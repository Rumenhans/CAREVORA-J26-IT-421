"""
CAREVORA Phase V5 — Hybrid Fusion & Temporal Modeling Architectures (E2–E5)
============================================================================
RESEARCH HYPOTHESIS IMPLEMENTATION — EXPLICITLY UNTRAINED (`is_trained = False`).
Do NOT treat these modules as validated or trained on Sinhala elderly speech until
ERC-approved genuine multi-speaker Sinhala elderly data pass `dataset_eligibility_v5.py`.

Implements all comparative neural architectures specified in Phase V5 Sections 4 & 5:
  - `EncoderMLPHeadV5`              (E2: Frozen SSL Encoder + Masked Mean/Std Pooling + MLP)
  - `EncoderBiLSTMHeadV5`           (E3: Frozen SSL Encoder + BiLSTM + Masked Attention)
  - `LateAcousticFusionV5`          (E4 / E6 / E7: SSL Encoder + 84D Acoustic Utterance Fusion)
  - `AgeAdaptiveHybridAttentionV5`  (E5: Primary Phase V5 Hypothesis — Frame-Aligned SSL +
                                     Temporal 50 Hz Acoustics + Age-Adaptive FiLM Modulation +
                                     Gated Modality Fusion + BiLSTM + Masked Attention Pooling)

Every model outputs:
  - `logits`: `(B, 5)` for `("HAPPY", "SAD", "ANGRY", "FEAR", "CALM")`
  - `representation`: `(B, D_repr)` compact penultimate vector for Mahalanobis OOD detection
  - `diagnostics`: interpretable attention / modality gate statistics
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Dict, Optional

import torch
import torch.nn as nn


def _masked_mean_std(x: torch.Tensor, lengths: torch.Tensor) -> torch.Tensor:
    """Computes masked temporal mean and std over valid frames `(B, T, D) -> (B, 2*D)`."""
    t_max = x.size(1)
    mask = (torch.arange(t_max, device=x.device)[None, :] < lengths[:, None]).unsqueeze(-1).float()
    denom = mask.sum(dim=1).clamp(min=1.0)
    mean = (x * mask).sum(dim=1) / denom
    var = (((x - mean.unsqueeze(1)) ** 2) * mask).sum(dim=1) / denom
    std = torch.sqrt(var.clamp(min=1e-6))
    return torch.cat([mean, std], dim=-1)


class MaskedAdditiveAttentionPool(nn.Module):
    """Interpretable masked additive attention pooling over variable-length sequences."""

    def __init__(self, in_dim: int, attn_dim: int = 64) -> None:
        super().__init__()
        self.proj = nn.Sequential(
            nn.Linear(in_dim, attn_dim),
            nn.Tanh(),
            nn.Linear(attn_dim, 1),
        )

    def forward(self, x: torch.Tensor, lengths: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
        t_max = x.size(1)
        mask = torch.arange(t_max, device=x.device)[None, :] < lengths[:, None]
        scores = self.proj(x).squeeze(-1)
        scores = scores.masked_fill(~mask, -1e9)
        weights = torch.softmax(scores, dim=1)
        pooled = torch.sum(x * weights.unsqueeze(-1), dim=1)
        return pooled, weights


class EncoderMLPHeadV5(nn.Module):
    """Experiment E2: Frozen Pretrained Speech Encoder + Masked Mean/Std Pooling + MLP."""

    IMPLEMENTATION_STATUS = "ARCHITECTURE_HYPOTHESIS_UNTRAINED"

    def __init__(
        self, ssl_dim: int = 768, repr_dim: int = 128, num_classes: int = 5, dropout: float = 0.30
    ) -> None:
        super().__init__()
        self.is_trained: bool = False
        self.repr_dim = repr_dim
        self.encoder_proj = nn.Sequential(
            nn.LayerNorm(ssl_dim * 2),
            nn.Linear(ssl_dim * 2, 256),
            nn.GELU(),
            nn.Dropout(dropout),
            nn.Linear(256, repr_dim),
            nn.LayerNorm(repr_dim),
            nn.GELU(),
        )
        self.classifier = nn.Linear(repr_dim, num_classes)

    def forward(
        self,
        ssl_seq: torch.Tensor,
        ssl_lengths: torch.Tensor,
        **_unused: Any,
    ) -> Dict[str, torch.Tensor]:
        pooled = _masked_mean_std(ssl_seq, ssl_lengths)
        rep = self.encoder_proj(pooled)
        logits = self.classifier(rep)
        return {"logits": logits, "representation": rep}


class EncoderBiLSTMHeadV5(nn.Module):
    """Experiment E3: Frozen Pretrained Speech Encoder + BiLSTM + Masked Attention."""

    IMPLEMENTATION_STATUS = "ARCHITECTURE_HYPOTHESIS_UNTRAINED"

    def __init__(
        self,
        ssl_dim: int = 768,
        proj_dim: int = 128,
        lstm_hidden: int = 96,
        repr_dim: int = 128,
        num_classes: int = 5,
        dropout: float = 0.30,
    ) -> None:
        super().__init__()
        self.is_trained: bool = False
        self.repr_dim = repr_dim
        self.in_proj = nn.Sequential(
            nn.LayerNorm(ssl_dim),
            nn.Linear(ssl_dim, proj_dim),
            nn.GELU(),
            nn.Dropout(dropout),
        )
        self.bilstm = nn.LSTM(
            input_size=proj_dim,
            hidden_size=lstm_hidden,
            num_layers=1,
            batch_first=True,
            bidirectional=True,
        )
        self.attn = MaskedAdditiveAttentionPool(lstm_hidden * 2)
        self.repr_proj = nn.Sequential(
            nn.LayerNorm(lstm_hidden * 2),
            nn.Dropout(dropout),
            nn.Linear(lstm_hidden * 2, repr_dim),
            nn.GELU(),
        )
        self.classifier = nn.Linear(repr_dim, num_classes)

    def forward(
        self,
        ssl_seq: torch.Tensor,
        ssl_lengths: torch.Tensor,
        **_unused: Any,
    ) -> Dict[str, torch.Tensor]:
        h = self.in_proj(ssl_seq)
        lstm_out, _ = self.bilstm(h)
        pooled, attn_w = self.attn(lstm_out, ssl_lengths)
        rep = self.repr_proj(pooled)
        return {"logits": self.classifier(rep), "representation": rep, "attention_weights": attn_w}


class LateAcousticFusionV5(nn.Module):
    """Experiments E4 / E6 / E7: Speech Encoder (WavLM/HuBERT/XLS-R) + 84D Acoustic Utterance Fusion."""

    IMPLEMENTATION_STATUS = "ARCHITECTURE_HYPOTHESIS_UNTRAINED"

    def __init__(
        self,
        ssl_dim: int = 768,
        acoustic_utt_dim: int = 84,
        repr_dim: int = 128,
        num_classes: int = 5,
        dropout: float = 0.30,
    ) -> None:
        super().__init__()
        self.is_trained: bool = False
        self.repr_dim = repr_dim
        self.ssl_branch = nn.Sequential(
            nn.LayerNorm(ssl_dim * 2),
            nn.Linear(ssl_dim * 2, 128),
            nn.GELU(),
            nn.Dropout(dropout),
        )
        self.ac_branch = nn.Sequential(
            nn.LayerNorm(acoustic_utt_dim),
            nn.Linear(acoustic_utt_dim, 64),
            nn.GELU(),
            nn.Dropout(dropout),
        )
        self.gate = nn.Sequential(
            nn.Linear(128 + 64, 2),
            nn.Softmax(dim=-1),
        )
        self.fused_proj = nn.Sequential(
            nn.LayerNorm(128 + 64),
            nn.Linear(128 + 64, repr_dim),
            nn.LayerNorm(repr_dim),
            nn.GELU(),
            nn.Dropout(dropout),
        )
        self.classifier = nn.Linear(repr_dim, num_classes)

    def forward(
        self,
        ssl_seq: torch.Tensor,
        ssl_lengths: torch.Tensor,
        acoustic_utt: torch.Tensor,
        **_unused: Any,
    ) -> Dict[str, torch.Tensor]:
        h_ssl = self.ssl_branch(_masked_mean_std(ssl_seq, ssl_lengths))
        h_ac = self.ac_branch(acoustic_utt)
        g = self.gate(torch.cat([h_ssl, h_ac], dim=-1))  # (B, 2)
        fused = torch.cat([h_ssl * g[:, 0:1], h_ac * g[:, 1:2]], dim=-1)
        rep = self.fused_proj(fused)
        return {"logits": self.classifier(rep), "representation": rep, "modality_gates": g}


@dataclass(frozen=True)
class HybridFusionV5Config:
    ssl_dim: int = 768
    acoustic_seq_dim: int = 32
    acoustic_utt_dim: int = 84
    frame_proj_dim: int = 96
    lstm_hidden: int = 96
    lstm_layers: int = 2
    repr_dim: int = 128
    num_classes: int = 5
    num_age_bands: int = 4  # 0=unknown, 1=60-74, 2=75-84, 3=85+
    dropout: float = 0.30


class AgeAdaptiveHybridAttentionV5(nn.Module):
    """
    Experiment E5 — Primary Phase V5 Research Hypothesis:
      - Branch A: Pretrained multilingual speech encoder temporal sequence `(B, T, D_ssl)`
      - Branch B: Frame-aligned 50 Hz temporal acoustics `(B, T, 32)` + 84D utterance summary
      - Age-Adaptive FiLM Conditioning: Modulates acoustic features using elderly presbyphonia
        context (utterance HNR/jitter/shimmer/F0 summary + optional age-band token; safe when
        age band is `0 = unknown`)
      - Frame-Level Gated Cross-Modal Fusion -> 2-layer BiLSTM -> Masked Attention Pooling
      - Outputs 5-class logits + compact `repr_dim` embedding for Mahalanobis OOD detection
    """

    IMPLEMENTATION_STATUS = "ARCHITECTURE_HYPOTHESIS_UNTRAINED"

    def __init__(self, config: Optional[HybridFusionV5Config] = None) -> None:
        super().__init__()
        self.config = config or HybridFusionV5Config()
        self.is_trained: bool = False
        c = self.config
        self.repr_dim = c.repr_dim

        # Branch A frame projection
        self.ssl_proj = nn.Sequential(
            nn.LayerNorm(c.ssl_dim),
            nn.Linear(c.ssl_dim, c.frame_proj_dim),
            nn.GELU(),
            nn.Dropout(c.dropout),
        )

        # Branch B temporal acoustic Conv1d encoder (50 Hz frame-aligned)
        self.ac_conv = nn.Sequential(
            nn.Conv1d(c.acoustic_seq_dim, c.frame_proj_dim, kernel_size=3, padding=1),
            nn.BatchNorm1d(c.frame_proj_dim),
            nn.GELU(),
            nn.Dropout(c.dropout),
        )

        # Age-Adaptive FiLM conditioning from utterance prosody/presbyphonia context + optional age band
        self.age_embed = nn.Embedding(c.num_age_bands, 16)
        self.utt_encoder = nn.Sequential(
            nn.LayerNorm(c.acoustic_utt_dim),
            nn.Linear(c.acoustic_utt_dim, 64),
            nn.GELU(),
            nn.Dropout(c.dropout),
        )
        self.film_generator = nn.Linear(64 + 16, c.frame_proj_dim * 2)

        # Frame-level learned cross-modal attention gate
        self.frame_gate = nn.Sequential(
            nn.Linear(c.frame_proj_dim * 2, c.frame_proj_dim),
            nn.Sigmoid(),
        )

        # Temporal BiLSTM + Masked Attention Pooling
        self.bilstm = nn.LSTM(
            input_size=c.frame_proj_dim,
            hidden_size=c.lstm_hidden,
            num_layers=c.lstm_layers,
            batch_first=True,
            bidirectional=True,
            dropout=c.dropout if c.lstm_layers > 1 else 0.0,
        )
        self.attn_pool = MaskedAdditiveAttentionPool(c.lstm_hidden * 2, attn_dim=64)

        # Final joint representation (temporal BiLSTM-Attn + utterance acoustic context)
        self.repr_head = nn.Sequential(
            nn.LayerNorm(c.lstm_hidden * 2 + 64),
            nn.Dropout(c.dropout),
            nn.Linear(c.lstm_hidden * 2 + 64, c.repr_dim),
            nn.LayerNorm(c.repr_dim),
            nn.GELU(),
        )
        self.classifier = nn.Linear(c.repr_dim, c.num_classes)

    def forward(
        self,
        ssl_seq: torch.Tensor,
        ssl_lengths: torch.Tensor,
        acoustic_seq: torch.Tensor,
        acoustic_utt: torch.Tensor,
        age_band_ids: Optional[torch.Tensor] = None,
    ) -> Dict[str, torch.Tensor]:
        bsz = ssl_seq.size(0)
        # Align temporal length cleanly between Branch A and Branch B (both 50 Hz)
        t_common = min(ssl_seq.size(1), acoustic_seq.size(1))
        ssl_t = ssl_seq[:, :t_common, :]
        ac_t = acoustic_seq[:, :t_common, :]
        lengths = torch.clamp(ssl_lengths, min=1, max=t_common)

        h_ssl = self.ssl_proj(ssl_t)  # (B, T, P)
        h_ac = self.ac_conv(ac_t.transpose(1, 2)).transpose(1, 2)  # (B, T, P)

        # Age-adaptive FiLM modulation on Branch B temporal features
        if age_band_ids is None:
            age_band_ids = torch.zeros(bsz, dtype=torch.long, device=ssl_seq.device)
        age_e = self.age_embed(age_band_ids)
        utt_h = self.utt_encoder(acoustic_utt)  # (B, 64)
        film = self.film_generator(torch.cat([utt_h, age_e], dim=-1))
        gamma, beta = torch.chunk(film, 2, dim=-1)
        h_ac_adapted = h_ac * (1.0 + 0.25 * torch.tanh(gamma).unsqueeze(1)) + 0.25 * beta.unsqueeze(1)

        # Frame-level gated cross-modal fusion
        g = self.frame_gate(torch.cat([h_ssl, h_ac_adapted], dim=-1))  # (B, T, P)
        fused_seq = g * h_ssl + (1.0 - g) * h_ac_adapted

        lstm_out, _ = self.bilstm(fused_seq)
        pooled_temporal, attn_weights = self.attn_pool(lstm_out, lengths)

        rep = self.repr_head(torch.cat([pooled_temporal, utt_h], dim=-1))
        logits = self.classifier(rep)
        return {
            "logits": logits,
            "representation": rep,
            "attention_weights": attn_weights,
            "mean_ssl_gate_weight": g.mean(dim=(1, 2)),
        }


def count_model_parameters(model: nn.Module) -> Dict[str, int]:
    total = sum(p.numel() for p in model.parameters())
    trainable = sum(p.numel() for p in model.parameters() if p.requires_grad)
    return {"total_params": int(total), "trainable_params": int(trainable)}
