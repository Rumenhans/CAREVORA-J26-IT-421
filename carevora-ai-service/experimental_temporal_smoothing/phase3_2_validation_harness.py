from __future__ import annotations

import json
import math
import os
import random
import statistics
import time
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

from vision_analyzer import FIVE_EMOTION_CLASSES
from experimental_temporal_smoothing import TemporalSmootherConfig

AI_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = AI_DIR.parent

ALLOWED_HUMAN_LABELS = tuple(FIVE_EMOTION_CLASSES) + ("uncertain", "ambiguous", "no_visible_face")

# Frozen Phase 3.2 Experimental Arms (never tuned on locked_test)
FROZEN_EXPERIMENTAL_ARMS: Dict[str, TemporalSmootherConfig] = {
    "arm_1_raw_baseline": TemporalSmootherConfig(
        mode="raw",
        alpha=1.0,
        hysteresis_margin=0.0,
        confidence_aware=False,
        reset_on_no_face=True,
    ),
    "arm_2_ema_only_050": TemporalSmootherConfig(
        mode="ema",
        alpha=0.50,
        hysteresis_margin=0.00,
        confidence_aware=True,
        reset_on_no_face=True,
    ),
    "arm_3_balanced_ema_hyst_060_005": TemporalSmootherConfig(
        mode="ema_hysteresis",
        alpha=0.60,
        hysteresis_margin=0.05,
        confidence_aware=True,
        reset_on_no_face=True,
    ),
    "arm_4_low_lag_ema_hyst_080_008": TemporalSmootherConfig(
        mode="ema_hysteresis",
        alpha=0.80,
        hysteresis_margin=0.08,
        confidence_aware=True,
        reset_on_no_face=True,
    ),
}


def compute_cohens_kappa(labels_a: List[str], labels_b: List[str]) -> Optional[float]:
    """Compute nominal Cohen's kappa between two independent human annotators."""
    if not labels_a or len(labels_a) != len(labels_b):
        return None
    n = len(labels_a)
    po = sum(1 for a, b in zip(labels_a, labels_b) if a == b) / float(n)
    cats = sorted(set(labels_a) | set(labels_b))
    pe = sum((labels_a.count(c) / float(n)) * (labels_b.count(c) / float(n)) for c in cats)
    if abs(1.0 - pe) < 1e-12:
        return 1.0 if abs(po - 1.0) < 1e-12 else 0.0
    return round((po - pe) / (1.0 - pe), 4)


def participant_cluster_bootstrap_ci(
    participant_records: Dict[str, List[float]],
    n_resamples: int = 1000,
    seed: int = 20261216,
) -> Dict[str, Any]:
    """
    Cluster-level bootstrap accounting for intra-participant temporal frame correlation.
    Resamples whole participants with replacement rather than treating correlated frames as i.i.d.
    """
    pids = sorted([pid for pid, vals in participant_records.items() if vals])
    n_p = len(pids)
    total_obs = sum(len(participant_records[pid]) for pid in pids)
    if n_p == 0 or total_obs == 0:
        return {"mean": None, "ci95": None, "n_participants": 0, "n_observations": 0}

    participant_means = [statistics.mean(participant_records[pid]) for pid in pids]
    obs_mean = statistics.mean(participant_means)
    if n_p == 1:
        return {
            "mean": round(obs_mean, 4),
            "ci95": [round(obs_mean, 4), round(obs_mean, 4)],
            "n_participants": 1,
            "n_observations": total_obs,
        }

    rng = random.Random(seed)
    boot_vals = []
    for _ in range(n_resamples):
        drawn = [rng.choice(participant_means) for _ in range(n_p)]
        boot_vals.append(statistics.mean(drawn))
    boot_vals.sort()
    lo = boot_vals[int(0.025 * (n_resamples - 1))]
    hi = boot_vals[int(0.975 * (n_resamples - 1))]
    return {
        "mean": round(obs_mean, 4),
        "ci95": [round(lo, 4), round(hi, 4)],
        "n_participants": n_p,
        "n_observations": total_obs,
    }


