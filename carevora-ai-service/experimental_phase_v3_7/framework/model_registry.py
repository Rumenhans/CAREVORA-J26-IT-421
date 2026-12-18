"""
CAREVORA Phase V3.7 — Isolated Experimental Model Comparison Registry
=====================================================================
Provides a clean, pluggable comparison interface for all four V3.7 model classes:
  1. Existing M3 baseline (`m3_w2v_6l_int8.onnx` + `m3_head_6l.joblib`, read-only)
  2. Lightweight acoustic/prosodic baseline (`M1` 198-dim prosody classifier)
  3. Sinhala/Multilingual speech representation adapter (`XLS-R-300M`, `Whisper-Small`,
     `MMS-300M` — with strict local cache availability & license verification)
  4. Multimodal voice feature adapter (gated on sufficient independent Sinhala data)

Zero production modifications; zero training or accuracy claims without verified sufficient data.
"""

from __future__ import annotations

import os
import sys
from abc import ABC, abstractmethod
from pathlib import Path
from typing import Any, Dict, List, Optional

import joblib
import numpy as np

FRAMEWORK_DIR = Path(__file__).resolve().parent
V37_DIR = FRAMEWORK_DIR.parent
AI_DIR = V37_DIR.parent
V35_DIR = AI_DIR / "experimental_phase_v3_5"
V34_DIR = AI_DIR / "experimental_phase_v3_4"
V33_DIR = AI_DIR / "experimental_phase_v3_3"

for p in (str(AI_DIR), str(V33_DIR), str(V34_DIR / "scripts")):
    if p not in sys.path:
        sys.path.insert(0, p)

from framework.audio_conditions import prepare_primary_reference_audio
from framework.metrics_and_calibration import CLASSES_5, apply_temperature


def _hf_hub_cache_dir() -> Path:
    return Path(os.environ.get("USERPROFILE", os.path.expanduser("~"))) / ".cache" / "huggingface" / "hub"


def check_hf_model_availability(hf_repo_id: str) -> Dict[str, Any]:
    folder = _hf_hub_cache_dir() / ("models--" + hf_repo_id.replace("/", "--")) / "snapshots"
    if not folder.is_dir():
        return {"available_locally": False, "snapshot_path": None}
    snaps = [d for d in sorted(folder.iterdir()) if (d / "config.json").is_file()]
    if not snaps:
        return {"available_locally": False, "snapshot_path": None}
    return {"available_locally": True, "snapshot_path": str(snaps[0])}


class VoiceModelAdapter(ABC):
    model_id: str
    license_name: str
    commercial_compatible: bool
    sinhala_pretrained: bool

    @abstractmethod
    def availability_report(self) -> Dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def predict_proba_primary_audio(self, samples: np.ndarray, sample_rate: int) -> Optional[np.ndarray]:
        """Returns 5-class probabilities (`ANG, FEA, HAP, NEU, SAD`) on original audio or None."""
        raise NotImplementedError


class M3BaselineAdapter(VoiceModelAdapter):
    """Read-only wrapper for existing Phase V3.3/V3.5 M3 6L ONNX INT8 + 198D Prosody baseline."""

    model_id = "M3_Baseline_6L_ONNX_5C"
    license_name = "Apache-2.0 (Wav2Vec2-SUPERB-ER backbone) / CAREVORA research artifact"
    commercial_compatible = True
    sinhala_pretrained = False

    def __init__(self) -> None:
        self.onnx_path = V35_DIR / "artifacts" / "m3_w2v_6l_int8.onnx"
        self.head_path = V34_DIR / "artifacts" / "m3_head_6l.joblib"
        self._sess = None
        self._head = None

    def availability_report(self) -> Dict[str, Any]:
        ort_ok = False
        try:
            import onnxruntime  # noqa: F401
            ort_ok = True
        except ImportError:
            ort_ok = False
        ready = ort_ok and self.onnx_path.is_file() and self.head_path.is_file()
        return {
            "model_id": self.model_id,
            "ready_for_baseline_eval": ready,
            "onnxruntime_installed": ort_ok,
            "onnx_exists": self.onnx_path.is_file(),
            "head_exists": self.head_path.is_file(),
            "classes": list(CLASSES_5),
            "supports_dis": False,
            "license": self.license_name,
            "commercial_compatible": self.commercial_compatible,
            "sinhala_pretrained": self.sinhala_pretrained,
        }

    def _load(self) -> None:
        if self._sess is None:
            import onnxruntime as ort

            so = ort.SessionOptions()
            so.intra_op_num_threads = 4
            so.inter_op_num_threads = 1
            so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
            self._sess = ort.InferenceSession(str(self.onnx_path), sess_options=so, providers=["CPUExecutionProvider"])
        if self._head is None:
            self._head = joblib.load(self.head_path)

    def predict_proba_primary_audio(self, samples: np.ndarray, sample_rate: int) -> Optional[np.ndarray]:
        import fast_features_v3_4 as ff34

        self._load()
        y_ref, _ = prepare_primary_reference_audio(samples, sample_rate)
        res198 = ff34.extract_features_198_fused(y_ref, 16000)
        if res198 is None:
            return None
        f198 = res198[0].astype(np.float64)
        h6 = self._sess.run(["last_hidden_state"], {"input_values": y_ref.astype(np.float32)[None, :]})[0][0]
        w_emb = np.concatenate([h6.mean(axis=0), h6.std(axis=0)]).astype(np.float64)
        x_cat = np.concatenate([f198, w_emb])[None, :]
        raw_p = self._head["model"].predict_proba(x_cat)
        return apply_temperature(raw_p, float(self._head["temperature"]))[0]


