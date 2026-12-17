"""
CAREVORA Phase V3.4 — Isolated M3 ONNX Export, Dynamic INT8 Quantization & ORT Parity Helper
===========================================================================================
Clean standalone pipeline to export `M3_V3_3_INT8_6L_Pruned` (6-layer Wav2Vec2) to ONNX FP32 +
ONNX Runtime INT8 and run parity checks. When `onnx` / `onnxruntime` are absent in an offline
environment, exits cleanly with explicit missing-dependency diagnostics (never fabricates ORT results).
"""

import json
import os
import sys
from pathlib import Path

os.environ["HF_HUB_OFFLINE"] = "1"

import numpy as np
import torch
from transformers import AutoFeatureExtractor, AutoModelForAudioClassification

V34_DIR = Path(__file__).resolve().parent.parent
ARTIFACTS_DIR = V34_DIR / "artifacts"


def _find_w2v_snap() -> Path:
    hub_root = Path(os.environ.get("USERPROFILE", "")) / ".cache" / "huggingface" / "hub" / "models--superb--wav2vec2-base-superb-er" / "snapshots"
    return [d for d in sorted(hub_root.iterdir()) if (d / "config.json").is_file()][0]


def main():
    missing = []
    for pkg in ("onnx", "onnxruntime", "onnxscript"):
        try:
            __import__(pkg)
        except Exception:
            missing.append(pkg)

    if missing:
        status = {
            "status": "BLOCKED_MISSING_DEPENDENCIES",
            "missing_packages": missing,
            "onnx_exported": False,
            "reason": "Install onnx, onnxscript, and onnxruntime in an approved offline/online environment to execute ONNX FP32/INT8 benchmarks.",
        }
        print(json.dumps(status, indent=2))
        return

    import onnxruntime as ort
    from onnxruntime.quantization import QuantType, quantize_dynamic

    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    snap = _find_w2v_snap()
    m = AutoModelForAudioClassification.from_pretrained(str(snap), local_files_only=True, output_hidden_states=False).eval()
    m.wav2vec2.encoder.layers = m.wav2vec2.encoder.layers[:6]

    fp32_onnx = ARTIFACTS_DIR / "m3_w2v_6l_fp32.onnx"
    int8_onnx = ARTIFACTS_DIR / "m3_w2v_6l_int8.onnx"
    dummy = torch.randn(1, 32000)

    torch.onnx.export(
        m.wav2vec2,
        (dummy,),
        str(fp32_onnx),
        opset_version=14,
        dynamo=False,
        input_names=["input_values"],
        output_names=["last_hidden_state"],
        dynamic_axes={"input_values": {0: "batch", 1: "seq"}, "last_hidden_state": {0: "batch", 1: "frames"}},
    )
    quantize_dynamic(str(fp32_onnx), str(int8_onnx), weight_type=QuantType.QInt8)

    sess = ort.InferenceSession(str(int8_onnx), providers=["CPUExecutionProvider"])
    out_ort = sess.run(["last_hidden_state"], {"input_values": dummy.numpy().astype(np.float32)})[0]
    with torch.no_grad():
        out_pt = m.wav2vec2(dummy).last_hidden_state.numpy()
    print(json.dumps({
        "status": "OK",
        "fp32_onnx_mb": round(fp32_onnx.stat().st_size / 1048576.0, 2),
        "int8_onnx_mb": round(int8_onnx.stat().st_size / 1048576.0, 2),
        "max_abs_diff_vs_fp32": round(float(np.max(np.abs(out_pt - out_ort))), 5),
    }, indent=2))


if __name__ == "__main__":
    main()
