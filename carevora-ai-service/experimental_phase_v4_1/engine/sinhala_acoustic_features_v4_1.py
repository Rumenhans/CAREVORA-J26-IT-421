"""
CAREVORA Phase V4.1 — 216-Dim Sinhala-Aware Acoustic, Formant, Temporal & Voice-Quality Extractor
==================================================================================================
Preserves exact 0.0-drift parity with the frozen V3.9 198-dim vector and appends 18 principled
features specifically targeting Sinhala prosody, elderly voice quality, and SAD-vs-NEU overlap:
  1-5.   F1 mean/std, F2 mean/std, F3 mean (voiced-frame formant-band centroid proxies)
  6.     F2/F1 vowel-articulation contrast ratio
  7.     H1-H2 glottal breathiness / phonation proxy (dB)
  8-9.   Syllable-nucleus speech rate & articulation rate (Hz)
  10-12. Second-half minus first-half temporal trajectory deltas (RMS dB, F0 st, centroid Hz)
  13-14. Contiguous voiced-segment mean & max duration (ms)
  15.    Normalized frame energy Shannon entropy
  16.    Mean voiced spectral kurtosis
  17.    Zero-crossing rate IQR
  18.    Low-energy active-frame ratio (trailing soft speech indicator)

Also extracts `(T, 44)` frame-level Log-Mel + Prosody sequences for the V4.1 Compact CNN-BiLSTM.
Zero test-time gain matching; zero 65 Hz high-pass filtering; original reference audio preserved.
"""

from __future__ import annotations

import math
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np

V41_DIR = Path(__file__).resolve().parent.parent
AI_DIR = V41_DIR.parent
V39_DIR = AI_DIR / "experimental_phase_v3_9"

if str(V39_DIR) not in sys.path:
    sys.path.insert(0, str(V39_DIR))

from phase_v3_9_fast_voice_engine import (
    _FREQS_512,
    _HANN_512,
    _HOP_LEN,
    _MEL_FB_16K,
    _SR_TARGET,
    _WIN_LEN,
    extract_features_198_and_qc,
    prepare_reference_16k_audio,
)

EXTRA_18_FEATURE_NAMES: Tuple[str, ...] = (
    "f1_proxy_mean_hz",
    "f1_proxy_std_hz",
    "f2_proxy_mean_hz",
    "f2_proxy_std_hz",
    "f3_proxy_mean_hz",
    "f2_f1_ratio_mean",
    "h1_h2_glottal_proxy_db",
    "syllable_nucleus_rate_hz",
    "speech_articulation_rate_hz",
    "energy_half_delta_db",
    "f0_half_delta_st",
    "centroid_half_delta_hz",
    "voiced_seg_mean_ms",
    "voiced_seg_max_ms",
    "frame_energy_entropy",
    "spectral_kurtosis_mean",
    "zcr_iqr",
    "low_energy_voiced_ratio",
)

_F1_MASK = (_FREQS_512 >= 250.0) & (_FREQS_512 <= 950.0)
_F2_MASK = (_FREQS_512 >= 950.0) & (_FREQS_512 <= 2600.0)
_F3_MASK = (_FREQS_512 >= 2400.0) & (_FREQS_512 <= 3800.0)
_F1_FREQS = _FREQS_512[_F1_MASK]
_F2_FREQS = _FREQS_512[_F2_MASK]
_F3_FREQS = _FREQS_512[_F3_MASK]
_BAND_MASK_ALL = (_FREQS_512 >= 75.0) & (_FREQS_512 <= 6500.0)
_BAND_FREQS_ALL = _FREQS_512[_BAND_MASK_ALL]


def _band_peak_centroid(mag: np.ndarray, freqs: np.ndarray) -> np.ndarray:
    """Energy-squared weighted centroid inside a formant band (suppresses valleys, tracks peak)."""
    w = mag * mag
    denom = np.maximum(np.sum(w, axis=1), 1e-12)
    return np.sum(w * freqs[None, :], axis=1) / denom


