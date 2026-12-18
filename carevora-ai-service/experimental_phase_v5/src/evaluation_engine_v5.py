"""
CAREVORA Phase V5 — Speaker-Independent Evaluation Engine & E1–E7 Experiment Registry
======================================================================================
Implements ALL Phase V5 Section 5 & Section 7 evaluation requirements cleanly and
deterministically, ready to execute automatically once ERC-approved genuine multi-speaker
Sinhala elderly data pass `dataset_eligibility_v5.py`:

Metrics computed:
  1. Overall All-Submitted Exact Accuracy (`correct / n_total`) & Accepted-Subset Accuracy
  2. Macro-F1, UAR (Unweighted Average Recall), Balanced Accuracy
  3. Per-class Precision, Recall, F1, Support, Abstained & OOD counts
     — with explicit `SAD` & `FEAR` recall safety alerts (`< 0.65`)
  4. `5×5` accepted Confusion Matrix & `5×7` all-submitted Confusion Matrix (`+ UNCERTAIN, OUT_OF_DOMAIN`)
  5. 10-bin ECE, MCE, Multiclass Brier Score, Negative Log-Likelihood (`NLL`)
  6. OOD False Acceptance Rate (`OOD-FAR`) & OOD Detection Rate (`OOD-DR`)
  7. Coverage–Risk curve & Area Under Risk–Coverage Curve (`AURC`)
  8. Speaker-clustered bootstrap 95% confidence intervals (resampling speakers, NOT clips!)
  9. CPU inference latency (median, P95) & Peak RSS memory profiler
 10. Complete `E1`–`E7` comparative experiment registry + gated pipeline runner
"""

from __future__ import annotations

import time
from dataclasses import dataclass
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import numpy as np
import psutil
from sklearn.metrics import (
    accuracy_score,
    balanced_accuracy_score,
    confusion_matrix,
    f1_score,
    precision_recall_fscore_support,
)

from src.dataset_eligibility_v5 import (
    UtteranceMetadataRecord,
    V5EligibilityRequirements,
    audit_dataset_eligibility_v5,
)
from src.uncertainty_and_ood_v5 import (
    V5_EMOTION_CLASSES,
    compute_ece_mce,
    compute_ood_false_acceptance_rate,
)


@dataclass(frozen=True)
class V5ExperimentSpec:
    exp_id: str
    name: str
    branch_a_backbone: Optional[str]
    branch_b_acoustics: bool
    temporal_module: str
    fusion_mechanism: str
    training_mode: str
    status: str


