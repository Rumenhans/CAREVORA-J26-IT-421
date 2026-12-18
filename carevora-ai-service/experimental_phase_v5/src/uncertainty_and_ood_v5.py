"""
CAREVORA Phase V5 — Calibration, Uncertainty Estimation & Representation-Based OOD Detection
=============================================================================================
Fully implemented, leakage-controlled reliability module supporting:
  1. Validation-only Temperature Scaling (`fit_temperature_val_only`, `apply_temperature`)
  2. Uncertainty estimation (calibrated confidence, top-2 margin, normalized Shannon entropy)
  3. Representation-based OOD detection (`RepresentationMahalanobisOOD`):
     - Regularized PCA-whitened Mahalanobis distance
     - Normalized orthogonal PCA reconstruction RMSE
     - Optional class-conditional tied-covariance Mahalanobis distance (min across classes)
     - Fit strictly on training representations; thresholds calibrated ONLY on unseen validation speakers
  4. Five-way safe rejection hierarchy:
     `HAPPY | SAD | ANGRY | FEAR | CALM` vs. `UNCERTAIN` vs. `OUT_OF_DOMAIN`
  5. Strict OOD False Acceptance Rate (`OOD-FAR`) & OOD Detection Rate (`OOD-DR`) metrics
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Any, Dict, Optional, Sequence, Tuple

import numpy as np
from scipy.optimize import minimize_scalar
from sklearn.decomposition import PCA
from sklearn.preprocessing import StandardScaler

V5_EMOTION_CLASSES: Tuple[str, ...] = ("HAPPY", "SAD", "ANGRY", "FEAR", "CALM")


def softmax_logits(logits: np.ndarray, temperature: float = 1.0) -> np.ndarray:
    t = max(float(temperature), 0.10)
    z = np.asarray(logits, dtype=np.float64) / t
    is_1d = z.ndim == 1
    if is_1d:
        z = z[None, :]
    z = z - np.max(z, axis=1, keepdims=True)
    ez = np.exp(z)
    probs = ez / np.maximum(np.sum(ez, axis=1, keepdims=True), 1e-12)
    return probs[0] if is_1d else probs


def apply_temperature_probs(probs: np.ndarray, temperature: float) -> np.ndarray:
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
    val_probs_or_logits: np.ndarray,
    val_labels: Sequence[str],
    *,
    is_logits: bool = False,
    classes: Sequence[str] = V5_EMOTION_CLASSES,
) -> float:
    """Fits scalar temperature T minimizing NLL strictly on held-out validation speakers."""
    c2i = {c: i for i, c in enumerate(classes)}
    y_idx = np.asarray([c2i[y] for y in val_labels], dtype=np.int64)
    arr = np.asarray(val_probs_or_logits, dtype=np.float64)

    def _nll(t: float) -> float:
        cal = softmax_logits(arr, t) if is_logits else apply_temperature_probs(arr, t)
        return float(-np.mean(np.log(np.clip(cal[np.arange(len(y_idx)), y_idx], 1e-7, 1.0))))

    res = minimize_scalar(_nll, bounds=(0.25, 5.0), method="bounded")
    return round(float(res.x), 6)


def compute_normalized_entropy(probs: np.ndarray) -> np.ndarray:
    """Normalized Shannon predictive entropy in [0, 1] (`0` = certain, `1` = uniform uncertainty)."""
    p = np.clip(np.asarray(probs, dtype=np.float64), 1e-12, 1.0)
    is_1d = p.ndim == 1
    if is_1d:
        p = p[None, :]
    k = p.shape[1]
    ent = -np.sum(p * np.log(p), axis=1) / max(math.log(max(k, 2)), 1e-9)
    return float(ent[0]) if is_1d else ent


def compute_ece_mce(
    probs: np.ndarray,
    y_true: Sequence[str],
    *,
    classes: Sequence[str] = V5_EMOTION_CLASSES,
    n_bins: int = 10,
) -> Dict[str, float]:
    """Computes 10-bin Expected Calibration Error (ECE) & Maximum Calibration Error (MCE)."""
    p = np.asarray(probs, dtype=np.float64)
    c2i = {c: i for i, c in enumerate(classes)}
    yt = np.asarray([c2i[y] for y in y_true], dtype=np.int64)
    pred = np.argmax(p, axis=1)
    conf = np.max(p, axis=1)
    corr = (pred == yt).astype(np.float64)

    edges = np.linspace(0.0, 1.0, n_bins + 1)
    ece = 0.0
    mce = 0.0
    n = max(len(yt), 1)
    for b in range(n_bins):
        lo, hi = edges[b], edges[b + 1]
        mask = (conf >= lo) & (conf <= hi) if b == n_bins - 1 else (conf >= lo) & (conf < hi)
        if np.any(mask):
            gap = abs(float(np.mean(corr[mask])) - float(np.mean(conf[mask])))
            ece += (float(np.sum(mask)) / n) * gap
            mce = max(mce, gap)
    return {"ece": round(float(ece), 5), "mce": round(float(mce), 5)}


class RepresentationMahalanobisOOD:
    """
    Representation-based Out-of-Domain (OOD) detector combining:
      1. PCA-whitened Mahalanobis distance (class-conditional min if train labels supplied, else global)
      2. Orthogonal PCA reconstruction RMSE (catches out-of-subspace channel/language/non-speech shifts)

    Zero test leakage: fit strictly on `X_train` and calibrate thresholds strictly on unseen `X_val`.
    """

    def __init__(self, n_components: int = 32, reg_eps: float = 0.05) -> None:
        self.n_components = int(n_components)
        self.reg_eps = float(reg_eps)
        self.scaler = StandardScaler()
        self.pca: Optional[PCA] = None
        self.class_means_: Dict[str, np.ndarray] = {}
        self.global_mean_: Optional[np.ndarray] = None
        self.inv_cov_: Optional[np.ndarray] = None
        self.mahal_threshold: float = float("inf")
        self.recon_threshold: float = float("inf")
        self.is_fit: bool = False

    def fit_train_only(
        self, X_train: np.ndarray, y_train: Optional[Sequence[str]] = None
    ) -> "RepresentationMahalanobisOOD":
        Xs = self.scaler.fit_transform(np.asarray(X_train, dtype=np.float64))
        k = min(self.n_components, max(1, Xs.shape[0] - 1), Xs.shape[1])
        self.pca = PCA(n_components=k, random_state=42)
        Z = self.pca.fit_transform(Xs)
        self.global_mean_ = np.mean(Z, axis=0)
        self.class_means_ = {}

        if y_train is not None:
            y_arr = np.asarray(list(y_train))
            residuals = []
            for cls in sorted(set(y_arr.tolist())):
                m = y_arr == cls
                if int(np.sum(m)) >= 2:
                    mu_c = np.mean(Z[m], axis=0)
                    self.class_means_[cls] = mu_c
                    residuals.append(Z[m] - mu_c[None, :])
            if residuals:
                res_all = np.vstack(residuals)
                cov = (res_all.T @ res_all) / max(res_all.shape[0] - 1, 1) + np.eye(k) * self.reg_eps
            else:
                cov = np.cov(Z, rowvar=False) + np.eye(k) * self.reg_eps
        else:
            cov = np.cov(Z, rowvar=False) + np.eye(k) * self.reg_eps

        if np.ndim(cov) == 0:
            cov = np.array([[float(cov)]], dtype=np.float64)
        self.inv_cov_ = np.linalg.pinv(cov)
        self.is_fit = True
        return self

    def score_batch(self, X: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
        if not self.is_fit or self.pca is None or self.inv_cov_ is None or self.global_mean_ is None:
            raise RuntimeError("RepresentationMahalanobisOOD must be fit via fit_train_only() first.")
        Xs = self.scaler.transform(np.asarray(X, dtype=np.float64))
        Z = self.pca.transform(Xs)
        if self.class_means_:
            dists = []
            for mu_c in self.class_means_.values():
                diff = Z - mu_c[None, :]
                d = np.sqrt(np.maximum(np.sum((diff @ self.inv_cov_) * diff, axis=1), 0.0))
                dists.append(d)
            mahal = np.min(np.vstack(dists), axis=0)
        else:
            diff = Z - self.global_mean_[None, :]
            mahal = np.sqrt(np.maximum(np.sum((diff @ self.inv_cov_) * diff, axis=1), 0.0))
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
        mahal_v, recon_v = self.score_batch(X_val_unseen_speakers)
        self.mahal_threshold = round(float(np.percentile(mahal_v, percentile) * margin_multiplier), 4)
        self.recon_threshold = round(float(np.percentile(recon_v, percentile) * margin_multiplier), 4)
        return {
            "mahal_threshold": self.mahal_threshold,
            "recon_threshold": self.recon_threshold,
            "val_mahal_median": round(float(np.median(mahal_v)), 4),
            "val_recon_median": round(float(np.median(recon_v)), 4),
        }

    def predict_ood_flags(self, X: np.ndarray) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
        mahal, recon = self.score_batch(X)
        is_ood = (mahal > self.mahal_threshold) | (recon > self.recon_threshold)
        return is_ood, mahal, recon


@dataclass(frozen=True)
class ReliabilityGateConfig:
    min_confidence: float = 0.52
    min_margin: float = 0.12
    max_norm_entropy: float = 0.78


@dataclass(frozen=True)
class ReliabilityDecisionV5:
    final_label: str  # HAPPY|SAD|ANGRY|FEAR|CALM|UNCERTAIN|OUT_OF_DOMAIN
    status: str       # ok|low_confidence_uncertain|out_of_domain
    raw_top_candidate: str
    confidence: float
    top2_margin: float
    normalized_entropy: float
    ood_mahal_dist: float
    ood_recon_rmse: float
    is_out_of_domain: bool
    reason: Optional[str]


def decide_single_prediction_v5(
    *,
    calibrated_probs: np.ndarray,
    ood_mahal: float,
    ood_recon: float,
    mahal_threshold: float,
    recon_threshold: float,
    gate_cfg: ReliabilityGateConfig = ReliabilityGateConfig(),
    classes: Sequence[str] = V5_EMOTION_CLASSES,
) -> ReliabilityDecisionV5:
    """Applies V5's strict reliability hierarchy: OOD -> Confidence/Margin/Entropy -> 5-Class Label."""
    p = np.asarray(calibrated_probs, dtype=np.float64)
    order = np.argsort(p)[::-1]
    top1_i, top2_i = int(order[0]), int(order[1])
    top1_p = float(p[top1_i])
    margin = float(top1_p - p[top2_i])
    norm_ent = float(compute_normalized_entropy(p))
    cand = str(classes[top1_i])

    is_ood = (ood_mahal > mahal_threshold) or (ood_recon > recon_threshold)
    if is_ood:
        return ReliabilityDecisionV5(
            final_label="OUT_OF_DOMAIN",
            status="out_of_domain",
            raw_top_candidate=cand,
            confidence=round(top1_p, 4),
            top2_margin=round(margin, 4),
            normalized_entropy=round(norm_ent, 4),
            ood_mahal_dist=round(float(ood_mahal), 4),
            ood_recon_rmse=round(float(ood_recon), 4),
            is_out_of_domain=True,
            reason=(
                f"representation_ood (mahal={ood_mahal:.2f}>{mahal_threshold:.2f} "
                f"or recon={ood_recon:.2f}>{recon_threshold:.2f})"
            ),
        )

    if top1_p < gate_cfg.min_confidence:
        return ReliabilityDecisionV5(
            final_label="UNCERTAIN",
            status="low_confidence_uncertain",
            raw_top_candidate=cand,
            confidence=round(top1_p, 4),
            top2_margin=round(margin, 4),
            normalized_entropy=round(norm_ent, 4),
            ood_mahal_dist=round(float(ood_mahal), 4),
            ood_recon_rmse=round(float(ood_recon), 4),
            is_out_of_domain=False,
            reason=f"confidence_below_threshold ({top1_p:.3f} < {gate_cfg.min_confidence:.2f})",
        )

    if margin < gate_cfg.min_margin:
        return ReliabilityDecisionV5(
            final_label="UNCERTAIN",
            status="low_confidence_uncertain",
            raw_top_candidate=cand,
            confidence=round(top1_p, 4),
            top2_margin=round(margin, 4),
            normalized_entropy=round(norm_ent, 4),
            ood_mahal_dist=round(float(ood_mahal), 4),
            ood_recon_rmse=round(float(ood_recon), 4),
            is_out_of_domain=False,
            reason=f"top2_margin_below_threshold ({margin:.3f} < {gate_cfg.min_margin:.2f})",
        )

    if norm_ent > gate_cfg.max_norm_entropy:
        return ReliabilityDecisionV5(
            final_label="UNCERTAIN",
            status="low_confidence_uncertain",
            raw_top_candidate=cand,
            confidence=round(top1_p, 4),
            top2_margin=round(margin, 4),
            normalized_entropy=round(norm_ent, 4),
            ood_mahal_dist=round(float(ood_mahal), 4),
            ood_recon_rmse=round(float(ood_recon), 4),
            is_out_of_domain=False,
            reason=f"entropy_above_threshold ({norm_ent:.3f} > {gate_cfg.max_norm_entropy:.2f})",
        )

    return ReliabilityDecisionV5(
        final_label=cand,
        status="ok",
        raw_top_candidate=cand,
        confidence=round(top1_p, 4),
        top2_margin=round(margin, 4),
        normalized_entropy=round(norm_ent, 4),
        ood_mahal_dist=round(float(ood_mahal), 4),
        ood_recon_rmse=round(float(ood_recon), 4),
        is_out_of_domain=False,
        reason=None,
    )