class LightweightAcousticProsodicAdapter(VoiceModelAdapter):
    """Lightweight CPU 198-dim prosodic baseline (`m1_fast_5c.joblib`, read-only baseline)."""

    model_id = "Lightweight_Acoustic_Prosodic_Baseline"
    license_name = "BSD-3-Clause (NumPy/SciPy/scikit-learn)"
    commercial_compatible = True
    sinhala_pretrained = False

    def __init__(self) -> None:
        self.ckpt_path = V34_DIR / "artifacts" / "m1_fast_5c.joblib"
        self._ckpt = None

    def availability_report(self) -> Dict[str, Any]:
        return {
            "model_id": self.model_id,
            "ready_for_baseline_eval": self.ckpt_path.is_file(),
            "checkpoint_exists": self.ckpt_path.is_file(),
            "classes": list(CLASSES_5),
            "supports_dis": False,
            "license": self.license_name,
            "commercial_compatible": self.commercial_compatible,
            "sinhala_pretrained": self.sinhala_pretrained,
        }

    def predict_proba_primary_audio(self, samples: np.ndarray, sample_rate: int) -> Optional[np.ndarray]:
        import fast_features_v3_4 as ff34

        if self._ckpt is None:
            self._ckpt = joblib.load(self.ckpt_path)
        y_ref, _ = prepare_primary_reference_audio(samples, sample_rate)
        res198 = ff34.extract_features_198_fused(y_ref, 16000)
        if res198 is None:
            return None
        raw_p = self._ckpt["model"].predict_proba(res198[0].reshape(1, -1))
        return apply_temperature(raw_p, float(self._ckpt["temperature"]))[0]


class SinhalaSSLRepresentationAdapter(VoiceModelAdapter):
    """
    Adapter for Sinhala-capable pretrained speech representation models
    (e.g., XLS-R-300M [Apache-2.0], Whisper-Small [MIT], MMS-300M [CC-BY-NC-4.0]).
    Strictly checks local cache availability and licensing before running.
    """

    sinhala_pretrained = True

    def __init__(
        self,
        model_id: str,
        hf_repo_id: str,
        license_name: str,
        commercial_compatible: bool,
    ) -> None:
        self.model_id = model_id
        self.hf_repo_id = hf_repo_id
        self.license_name = license_name
        self.commercial_compatible = commercial_compatible

    def availability_report(self) -> Dict[str, Any]:
        avail = check_hf_model_availability(self.hf_repo_id)
        status = (
            "READY_FOR_FEATURE_EXTRACTION"
            if avail["available_locally"]
            else "UNAVAILABLE_NOT_CACHED_LOCALLY"
        )
        return {
            "model_id": self.model_id,
            "hf_repo_id": self.hf_repo_id,
            "status": status,
            "available_locally": avail["available_locally"],
            "snapshot_path": avail["snapshot_path"],
            "license": self.license_name,
            "commercial_compatible": self.commercial_compatible,
            "license_restriction": None if self.commercial_compatible else "NON_COMMERCIAL_ACADEMIC_ONLY",
            "sinhala_pretrained": True,
            "trained_sinhala_head_available": False,
        }

    def predict_proba_primary_audio(self, samples: np.ndarray, sample_rate: int) -> Optional[np.ndarray]:
        rep = self.availability_report()
        raise RuntimeError(
            f"{self.model_id} cannot run Sinhala classification yet: "
            f"local_status={rep['status']}, trained_sinhala_head_available=False "
            f"(blocked on verified Sinhala elderly dataset sufficiency)."
        )


class MultimodalVoiceFeatureAdapter(VoiceModelAdapter):
    """
    Gated multimodal adapter (Acoustic SSL + Prosody + optional Sinhala ASR lexical/disfluency cues).
    Refuses training or inference unless independent Sinhala data sufficiency is verified.
    """

    model_id = "Multimodal_Voice_Feature_Fusion"
    license_name = "Requires Apache-2.0/MIT acoustic + ASR sub-models"
    commercial_compatible = True
    sinhala_pretrained = True

    def availability_report(self) -> Dict[str, Any]:
        return {
            "model_id": self.model_id,
            "status": "BLOCKED_INSUFFICIENT_SINHALA_DATA",
            "justified_by_current_data": False,
            "reason": "0 genuine Sinhala elderly recordings available; multimodal fusion requires independent multi-speaker acoustic+transcript data to justify added parameter count.",
            "license": self.license_name,
            "commercial_compatible": self.commercial_compatible,
        }

    def predict_proba_primary_audio(self, samples: np.ndarray, sample_rate: int) -> Optional[np.ndarray]:
        raise RuntimeError(
            "INSUFFICIENT_DATA: Multimodal_Voice_Feature_Fusion is gated until verified "
            "independent Sinhala elderly training/validation data satisfy sufficiency thresholds."
        )


def build_default_v3_7_registry() -> List[VoiceModelAdapter]:
    return [
        M3BaselineAdapter(),
        LightweightAcousticProsodicAdapter(),
        SinhalaSSLRepresentationAdapter(
            model_id="Sinhala_SSL_XLS_R_300M",
            hf_repo_id="facebook/wav2vec2-xls-r-300m",
            license_name="Apache-2.0",
            commercial_compatible=True,
        ),
        SinhalaSSLRepresentationAdapter(
            model_id="Sinhala_SSL_Whisper_Small_Encoder",
            hf_repo_id="openai/whisper-small",
            license_name="MIT",
            commercial_compatible=True,
        ),
        SinhalaSSLRepresentationAdapter(
            model_id="Sinhala_SSL_MMS_300M_AcademicOnly",
            hf_repo_id="facebook/mms-300m",
            license_name="CC-BY-NC-4.0",
            commercial_compatible=False,
        ),
        MultimodalVoiceFeatureAdapter(),
    ]