V5_EXPERIMENTS_E1_TO_E7: Tuple[V5ExperimentSpec, ...] = (
    V5ExperimentSpec(
        exp_id="E1",
        name="V4.1 Acoustic Baseline (216D / 84D V5 Acoustic Comparator)",
        branch_a_backbone=None,
        branch_b_acoustics=True,
        temporal_module="None (utterance statistics)",
        fusion_mechanism="Acoustic-only classifier",
        training_mode="cpu_sklearn",
        status="READY_AWAITING_ELIGIBLE_SINHALA_ELDERLY_DATA",
    ),
    V5ExperimentSpec(
        exp_id="E2",
        name="WavLM Base+ + MLP",
        branch_a_backbone="wavlm_base_plus",
        branch_b_acoustics=False,
        temporal_module="Masked Mean+Std Pooling",
        fusion_mechanism="Encoder-only MLP (`EncoderMLPHeadV5`)",
        training_mode="frozen_encoder_first",
        status="SCAFFOLDED_UNTRAINED_AWAITING_DOWNLOAD_APPROVAL_AND_DATA",
    ),
    V5ExperimentSpec(
        exp_id="E3",
        name="WavLM Base+ + BiLSTM",
        branch_a_backbone="wavlm_base_plus",
        branch_b_acoustics=False,
        temporal_module="1-Layer BiLSTM + Masked Attention",
        fusion_mechanism="Encoder-only temporal (`EncoderBiLSTMHeadV5`)",
        training_mode="frozen_encoder_first",
        status="SCAFFOLDED_UNTRAINED_AWAITING_DOWNLOAD_APPROVAL_AND_DATA",
    ),
    V5ExperimentSpec(
        exp_id="E4",
        name="WavLM Base+ + Acoustic Feature Fusion",
        branch_a_backbone="wavlm_base_plus",
        branch_b_acoustics=True,
        temporal_module="Masked Mean+Std Pooling",
        fusion_mechanism="Gated utterance-level fusion (`LateAcousticFusionV5`)",
        training_mode="frozen_encoder_first",
        status="SCAFFOLDED_UNTRAINED_AWAITING_DOWNLOAD_APPROVAL_AND_DATA",
    ),
    V5ExperimentSpec(
        exp_id="E5",
        name="WavLM Base+ + Acoustic Features + BiLSTM + Attention (Primary V5 Hypothesis)",
        branch_a_backbone="wavlm_base_plus",
        branch_b_acoustics=True,
        temporal_module="50 Hz Frame-Aligned 2-Layer BiLSTM + Masked Attention",
        fusion_mechanism="Age-Adaptive FiLM + Frame-Gated Cross-Modal Fusion (`AgeAdaptiveHybridAttentionV5`)",
        training_mode="frozen_encoder_first_then_optional_partial_finetune",
        status="SCAFFOLDED_UNTRAINED_AWAITING_DOWNLOAD_APPROVAL_AND_DATA",
    ),
    V5ExperimentSpec(
        exp_id="E6",
        name="HuBERT Base + Acoustic Feature Fusion",
        branch_a_backbone="hubert_base",
        branch_b_acoustics=True,
        temporal_module="Masked Mean+Std Pooling (and optional E5 temporal)",
        fusion_mechanism="Gated acoustic fusion (`LateAcousticFusionV5`)",
        training_mode="frozen_encoder_first",
        status="SCAFFOLDED_UNTRAINED_AWAITING_DOWNLOAD_APPROVAL_AND_DATA",
    ),
    V5ExperimentSpec(
        exp_id="E7",
        name="XLS-R 300M + Acoustic Feature Fusion",
        branch_a_backbone="xls_r_300m",
        branch_b_acoustics=True,
        temporal_module="Masked Mean+Std Pooling (and optional E5 temporal)",
        fusion_mechanism="Gated acoustic fusion (`LateAcousticFusionV5`; GPU/RAM gated)",
        training_mode="frozen_encoder_only_on_cpu_gpu_for_finetune",
        status="SCAFFOLDED_UNTRAINED_AWAITING_DOWNLOAD_APPROVAL_HW_AND_DATA",
    ),
)