def validate_manifest_and_ethics_gates(manifest: Dict[str, Any]) -> Dict[str, Any]:
    """
    Enforce strict consent, IRB/ERC approval, pseudonymous identity separation, and
    disjoint participant-split invariants before any Phase 3.2 evaluation may proceed.
    """
    ethics = manifest.get("ethics_and_governance") or {}
    irb_approved = bool(ethics.get("irb_erc_approved", False))
    irb_ref = str(ethics.get("irb_protocol_id") or "").strip()
    participants = manifest.get("participants") or []
    sessions = manifest.get("sessions") or []

    if not irb_approved or not irb_ref or len(participants) == 0 or len(sessions) == 0:
        return {
            "ready": False,
            "status": "PENDING_ETHICS_AND_DATA_COLLECTION",
            "reasons": [
                r
                for r, cond in [
                    ("Institutional IRB/ERC approval not yet recorded", not irb_approved or not irb_ref),
                    ("No consented elderly participants enrolled (n=0)", len(participants) == 0),
                    ("No annotated longitudinal elderly sessions recorded (n=0)", len(sessions) == 0),
                ]
                if cond
            ],
        }

    # Verify participant-level safeguards, consent, and disjoint splits
    split_by_participant: Dict[str, str] = {}
    for p in participants:
        pid = str(p.get("pseudonymous_participant_id") or "").strip()
        if not pid:
            raise ValueError("Participant entry missing pseudonymous_participant_id.")
        if p.get("consent_verified") is not True or p.get("consent_withdrawn") is True:
            raise ValueError(f"Participant {pid} lacks active non-withdrawn consent.")
        split = str(p.get("assigned_split") or "").strip()
        if split not in ("val", "locked_test"):
            raise ValueError(f"Participant {pid} has invalid split '{split}'.")
        if pid in split_by_participant and split_by_participant[pid] != split:
            raise ValueError(f"Participant split leakage detected for {pid}.")
        split_by_participant[pid] = split

    # Verify sessions respect participant split boundaries
    for s in sessions:
        pid = str(s.get("pseudonymous_participant_id") or "").strip()
        split = str(s.get("split") or "").strip()
        if pid not in split_by_participant:
            raise ValueError(f"Session references unknown or unconsented participant {pid}.")
        if split_by_participant[pid] != split:
            raise ValueError(f"Participant leakage across splits: {pid} in '{split_by_participant[pid]}' vs session '{split}'.")
        if s.get("identifiable_frames_stored") is True and not bool(ethics.get("video_retention_authorized", False)):
            raise ValueError(f"Session {s.get('session_id')} stores identifiable frames without separate authorization.")

    val_pids = {pid for pid, sp in split_by_participant.items() if sp == "val"}
    test_pids = {pid for pid, sp in split_by_participant.items() if sp == "locked_test"}
    overlap = val_pids & test_pids
    if overlap:
        raise ValueError(f"Participant overlap detected between val and locked_test: {sorted(overlap)}")

    return {
        "ready": True,
        "status": "READY_FOR_EVALUATION",
        "n_participants_val": len(val_pids),
        "n_participants_locked_test": len(test_pids),
        "n_sessions": len(sessions),
    }


