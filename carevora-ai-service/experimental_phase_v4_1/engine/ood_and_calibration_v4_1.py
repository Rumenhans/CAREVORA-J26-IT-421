"""
CAREVORA Phase V4.1 — Training-Fold-Only Out-of-Domain (OOD) Detector & Validation Calibration
==============================================================================================
Explicitly separates five system outcomes:
  1. Valid high-confidence 5-class prediction (`ANG`, `FEA`, `HAP`, `NEU`, `SAD`)
  2. `UNCERTAIN` (in-domain speech, insufficient confidence or top-2 margin)
  3. `OUT_OF_DOMAIN` (acoustic/embedding distribution outside training manifold — e.g. unadapted
     Sinhala speech, extreme channel shift, or non-speech tonal artifacts)
  4. `NO_SPEECH` / `INVALID_AUDIO` (silence, too short, broadband noise)

ZERO test-set tuning: OOD bounds, Temperature Scaling T, and (min_conf, min_margin) are fit
exclusively on training/inner-validation speaker folds.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Dict, Sequence, Tuple

import numpy as np
from scipy.optimize import minimize_scalar
from sklearn.decomposition import PCA
from sklearn.preprocessing import StandardScaler

CLASSES_5: Tuple[str, ...] = ("ANG", "FEA", "HAP", "NEU", "SAD")


def apply_temperature(probs: np.ndarray, temperature: float) -> np.ndarray:
    t = max(float(temperature), 0.10)
    p = np.asarray(probs, dtype=np.float64)
    is_1d = p.ndim == 1
    if is_1d:
        p = p[None, :]
    lp = np.log(np.clip(p, 1e-7, 1.0)) / t
    lp -= np.max(lp, axis=1, keepdims=True)
    ep = np.exp(lp)
    out = ep / np.maximum(np.sum(ep, axis=1, keepdims=True), 1e-12)
    return out[0] if is_1d else out


def fit_temperature_val_only(
    val_probs: np.ndarray,
    val_labels: Sequence[str],
    classes: Sequence[str] = CLASSES_5,
) -> float:
    c2i = {c: i for i, c in enumerate(classes)}
    y_idx = np.asarray([c2i[y] for y in val_labels], dtype=np.int64)
    p = np.clip(np.asarray(val_probs, dtype=np.float64), 1e-7, 1.0)

    def _nll(t: float) -> float:
        cal = apply_temperature(p, t)
        return float(-np.mean(np.log(np.clip(cal[np.arange(len(y_idx)), y_idx], 1e-7, 1.0))))

    res = minimize_scalar(_nll, bounds=(0.25, 5.0), method="bounded")
    return round(float(res.x), 6)


class PCAMahalanobisOODDetector:
    """
    Lightweight, fast (< 0.1 ms) feature-space Out-of-Domain detector combining:
      - Regularized Mahalanobis distance inside the principal training acoustic/SSL subspace
      - Normalized orthogonal PCA reconstruction error (catches spectral/channel shift outside subspace)
    Fit strictly on `X_train`; threshold calibrated strictly on unseen `X_val` speakers!
    """

    def __init__(self, n_components: int = 32, reg_eps: float = 0.05) -> None:
        self.n_components = int(n_components)
        self.reg_eps = float(reg_eps)
        self.scaler = StandardScaler()
        self.pca: PCA | None = None
        self.mean_z: np.ndarray | None = None
        self.inv_cov: np.ndarray | None = None
        self.mahal_threshold: float = float("inf")
        self.recon_threshold: float = float("inf")

    def fit_train_only(self, X_train: np.ndarray) -> "PCAMahalanobisOODDetector":
        Xs = self.scaler.fit_transform(np.asarray(X_train, dtype=np.float64))
        k = min(self.n_components, Xs.shape[0] - 1, Xs.shape[1])
        self.pca = PCA(n_components=k, random_state=42)
        Z = self.pca.fit_transform(Xs)
        self.mean_z = np.mean(Z, axis=0)
        cov = np.cov(Z, rowvar=False) + np.eye(k) * self.reg_eps
        self.inv_cov = np.linalg.pinv(cov)
        return self

    def score_batch(self, X: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
        assert self.pca is not None and self.mean_z is not None and self.inv_cov is not None
        Xs = self.scaler.transform(np.asarray(X, dtype=np.float64))
        Z = self.pca.transform(Xs)
        diff = Z - self.mean_z[None, :]
        mahal = np.sqrt(np.maximum(np.sum((diff @ self.inv_cov) * diff, axis=1), 0.0))
        X_rec = self.pca.inverse_transform(Z)
        recon_rmse = np.sqrt(np.mean((Xs - X_rec) ** 2, axis=1))
        return mahal, recon_rmse

    def calibrate_thresholds_val_only(
        self,
        X_val_unseen_speakers: np.ndarray,
        *,
        percentile: float = 99.0,
        margin_multiplier: float = 1.10,
    ) -> Dict[str, float]:
        """Sets conservative OOD bounds from unseen in-domain validation speakers ONLY."""
        mahal_v, recon_v = self.score_batch(X_val_unseen_speakers)
        self.mahal_threshold = round(float(np.percentile(mahal_v, percentile) * margin_multiplier), 4)
        self.recon_threshold = round(float(np.percentile(recon_v, percentile) * margin_multiplier), 4)
        return {
            "mahal_threshold": self.mahal_threshold,
            "recon_threshold": self.recon_threshold,
            "val_mahal_median": round(float(np.median(mahal_v)), 4),
            "val_recon_median": round(float(np.median(recon_v)), 4),
        }

    def is_ood_batch(self, X: np.ndarray) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
        mahal, recon = self.score_batch(X)
        is_ood = (mahal > self.mahal_threshold) | (recon > self.recon_threshold)
        return is_ood, mahal, recon


@dataclass(frozen=True)
class ReliabilityDecision:
    final_label: str  # ANG|FEA|HAP|NEU|SAD|UNCERTAIN|OUT_OF_DOMAIN
    status: str  # ok|low_confidence_uncertain|out_of_domain
    raw_top_candidate: str
    confidence: float
    top2_margin: float
    ood_mahal_dist: float
    ood_recon_rmse: float
    is_ood: bool
    reason: str | None = None


def evaluate_single_reliability_decision(
    *,
    calibrated_probs: np.ndarray,
    ood_mahal: float,
    ood_recon: float,
    mahal_threshold: float,
    recon_threshold: float,
    min_confidence: float,
    min_margin: float,
    classes: Sequence[str] = CLASSES_5,
) -> ReliabilityDecision:
    p = np.asarray(calibrated_probs, dtype=np.float64)
    order = np.argsort(p)[::-1]
    top1_idx, top2_idx = int(order[0]), int(order[1])
    top1_p = float(p[top1_idx])
    margin = float(top1_p - p[top2_idx])
    cand = classes[top1_idx]

    is_ood = (ood_mahal > mahal_threshold) or (ood_recon > recon_threshold)
    if is_ood:
        return ReliabilityDecision(
            final_label="OUT_OF_DOMAIN",
            status="out_of_domain",
            raw_top_candidate=cand,
            confidence=round(top1_p, 4),
            top2_margin=round(margin, 4),
            ood_mahal_dist=round(float(ood_mahal), 4),
            ood_recon_rmse=round(float(ood_recon), 4),
            is_ood=True,
            reason=(
                f"acoustic_embedding_ood (mahal={ood_mahal:.2f}>{mahal_threshold:.2f} "
                f"or recon={ood_recon:.2f}>{recon_threshold:.2f})"
            ),
        )

    if top1_p < min_confidence:
        return ReliabilityDecision(
            final_label="UNCERTAIN",
            status="low_confidence_uncertain",
            raw_top_candidate=cand,
            confidence=round(top1_p, 4),
            top2_margin=round(margin, 4),
            ood_mahal_dist=round(float(ood_mahal), 4),
            ood_recon_rmse=round(float(ood_recon), 4),
            is_ood=False,
            reason=f"confidence_below_threshold ({top1_p:.3f} < {min_confidence:.2f})",
        )

    if margin < min_margin:
        return ReliabilityDecision(
            final_label="UNCERTAIN",
            status="low_confidence_uncertain",
            raw_top_candidate=cand,
            confidence=round(top1_p, 4),
            top2_margin=round(margin, 4),
            ood_mahal_dist=round(float(ood_mahal), 4),
            ood_recon_rmse=round(float(ood_recon), 4),
            is_ood=False,
            reason=f"top2_margin_below_threshold ({margin:.3f} < {min_margin:.2f})",
        )

    return ReliabilityDecision(
        final_label=cand,
        status="ok",
        raw_top_candidate=cand,
        confidence=round(top1_p, 4),
        top2_margin=round(margin, 4),
        ood_mahal_dist=round(float(ood_mahal), 4),
        ood_recon_rmse=round(float(ood_recon), 4),
        is_ood=False,
        reason=None,
    )