def compute_coverage_risk_curve(
    probs: np.ndarray,
    y_true: Sequence[str],
    *,
    classes: Sequence[str] = V5_EMOTION_CLASSES,
    n_points: int = 20,
) -> Dict[str, Any]:
    """
    Computes selective prediction Coverage–Risk curve and Area Under Risk–Coverage Curve (AURC).
    Risk(coverage) = error rate among the top-confidence `coverage` fraction of utterances.
    Lower AURC = better separation of correct vs. error predictions by confidence.
    """
    p = np.asarray(probs, dtype=np.float64)
    c2i = {c: i for i, c in enumerate(classes)}
    yt = np.asarray([c2i[y] for y in y_true], dtype=np.int64)
    conf = np.max(p, axis=1)
    pred = np.argmax(p, axis=1)
    errors = (pred != yt).astype(np.float64)

    order = np.argsort(conf)[::-1]
    sorted_err = errors[order]
    n = len(sorted_err)
    cum_err = np.cumsum(sorted_err)
    ks = np.arange(1, n + 1)
    all_cov = ks / float(n)
    all_risk = cum_err / ks.astype(np.float64)
    # Exact discrete AURC via trapezoid integration over [1/n, 1.0]
    aurc = float(np.trapezoid(all_risk, all_cov))

    sample_idx = np.unique(np.linspace(max(0, n // n_points - 1), n - 1, min(n_points, n)).astype(int))
    curve = [
        {
            "coverage": round(float(all_cov[i]), 4),
            "selective_risk": round(float(all_risk[i]), 4),
            "selective_accuracy": round(float(1.0 - all_risk[i]), 4),
            "confidence_cutoff": round(float(conf[order[i]]), 4),
        }
        for i in sample_idx
    ]
    return {"aurc": round(aurc, 5), "curve": curve}


def speaker_clustered_bootstrap_ci(
    y_true: Sequence[str],
    y_pred: Sequence[str],
    speakers: Sequence[str],
    *,
    classes: Sequence[str] = V5_EMOTION_CLASSES,
    n_boot: int = 2000,
    seed: int = 42,
) -> Dict[str, Any]:
    """Computes speaker-level clustered bootstrap 95% CIs (resamples whole speakers, never clips)."""
    yt = np.asarray(list(y_true))
    yp = np.asarray(list(y_pred))
    sp = np.asarray(list(speakers))
    uniq_spks = sorted(set(sp.tolist()))
    k_spk = len(uniq_spks)
    if k_spk < 2:
        return {"n_speakers": k_spk, "status": "INSUFFICIENT_SPEAKERS_FOR_CI"}

    blocks = [(yt[sp == s], yp[sp == s]) for s in uniq_spks]
    rng = np.random.default_rng(seed)
    accs, mf1s, uars = [], [], []
    cls_list = list(classes)

    for _ in range(n_boot):
        idxs = rng.integers(0, k_spk, size=k_spk)
        bt = np.concatenate([blocks[i][0] for i in idxs])
        bp = np.concatenate([blocks[i][1] for i in idxs])
        accs.append(float(accuracy_score(bt, bp)))
        mf1s.append(float(f1_score(bt, bp, labels=cls_list, average="macro", zero_division=0)))
        uars.append(float(balanced_accuracy_score(bt, bp)))

    return {
        "n_speakers": k_spk,
        "n_boot": int(n_boot),
        "accuracy_ci95": [round(float(np.percentile(accs, 2.5)), 4), round(float(np.percentile(accs, 97.5)), 4)],
        "macro_f1_ci95": [round(float(np.percentile(mf1s, 2.5)), 4), round(float(np.percentile(mf1s, 97.5)), 4)],
        "uar_ci95": [round(float(np.percentile(uars, 2.5)), 4), round(float(np.percentile(uars, 97.5)), 4)],
    }


def evaluate_predictions_v5(
    *,
    y_true: Sequence[str],
    final_labels: Sequence[str],
    calibrated_probs: np.ndarray,
    speakers: Sequence[str],
    ood_flags_on_true_ood: Optional[Sequence[bool]] = None,
    classes: Sequence[str] = V5_EMOTION_CLASSES,
    n_boot: int = 2000,
) -> Dict[str, Any]:
    """
    Computes the COMPLETE Phase V5 Section 7 metric suite without conflating denominators.
    `final_labels` may include `HAPPY`, `SAD`, `ANGRY`, `FEAR`, `CALM`, `UNCERTAIN`, `OUT_OF_DOMAIN`.
    """
    cls_list = list(classes)
    yt = np.asarray(list(y_true))
    fl = np.asarray(list(final_labels))
    sp = np.asarray(list(speakers))
    probs = np.asarray(calibrated_probs, dtype=np.float64)
    n_total = len(yt)
    assert len(fl) == len(sp) == len(probs) == n_total and n_total > 0

    acc_mask = np.isin(fl, cls_list)
    unc_mask = fl == "UNCERTAIN"
    ood_mask = fl == "OUT_OF_DOMAIN"
    n_acc = int(np.sum(acc_mask))
    n_unc = int(np.sum(unc_mask))
    n_ood = int(np.sum(ood_mask))

    # All-submitted exact accuracy (`correct / n_total` — abstained/OOD are NOT counted as correct)
    n_correct_exact = int(np.sum(acc_mask & (fl == yt)))
    all_submitted_exact_acc = float(n_correct_exact / n_total)
    wrong_forced = int(np.sum(acc_mask & (fl != yt)))

    # Accepted-subset classification metrics
    if n_acc > 0:
        yt_a, fl_a, sp_a = yt[acc_mask], fl[acc_mask], sp[acc_mask]
        accepted_acc = float(accuracy_score(yt_a, fl_a))
        macro_f1 = float(f1_score(yt_a, fl_a, labels=cls_list, average="macro", zero_division=0))
        uar = float(balanced_accuracy_score(yt_a, fl_a))
        pr, rc, f1s, sup = precision_recall_fscore_support(
            yt_a, fl_a, labels=cls_list, zero_division=0
        )
        cm_5x5 = confusion_matrix(yt_a, fl_a, labels=cls_list).tolist()
        spk_ci = speaker_clustered_bootstrap_ci(yt_a, fl_a, sp_a, classes=cls_list, n_boot=n_boot)
    else:
        accepted_acc = macro_f1 = uar = 0.0
        pr = rc = f1s = np.zeros(len(cls_list))
        sup = np.zeros(len(cls_list), dtype=int)
        cm_5x5 = np.zeros((len(cls_list), len(cls_list)), dtype=int).tolist()
        spk_ci = {"n_speakers": 0, "status": "ZERO_ACCEPTED_PREDICTIONS"}

    # Full 5×7 all-submitted confusion matrix (rows=5 true classes, cols=5 classes + UNCERTAIN + OUT_OF_DOMAIN)
    ext_cols = cls_list + ["UNCERTAIN", "OUT_OF_DOMAIN"]
    cm_5x7 = []
    for c_true in cls_list:
        rm = yt == c_true
        cm_5x7.append([int(np.sum(rm & (fl == c_pred))) for c_pred in ext_cols])

    per_class: Dict[str, Any] = {}
    for idx, c in enumerate(cls_list):
        rm = yt == c
        per_class[c] = {
            "precision": round(float(pr[idx]), 4),
            "recall": round(float(rc[idx]), 4),
            "f1": round(float(f1s[idx]), 4),
            "support_total": int(np.sum(rm)),
            "support_accepted": int(sup[idx]),
            "abstained_uncertain": int(np.sum(rm & unc_mask)),
            "rejected_ood": int(np.sum(rm & ood_mask)),
        }

    # Calibration metrics computed on ALL submitted probabilities prior to abstention
    c2i = {c: i for i, c in enumerate(cls_list)}
    yt_idx = np.asarray([c2i[y] for y in yt], dtype=np.int64)
    onehot = np.eye(len(cls_list))[yt_idx]
    cal_stats = compute_ece_mce(probs, yt, classes=cls_list, n_bins=10)
    brier = float(np.mean(np.sum((probs - onehot) ** 2, axis=1)))
    nll = float(-np.mean(np.log(np.clip(probs[np.arange(n_total), yt_idx], 1e-7, 1.0))))
    cov_risk = compute_coverage_risk_curve(probs, yt, classes=cls_list)

    ood_summary = (
        compute_ood_false_acceptance_rate(ood_flags_on_true_ood, ood_mask.tolist())
        if ood_flags_on_true_ood is not None
        else {"in_domain_false_ood_rate": round(float(n_ood / n_total), 5), "true_ood_eval": "NOT_SUPPLIED"}
    )

    return {
        "n_submitted": int(n_total),
        "n_accepted": n_acc,
        "n_uncertain": n_unc,
        "n_out_of_domain": n_ood,
        "coverage_pct": round(100.0 * n_acc / n_total, 2),
        "uncertain_rate_pct": round(100.0 * n_unc / n_total, 2),
        "in_domain_ood_rejection_pct": round(100.0 * n_ood / n_total, 2),
        "all_submitted_exact_accuracy": round(all_submitted_exact_acc, 4),
        "accepted_accuracy": round(accepted_acc, 4),
        "macro_f1": round(macro_f1, 4),
        "uar": round(uar, 4),
        "balanced_accuracy": round(uar, 4),
        "wrong_forced_predictions_count": wrong_forced,
        "wrong_forced_predictions_pct_of_all": round(100.0 * wrong_forced / n_total, 2),
        "sad_recall": per_class["SAD"]["recall"],
        "fear_recall": per_class["FEAR"]["recall"],
        "sad_recall_safety_alert": bool(per_class["SAD"]["recall"] < 0.65),
        "fear_recall_safety_alert": bool(per_class["FEAR"]["recall"] < 0.65),
        "per_class": per_class,
        "confusion_matrix_5x5_accepted": cm_5x5,
        "confusion_matrix_5x7_all_submitted": cm_5x7,
        "ece_10bin": cal_stats["ece"],
        "mce_10bin": cal_stats["mce"],
        "brier_score": round(brier, 5),
        "nll": round(nll, 5),
        "ood_metrics": ood_summary,
        "coverage_risk": cov_risk,
        "speaker_clustered_ci95": spk_ci,
    }


def benchmark_cpu_latency_and_memory(
    fn: Callable[[], Any],
    *,
    n_warmup: int = 2,
    n_runs: int = 10,
    audio_duration_ms: float = 0.0,
) -> Dict[str, Any]:
    """Measures CPU median/P95 latency & process RSS/Peak RSS strictly separated from audio duration."""
    proc = psutil.Process()
    for _ in range(n_warmup):
        fn()
    rss_before = round(proc.memory_info().rss / 1048576.0, 2)
    latencies: List[float] = []
    for _ in range(n_runs):
        t0 = time.perf_counter()
        fn()
        latencies.append((time.perf_counter() - t0) * 1000.0)
    mi = proc.memory_info()
    peak_rss = getattr(mi, "peak_wset", mi.rss)
    return {
        "n_runs": int(n_runs),
        "audio_recording_duration_ms": round(float(audio_duration_ms), 2),
        "ai_latency_median_ms": round(float(np.median(latencies)), 3),
        "ai_latency_p95_ms": round(float(np.percentile(latencies, 95)), 3),
        "rss_before_mb": rss_before,
        "rss_after_mb": round(mi.rss / 1048576.0, 2),
        "peak_rss_mb": round(peak_rss / 1048576.0, 2),
    }


def run_gated_v5_training_pipeline_preflight(
    records: Sequence[UtteranceMetadataRecord],
    *,
    dataset_name: str,
    requirements: V5EligibilityRequirements = V5EligibilityRequirements(),
) -> Dict[str, Any]:
    """
    Future training/evaluation entry-point preflight gate.
    Refuses to start E1–E7 training unless genuine ERC-approved Sinhala elderly data pass
    every Phase V5 eligibility check.
    """
    audit = audit_dataset_eligibility_v5(records, dataset_name=dataset_name, requirements=requirements)
    if not audit["eligible_for_training_and_validation"]:
        return {
            "pipeline_status": "HALTED_INELIGIBLE_DATA",
            "decision": audit["decision"],
            "training_executed": False,
            "eligibility_audit": audit,
            "registered_experiments": [e.exp_id for e in V5_EXPERIMENTS_E1_TO_E7],
        }
    return {
        "pipeline_status": "READY_FOR_SPEAKER_INDEPENDENT_E1_TO_E7_EXECUTION",
        "decision": audit["decision"],
        "training_executed": False,
        "eligibility_audit": audit,
        "registered_experiments": [e.exp_id for e in V5_EXPERIMENTS_E1_TO_E7],
    }