def compute_ood_false_acceptance_rate(
    ood_flags_on_true_ood: Sequence[bool],
    ood_flags_on_in_domain: Optional[Sequence[bool]] = None,
) -> Dict[str, Any]:
    """
    Computes OOD False Acceptance Rate (`OOD-FAR`): fraction of TRUE out-of-domain samples
    that were erroneously accepted as in-domain (lower is safer; `0.0` = perfect OOD safety).
    Also reports `OOD Detection Rate (OOD-DR = 1 - OOD-FAR)` and optional in-domain false-reject rate.
    """
    arr_ood = np.asarray(list(ood_flags_on_true_ood), dtype=bool)
    if arr_ood.size == 0:
        raise ValueError("ood_flags_on_true_ood cannot be empty.")
    ood_dr = float(np.mean(arr_ood))
    ood_far = float(1.0 - ood_dr)
    out: Dict[str, Any] = {
        "n_true_ood": int(arr_ood.size),
        "ood_detection_rate": round(ood_dr, 5),
        "ood_false_acceptance_rate": round(ood_far, 5),
    }
    if ood_flags_on_in_domain is not None and len(ood_flags_on_in_domain) > 0:
        arr_id = np.asarray(list(ood_flags_on_in_domain), dtype=bool)
        out["n_in_domain"] = int(arr_id.size)
        out["in_domain_false_ood_rate"] = round(float(np.mean(arr_id)), 5)
    return out
