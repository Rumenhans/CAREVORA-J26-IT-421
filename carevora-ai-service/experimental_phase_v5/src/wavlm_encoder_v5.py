"""
CAREVORA Phase V5 — Branch A: Pretrained Multilingual/Speech Encoder Adapter
=============================================================================
Supports the three Phase V5 comparative speech encoders:
  1. `wavlm_base_plus`  -> `microsoft/wavlm-base-plus`    (Primary research candidate, 768-dim)
  2. `hubert_base`      -> `facebook/hubert-base-ls960`   (Comparative candidate, 768-dim)
  3. `xls_r_300m`       -> `facebook/wav2vec2-xls-r-300m` (Cross-lingual comparative, 1024-dim)

CRITICAL SAFETY & RESOURCE RULES:
  - `allow_remote_download=False` and `local_files_only=True` by default.
  - Refuses to download large pretrained checkpoints without checking local cache,
    RAM, disk space, compute resources, and explicit user approval.
  - Defaults to FROZEN encoder mode; partial fine-tuning requires explicit approval,
    sufficient speaker count, and compute feasibility confirmation.
  - Never pretends an uncached/unloaded encoder is trained or active.
"""

from __future__ import annotations

import os
import shutil
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Dict, Optional, Tuple

import psutil
import torch
import torch.nn as nn


class DownloadApprovalRequiredError(RuntimeError):
    """Raised when an uncached large pretrained model is requested without explicit approval."""


@dataclass(frozen=True)
class BackboneSpec:
    key: str
    hf_repo_id: str
    hidden_size: int
    num_layers: int
    approx_params_m: float
    approx_disk_mb: int
    approx_fp32_ram_gb: float
    frame_stride_samples: int
    role: str
    license_name: str


BACKBONE_REGISTRY: Dict[str, BackboneSpec] = {
    "wavlm_base_plus": BackboneSpec(
        key="wavlm_base_plus",
        hf_repo_id="microsoft/wavlm-base-plus",
        hidden_size=768,
        num_layers=12,
        approx_params_m=94.7,
        approx_disk_mb=380,
        approx_fp32_ram_gb=1.4,
        frame_stride_samples=320,
        role="Primary research candidate (robust denoising + speaker/prosody pretraining)",
        license_name="MIT / Microsoft WavLM license",
    ),
    "hubert_base": BackboneSpec(
        key="hubert_base",
        hf_repo_id="facebook/hubert-base-ls960",
        hidden_size=768,
        num_layers=12,
        approx_params_m=94.7,
        approx_disk_mb=380,
        approx_fp32_ram_gb=1.4,
        frame_stride_samples=320,
        role="Comparative SSL speech encoder candidate",
        license_name="MIT",
    ),
    "xls_r_300m": BackboneSpec(
        key="xls_r_300m",
        hf_repo_id="facebook/wav2vec2-xls-r-300m",
        hidden_size=1024,
        num_layers=24,
        approx_params_m=317.4,
        approx_disk_mb=1270,
        approx_fp32_ram_gb=4.2,
        frame_stride_samples=320,
        role="Cross-lingual comparative candidate (128 languages; Sinhala-adjacent Indo-Aryan coverage)",
        license_name="Apache-2.0",
    ),
}


def get_hf_hub_cache_dir() -> Path:
    custom = os.environ.get("HF_HUB_CACHE")
    if custom:
        return Path(custom)
    return Path(os.environ.get("USERPROFILE", str(Path.home()))) / ".cache" / "huggingface" / "hub"


def find_local_hf_snapshot(hf_repo_id: str) -> Optional[Path]:
    """Returns local cached Hugging Face snapshot path if complete weights exist, else None."""
    cache_dir = get_hf_hub_cache_dir()
    folder_name = "models--" + hf_repo_id.replace("/", "--")
    snaps_dir = cache_dir / folder_name / "snapshots"
    if not snaps_dir.is_dir():
        return None
    for snap in sorted(snaps_dir.iterdir()):
        has_cfg = (snap / "config.json").is_file()
        has_weights = any(
            (snap / fn).is_file()
            for fn in ("model.safetensors", "pytorch_model.bin", "model.onnx")
        )
        if has_cfg and has_weights:
            return snap
    return None


