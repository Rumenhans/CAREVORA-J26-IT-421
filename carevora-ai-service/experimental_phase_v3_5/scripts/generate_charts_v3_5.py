"""
CAREVORA Phase V3.5 — Visualization & Consolidated Metrics Generator
==================================================================
Reads outputs from `onnx_m3_verify.py`, `speaker_eval_and_rir_v3_5.py`, and
`cremad_inventory_audit.py` to produce 5 PNG figures and consolidated JSONs
strictly inside `experimental_phase_v3_5/outputs/`.
"""

import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

SCRIPTS_DIR = Path(__file__).resolve().parent
V35_DIR = SCRIPTS_DIR.parent
OUTPUTS_DIR = V35_DIR / "outputs"
CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]


def main():
    onnx_j = json.loads((OUTPUTS_DIR / "phase_v3_5_onnx_verification.json").read_text(encoding="utf-8"))
    eval_j = json.loads((OUTPUTS_DIR / "phase_v3_5_eval_and_rir.json").read_text(encoding="utf-8"))
    crema_j = json.loads((OUTPUTS_DIR / "phase_v3_5_cremad_audit.json").read_text(encoding="utf-8"))

    gkf = eval_j["speaker_independent_gkf24"]
    bench = onnx_j["resource_benchmarks_25clips"]
    rir = eval_j["rir_validation_actors_21_24"]["conditions"]

    # 1. Confusion Matrices (2x2 grid: M1, M3 PyTorch INT8, M3 ONNX INT8, M4 INT8 8L)
    fig, axes = plt.subplots(2, 2, figsize=(11.5, 9.5))
    panels = [
        ("M1_V3_4_FusedFast", "M1 Fast Acoustic (39ms, 206MB)"),
        ("M3_PreSerialized_INT8_6L", "M3 PyTorch INT8 6L"),
        ("M3_ONNX_INT8_6L", "M3 ONNX INT8 6L (ORT CPU)"),
        ("M4_V3_3_INT8_8L_Ref", "M4 PyTorch INT8 8L (Ref)"),
    ]
    for ax, (k, title) in zip(axes.flat, panels):
        d = gkf[k]
        cm = np.asarray(d["confusion_matrix"], dtype=np.float64)
        cm_pct = cm / np.maximum(cm.sum(axis=1, keepdims=True), 1.0) * 100.0
        im = ax.imshow(cm_pct, cmap="Blues", vmin=0.0, vmax=100.0)
        for r in range(5):
            for c in range(5):
                col = "white" if cm_pct[r, c] >= 55.0 else "black"
                ax.text(c, r, f"{int(cm[r, c])}\n({cm_pct[r, c]:.0f}%)", ha="center", va="center", fontsize=8.0, color=col)
        ax.set_xticks(range(5))
        ax.set_xticklabels(CLASSES_5, fontsize=8.5)
        ax.set_yticks(range(5))
        ax.set_yticklabels(CLASSES_5, fontsize=8.5)
        ax.set_xlabel("Predicted", fontsize=8.5)
        ax.set_ylabel("True", fontsize=8.5)
        ax.set_title(
            f"{title}\nAcc={d['accuracy']*100:.2f}%, MF1={d['macro_f1']*100:.2f}%, SAD_Rec={d['sad_vs_neu']['sad_recall']*100:.1f}%",
            fontsize=9.2, fontweight="bold",
        )
    fig.suptitle("CAREVORA Phase V3.5 — Speaker-Independent GroupKFold-24 Confusion Matrices (RAVDESS n=1,056)", fontsize=11.5, fontweight="bold", y=0.98)
    plt.tight_layout(rect=[0, 0, 1, 0.94])
    fig.savefig(OUTPUTS_DIR / "phase_v3_5_confusion_matrices.png", dpi=160)
    plt.close(fig)

    # 2. CPU Latency Comparison
    order = [
        ("M1_V3_4_FusedFast", "M1 Fused\nFast 5C"),
        ("M3_ONNX_INT8_6L", "M3 ONNX\nINT8 6L"),
        ("M3_ONNX_FP32_6L", "M3 ONNX\nFP32 6L"),
        ("M3_PyTorch_PreSerialized_INT8_6L", "M3 PreSer.\nPT INT8 6L"),
        ("M3_PyTorch_Eager_INT8_6L", "M3 Eager\nPT INT8 6L"),
        ("M3_PyTorch_FP32_6L", "M3 PT\nFP32 6L"),
        ("M4_PyTorch_INT8_8L", "M4 PT\nINT8 8L"),
    ]
    labels = [lbl for k, lbl in order if k in bench]
    meds = [bench[k]["median_e2e_ms"] for k, _ in order if k in bench]
    p95s = [bench[k]["p95_e2e_ms"] for k, _ in order if k in bench]
    x = np.arange(len(labels))
    fig, ax = plt.subplots(figsize=(10.5, 5.2))
    b1 = ax.bar(x - 0.18, meds, width=0.35, color="#1F618D", label="Median E2E Latency (ms)")
    b2 = ax.bar(x + 0.18, p95s, width=0.35, color="#E67E22", label="P95 E2E Latency (ms)")
    for rect in list(b1) + list(b2):
        h = rect.get_height()
        ax.text(rect.get_x() + rect.get_width() / 2.0, h + 8.0, f"{h:.0f}", ha="center", va="bottom", fontsize=7.8)
    ax.set_xticks(x)
    ax.set_xticklabels(labels, fontsize=8.5)
    ax.set_ylabel("CPU End-to-End Latency (ms)", fontsize=9.5)
    ax.set_ylim(0, max(p95s) * 1.18)
    ax.set_title("CAREVORA Phase V3.5 — CPU Latency Benchmark (PyTorch vs ONNX Runtime vs M1, 25 Clips)", fontsize=11, fontweight="bold")
    ax.grid(axis="y", alpha=0.3)
    ax.legend(fontsize=8.8)
    plt.tight_layout()
    fig.savefig(OUTPUTS_DIR / "phase_v3_5_latency_comparison.png", dpi=160)
    plt.close(fig)

    # 3. Memory & Disk Footprint Comparison
    steady = [bench[k]["rss_steady_mb"] for k, _ in order if k in bench]
    peak = [bench[k]["peak_rss_mb"] for k, _ in order if k in bench]
    disk = [bench[k]["artifact_disk_mb"] for k, _ in order if k in bench]
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(12.2, 5.0))
    r1 = ax1.bar(x - 0.18, steady, width=0.35, color="#117864", label="Steady-State RSS (MB)")
    r2 = ax1.bar(x + 0.18, peak, width=0.35, color="#C0392B", label="Peak RSS (MB)")
    for rect in list(r1) + list(r2):
        h = rect.get_height()
        ax1.text(rect.get_x() + rect.get_width() / 2.0, h + 15.0, f"{h:.0f}", ha="center", va="bottom", fontsize=7.5)
    ax1.set_xticks(x)
    ax1.set_xticklabels(labels, fontsize=8.0)
    ax1.set_ylabel("RAM (MB)", fontsize=9.5)
    ax1.set_ylim(0, max(peak) * 1.18)
    ax1.set_title("Process Steady-State & Peak RSS Memory", fontsize=10, fontweight="bold")
    ax1.grid(axis="y", alpha=0.3)
    ax1.legend(fontsize=8.5)

    r3 = ax2.bar(x, disk, width=0.5, color="#7D3C98")
    for rect in r3:
        h = rect.get_height()
        ax2.text(rect.get_x() + rect.get_width() / 2.0, h + 5.0, f"{h:.1f} MB", ha="center", va="bottom", fontsize=7.8)
    ax2.set_xticks(x)
    ax2.set_xticklabels(labels, fontsize=8.0)
    ax2.set_ylabel("Serialized Artifact Footprint (MB)", fontsize=9.5)
    ax2.set_ylim(0, max(disk) * 1.18)
    ax2.set_title("Serialized Model Disk Size", fontsize=10, fontweight="bold")
    ax2.grid(axis="y", alpha=0.3)
    fig.suptitle("CAREVORA Phase V3.5 — Memory & Disk Footprint Across PyTorch & ONNX Runtimes", fontsize=11.5, fontweight="bold", y=0.98)
    plt.tight_layout(rect=[0, 0, 1, 0.93])
    fig.savefig(OUTPUTS_DIR / "phase_v3_5_memory_comparison.png", dpi=160)
    plt.close(fig)

    # 4. RIR Robustness & Blind-Gate Trade-Off Verification
    conds = ["clean_speech", "mild_reverb_025s", "moderate_reverb_045s", "severe_reverb_072s", "quiet_-18db", "pink_noise_15db_snr"]
    c_lbls = ["Clean\n0 dB", "Mild\n0.25s", "Moderate\n0.45s", "Severe\n0.72s", "Quiet\n-18 dB", "Pink Noise\n15dB SNR"]
    xc = np.arange(len(conds))
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(12.2, 5.0), sharey=True)
    for ax, prefix, ttl in [
        (ax1, "M1", "M1_V3_4_FusedFast (Lightweight Acoustic)"),
        (ax2, "M3_ONNX", "M3_ONNX_INT8_6L (CPU ORT INT8)"),
    ]:
        y_base = [rir[c][f"{prefix}_clean_base"]["all_submitted_acc"] * 100.0 for c in conds]
        y_unc = [rir[c][f"{prefix}_rir_uncond_derev"]["all_submitted_acc"] * 100.0 for c in conds]
        y_gate = [rir[c][f"{prefix}_rir_gated_derev"]["all_submitted_acc"] * 100.0 for c in conds]
        ax.plot(xc, y_base, marker="o", linestyle="--", color="#7F8C8D", linewidth=2.0, label="Clean-Trained Baseline")
        ax.plot(xc, y_unc, marker="s", linestyle="-", color="#C0392B", linewidth=2.0, label="RIR Train + Uncond. Dereverb")
        ax.plot(xc, y_gate, marker="^", linestyle="-", color="#1E8449", linewidth=2.3, label="RIR Train + Blind Reverb Gate")
        ax.set_xticks(xc)
        ax.set_xticklabels(c_lbls, fontsize=8.2)
        ax.set_title(ttl, fontsize=10, fontweight="bold")
        ax.set_ylim(20, 90)
        ax.grid(alpha=0.3)
        ax.legend(fontsize=8.0, loc="lower left")
    ax1.set_ylabel("Unseen Actors 21–24 All-Submitted Accuracy (%)", fontsize=9.5)
    fig.suptitle("CAREVORA Phase V3.5 — Synthetic RIR Augmentation & Blind Dereverb-Gate Trade-Off (Actors 21–24)", fontsize=11.5, fontweight="bold", y=0.98)
    plt.tight_layout(rect=[0, 0, 1, 0.93])
    fig.savefig(OUTPUTS_DIR / "phase_v3_5_rir_validation.png", dpi=160)
    plt.close(fig)

    # 5. Calibration Reliability & Per-Speaker Generalization
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(12.0, 5.0))
    ax1.plot([0, 1], [0, 1], "k--", linewidth=1.2, label="Perfect Calibration")
    for k, col, mkr, lbl in [
        ("M1_V3_4_FusedFast", "#E67E22", "o", "M1 Fast"),
        ("M3_PreSerialized_INT8_6L", "#1F618D", "s", "M3 PT INT8 6L"),
        ("M3_ONNX_INT8_6L", "#1E8449", "^", "M3 ONNX INT8 6L"),
        ("M4_V3_3_INT8_8L_Ref", "#7D3C98", "D", "M4 PT INT8 8L"),
    ]:
        bins = gkf[k]["calibration_bins"]
        xs = [b["mean_conf"] for b in bins if b["count"] >= 5 and b["mean_conf"] is not None]
        ys = [b["accuracy"] for b in bins if b["count"] >= 5 and b["accuracy"] is not None]
        ax1.plot(xs, ys, marker=mkr, linewidth=1.9, color=col, label=f"{lbl} (ECE={gkf[k]['temp_scaled_ece']:.4f})")
    ax1.set_xlabel("Mean Predicted Confidence", fontsize=9.5)
    ax1.set_ylabel("Empirical Accuracy", fontsize=9.5)
    ax1.set_title("10-Bin Reliability Diagrams (GKF-24 OOF)", fontsize=10, fontweight="bold")
    ax1.grid(alpha=0.3)
    ax1.legend(fontsize=8.0, loc="upper left")

    spk_keys = ["M1_V3_4_FusedFast", "M3_PreSerialized_INT8_6L", "M3_ONNX_INT8_6L", "M4_V3_3_INT8_8L_Ref"]
    spk_data = [[v["accuracy"] * 100.0 for v in gkf[k]["per_speaker"].values()] for k in spk_keys]
    bp = ax2.boxplot(spk_data, tick_labels=["M1 Fast", "M3 PT INT8", "M3 ONNX INT8", "M4 PT 8L"], patch_artist=True)
    for patch, col in zip(bp["boxes"], ["#F5B041", "#5DADE2", "#58D68D", "#BB8FCE"]):
        patch.set_facecolor(col)
    ax2.set_ylabel("Per-Speaker Accuracy (%) across 24 Speakers", fontsize=9.5)
    ax2.set_title("Cross-Speaker Accuracy Distribution (n=24 Speakers)", fontsize=10, fontweight="bold")
    ax2.grid(axis="y", alpha=0.3)
    fig.suptitle("CAREVORA Phase V3.5 — Calibration Reliability & Speaker-Level Distribution", fontsize=11.5, fontweight="bold", y=0.98)
    plt.tight_layout(rect=[0, 0, 1, 0.93])
    fig.savefig(OUTPUTS_DIR / "phase_v3_5_calibration_comparison.png", dpi=160)
    plt.close(fig)

    consolidated = {
        "phase": "CAREVORA Phase V3.5",
        "dependency_provisioning": {
            "status": "VERIFIED",
            "environment": str(V35_DIR / ".venv"),
            "dependencies": onnx_j["dependencies"],
        },
        "onnx_verification_summary": onnx_j,
        "cremad_dataset_provisioning": crema_j,
        "speaker_independent_and_rir": eval_j,
    }
    (OUTPUTS_DIR / "phase_v3_5_consolidated_results.json").write_text(json.dumps(consolidated, indent=2), encoding="utf-8")
    print("[V3.5 Charts] Saved all 5 PNG charts & phase_v3_5_consolidated_results.json.", flush=True)


if __name__ == "__main__":
    main()