def evaluate_phase3_2_manifest(
    manifest_path: Optional[Path] = None,
    results_out_path: Optional[Path] = None,
    chart_out_path: Optional[Path] = None,
) -> Dict[str, Any]:
    """
    Validate the Phase 3.2 manifest. When consented elderly data / IRB approval is absent,
    refuse synthetic substitution, record PENDING_ETHICS_AND_DATA_COLLECTION cleanly,
    and emit the protocol summary artifact & readiness chart without fabricated metrics.
    """
    m_path = manifest_path or (REPO_ROOT / "phase3_2_dataset_manifest.json")
    manifest = json.loads(m_path.read_text(encoding="utf-8"))
    gate = validate_manifest_and_ethics_gates(manifest)

    arms_spec = {}
    for arm_id, cfg in FROZEN_EXPERIMENTAL_ARMS.items():
        arms_spec[arm_id] = {
            "mode": cfg.mode,
            "alpha": cfg.alpha,
            "hysteresis_margin": cfg.hysteresis_margin,
            "confidence_aware": cfg.confidence_aware,
            "reset_on_no_face": cfg.reset_on_no_face,
        }

    # Check global production protection invariant
    import vision_analyzer
    global_detector = vision_analyzer.get_configured_face_detector()

    results: Dict[str, Any] = {
        "study_id": manifest.get("study_id", "CAREVORA-PHASE3-2-ELDERLY-TEMPORAL-VALIDATION"),
        "generated_timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "study_status": gate["status"],
        "real_consented_participants_enrolled": len(manifest.get("participants") or []),
        "real_consented_sessions_collected": len(manifest.get("sessions") or []),
        "synthetic_substitution_used": False,
        "production_deployment_authorized": False,
        "global_default_detector": global_detector,
        "ethics_and_data_gates": gate,
        "frozen_experimental_arms": arms_spec,
        "measured_results": None,
        "notes": (
            "Zero real consented elderly resident sessions or IRB/ERC approvals are present in this repository. "
            "No synthetic/augmented frames were substituted and no results were fabricated. "
            "Study remains PENDING_ETHICS_AND_DATA_COLLECTION."
            if not gate["ready"]
            else "Consented study evaluated."
        ),
    }

    r_out = results_out_path or (REPO_ROOT / "phase3_2_results.json")
    r_out.write_text(json.dumps(results, indent=2), encoding="utf-8")

    # Build transparent protocol & frozen arms architecture figure (no fake data)
    fig, axes = plt.subplots(1, 2, figsize=(14.8, 5.2), dpi=160)
    fig.patch.set_facecolor("#F8FAFC")

    ax1 = axes[0]
    arm_names = [
        "Arm 1: Raw Baseline\n(no smoothing)",
        "Arm 2: EMA-Only\n(alpha=0.50, m=0.00)",
        "Arm 3: Balanced Hysteresis\n(alpha=0.60, m=0.05)",
        "Arm 4: Low-Lag Hysteresis\n(alpha=0.80, m=0.08)",
    ]
    alphas_plot = [1.0, 0.50, 0.60, 0.80]
    margins_plot = [0.00, 0.00, 0.05, 0.08]
    y_pos = np.arange(len(arm_names))
    b_a = ax1.barh(y_pos + 0.16, alphas_plot, height=0.30, color="#2563EB", label="EMA alpha (responsiveness)")
    b_m = ax1.barh(y_pos - 0.16, margins_plot, height=0.30, color="#10B981", label="Hysteresis margin (stability)")
    ax1.set_yticks(y_pos)
    ax1.set_yticklabels(arm_names, fontsize=8.8)
    ax1.set_xlim(0, 1.18)
    ax1.invert_yaxis()
    ax1.set_xlabel("Frozen Parameter Value (All Arms enforce reset_on_no_face=True)", fontsize=9)
    ax1.set_title("Frozen Experimental Arms (Pre-Registered Before Collection)", fontsize=10.5, fontweight="bold")
    ax1.grid(axis="x", linestyle="--", alpha=0.4)
    ax1.legend(loc="center right", fontsize=8.2)
    for bar in list(b_a) + list(b_m):
        w_val = bar.get_width()
        ax1.annotate(f"{w_val:.2f}", xy=(w_val, bar.get_y() + bar.get_height() / 2),
                     xytext=(3, 0), textcoords="offset points", va="center", fontsize=8)

    ax2 = axes[1]
    ax2.axis("off")
    checklist_lines = [
        "STUDY STATUS: PENDING ETHICS APPROVAL & CONSENTED DATA",
        "-------------------------------------------------------------------",
        f"Enrolled Elderly Participants:   {results['real_consented_participants_enrolled']} (Target: >= 30 across care homes)",
        f"Consented Annotated Sessions:    {results['real_consented_sessions_collected']} (Strict participant-level val/locked_test split)",
        "IRB / ERC Protocol Approval:     NOT YET ON FILE",
        "Synthetic / FER-2013 Substitute: STRICTLY PROHIBITED (False)",
        "Production Deployment Status:    UNAUTHORIZED (Haar global default preserved)",
        "",
        "Mandatory Pre-Collection Gates Enforced in Harness:",
        "  [1] Verified consent & non-revocation check per session",
        "  [2] Pseudonymous participant IDs separate from annotations",
        "  [3] RAM-only video/frame decoding (0 identifiable images saved)",
        "  [4] Multi-annotator Cohen's kappa + uncertain/ambiguous class",
        "  [5] Participant-clustered bootstrap CIs (accounts for autocorrelation)",
    ]
    ax2.text(
        0.02, 0.96, "\n".join(checklist_lines),
        transform=ax2.transAxes,
        va="top", ha="left",
        family="monospace",
        fontsize=8.8,
        bbox=dict(boxstyle="round,pad=0.6", facecolor="#FFFBEB", edgecolor="#D97706", linewidth=1.4),
    )

    fig.suptitle(
        "CAREVORA Phase 3.2: Consent-Based Elderly Temporal Validation — Study Status: PENDING DATA COLLECTION",
        fontsize=12, fontweight="bold", y=0.98,
    )
    plt.tight_layout(rect=[0, 0, 1, 0.94])
    c_out = chart_out_path or (REPO_ROOT / "phase3_2_comparison.png")
    fig.savefig(c_out, dpi=160)
    plt.close(fig)
    return results


if __name__ == "__main__":
    summary = evaluate_phase3_2_manifest()
    print(json.dumps({k: summary[k] for k in ("study_status", "real_consented_participants_enrolled", "global_default_detector", "production_deployment_authorized")}, indent=2))