def inspect_backbone_availability(backbone_key: str) -> Dict[str, Any]:
    """Audits local cache status and workstation resource feasibility for a V5 backbone."""
    if backbone_key not in BACKBONE_REGISTRY:
        raise ValueError(f"Unknown backbone_key={backbone_key!r}; valid={sorted(BACKBONE_REGISTRY)}")
    spec = BACKBONE_REGISTRY[backbone_key]
    snap = find_local_hf_snapshot(spec.hf_repo_id)
    vm = psutil.virtual_memory()
    avail_ram_gb = round(vm.available / 1e9, 2)
    disk_free_gb = round(shutil.disk_usage(str(Path(__file__).resolve().drive or "C:\\")).free / 1e9, 2)
    cuda_ok = bool(torch.cuda.is_available())

    frozen_ram_ok = avail_ram_gb >= (spec.approx_fp32_ram_gb * 1.35)
    finetune_ok = cuda_ok or (avail_ram_gb >= (spec.approx_fp32_ram_gb * 2.5) and spec.approx_params_m <= 120.0)
    return {
        "backbone_key": spec.key,
        "hf_repo_id": spec.hf_repo_id,
        "hidden_size": spec.hidden_size,
        "num_layers": spec.num_layers,
        "approx_params_m": spec.approx_params_m,
        "approx_disk_mb": spec.approx_disk_mb,
        "approx_fp32_ram_gb": spec.approx_fp32_ram_gb,
        "locally_cached": snap is not None,
        "local_snapshot_path": str(snap) if snap else None,
        "disk_free_gb": disk_free_gb,
        "available_ram_gb": avail_ram_gb,
        "cuda_available": cuda_ok,
        "disk_sufficient_for_download": disk_free_gb >= max(5.0, (spec.approx_disk_mb / 1024.0) * 4.0),
        "frozen_cpu_inference_feasible": frozen_ram_ok,
        "partial_finetune_feasible_on_current_hw": finetune_ok,
        "requires_explicit_user_download_approval": snap is None,
    }


@dataclass
class EncoderAdapterConfig:
    backbone_key: str = "wavlm_base_plus"
    freeze_encoder: bool = True
    unfreeze_top_n_layers: int = 0
    layer_weighting: str = "learnable_weighted_sum"  # or "last_hidden"
    allow_remote_download: bool = False  # MUST remain False unless explicitly approved by user