def extract_features_216_and_qc(
    y16: np.ndarray,
    prep_meta: Dict[str, Any],
) -> Tuple[Optional[np.ndarray], Dict[str, Any]]:
    """
    Computes the 216-dim V4.1 feature vector (exact 198D V3.9 + 18 Sinhala/SAD-NEU features)
    alongside complete signal quality-control diagnostics.
    """
    f198, qc = extract_features_198_and_qc(y16, prep_meta)
    if f198 is None or not qc.get("usable_audio", False):
        return None, qc

    sr = _SR_TARGET
    hop_sec = _HOP_LEN / float(sr)
    n_frames = 1 + (y16.size - _WIN_LEN) // _HOP_LEN
    frames = np.lib.stride_tricks.sliding_window_view(y16, _WIN_LEN)[::_HOP_LEN][:n_frames]
    rms_arr = np.sqrt(np.mean(frames * frames, axis=1))
    peak_rms = float(np.percentile(rms_arr, 95))
    active_thresh = max(0.0015, peak_rms * 0.12)
    v_mask = rms_arr >= active_thresh
    v_idx = np.where(v_mask)[0]
    if v_idx.size < 4:
        v_idx = np.arange(n_frames)
        v_mask = np.ones(n_frames, dtype=bool)

    spec = np.fft.rfft(frames[v_idx] * _HANN_512[None, :], n=_WIN_LEN, axis=1)
    mag = np.abs(spec)
    pow_v = (mag * mag) + 1e-12

    # 1-6. Formant-band proxies (F1, F2, F3 & vowel articulation contrast F2/F1)
    f1_arr = _band_peak_centroid(mag[:, _F1_MASK], _F1_FREQS)
    f2_arr = _band_peak_centroid(mag[:, _F2_MASK], _F2_FREQS)
    f3_arr = _band_peak_centroid(mag[:, _F3_MASK], _F3_FREQS)
    f1_mean, f1_std = float(np.mean(f1_arr)), float(np.std(f1_arr))
    f2_mean, f2_std = float(np.mean(f2_arr)), float(np.std(f2_arr))
    f3_mean = float(np.mean(f3_arr))
    f2_f1_ratio = float(np.mean(f2_arr / np.maximum(f1_arr, 120.0)))

    # 7. Glottal breathiness proxy H1 - H2 (dB) around utterance median F0
    f0_med = float(f198[153])
    if 75.0 <= f0_med <= 400.0:
        h1_m = (_FREQS_512 >= f0_med * 0.78) & (_FREQS_512 <= f0_med * 1.28)
        h2_m = (_FREQS_512 >= f0_med * 1.72) & (_FREQS_512 <= f0_med * 2.35)
        if np.any(h1_m) and np.any(h2_m):
            e_h1 = float(np.mean(np.max(pow_v[:, h1_m], axis=1))) + 1e-12
            e_h2 = float(np.mean(np.max(pow_v[:, h2_m], axis=1))) + 1e-12
            h1_h2_db = float(10.0 * math.log10(e_h1 / e_h2))
        else:
            h1_h2_db = 0.0
    else:
        h1_h2_db = 0.0

    # 8-9. Syllable-nucleus speech rate & articulation rate via smoothed loudness envelope
    env_kernel = np.array([0.1, 0.2, 0.4, 0.2, 0.1], dtype=np.float64)
    smooth_rms = np.convolve(rms_arr, env_kernel, mode="same") if n_frames >= 5 else rms_arr
    peak_floor = max(active_thresh * 1.15, float(np.percentile(smooth_rms, 55)))
    min_gap_frames = 12  # 120 ms minimum syllable spacing
    nuc_count = 0
    last_nuc = -min_gap_frames
    for i in range(1, n_frames - 1):
        if (
            smooth_rms[i] >= peak_floor
            and smooth_rms[i] >= smooth_rms[i - 1]
            and smooth_rms[i] > smooth_rms[i + 1]
            and (i - last_nuc) >= min_gap_frames
        ):
            nuc_count += 1
            last_nuc = i
    total_dur = max(float(y16.size / float(sr)), 0.2)
    active_dur = max(float(qc.get("active_speech_duration_sec", 0.2)), 0.2)
    syllable_rate_hz = float(nuc_count / total_dur)
    articulation_rate_hz = float(nuc_count / active_dur)

    # 10-12. Temporal trajectory deltas (second half minus first half of voiced frames)
    mid = v_idx.size // 2
    v_rms_db = 20.0 * np.log10(np.maximum(rms_arr[v_idx], 1e-6))
    band_mag_v = mag[:, _BAND_MASK_ALL]
    cent_v = np.sum(band_mag_v * _BAND_FREQS_ALL[None, :], axis=1) / np.maximum(np.sum(band_mag_v, axis=1), 1e-12)
    if mid >= 2:
        energy_half_delta_db = float(np.mean(v_rms_db[mid:]) - np.mean(v_rms_db[:mid]))
        centroid_half_delta_hz = float(np.mean(cent_v[mid:]) - np.mean(cent_v[:mid]))
        # Use low-band F0/F1 proxy shift if pitch contour is voiced
        f0_half_delta_st = float(12.0 * math.log2(max(float(np.median(f1_arr[mid:])), 80.0) / max(float(np.median(f1_arr[:mid])), 80.0)))
    else:
        energy_half_delta_db = 0.0
        centroid_half_delta_hz = 0.0
        f0_half_delta_st = 0.0

    # 13-14. Contiguous voiced-segment duration stats (ms)
    seg_durs_ms: List[float] = []
    cur_len = 0
    for val in v_mask:
        if val:
            cur_len += 1
        elif cur_len > 0:
            if cur_len >= 3:
                seg_durs_ms.append(cur_len * hop_sec * 1000.0)
            cur_len = 0
    if cur_len >= 3:
        seg_durs_ms.append(cur_len * hop_sec * 1000.0)
    voiced_seg_mean_ms = float(np.mean(seg_durs_ms)) if seg_durs_ms else 0.0
    voiced_seg_max_ms = float(np.max(seg_durs_ms)) if seg_durs_ms else 0.0

    # 15. Normalized frame energy Shannon entropy
    e_norm = (rms_arr * rms_arr) + 1e-12
    p_e = e_norm / float(np.sum(e_norm))
    energy_entropy = float(-np.sum(p_e * np.log(p_e)) / max(math.log(max(n_frames, 2)), 1e-9))

    # 16. Mean voiced spectral kurtosis
    p_spec = pow_v[:, _BAND_MASK_ALL]
    p_spec = p_spec / np.maximum(np.sum(p_spec, axis=1, keepdims=True), 1e-12)
    mu_f = np.sum(p_spec * _BAND_FREQS_ALL[None, :], axis=1, keepdims=True)
    diff_f = _BAND_FREQS_ALL[None, :] - mu_f
    var_f = np.maximum(np.sum(p_spec * (diff_f ** 2), axis=1), 1.0)
    m4_f = np.sum(p_spec * (diff_f ** 4), axis=1)
    spec_kurt = float(np.mean(np.clip(m4_f / (var_f ** 2), 0.0, 50.0)))

    # 17. ZCR IQR on voiced frames
    signs = frames[v_idx] >= 0.0
    zcr_v = np.sum(signs[:, 1:] != signs[:, :-1], axis=1) / float(_WIN_LEN - 1)
    zcr_iqr = float(np.percentile(zcr_v, 75) - np.percentile(zcr_v, 25))

    # 18. Low-energy voiced-frame ratio
    rms_v = rms_arr[v_idx]
    low_energy_ratio = float(np.mean(rms_v <= (0.45 * float(np.median(rms_v)))))

    extra_18 = np.array(
        [
            f1_mean, f1_std, f2_mean, f2_std, f3_mean, f2_f1_ratio,
            h1_h2_db, syllable_rate_hz, articulation_rate_hz,
            energy_half_delta_db, f0_half_delta_st, centroid_half_delta_hz,
            voiced_seg_mean_ms, voiced_seg_max_ms, energy_entropy,
            spec_kurt, zcr_iqr, low_energy_ratio,
        ],
        dtype=np.float64,
    )
    feat_216 = np.nan_to_num(np.concatenate([f198, extra_18]), nan=0.0, posinf=0.0, neginf=0.0)
    qc.update(
        {
            "f1_proxy_mean_hz": round(f1_mean, 1),
            "f2_proxy_mean_hz": round(f2_mean, 1),
            "h1_h2_glottal_proxy_db": round(h1_h2_db, 2),
            "syllable_nucleus_rate_hz": round(syllable_rate_hz, 2),
            "energy_half_delta_db": round(energy_half_delta_db, 2),
        }
    )
    return feat_216, qc


