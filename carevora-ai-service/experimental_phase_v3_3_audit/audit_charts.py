"""
CAREVORA Phase V3.3 Independent Audit — Audit Charts Generator
==============================================================
Generates:
  - outputs/phase_v3_3_audit_summary.png (and repo root mirror)
  - outputs/phase_v3_3_audit_confusion_matrices.png (and repo root mirror)
"""

import json
import shutil
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

AUDIT_DIR = Path(__file__).resolve().parent
AI_DIR = AUDIT_DIR.parent
REPO_ROOT = AI_DIR.parent
V33_DIR = AI_DIR / "experimental_phase_v3_3"
OUT_DIR = AUDIT_DIR / "outputs"
OUT_DIR.mkdir(parents=True, exist_ok=True)

CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]


def main():
    v33_metrics = json.loads((V33_DIR / "phase_v3_3_metrics.json").read_text(encoding="utf-8"))
    repro = json.loads((AUDIT_DIR / "phase_v3_3_reproducibility_results.json").read_text(encoding="utf-8"))
    stat = json.loads((AUDIT_DIR / "phase_v3_3_statistical_audit.json").read_text(encoding="utf-8"))
    cal = json.loads((AUDIT_DIR / "phase_v3_3_calibration_audit.json").read_text(encoding="utf-8"))
    res = json.loads((AUDIT_DIR / "phase_v3_3_resource_audit.json").read_text(encoding="utf-8"))

    # 1. Confusion Matrices (M0, M1, M3, M4)
    fig, axes = plt.subplots(1, 4, figsize=(19.2, 4.7), dpi=160)
    panels = [
        ("M0: V3.2 Exp5 FP32 (SAD 38.5%)", "M0_Exp5_V3_2_FP32"),
        ("M1: V3.3 Fast 5C (64.2%, 55ms)", "M1_V3_3_Fast_Acoustic_5C"),
        ("M3: V3.3 INT8 6L (77.2%, SAD 65.6%)", "M3_V3_3_INT8_6L_Pruned"),
        ("M4: V3.3 INT8 8L (76.8%, SAD 64.1%)", "M4_V3_3_INT8_8L_Pruned"),
    ]
    for ax, (title, mkey) in zip(axes, panels):
        cm = np.asarray(v33_metrics["groupkfold_24speaker_comparisons"][mkey]["temp_scaled"]["accepted_only"]["confusion_matrix"], dtype=np.float64)
        cm_n = cm / np.maximum(cm.sum(axis=1, keepdims=True), 1.0)
        ax.imshow(cm_n, cmap="Blues", vmin=0.0, vmax=1.0)
        ax.set_xticks(range(5))
        ax.set_yticks(range(5))
        ax.set_xticklabels(CLASSES_5, fontsize=8.5)
        ax.set_yticklabels(CLASSES_5, fontsize=8.5)
        ax.set_xlabel("Predicted", fontsize=8.5)
        ax.set_ylabel("True", fontsize=8.5)
        ax.set_title(title, fontsize=9.1, fontweight="bold")
        for i in range(5):
            for j in range(5):
                val = int(cm[i, j])
                pct = cm_n[i, j] * 100.0
                col = "white" if cm_n[i, j] > 0.55 else "#1F2937"
                ax.text(j, i, f"{val}\n({pct:.0f}%)", ha="center", va="center", fontsize=7.2, color=col)
    fig.suptitle("Phase V3.3 Independent Audit — Verified Confusion Matrices (M0, M1, M3, M4)", fontsize=12.0, fontweight="bold", y=0.99)
    plt.tight_layout(rect=[0, 0.01, 1, 0.93])
    p_cm = OUT_DIR / "phase_v3_3_audit_confusion_matrices.png"
    fig.savefig(p_cm, dpi=160)
    plt.close(fig)
    shutil.copy2(p_cm, REPO_ROOT / "phase_v3_3_audit_confusion_matrices.png")
    shutil.copy2(p_cm, AUDIT_DIR / "phase_v3_3_audit_confusion_matrices.png")

    # 2. 3-Panel Audit Summary: Cluster vs Clip CIs | Fold-by-Fold SAD Recall | Step-by-Step RSS Memory
    fig, axes = plt.subplots(1, 3, figsize=(18.4, 5.2), dpi=160)
    ax0, ax1, ax2 = axes

    # Panel A: Cluster vs Clip CIs
    keys = ["M0_Exp5_V3_2_FP32", "M1_V3_3_Fast_Acoustic_5C", "M3_V3_3_INT8_6L_Pruned", "M4_V3_3_INT8_8L_Pruned"]
    lbls = ["M0 Exp5\n(FP32)", "M1 Fast 5C\n(Light)", "M3 INT8 6L\n(Candidate)", "M4 INT8 8L\n(Parity)"]
    y_pos = np.arange(len(keys))
    for i, k in enumerate(keys):
        acc = repro["models"][k]["reproduced_accuracy"] * 100.0
        c_lo, c_hi = [v * 100.0 for v in stat["cluster_vs_clip_ci_audit"][k]["speaker_cluster_boot5000_acc_ci95"]]
        n_lo, n_hi = [v * 100.0 for v in stat["cluster_vs_clip_ci_audit"][k]["naive_clip_boot5000_acc_ci95"]]
        ax0.errorbar(acc, i + 0.14, xerr=[[acc - c_lo], [c_hi - acc]], fmt="o", color="#1E8449", capsize=4, linewidth=2.2, label="Speaker-Cluster 95% CI" if i == 0 else None)
        ax0.errorbar(acc, i - 0.14, xerr=[[acc - n_lo], [n_hi - acc]], fmt="s", color="#7D3C98", capsize=3, linewidth=1.6, linestyle="--", label="Naive Clip 95% CI (Under-dispersed)" if i == 0 else None)
    ax0.set_yticks(y_pos)
    ax0.set_yticklabels(lbls, fontsize=8.5)
    ax0.set_xlim(55, 86)
    ax0.set_xlabel("Accuracy (%)", fontsize=9)
    ax0.set_title("Cluster-Adjusted vs. Naive Clip CIs (24 Speakers)", fontsize=9.8, fontweight="bold")
    ax0.grid(axis="x", alpha=0.3)
    ax0.legend(fontsize=7.4, loc="lower right")

    # Panel B: Per-Fold SAD Recall consistency
    sad_folds = stat["sad_vs_neu_verification"]["per_fold_sad_comparison"]
    xf = np.arange(len(sad_folds))
    w = 0.25
    m0_s = [r["M0_sad_rec"] * 100.0 for r in sad_folds]
    m1_s = [f["sad_recall"] * 100.0 for f in repro["models"]["M1_V3_3_Fast_Acoustic_5C"]["per_fold"]]
    m3_s = [r["M3_sad_rec"] * 100.0 for r in sad_folds]
    ax1.bar(xf - w, m0_s, w, label="M0 Exp5 (Mean 38.5%)", color="#7D3C98")
    ax1.bar(xf, m1_s, w, label="M1 Fast 5C (Mean 45.8%)", color="#2E86C1")
    ax1.bar(xf + w, m3_s, w, label="M3 INT8 6L (Mean 65.6%)", color="#1E8449")
    ax1.set_xticks(xf)
    ax1.set_xticklabels([f"Fold {i}" for i in xf], fontsize=8.5)
    ax1.set_ylim(0, 95)
    ax1.set_ylabel("SAD Recall (%)", fontsize=9)
    ax1.set_title("SAD Recall Across All 6 Speaker-Disjoint Folds", fontsize=9.8, fontweight="bold")
    ax1.grid(axis="y", alpha=0.3)
    ax1.legend(fontsize=7.6, loc="upper left")

    # Panel C: Memory Waterfall (Peak RSS & Steady RSS)
    prof = res["profiles"]
    p_labels = ["M1 Fast 5C\nSteady/Peak", "M3 Eager\nAfter FP32 Load", "M3 Eager\nPeakQuant", "M3 Eager\nSteady State", "M3 Pre-Ser.\n6L INT8 Sim"]
    p_vals = [
        prof["M1_V3_3_Fast_Acoustic_5C"]["peak_rss_mb"],
        prof["M3_Eager_Load_Quantize"]["after_fp32_12l_load"]["rss_mb"],
        prof["M3_Eager_Load_Quantize"]["peak_rss_mb"],
        prof["M3_Eager_Load_Quantize"]["steady_state_rss_mb"],
        prof["M3_EmptySkeleton_QuantizedLoad_Sim"]["peak_rss_mb"],
    ]
    cols = ["#2E86C1", "#E67E22", "#C0392B", "#16A085", "#1E8449"]
    xb = np.arange(len(p_labels))
    bars = ax2.bar(xb, p_vals, color=cols)
    for b_obj, val in zip(bars, p_vals):
        ax2.text(b_obj.get_x() + b_obj.get_width() / 2.0, val + 20.0, f"{val:.0f} MB", ha="center", va="bottom", fontsize=7.5)
    ax2.set_xticks(xb)
    ax2.set_xticklabels(p_labels, fontsize=7.7)
    ax2.set_ylim(0, max(p_vals) * 1.18)
    ax2.set_ylabel("Process RSS Memory (MB)", fontsize=9)
    ax2.set_title("Memory Audit: Eager FP32 Spike vs. Pre-Serialized 6L INT8", fontsize=9.8, fontweight="bold")
    ax2.grid(axis="y", alpha=0.3)

    fig.suptitle("CAREVORA Phase V3.3 — Independent Statistical, SAD-NEU & Memory Audit Summary", fontsize=12.0, fontweight="bold", y=0.99)
    plt.tight_layout(rect=[0, 0.01, 1, 0.93])
    p_sum = OUT_DIR / "phase_v3_3_audit_summary.png"
    fig.savefig(p_sum, dpi=160)
    plt.close(fig)
    shutil.copy2(p_sum, REPO_ROOT / "phase_v3_3_audit_summary.png")
    shutil.copy2(p_sum, AUDIT_DIR / "phase_v3_3_audit_summary.png")
    print("Saved audit summary and confusion matrix charts!", flush=True)


if __name__ == "__main__":
    main()