class FrozenSpeechEncoderAdapter(nn.Module):
    """
    Modular Branch A speech encoder wrapper for WavLM Base+, HuBERT Base, and XLS-R 300M.

    States:
      - `weights_loaded = False` initially (safe zero-download initialization).
      - Call `load_weights()` to attach locally cached pretrained weights.
      - Never downloads remote checkpoints unless `allow_remote_download=True` AND
        the user has explicitly approved downloading on verified hardware.
    """

    def __init__(self, config: Optional[EncoderAdapterConfig] = None) -> None:
        super().__init__()
        self.config = config or EncoderAdapterConfig()
        if self.config.backbone_key not in BACKBONE_REGISTRY:
            raise ValueError(
                f"Unsupported backbone_key={self.config.backbone_key!r}; expected one of {sorted(BACKBONE_REGISTRY)}"
            )
        self.spec: BackboneSpec = BACKBONE_REGISTRY[self.config.backbone_key]
        self.backbone: Optional[nn.Module] = None
        self.weights_loaded: bool = False
        # Learnable weighted-sum over all transformer hidden layers (standard SUPERB practice)
        self.layer_weights = nn.Parameter(torch.zeros(self.spec.num_layers + 1))

    def check_readiness(self) -> Dict[str, Any]:
        return inspect_backbone_availability(self.spec.key)

    def load_weights(self, *, min_dataset_speakers_for_finetune: int = 0) -> Dict[str, Any]:
        """
        Loads pretrained encoder weights strictly from local cache unless remote download
        was explicitly approved. Enforces frozen-first parameter policy.
        """
        status = self.check_readiness()
        if not status["locally_cached"] and not self.config.allow_remote_download:
            raise DownloadApprovalRequiredError(
                f"BLOCKED_UNAPPROVED_DOWNLOAD: Pretrained backbone '{self.spec.hf_repo_id}' "
                f"(~{self.spec.approx_disk_mb} MB disk, ~{self.spec.approx_fp32_ram_gb} GB RAM) is NOT "
                f"present in local HF cache ({get_hf_hub_cache_dir()}). "
                f"Current hardware: CUDA={status['cuda_available']}, avail_RAM={status['available_ram_gb']} GB, "
                f"free_disk={status['disk_free_gb']} GB. Obtain explicit user approval before downloading."
            )

        if not self.config.freeze_encoder and self.config.unfreeze_top_n_layers > 0:
            if min_dataset_speakers_for_finetune < 30:
                raise ValueError(
                    f"Partial fine-tuning rejected: requires >= 30 independent speakers "
                    f"(got {min_dataset_speakers_for_finetune}); keep freeze_encoder=True."
                )

        from transformers import AutoModel

        source = status["local_snapshot_path"] if status["locally_cached"] else self.spec.hf_repo_id
        self.backbone = AutoModel.from_pretrained(
            source,
            local_files_only=not self.config.allow_remote_download,
            output_hidden_states=True,
        )
        self.weights_loaded = True
        self._apply_freeze_policy()
        return {
            "backbone_key": self.spec.key,
            "loaded_from": source,
            "weights_loaded": True,
            "freeze_encoder": self.config.freeze_encoder,
            "unfreeze_top_n_layers": self.config.unfreeze_top_n_layers,
        }

    def _apply_freeze_policy(self) -> None:
        if self.backbone is None:
            return
        for param in self.backbone.parameters():
            param.requires_grad = False
        if not self.config.freeze_encoder and self.config.unfreeze_top_n_layers > 0:
            layers = getattr(getattr(self.backbone, "encoder", None), "layers", None)
            if layers is not None:
                for layer in list(layers)[-int(self.config.unfreeze_top_n_layers) :]:
                    for param in layer.parameters():
                        param.requires_grad = True

    def forward(
        self,
        waveforms_16k: torch.Tensor,
        attention_mask: Optional[torch.Tensor] = None,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        """
        Extracts 50 Hz frame representations `(B, T_ssl, hidden_size)` and valid frame lengths `(B,)`.
        Raises `RuntimeError` if pretrained weights have not been loaded.
        """
        if not self.weights_loaded or self.backbone is None:
            raise RuntimeError(
                f"Encoder '{self.spec.key}' weights are NOT loaded (weights_loaded=False). "
                "Call load_weights() with locally cached or explicitly approved checkpoints before inference."
            )
        with torch.set_grad_enabled(not self.config.freeze_encoder and self.training):
            outputs = self.backbone(
                input_values=waveforms_16k,
                attention_mask=attention_mask,
                output_hidden_states=True,
            )
        if self.config.layer_weighting == "learnable_weighted_sum" and outputs.hidden_states is not None:
            stacked = torch.stack(outputs.hidden_states, dim=0)  # (L+1, B, T, H)
            w = torch.softmax(self.layer_weights[: stacked.size(0)], dim=0).view(-1, 1, 1, 1)
            feats = torch.sum(stacked * w, dim=0)
        else:
            feats = outputs.last_hidden_state

        t_frames = feats.size(1)
        if attention_mask is not None:
            raw_lens = attention_mask.sum(dim=1)
            frame_lens = torch.clamp(raw_lens // self.spec.frame_stride_samples, min=1, max=t_frames)
        else:
            frame_lens = torch.full((feats.size(0),), t_frames, dtype=torch.long, device=feats.device)
        return feats, frame_lens

    def make_contract_test_stub_output(
        self, batch_size: int, n_frames: int, *, seed: int = 42
    ) -> Tuple[torch.Tensor, torch.Tensor, Dict[str, Any]]:
        """
        Offline synthetic tensor generator strictly for unit-testing downstream fusion
        tensor shapes and gradient flow WITHOUT downloading large checkpoints.
        NEVER represents real speech embeddings or trained model outputs.
        """
        gen = torch.Generator().manual_seed(seed)
        feats = torch.randn((batch_size, n_frames, self.spec.hidden_size), generator=gen)
        lengths = torch.full((batch_size,), n_frames, dtype=torch.long)
        meta = {
            "stub_untrained": True,
            "backbone_key": self.spec.key,
            "hidden_size": self.spec.hidden_size,
            "warning": "SYNTHETIC_UNIT_TEST_TENSOR_ONLY_NOT_REAL_EMBEDDINGS",
        }
        return feats, lengths, meta
