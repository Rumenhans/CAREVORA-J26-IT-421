"""
CAREVORA Phase V4.1 — Compact 1D-CNN + BiLSTM Temporal Acoustic Benchmark Architecture
======================================================================================
Lightweight PyTorch CPU temporal architecture (~115K parameters) trained strictly on
frame-level 44-dim Log-Mel + Prosody sequences `(B, T=200, 44)` for honest multi-architecture
comparison on identical speaker-disjoint folds (Section 3).
"""

from __future__ import annotations

import numpy as np
import torch
import torch.nn as nn
from torch.utils.data import DataLoader, TensorDataset


class CompactCNNBiLSTM(nn.Module):
    def __init__(self, in_features: int = 44, num_classes: int = 5) -> None:
        super().__init__()
        self.conv = nn.Sequential(
            nn.Conv1d(in_features, 64, kernel_size=5, padding=2),
            nn.BatchNorm1d(64),
            nn.GELU(),
            nn.MaxPool1d(2),
            nn.Dropout(0.25),
            nn.Conv1d(64, 64, kernel_size=3, padding=1),
            nn.BatchNorm1d(64),
            nn.GELU(),
            nn.MaxPool1d(2),
            nn.Dropout(0.25),
        )
        self.bilstm = nn.LSTM(
            input_size=64,
            hidden_size=48,
            num_layers=1,
            batch_first=True,
            bidirectional=True,
        )
        self.attn = nn.Linear(96, 1)
        self.head = nn.Sequential(
            nn.Dropout(0.30),
            nn.Linear(96, num_classes),
        )

    def forward(self, x: torch.Tensor, lengths: torch.Tensor) -> torch.Tensor:
        # x: (B, T, F) -> conv expects (B, F, T)
        h = self.conv(x.transpose(1, 2)).transpose(1, 2)  # (B, T//4, 64)
        out, _ = self.bilstm(h)  # (B, T', 96)
        t_prime = out.size(1)
        eff_len = torch.clamp(lengths // 4, min=1, max=t_prime)
        arange_t = torch.arange(t_prime, device=out.device)[None, :]
        mask = arange_t < eff_len[:, None]

        scores = self.attn(out).squeeze(-1)
        scores = scores.masked_fill(~mask, -1e9)
        weights = torch.softmax(scores, dim=1).unsqueeze(-1)
        pooled = torch.sum(out * weights, dim=1)
        return self.head(pooled)


def train_and_predict_cnn_bilstm(
    X_seq_tr: np.ndarray,
    len_tr: np.ndarray,
    y_tr_idx: np.ndarray,
    X_seq_eval: np.ndarray,
    len_eval: np.ndarray,
    *,
    num_classes: int = 5,
    epochs: int = 24,
    batch_size: int = 48,
    lr: float = 2.2e-3,
    seed: int = 42,
) -> tuple[np.ndarray, CompactCNNBiLSTM]:
    """Trains CompactCNNBiLSTM deterministically on CPU and returns eval softmax probabilities."""
    torch.manual_seed(seed)
    np.random.seed(seed)
    torch.set_num_threads(6)

    model = CompactCNNBiLSTM(in_features=X_seq_tr.shape[2], num_classes=num_classes)
    counts = np.bincount(y_tr_idx, minlength=num_classes).astype(np.float32)
    class_w = torch.tensor(len(y_tr_idx) / (num_classes * np.maximum(counts, 1.0)), dtype=torch.float32)
    criterion = nn.CrossEntropyLoss(weight=class_w, label_smoothing=0.05)
    optimizer = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=2e-4)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=epochs)

    ds = TensorDataset(
        torch.from_numpy(X_seq_tr.astype(np.float32)),
        torch.from_numpy(len_tr.astype(np.int64)),
        torch.from_numpy(y_tr_idx.astype(np.int64)),
    )
    gen = torch.Generator().manual_seed(seed)
    loader = DataLoader(ds, batch_size=batch_size, shuffle=True, generator=gen)

    model.train()
    for _ in range(epochs):
        for bx, bl, by in loader:
            optimizer.zero_grad()
            logits = model(bx, bl)
            loss = criterion(logits, by)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.5)
            optimizer.step()
        scheduler.step()

    model.eval()
    with torch.no_grad():
        logits_ev = model(
            torch.from_numpy(X_seq_eval.astype(np.float32)),
            torch.from_numpy(len_eval.astype(np.int64)),
        )
        probs = torch.softmax(logits_ev, dim=-1).cpu().numpy().astype(np.float64)
    return probs, model
