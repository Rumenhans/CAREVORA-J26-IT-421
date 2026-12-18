"""
CAREVORA Phase V3.7 — Reference Audio Conditioning & Preprocessing Guard
========================================================================
Implements V3.6.1 lessons directly in code:
  - Preserves ORIGINAL AUDIO (16 kHz polyphase mono + DC removal only) as the
    mandatory primary reference condition.
  - Explicitly prohibits arbitrary fixed-target gain matching and arbitrary
    high-pass filtering on primary reference evaluation paths.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Tuple

import numpy as np
from scipy.signal import resample_poly

TARGET_SAMPLE_RATE = 16000


@dataclass(frozen=True)
class AudioConditionRecord:
    condition_id: str
    sample_rate_hz: int
    gain_matching_applied: bool
    high_pass_applied: bool
    raw_active_rms: float
    duration_sec: float


def measure_active_rms(samples_16k: np.ndarray) -> float:
    if samples_16k is None or len(samples_16k) == 0:
        return 0.0
    a = np.abs(samples_16k)
    thr = max(1e-4, float(np.percentile(a, 62)))
    act = samples_16k[a >= thr]
    if len(act) == 0:
        return float(np.sqrt(np.mean(samples_16k * samples_16k)))
    return float(np.sqrt(np.mean(act * act)))


def prepare_primary_reference_audio(
    samples: np.ndarray,
    sample_rate: int,
    *,
    allow_gain_matching: bool = False,
    allow_high_pass: bool = False,
) -> Tuple[np.ndarray, AudioConditionRecord]:
    """
    Prepares the mandatory V3.7 primary reference condition:
      1. NaN/Inf sanitization + DC offset removal.
      2. Linear-phase polyphase resampling to 16,000 Hz mono (only if sample_rate != 16000).
      3. ZERO arbitrary gain matching and ZERO arbitrary high-pass filtering.

    Passing `allow_gain_matching=True` or `allow_high_pass=True` raises ValueError to
    enforce V3.6.1 audit controls on the primary evaluation path.
    """
    if allow_gain_matching:
        raise ValueError(
            "Arbitrary gain matching is prohibited on the V3.7 primary reference condition "
            "(V3.6.1 showed -12.50 pp degradation on clean 40-clip M3 evaluation)."
        )
    if allow_high_pass:
        raise ValueError(
            "Arbitrary high-pass filtering is prohibited on the V3.7 primary reference condition "
            "(V3.6.1 showed phase-dispersion crest/jitter distortion and -5.00 pp degradation)."
        )
    if samples is None or len(samples) == 0 or sample_rate <= 0:
        empty = np.zeros(0, dtype=np.float64)
        return empty, AudioConditionRecord(
            condition_id="original_16k_mono_dc_removed_only",
            sample_rate_hz=TARGET_SAMPLE_RATE,
            gain_matching_applied=False,
            high_pass_applied=False,
            raw_active_rms=0.0,
            duration_sec=0.0,
        )

    y = np.asarray(samples, dtype=np.float64)
    y = np.nan_to_num(y, nan=0.0, posinf=1.0, neginf=-1.0)
    y = y - float(np.mean(y))
    if int(sample_rate) != TARGET_SAMPLE_RATE:
        g = math.gcd(TARGET_SAMPLE_RATE, int(sample_rate))
        y = resample_poly(y, TARGET_SAMPLE_RATE // g, int(sample_rate) // g).astype(np.float64)
    y = np.clip(y, -1.0, 1.0)

    rec = AudioConditionRecord(
        condition_id="original_16k_mono_dc_removed_only",
        sample_rate_hz=TARGET_SAMPLE_RATE,
        gain_matching_applied=False,
        high_pass_applied=False,
        raw_active_rms=round(measure_active_rms(y), 6),
        duration_sec=round(len(y) / float(TARGET_SAMPLE_RATE), 4),
    )
    return y, rec