def extract_frame_sequence_44(y16: np.ndarray, max_frames: int = 200) -> Tuple[np.ndarray, int]:
    """
    Extracts compact `(max_frames, 44)` frame-level temporal feature sequence for the V4.1
    Compact 1D-CNN + BiLSTM model:
      - 40 per-frame log-Mel filterbank energies (utterance z-normalized)
      - 4 prosodic frame tracks: RMS_dB, delta_RMS_dB, ZCR, normalized spectral centroid
    Returns `(seq_float32, valid_length)`.
    """
    if y16.size < _WIN_LEN:
        return np.zeros((max_frames, 44), dtype=np.float32), 1

    # 20 ms hop (320 samples) -> 200 frames covers 4.0 seconds cleanly
    hop = 320
    n_frames = 1 + (y16.size - _WIN_LEN) // hop
    frames = np.lib.stride_tricks.sliding_window_view(y16, _WIN_LEN)[::hop][:n_frames]
    spec = np.fft.rfft(frames * _HANN_512[None, :], n=_WIN_LEN, axis=1)
    mag = np.abs(spec)
    power = (mag * mag) + 1e-12

    log_mel = np.log(np.maximum(power @ _MEL_FB_16K.T, 1e-10))
    log_mel = (log_mel - np.mean(log_mel, axis=0, keepdims=True)) / np.maximum(np.std(log_mel, axis=0, keepdims=True), 1e-4)

    rms = np.sqrt(np.mean(frames * frames, axis=1))
    rms_db = 20.0 * np.log10(np.maximum(rms, 1e-5))
    rms_db_norm = (rms_db - np.mean(rms_db)) / max(float(np.std(rms_db)), 1.0)
    d_rms = np.concatenate(([0.0], np.diff(rms_db_norm)))

    signs = frames >= 0.0
    zcr = (np.sum(signs[:, 1:] != signs[:, :-1], axis=1) / float(_WIN_LEN - 1)) * 4.0
    band_mag = mag[:, _BAND_MASK_ALL]
    cent = (np.sum(band_mag * _BAND_FREQS_ALL[None, :], axis=1) / np.maximum(np.sum(band_mag, axis=1), 1e-12)) / 3000.0

    seq = np.hstack([log_mel, rms_db_norm[:, None], d_rms[:, None], zcr[:, None], cent[:, None]]).astype(np.float32)
    seq = np.nan_to_num(seq, nan=0.0, posinf=0.0, neginf=0.0)

    valid_len = min(int(seq.shape[0]), max_frames)
    out = np.zeros((max_frames, 44), dtype=np.float32)
    out[:valid_len] = seq[:valid_len]
    return out, max(valid_len, 1)
