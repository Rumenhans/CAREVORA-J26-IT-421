"""
CAREVORA Phase V3.9 — Fast, Calibrated, Confidence-Aware Experimental Voice Emotion Engine
==========================================================================================
Strictly isolated inside `carevora-ai-service/experimental_phase_v3_9/`.
Zero modifications to `main.py`, `audio_analyzer.py`, `pilot_voice_config.json`, Flutter,
or any protected model weights.

Design Principles (Grounded in V3.5, V3.6.1, and V3.7 Findings):
  1. Five canonical classes ONLY: ANG, FEA, HAP, NEU, SAD (+ explicit UNCERTAIN / NO_SPEECH).
     DIS (Disgust) is NEVER mapped to elderly Confusion.
  2. Preserves original audio (DC-offset removal ONLY) as primary reference input:
     - NO unconditional fixed-RMS gain matching before Wav2Vec2 (V3.6.1: -12.5pp drop).
     - NO 65 Hz high-pass filter on the primary inference path (V3.6.1: -5.0pp drop).
     - NO hand-crafted prosody overrides that collapse SAD recall (V3.6.1: 75% -> 25-50%).
  3. Zero `torch`, zero `transformers`, zero `cv2` runtime imports:
     - Exact `0.0` parity with `superb/wav2vec2-base-superb-er` (`do_normalize=False`).
     - Pre-optimized ONNX Runtime INT8 CPU session loaded ONCE and reused across calls.
     - Single-pass fused 198-dim acoustic/prosodic + adaptive QC/VAD extractor (no double FFT).
     - Overlapped concurrent execution of ONNX INT8 + 198D prosody extraction on multi-core CPU.
  4. Reliability safeguards:
     - Validation-only temperature scaling.
     - Confidence & margin-based UNCERTAIN rejection (never invents an emotion when uncertain).
     - Optional per-session EMA + hysteresis smoother with instant reset on no-speech and full
       raw-vs-smoothed transparency (so smoothing never masks systematic errors).
  5. Strict scientific honesty:
     - Current trained weights come from RAVDESS (acted young-adult North American English).
     - NOT validated for genuine Sri Lankan Sinhala elderly speech (`n = 0` collected).
"""

from __future__ import annotations

import io
import math
import os
import threading
import time
import wave
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
os.environ.setdefault("MKL_NUM_THREADS", "1")
os.environ.setdefault("OMP_NUM_THREADS", "1")

import joblib
import numpy as np
from scipy.fft import dct
from scipy.signal import resample_poly

CLASSES_5: Tuple[str, ...] = ("ANG", "FEA", "HAP", "NEU", "SAD")

V39_DIR = Path(__file__).resolve().parent
AI_DIR = V39_DIR.parent
V34_ARTIFACTS = AI_DIR / "experimental_phase_v3_4" / "artifacts"
V35_ARTIFACTS = AI_DIR / "experimental_phase_v3_5" / "artifacts"
V39_ARTIFACTS = V39_DIR / "artifacts"

DEFAULT_M3_ONNX_PATH = V35_ARTIFACTS / "m3_w2v_6l_int8.onnx"
DEFAULT_M3_OPT_ONNX_PATH = V39_ARTIFACTS / "m3_w2v_6l_int8_opt.onnx"
DEFAULT_M3_HEAD_PATH = V34_ARTIFACTS / "m3_head_6l.joblib"
DEFAULT_M1_MODEL_PATH = V34_ARTIFACTS / "m1_fast_5c.joblib"

# ---------------------------------------------------------------------------
# Precomputed DSP Constants (Exact Parity with V3.4 198-Dim Feature Extractor)
# ---------------------------------------------------------------------------
_SR_TARGET = 16000
_WIN_LEN = 512
_HOP_LEN = 160
_HANN_512 = np.hanning(_WIN_LEN).astype(np.float64)
_FREQS_512 = np.fft.rfftfreq(_WIN_LEN, d=1.0 / float(_SR_TARGET))
_BAND_MASK = (_FREQS_512 >= 75.0) & (_FREQS_512 <= 6500.0)
_HIGH_MASK = _BAND_MASK & (_FREQS_512 >= 1500.0)
_BAND_FREQS = _FREQS_512[_BAND_MASK]
_LOW_M = (_FREQS_512 >= 100.0) & (_FREQS_512 <= 450.0)
_MID_LOW_M = (_FREQS_512 >= 100.0) & (_FREQS_512 <= 300.0)
_HIGH_TILT_M = (_FREQS_512 >= 1200.0) & (_FREQS_512 <= 4000.0)
_TOT_B_M = (_FREQS_512 >= 80.0) & (_FREQS_512 <= 6500.0)
_TILT_M = (_FREQS_512 >= 100.0) & (_FREQS_512 <= 4000.0)
_LOG_F_C = np.log10(_FREQS_512[_TILT_M]) - float(np.mean(np.log10(_FREQS_512[_TILT_M])))
_LOG_F_DEN = max(float(np.sum(_LOG_F_C * _LOG_F_C)), 1e-9)
_CONTRAST_EDGES = [75.0, 150.0, 300.0, 600.0, 1200.0, 2400.0, 6400.0]
_CONTRAST_MASKS = [
    (_FREQS_512 >= _CONTRAST_EDGES[b]) & (_FREQS_512 < _CONTRAST_EDGES[b + 1])
    for b in range(6)
]


def _build_mel_filterbank(sr: int = 16000, n_fft: int = 512, n_mels: int = 40) -> np.ndarray:
    """Exact Slaney-normalized triangular mel filterbank matching vocal_feature_extractor._get_mel_filterbank."""
    fmin = 60.0
    fmax = min(7600.0, sr * 0.48)
    mel_min = 2595.0 * math.log10(1.0 + fmin / 700.0)
    mel_max = 2595.0 * math.log10(1.0 + fmax / 700.0)
    mel_pts = np.linspace(mel_min, mel_max, n_mels + 2)
    hz_pts = 700.0 * (10.0 ** (mel_pts / 2595.0) - 1.0)
    bins = np.floor((n_fft + 1) * hz_pts / float(sr)).astype(int)
    fb = np.zeros((n_mels, n_fft // 2 + 1), dtype=np.float64)
    for m in range(1, n_mels + 1):
        left, center, right = int(bins[m - 1]), int(bins[m]), int(bins[m + 1])
        if center > left:
            for k in range(left, min(center, fb.shape[1])):
                fb[m - 1, k] = (k - left) / float(center - left)
        if right > center:
            for k in range(center, min(right, fb.shape[1])):
                fb[m - 1, k] = (right - k) / float(right - center)
    enorm = 2.0 / np.maximum(hz_pts[2 : n_mels + 2] - hz_pts[:n_mels], 1.0)
    fb *= enorm[:, np.newaxis]
    return fb


_MEL_FB_16K = _build_mel_filterbank(_SR_TARGET, _WIN_LEN, 40)


# ---------------------------------------------------------------------------
# Fast Pure-NumPy Audio Decoding & Resampling (Zero Torch / Zero OpenCV)
# ---------------------------------------------------------------------------
def decode_wav_bytes_fast(wav_bytes: bytes) -> Tuple[np.ndarray, int]:
    """Decodes PCM RIFF WAV bytes into mono float64 waveform in [-1.0, 1.0] without heavy deps."""
    if not wav_bytes or len(wav_bytes) < 44:
        raise ValueError("Empty or truncated WAV payload (< 44 bytes).")
    with wave.open(io.BytesIO(wav_bytes), "rb") as wf:
        n_channels = wf.getnchannels()
        sampwidth = wf.getsampwidth()
        sr = wf.getframerate()
        n_frames = wf.getnframes()
        raw = wf.readframes(n_frames)

    if n_frames == 0 or not raw:
        return np.zeros(0, dtype=np.float64), int(sr)

    if sampwidth == 2:
        data = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
    elif sampwidth == 1:
        data = (np.frombuffer(raw, dtype=np.uint8).astype(np.float64) - 128.0) / 128.0
    elif sampwidth == 4:
        data = np.frombuffer(raw, dtype="<i4").astype(np.float64) / 2147483648.0
    elif sampwidth == 3:
        # 24-bit signed little-endian PCM
        b = np.frombuffer(raw, dtype=np.uint8).reshape(-1, 3)
        vals = (b[:, 0].astype(np.int32) | (b[:, 1].astype(np.int32) << 8) | (b[:, 2].astype(np.int32) << 16))
        vals = np.where(vals >= 0x800000, vals - 0x1000000, vals)
        data = vals.astype(np.float64) / 8388608.0
    else:
        raise ValueError(f"Unsupported WAV sample width: {sampwidth} bytes")

    if n_channels > 1:
        data = data.reshape(-1, n_channels).mean(axis=1)
    return data, int(sr)


def decode_pcm16_bytes_fast(pcm16_bytes: bytes, sample_rate: int = 16000) -> Tuple[np.ndarray, int]:
    """Zero-copy conversion of raw 16 kHz mono signed PCM16 bytes (Flutter AudioWorklet format)."""
    if not pcm16_bytes or len(pcm16_bytes) < 2:
        return np.zeros(0, dtype=np.float64), int(sample_rate)
    usable = len(pcm16_bytes) - (len(pcm16_bytes) % 2)
    arr = np.frombuffer(pcm16_bytes[:usable], dtype="<i2").astype(np.float64) / 32768.0
    return arr, int(sample_rate)


def prepare_reference_16k_audio(samples: np.ndarray, sample_rate: int) -> Tuple[np.ndarray, Dict[str, Any]]:
    """
    Prepares the canonical V3.9 reference 16 kHz mono waveform:
      - Preserves natural amplitude (NO gain matching, NO 65 Hz high-pass filter).
      - Removes DC offset only.
      - Computes pre-resampling clipping diagnostics on original samples.
    """
    y = np.asarray(samples, dtype=np.float64).reshape(-1)
    if y.size == 0:
        return np.zeros(0, dtype=np.float64), {
            "original_sample_rate_hz": int(sample_rate),
            "resampled": False,
            "duration_sec": 0.0,
            "clipped_samples": 0,
            "clipped_ratio": 0.0,
            "max_consecutive_clipped": 0,
            "is_clipped": False,
        }

    # Replace any non-finite samples safely
    if not np.all(np.isfinite(y)):
        y = np.nan_to_num(y, nan=0.0, posinf=0.0, neginf=0.0)

    # Clipping detection on raw incoming signal
    clipped_mask = np.abs(y) >= 0.995
    clipped_count = int(np.sum(clipped_mask))
    clipped_ratio = float(clipped_count / float(y.size))
    max_consec = 0
    if clipped_count >= 5:
        padded = np.concatenate(([False], clipped_mask, [False]))
        diffs = np.diff(padded.astype(np.int8))
        starts = np.where(diffs == 1)[0]
        ends = np.where(diffs == -1)[0]
        if starts.size > 0:
            max_consec = int(np.max(ends - starts))

    # DC offset removal ONLY (preserves true amplitude & loudness cues)
    y = y - float(np.mean(y))
    resampled = False
    if int(sample_rate) != _SR_TARGET:
        g = math.gcd(_SR_TARGET, int(sample_rate))
        up = _SR_TARGET // g
        down = int(sample_rate) // g
        y = resample_poly(y, up, down).astype(np.float64)
        resampled = True

    y = np.clip(y, -1.0, 1.0)
    duration_sec = float(y.size / float(_SR_TARGET))
    return y, {
        "original_sample_rate_hz": int(sample_rate),
        "target_sample_rate_hz": _SR_TARGET,
        "resampled": resampled,
        "duration_sec": round(duration_sec, 4),
        "n_samples_16k": int(y.size),
        "clipped_samples": clipped_count,
        "clipped_ratio": round(clipped_ratio, 6),
        "max_consecutive_clipped": max_consec,
        "is_clipped": bool(max_consec >= 5 or clipped_ratio >= 0.01),
    }


# ---------------------------------------------------------------------------
# Single-Pass Fused 198-Dim Acoustic Feature + Signal QC Extractor
# ---------------------------------------------------------------------------
def _estimate_f0_batch(frames: np.ndarray, sr: int = 16000) -> Tuple[np.ndarray, np.ndarray]:
    """Batched autocorrelation F0 + harmonicity estimator (exact V3.4 numerical parity)."""
    m_cnt, n = frames.shape
    f0_out = np.zeros(m_cnt, dtype=np.float64)
    harm_out = np.zeros(m_cnt, dtype=np.float64)
    if m_cnt == 0 or n < 64:
        return f0_out, harm_out

    centered = frames - np.mean(frames, axis=1, keepdims=True)
    rms = np.sqrt(np.mean(centered * centered, axis=1))
    valid_rms = rms > 0.0015
    if not np.any(valid_rms):
        return f0_out, harm_out

    min_lag = max(2, int(math.floor(sr / 420.0)))
    max_lag = min(n // 2, int(math.ceil(sr / 75.0)))
    if max_lag <= min_lag:
        return f0_out, harm_out

    sub = centered[valid_rms]
    fft_size = 1 << (2 * n - 1).bit_length()
    spec = np.fft.rfft(sub, n=fft_size, axis=1)
    acf = np.fft.irfft(spec * np.conj(spec), n=fft_size, axis=1)[:, :n]

    sq = sub * sub
    csum = np.concatenate([np.zeros((sub.shape[0], 1), dtype=np.float64), np.cumsum(sq, axis=1)], axis=1)
    lags = np.arange(min_lag, max_lag + 1)
    e1 = csum[:, n - lags]
    e2 = csum[:, n : n + 1] - csum[:, lags]
    denom = np.sqrt(np.maximum(e1 * e2, 1e-18))
    corr = acf[:, lags] / denom

    gmax = np.max(corr, axis=1)
    h_sub = np.clip(gmax, 0.0, 1.0)
    f0_sub = np.zeros(sub.shape[0], dtype=np.float64)
    good = gmax > 0.20

    # Vectorized first prominent peak above 0.85 * global_max
    if np.any(good):
        good_idx = np.where(good)[0]
        c_good = corr[good_idx]
        thresh = (gmax[good_idx] * 0.85)[:, None]
        is_peak = (c_good[:, 1:-1] >= thresh) & (c_good[:, 1:-1] >= c_good[:, :-2]) & (c_good[:, 1:-1] >= c_good[:, 2:])
        has_peak = np.any(is_peak, axis=1)
        first_peak = np.argmax(is_peak, axis=1) + 1
        fallback_peak = np.argmax(c_good, axis=1)
        best_idx = np.where(has_peak, first_peak, fallback_peak)
        f0_sub[good_idx] = float(sr) / lags[best_idx].astype(np.float64)

    f0_out[valid_rms] = f0_sub
    harm_out[valid_rms] = h_sub
    return f0_out, harm_out


def extract_features_198_and_qc(
    y16: np.ndarray,
    prep_meta: Dict[str, Any],
) -> Tuple[Optional[np.ndarray], Dict[str, Any]]:
    """
    Single-pass vectorized extractor returning BOTH:
      - Exact 198-dim acoustic/prosodic vector matching `fast_features_v3_4.extract_features_198_fused`
      - Adaptive VAD / SNR / silence / amplitude-tier quality control dictionary (no second FFT pass!)
    """
    sr = _SR_TARGET
    y = y16
    duration_sec = float(y.size / float(sr))
    qc: Dict[str, Any] = dict(prep_meta)
    qc.update(
        {
            "usable_audio": False,
            "reject_reason": None,
            "raw_active_rms": 0.0,
            "noise_floor_rms": 0.0,
            "estimated_snr_db": 0.0,
            "active_speech_duration_sec": 0.0,
            "voiced_ratio": 0.0,
            "mean_flatness": 1.0,
            "mean_harmonicity": 0.0,
            "amplitude_tier": "silence",
        }
    )

    if y.size < _WIN_LEN or duration_sec < 0.45:
        qc["reject_reason"] = "audio_too_short"
        return None, qc

    hop_sec = _HOP_LEN / float(sr)
    n_frames = 1 + (y.size - _WIN_LEN) // _HOP_LEN
    raw_frames = np.lib.stride_tricks.sliding_window_view(y, _WIN_LEN)[::_HOP_LEN][:n_frames]
    raw_rms = np.sqrt(np.mean(raw_frames * raw_frames, axis=1))
    max_raw_rms = float(np.max(raw_rms))
    if max_raw_rms <= 0.0012:
        qc["reject_reason"] = "silence_or_near_zero_signal"
        return None, qc

    raw_peak = float(np.percentile(raw_rms, 95))
    raw_active = raw_rms[raw_rms >= max(0.0025, raw_peak * 0.18)]
    raw_active_rms = float(np.mean(raw_active)) if raw_active.size > 0 else float(np.mean(raw_rms))

    # Track natural amplitude tier purely as telemetry (NO gain modification to Wav2Vec2 input!)
    if raw_active_rms < 0.012:
        amp_tier = "quiet_far_field"
    elif raw_active_rms <= 0.18:
        amp_tier = "normal_conversational"
    else:
        amp_tier = "loud_near_field"
    qc["raw_active_rms"] = round(raw_active_rms, 6)
    qc["amplitude_tier"] = amp_tier

    # Internal feature-space amplitude normalization identical to V3.4 (preserves raw_active_rms in vec_21[18])
    norm_gain = float(np.clip(0.08 / max(raw_active_rms, 1e-4), 0.15, 25.0))
    yn = np.clip(y * norm_gain, -1.0, 1.0)

    frames = np.lib.stride_tricks.sliding_window_view(yn, _WIN_LEN)[::_HOP_LEN][:n_frames]
    rms_arr = np.sqrt(np.mean(frames * frames, axis=1))
    signs = frames >= 0.0
    zcr_arr = np.sum(signs[:, 1:] != signs[:, :-1], axis=1) / float(_WIN_LEN - 1)

    spec = np.fft.rfft(frames * _HANN_512[None, :], n=_WIN_LEN, axis=1)
    power = (np.abs(spec) ** 2) + 1e-12
    band_pow = power[:, _BAND_MASK]
    band_mag = np.sqrt(band_pow)
    total_pow = np.sum(band_pow, axis=1)
    total_mag = np.maximum(np.sum(band_mag, axis=1), 1e-12)
    centroid_arr = np.sum(band_mag * _BAND_FREQS[None, :], axis=1) / total_mag
    bw_arr = np.sqrt(np.sum(band_mag * ((_BAND_FREQS[None, :] - centroid_arr[:, None]) ** 2), axis=1) / total_mag)
    flatness_arr = np.clip(
        np.exp(np.mean(np.log(band_pow), axis=1)) / np.maximum(np.mean(band_pow, axis=1), 1e-12),
        0.0,
        1.0,
    )
    high_ratio_arr = np.clip(np.sum(power[:, _HIGH_MASK], axis=1) / np.maximum(total_pow, 1e-12), 0.0, 1.0)

    cum_pow = np.cumsum(band_pow, axis=1)
    rolloff_idx = np.argmax(cum_pow >= (0.85 * cum_pow[:, -1:]), axis=1)
    rolloff_arr = _BAND_FREQS[rolloff_idx]

    peak_rms_global = float(np.percentile(rms_arr, 95))
    qf = rms_arr[(flatness_arr > 0.58) | (rms_arr <= max(0.002, peak_rms_global * 0.10))]
    est_floor = (
        max(0.0008, float(np.percentile(qf, 25)))
        if qf.size > 0
        else max(0.0008, float(np.percentile(rms_arr, 10)) * 0.5)
    )
    active_thresh = max(0.0020, est_floor * 1.8, peak_rms_global * 0.08)

    cand_indices = np.where((rms_arr >= active_thresh * 0.65) & (flatness_arr <= 0.72))[0]
    f0_arr = np.zeros(n_frames, dtype=np.float64)
    harm_arr = np.zeros(n_frames, dtype=np.float64)
    if cand_indices.size > 0:
        f0_c, harm_c = _estimate_f0_batch(frames[cand_indices], sr)
        f0_arr[cand_indices] = f0_c
        harm_arr[cand_indices] = harm_c

    voiced_mask = (rms_arr >= active_thresh) & ((harm_arr >= 0.24) | (flatness_arr <= 0.55))
    voiced_indices = np.where(voiced_mask)[0]
    if voiced_indices.size < 8:
        soft_mask = (rms_arr >= max(0.0015, peak_rms_global * 0.06)) & (flatness_arr <= 0.58)
        voiced_indices = np.where(soft_mask)[0]
        voiced_mask = soft_mask

    # Compute adaptive SNR & speech-presence QC from same frame pass
    raw_floor = est_floor / max(norm_gain, 1e-6)
    est_snr_db = float(20.0 * math.log10(max(raw_active_rms, 1e-6) / max(raw_floor, 1e-6)))
    active_speech_sec = float(voiced_indices.size * hop_sec)
    qc["noise_floor_rms"] = round(raw_floor, 6)
    qc["estimated_snr_db"] = round(est_snr_db, 2)
    qc["active_speech_duration_sec"] = round(active_speech_sec, 4)
    qc["voiced_ratio"] = round(float(voiced_indices.size / float(n_frames)), 4)

    if voiced_indices.size == 0 or active_speech_sec < 0.22:
        qc["mean_flatness"] = round(float(np.mean(flatness_arr)), 4)
        qc["reject_reason"] = "no_speech_or_noise_only"
        return None, qc

    v_flat_mean = float(np.mean(flatness_arr[voiced_indices]))
    v_harm_mean = float(np.mean(harm_arr[voiced_indices]))
    qc["mean_flatness"] = round(v_flat_mean, 4)
    qc["mean_harmonicity"] = round(v_harm_mean, 4)

    # Reject pure broadband noise (flat spectrum + low harmonicity / no voiced pitch)
    n_voiced_f0 = int(np.sum((f0_arr[voiced_indices] >= 75.0) & (f0_arr[voiced_indices] <= 420.0)))
    if (v_flat_mean > 0.42 and v_harm_mean < 0.22) or (v_harm_mean < 0.16 and n_voiced_f0 < 3):
        qc["reject_reason"] = "broadband_noise_not_speech"
        return None, qc

    qc["usable_audio"] = True

    y_pre = np.append(yn[0], yn[1:] - 0.97 * yn[:-1])
    pre_frames = np.lib.stride_tricks.sliding_window_view(y_pre, _WIN_LEN)[::_HOP_LEN][:n_frames]
    voiced_pre = pre_frames[voiced_indices]
    pre_rms_level = float(np.sqrt(np.mean(voiced_pre * voiced_pre)))
    voiced_pre_norm = voiced_pre * (0.10 / max(pre_rms_level, 1e-6))

    norm_spec = np.fft.rfft(voiced_pre_norm * _HANN_512[None, :], n=_WIN_LEN, axis=1)
    norm_mag = np.abs(norm_spec)
    norm_pow = (norm_mag ** 2) + 1e-12

    if norm_mag.shape[0] >= 2:
        norm_mag_unit = norm_mag / np.maximum(np.linalg.norm(norm_mag, axis=1, keepdims=True), 1e-8)
        flux_mean = float(np.mean(np.sqrt(np.sum(np.diff(norm_mag_unit, axis=0) ** 2, axis=1))))
    else:
        flux_mean = 0.0

    contrast_means = np.zeros(6, dtype=np.float64)
    contrast_stds = np.zeros(6, dtype=np.float64)
    for b, mk in enumerate(_CONTRAST_MASKS):
        sub_m = norm_mag[:, mk]
        if sub_m.shape[1] >= 2:
            diff = np.log1p(np.percentile(sub_m, 90, axis=1)) - np.log1p(np.percentile(sub_m, 10, axis=1))
            contrast_means[b] = float(np.mean(diff))
            contrast_stds[b] = float(np.std(diff))

    log_mel = np.log(np.maximum(norm_pow @ _MEL_FB_16K.T, 1e-10))
    mfccs = dct(log_mel, type=2, axis=1, norm="ortho")[:, :20]
    mfcc_means = np.mean(mfccs, axis=0)
    mfcc_stds = np.std(mfccs, axis=0)
    mfcc_p25 = np.percentile(mfccs, 25, axis=0)
    mfcc_p75 = np.percentile(mfccs, 75, axis=0)
    if mfccs.shape[0] >= 4:
        dmfcc = np.diff(mfccs, axis=0)
        dmfcc_stds = np.std(dmfcc, axis=0)
        d2mfcc_stds = np.std(np.diff(dmfcc, axis=0), axis=0)
    else:
        dmfcc_stds = np.zeros(20, dtype=np.float64)
        d2mfcc_stds = np.zeros(20, dtype=np.float64)

    log_mel_bands = log_mel.reshape(log_mel.shape[0], 10, 4).mean(axis=2)
    mel_band_means = np.mean(log_mel_bands, axis=0)
    mel_band_stds = np.std(log_mel_bands, axis=0)

    v_f0_idx = voiced_indices[(f0_arr[voiced_indices] >= 75.0) & (f0_arr[voiced_indices] <= 420.0)]
    if v_f0_idx.size > 0:
        vf0 = f0_arr[v_f0_idx]
        vts = v_f0_idx.astype(np.float64) * hop_sec
        f0_mean = float(np.mean(vf0))
        f0_median = float(np.median(vf0))
        semis = 12.0 * np.log2(np.maximum(vf0, 50.0) / max(f0_median, 50.0))
        f0_iqr_st = float(np.percentile(semis, 75) - np.percentile(semis, 25))
        f0_range_st = float(np.percentile(semis, 90) - np.percentile(semis, 10))
        f0_cv = float(np.std(vf0)) / max(f0_mean, 1.0)
        if vf0.size >= 2:
            f0_jitter = float(np.mean(np.abs(np.diff(vf0)))) / max(f0_mean, 1.0)
            t_mean = float(np.mean(vts))
            den = float(np.sum((vts - t_mean) ** 2))
            f0_slope = float(np.sum((vts - t_mean) * (vf0 - f0_mean)) / den) if den > 1e-6 else 0.0
        else:
            f0_jitter = f0_slope = 0.0
    else:
        f0_mean = f0_median = f0_iqr_st = f0_range_st = f0_cv = f0_jitter = f0_slope = 0.0

    v_rms = rms_arr[voiced_indices]
    rms_mean = float(np.mean(v_rms))
    rms_log10 = float(math.log10(max(rms_mean, 1e-5)))
    rms_cv = float(np.std(v_rms) / max(rms_mean, 1e-6))
    rms_db = 20.0 * np.log10(np.maximum(v_rms, 1e-5))
    rms_db_range = float(np.percentile(rms_db, 90) - np.percentile(rms_db, 10))
    crest_factor = float(np.max(np.abs(frames[voiced_indices])) / max(rms_mean, 1e-6))

    harm_mean = v_harm_mean
    harm_std = float(np.std(harm_arr[voiced_indices]))
    centroid_mean = float(np.mean(centroid_arr[voiced_indices]))
    centroid_std = float(np.std(centroid_arr[voiced_indices]))
    bw_mean = float(np.mean(bw_arr[voiced_indices]))
    rolloff_mean = float(np.mean(rolloff_arr[voiced_indices]))
    flatness_mean = v_flat_mean
    high_ratio_mean = float(np.mean(high_ratio_arr[voiced_indices]))
    zcr_mean = float(np.mean(zcr_arr[voiced_indices]))
    zcr_std = float(np.std(zcr_arr[voiced_indices]))
    voiced_ratio = float(voiced_indices.size / float(n_frames))
    total_dur = max(y.size / float(sr), n_frames * hop_sec)

    peak_rms = float(np.max(v_rms))
    burst_on = max(active_thresh, peak_rms * 0.42)
    burst_off = max(active_thresh * 0.75, peak_rms * 0.25)
    burst_count = 0
    in_burst = False
    cur_start = 0
    burst_durs: List[float] = []
    for i in range(n_frames):
        v = bool(voiced_mask[i])
        r = float(rms_arr[i])
        if not in_burst and v and r >= burst_on:
            in_burst = True
            cur_start = i
            burst_count += 1
        elif in_burst and ((not v) or r < burst_off):
            in_burst = False
            burst_durs.append(max(hop_sec * 1000.0, (i - cur_start) * hop_sec * 1000.0))
    if in_burst:
        burst_durs.append(max(hop_sec * 1000.0, (n_frames - cur_start) * hop_sec * 1000.0))
    mean_burst_dur = float(np.mean(burst_durs)) if burst_durs else 0.0
    burst_rate_hz = (burst_count / total_dur) if total_dur > 0.2 else 0.0

    sp_mask = (rms_arr >= max(0.0020, est_floor * 1.8, peak_rms_global * 0.10)) & (flatness_arr <= 0.62)
    if int(np.sum(sp_mask)) < 4:
        sp_mask = rms_arr >= max(0.0012, peak_rms_global * 0.08)
    pause_mask = ~sp_mask
    pause_ratio = float(np.mean(pause_mask))
    sp_idx = np.where(sp_mask)[0]
    pause_durs_ms: List[float] = []
    if sp_idx.size >= 2:
        i0, i1 = int(sp_idx[0]), int(sp_idx[-1])
        active_span_ratio = float((i1 - i0 + 1) / float(n_frames))
        cur_p = 0
        for idx in range(i0, i1 + 1):
            if pause_mask[idx]:
                cur_p += 1
            elif cur_p > 0:
                if cur_p >= 3:
                    pause_durs_ms.append(cur_p * hop_sec * 1000.0)
                cur_p = 0
    else:
        active_span_ratio = float(np.mean(sp_mask))

    pause_count_rate = float(len(pause_durs_ms) / max(total_dur, 0.2))
    mean_pause_ms = float(np.mean(pause_durs_ms)) if pause_durs_ms else 0.0
    max_pause_ms = float(np.max(pause_durs_ms)) if pause_durs_ms else 0.0

    v_sidx = sp_idx if sp_idx.size >= 4 else np.arange(n_frames)
    v_rms_s = np.maximum(rms_arr[v_sidx], 1e-5)
    v_db = 20.0 * np.log10(v_rms_s)
    v_ts = v_sidx.astype(np.float64) * hop_sec
    if v_db.size >= 4:
        tc = v_ts - float(np.mean(v_ts))
        den_t = float(np.sum(tc * tc))
        rms_decay_slope = float(np.sum(tc * (v_db - float(np.mean(v_db)))) / den_t) if den_t > 1e-6 else 0.0
        shimmer_db = float(np.mean(np.abs(np.diff(v_db))))
        if v_rms_s.size >= 5:
            sm3 = np.convolve(v_rms_s, np.ones(3) / 3.0, mode="valid")
            shimmer_apq3 = float(np.mean(np.abs(v_rms_s[1:-1] - sm3)) / max(float(np.mean(v_rms_s)), 1e-5))
        else:
            shimmer_apq3 = 0.0
        rms_skew = float(np.mean(((v_db - float(np.mean(v_db))) / max(float(np.std(v_db)), 1e-4)) ** 3))
    else:
        rms_decay_slope = shimmer_db = shimmer_apq3 = rms_skew = 0.0

    v_pow = power[v_sidx]
    e_low = float(np.mean(np.sum(v_pow[:, _LOW_M], axis=1))) + 1e-12
    e_high = float(np.mean(np.sum(v_pow[:, _HIGH_TILT_M], axis=1))) + 1e-12
    e_tot = float(np.mean(np.sum(v_pow[:, _TOT_B_M], axis=1))) + 1e-12
    low_high_ratio_db = float(10.0 * math.log10(e_low / e_high))
    subband_100_300_ratio = float(np.mean(np.sum(v_pow[:, _MID_LOW_M], axis=1)) / e_tot)
    mean_log_p = np.log10(np.maximum(np.mean(v_pow[:, _TILT_M], axis=0), 1e-12))
    spectral_tilt_slope = float(np.sum(_LOG_F_C * (mean_log_p - float(np.mean(mean_log_p)))) / _LOG_F_DEN)

    h_sub = harm_arr[v_sidx]
    harm_p25 = float(np.percentile(h_sub, 25)) if h_sub.size else 0.0
    harm_p75 = float(np.percentile(h_sub, 75)) if h_sub.size else 0.0
    vf_s_mask = (f0_arr[v_sidx] >= 75.0) & (f0_arr[v_sidx] <= 420.0)
    if np.sum(vf_s_mask) >= 3:
        fa = f0_arr[v_sidx][vf_s_mask]
        ta = v_sidx[vf_s_mask].astype(np.float64) * hop_sec
        sem = 12.0 * np.log2(np.maximum(fa, 50.0) / max(float(np.median(fa)), 50.0))
        f0_p10_st = float(np.percentile(sem, 10))
        f0_p90_st = float(np.percentile(sem, 90))
        t_c2 = ta - float(np.mean(ta))
        d2 = float(np.sum(t_c2 * t_c2))
        f0_declination = float(np.sum(t_c2 * (sem - float(np.mean(sem)))) / d2) if d2 > 1e-6 else 0.0
        f0_micro_var = float(np.std(np.diff(sem))) if sem.size >= 2 else 0.0
    else:
        f0_p10_st = f0_p90_st = f0_declination = f0_micro_var = 0.0

    raw_act_21 = (
        float(np.mean(raw_rms[raw_rms >= max(0.0020, raw_peak * 0.15)]))
        if np.any(raw_rms >= max(0.0020, raw_peak * 0.15))
        else float(np.mean(raw_rms))
    )
    vec_177 = np.concatenate(
        [
            mfcc_means, mfcc_stds, mfcc_p25, mfcc_p75, dmfcc_stds, d2mfcc_stds,
            mel_band_means, mel_band_stds, contrast_means, contrast_stds,
            np.array(
                [
                    f0_mean, f0_median, f0_iqr_st, f0_range_st, f0_cv, f0_jitter, f0_slope,
                    harm_mean, harm_std, centroid_mean, centroid_std, bw_mean, rolloff_mean,
                    flatness_mean, flux_mean, high_ratio_mean, zcr_mean, zcr_std,
                    rms_log10, rms_cv, rms_db_range, crest_factor, burst_rate_hz, mean_burst_dur, voiced_ratio,
                ],
                dtype=np.float64,
            ),
        ]
    )
    vec_21 = np.array(
        [
            pause_ratio, pause_count_rate, mean_pause_ms, max_pause_ms, active_span_ratio,
            rms_decay_slope, shimmer_db, shimmer_apq3, rms_skew, low_high_ratio_db,
            spectral_tilt_slope, subband_100_300_ratio, harm_p25, harm_p75,
            f0_p10_st, f0_p90_st, f0_declination, f0_micro_var,
            float(math.log10(max(raw_act_21, 1e-5))), float(mfcc_stds[1]), float(mfcc_means[2]),
        ],
        dtype=np.float64,
    )
    feat = np.nan_to_num(np.concatenate([vec_177, vec_21]), nan=0.0, posinf=0.0, neginf=0.0)
    qc["f0_mean_hz"] = round(f0_mean, 2)
    qc["f0_cv"] = round(f0_cv, 4)
    qc["pause_ratio"] = round(pause_ratio, 4)
    return feat, qc


# ---------------------------------------------------------------------------
# Calibration & Session-Isolated Temporal Smoothing
# ---------------------------------------------------------------------------
def apply_temperature_single(probs_1d: np.ndarray, temperature: float) -> np.ndarray:
    t = max(float(temperature), 0.10)
    lp = np.log(np.clip(np.asarray(probs_1d, dtype=np.float64), 1e-7, 1.0)) / t
    lp -= float(np.max(lp))
    ep = np.exp(lp)
    return ep / max(float(np.sum(ep)), 1e-12)


@dataclass
class _SessionState:
    ema_probs: Optional[np.ndarray] = None
    active_label: Optional[str] = None
    updates: int = 0


class SessionTemporalSmoother:
    """
    Resident/session-isolated EMA + label-hysteresis temporal smoother.
    - Guarantees zero cross-session bleed.
    - Immediately resets state upon no-speech/silence so stale emotions never persist.
    - Reports BOTH raw single-utterance prediction and smoothed prediction so smoothing
      never masks systematic classification errors.
    """

    def __init__(self, alpha: float = 0.60, hysteresis_margin: float = 0.05) -> None:
        self.alpha = float(np.clip(alpha, 0.10, 1.0))
        self.hysteresis_margin = max(float(hysteresis_margin), 0.0)
        self._lock = threading.Lock()
        self._sessions: Dict[str, _SessionState] = {}

    def reset_session(self, session_id: str) -> None:
        with self._lock:
            self._sessions.pop(session_id, None)

    def update(
        self,
        *,
        session_id: str,
        calibrated_probs: np.ndarray,
        is_usable_speech: bool,
    ) -> Dict[str, Any]:
        with self._lock:
            if not is_usable_speech:
                self._sessions.pop(session_id, None)
                return {
                    "smoothed_probs": None,
                    "smoothed_label": "NO_SPEECH",
                    "state_reset": True,
                    "smoother_changed_label": False,
                }

            st = self._sessions.get(session_id)
            if st is None or st.ema_probs is None:
                ema = calibrated_probs.copy()
                top_idx = int(np.argmax(ema))
                lbl = CLASSES_5[top_idx]
                self._sessions[session_id] = _SessionState(ema_probs=ema, active_label=lbl, updates=1)
                return {
                    "smoothed_probs": ema,
                    "smoothed_label": lbl,
                    "state_reset": False,
                    "smoother_changed_label": False,
                }

            ema = self.alpha * calibrated_probs + (1.0 - self.alpha) * st.ema_probs
            ema = ema / max(float(np.sum(ema)), 1e-12)
            raw_top_idx = int(np.argmax(calibrated_probs))
            ema_top_idx = int(np.argmax(ema))
            cand_label = CLASSES_5[ema_top_idx]

            prev_label = st.active_label or cand_label
            if cand_label != prev_label:
                prev_idx = CLASSES_5.index(prev_label)
                if float(ema[ema_top_idx] - ema[prev_idx]) >= self.hysteresis_margin:
                    chosen_label = cand_label
                else:
                    chosen_label = prev_label
            else:
                chosen_label = cand_label

            st.ema_probs = ema
            st.active_label = chosen_label
            st.updates += 1
            return {
                "smoothed_probs": ema,
                "smoothed_label": chosen_label,
                "state_reset": False,
                "smoother_changed_label": chosen_label != CLASSES_5[raw_top_idx],
            }


# ---------------------------------------------------------------------------
# Fast Experimental Voice Emotion Engine (M3 ONNX INT8 & M1 Lightweight)
# ---------------------------------------------------------------------------
@dataclass
class EngineConfig:
    mode: str = "m3_onnx_int8"  # "m3_onnx_int8" | "m1_fast_acoustic"
    ort_intra_threads: int = 6
    use_cached_opt_onnx: bool = True
    concurrent_feature_extraction: bool = True
    temperature_override: Optional[float] = None
    confidence_gating_enabled: bool = True
    min_confidence: float = 0.50
    min_margin: float = 0.12
    temporal_smoothing_enabled: bool = False
    ema_alpha: float = 0.60
    hysteresis_margin: float = 0.05


class FastVoiceEmotionEngine:
    """
    Reusable, low-latency, memory-efficient experimental voice emotion engine.
    Instantiate ONCE at service startup; reuse across all microphone recordings.
    """

    def __init__(
        self,
        config: Optional[EngineConfig] = None,
        *,
        m3_onnx_path: Path = DEFAULT_M3_ONNX_PATH,
        m3_opt_onnx_path: Path = DEFAULT_M3_OPT_ONNX_PATH,
        m3_head_path: Path = DEFAULT_M3_HEAD_PATH,
        m1_model_path: Path = DEFAULT_M1_MODEL_PATH,
    ) -> None:
        self.config = config or EngineConfig()
        if self.config.mode not in ("m3_onnx_int8", "m1_fast_acoustic"):
            raise ValueError(f"Unsupported engine mode: {self.config.mode!r}")

        self._ort_session = None
        self._head_model = None
        self._temperature = 1.0
        self._classes: Tuple[str, ...] = CLASSES_5
        self._executor: Optional[ThreadPoolExecutor] = None
        self.smoother = SessionTemporalSmoother(
            alpha=self.config.ema_alpha,
            hysteresis_margin=self.config.hysteresis_margin,
        )

        t0 = time.perf_counter()
        if self.config.mode == "m3_onnx_int8":
            import onnxruntime as ort

            so = ort.SessionOptions()
            so.intra_op_num_threads = int(self.config.ort_intra_threads)
            so.inter_op_num_threads = 1
            so.execution_mode = ort.ExecutionMode.ORT_SEQUENTIAL
            so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
            so.enable_mem_pattern = True
            so.enable_cpu_mem_arena = True

            load_target = Path(m3_onnx_path)
            if self.config.use_cached_opt_onnx:
                opt_path = Path(m3_opt_onnx_path)
                opt_path.parent.mkdir(parents=True, exist_ok=True)
                if opt_path.is_file() and opt_path.stat().st_size > 1_000_000:
                    load_target = opt_path
                    so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_DISABLE_ALL
                else:
                    so.optimized_model_filepath = str(opt_path)

            self._ort_session = ort.InferenceSession(
                str(load_target),
                sess_options=so,
                providers=["CPUExecutionProvider"],
            )
            ck = joblib.load(m3_head_path)
            self._head_model = ck["model"]
            self._temperature = (
                float(self.config.temperature_override)
                if self.config.temperature_override is not None
                else float(ck.get("temperature", 1.0))
            )
            self._classes = tuple(ck.get("classes", CLASSES_5))
            self._artifact_size_mb = round(
                (Path(m3_onnx_path).stat().st_size + Path(m3_head_path).stat().st_size) / 1048576.0, 2
            )
            if self.config.concurrent_feature_extraction:
                self._executor = ThreadPoolExecutor(max_workers=1, thread_name_prefix="v39_f198")
        else:
            ck = joblib.load(m1_model_path)
            self._head_model = ck["model"]
            self._temperature = (
                float(self.config.temperature_override)
                if self.config.temperature_override is not None
                else float(ck.get("temperature", 1.0))
            )
            self._classes = tuple(ck.get("classes", CLASSES_5))
            self._artifact_size_mb = round(Path(m1_model_path).stat().st_size / 1048576.0, 2)

        self.cold_init_ms = round((time.perf_counter() - t0) * 1000.0, 2)

    def close(self) -> None:
        if self._executor is not None:
            self._executor.shutdown(wait=False)
            self._executor = None

    def warmup(self, duration_sec: float = 2.0) -> float:
        """Runs one synthetic warmup pass to initialize ONNX memory arenas and BLAS caches."""
        t0 = time.perf_counter()
        rng = np.random.default_rng(0)
        t = np.arange(int(_SR_TARGET * duration_sec), dtype=np.float64) / float(_SR_TARGET)
        synth = 0.05 * np.sin(2.0 * np.pi * 180.0 * t) + 0.005 * rng.normal(size=t.size)
        self.predict_waveform(synth, _SR_TARGET, session_id=None)
        return round((time.perf_counter() - t0) * 1000.0, 2)

    def _run_m3_onnx(self, y16: np.ndarray) -> np.ndarray:
        assert self._ort_session is not None
        # Exact `0.0` parity with `superb/wav2vec2-base-superb-er` (`do_normalize=False`)
        inp = y16.astype(np.float32, copy=False)[None, :]
        h_last = self._ort_session.run(["last_hidden_state"], {"input_values": inp})[0][0]
        return np.concatenate([h_last.mean(axis=0), h_last.std(axis=0)]).astype(np.float32)

    def predict_wav_bytes(
        self,
        wav_bytes: bytes,
        *,
        session_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        t_dec0 = time.perf_counter()
        samples, sr = decode_wav_bytes_fast(wav_bytes)
        decode_ms = (time.perf_counter() - t_dec0) * 1000.0
        res = self.predict_waveform(samples, sr, session_id=session_id)
        res["timing_ms"]["decode_ms"] = round(decode_ms, 3)
        res["timing_ms"]["total_ai_processing_ms"] = round(
            decode_ms + res["timing_ms"]["pipeline_processing_ms"], 3
        )
        return res

    def predict_pcm16_bytes(
        self,
        pcm16_bytes: bytes,
        *,
        sample_rate: int = 16000,
        session_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        t_dec0 = time.perf_counter()
        samples, sr = decode_pcm16_bytes_fast(pcm16_bytes, sample_rate=sample_rate)
        decode_ms = (time.perf_counter() - t_dec0) * 1000.0
        res = self.predict_waveform(samples, sr, session_id=session_id)
        res["timing_ms"]["decode_ms"] = round(decode_ms, 3)
        res["timing_ms"]["total_ai_processing_ms"] = round(
            decode_ms + res["timing_ms"]["pipeline_processing_ms"], 3
        )
        return res

    def predict_waveform(
        self,
        samples: np.ndarray,
        sample_rate: int = 16000,
        *,
        session_id: Optional[str] = None,
    ) -> Dict[str, Any]:
        t_start = time.perf_counter()

        # 1. Reference audio preparation (DC removal only; NO gain matching, NO 65Hz HPF)
        t_prep0 = time.perf_counter()
        y16, prep_meta = prepare_reference_16k_audio(samples, sample_rate)
        prep_ms = (time.perf_counter() - t_prep0) * 1000.0

        # Early fast reject on empty/too-short audio before touching ONNX
        if y16.size < _WIN_LEN or prep_meta["duration_sec"] < 0.45:
            if session_id and self.config.temporal_smoothing_enabled:
                self.smoother.reset_session(session_id)
            total_ms = (time.perf_counter() - t_start) * 1000.0
            return self._build_unusable_result(
                status="insufficient_audio",
                reason="audio_too_short",
                qc={**prep_meta, "usable_audio": False, "reject_reason": "audio_too_short"},
                prep_ms=prep_ms,
                total_ms=total_ms,
            )

        # 2. Inference + 198D feature extraction
        t_inf0 = time.perf_counter()
        onnx_ms = 0.0
        f198_ms = 0.0

        if self.config.mode == "m3_onnx_int8":
            if self._executor is not None:
                fut_f198 = self._executor.submit(extract_features_198_and_qc, y16, prep_meta)
                t_o0 = time.perf_counter()
                w_emb = self._run_m3_onnx(y16)
                onnx_ms = (time.perf_counter() - t_o0) * 1000.0
                f198, qc = fut_f198.result()
                f198_ms = 0.0  # overlapped inside ONNX wall clock
            else:
                t_f0 = time.perf_counter()
                f198, qc = extract_features_198_and_qc(y16, prep_meta)
                f198_ms = (time.perf_counter() - t_f0) * 1000.0
                if f198 is None:
                    w_emb = None
                else:
                    t_o0 = time.perf_counter()
                    w_emb = self._run_m3_onnx(y16)
                    onnx_ms = (time.perf_counter() - t_o0) * 1000.0
        else:
            t_f0 = time.perf_counter()
            f198, qc = extract_features_198_and_qc(y16, prep_meta)
            f198_ms = (time.perf_counter() - t_f0) * 1000.0
            w_emb = None

        if f198 is None or not qc.get("usable_audio", False):
            if session_id and self.config.temporal_smoothing_enabled:
                self.smoother.reset_session(session_id)
            total_ms = (time.perf_counter() - t_start) * 1000.0
            return self._build_unusable_result(
                status="no_speech",
                reason=str(qc.get("reject_reason") or "no_speech_detected"),
                qc=qc,
                prep_ms=prep_ms,
                total_ms=total_ms,
            )

        # 3. Classifier head + validation-calibrated temperature scaling
        t_h0 = time.perf_counter()
        assert self._head_model is not None
        if self.config.mode == "m3_onnx_int8":
            assert w_emb is not None
            x_in = np.hstack([f198.astype(np.float32), w_emb]).reshape(1, -1)
        else:
            x_in = f198.reshape(1, -1)
        raw_probs = np.asarray(self._head_model.predict_proba(x_in)[0], dtype=np.float64)
        cal_probs = apply_temperature_single(raw_probs, self._temperature)
        head_ms = (time.perf_counter() - t_h0) * 1000.0

        # 4. Confidence & margin uncertainty gating (NEVER invent emotion when uncertain)
        order = np.argsort(cal_probs)[::-1]
        top1_idx, top2_idx = int(order[0]), int(order[1])
        top1_prob = float(cal_probs[top1_idx])
        top2_prob = float(cal_probs[top2_idx])
        margin = top1_prob - top2_prob
        raw_top_label = self._classes[top1_idx]

        # Optional per-session temporal smoothing (keeps raw prediction fully visible)
        smoothing_info: Optional[Dict[str, Any]] = None
        decision_probs = cal_probs
        decision_label = raw_top_label
        if self.config.temporal_smoothing_enabled and session_id:
            sm = self.smoother.update(
                session_id=session_id,
                calibrated_probs=cal_probs,
                is_usable_speech=True,
            )
            decision_probs = sm["smoothed_probs"]
            decision_label = sm["smoothed_label"]
            sm_order = np.argsort(decision_probs)[::-1]
            top1_prob = float(decision_probs[int(sm_order[0])])
            margin = float(decision_probs[int(sm_order[0])] - decision_probs[int(sm_order[1])])
            smoothing_info = {
                "enabled": True,
                "session_id": session_id,
                "raw_utterance_label": raw_top_label,
                "smoothed_label": decision_label,
                "smoother_changed_label": bool(sm["smoother_changed_label"]),
            }

        uncertain_reason: Optional[str] = None
        if self.config.confidence_gating_enabled:
            if top1_prob < self.config.min_confidence:
                uncertain_reason = f"confidence_below_threshold ({top1_prob:.3f} < {self.config.min_confidence:.2f})"
            elif margin < self.config.min_margin:
                uncertain_reason = f"top2_margin_below_threshold ({margin:.3f} < {self.config.min_margin:.2f})"

        if uncertain_reason is not None:
            final_label = "UNCERTAIN"
            status = "low_confidence_uncertain"
            is_reliable = False
        else:
            final_label = decision_label
            status = "ok"
            is_reliable = True

        total_ms = (time.perf_counter() - t_start) * 1000.0
        probs_dict = {self._classes[i]: round(float(decision_probs[i]), 4) for i in range(len(self._classes))}

        return {
            "engine_version": "carevora_v3_9_experimental",
            "model_mode": self.config.mode,
            "status": status,
            "usable_audio": True,
            "is_reliable": is_reliable,
            "predicted_label": final_label,
            "raw_top_candidate": raw_top_label,
            "confidence": round(top1_prob, 4),
            "top2_margin": round(margin, 4),
            "uncertainty_reason": uncertain_reason,
            "probabilities": probs_dict,
            "raw_probabilities": {self._classes[i]: round(float(raw_probs[i]), 4) for i in range(len(self._classes))},
            "calibration_temperature": round(self._temperature, 4),
            "audio_qc": qc,
            "temporal_smoothing": smoothing_info,
            "timing_ms": {
                "decode_ms": 0.0,
                "preprocess_ms": round(prep_ms, 3),
                "onnx_ms": round(onnx_ms, 3),
                "f198_sequential_ms": round(f198_ms, 3),
                "head_and_calibration_ms": round(head_ms, 3),
                "pipeline_processing_ms": round(total_ms, 3),
                "total_ai_processing_ms": round(total_ms, 3),
                "audio_recording_duration_ms": round(prep_meta["duration_sec"] * 1000.0, 1),
            },
            "artifact_size_mb": self._artifact_size_mb,
            "scientific_boundary": (
                "Experimental 5-class voice emotion engine trained on RAVDESS acted English speech; "
                "NOT validated for genuine Sinhala elderly speech and NOT a clinical diagnostic tool."
            ),
        }

    def _build_unusable_result(
        self,
        *,
        status: str,
        reason: str,
        qc: Dict[str, Any],
        prep_ms: float,
        total_ms: float,
    ) -> Dict[str, Any]:
        return {
            "engine_version": "carevora_v3_9_experimental",
            "model_mode": self.config.mode,
            "status": status,
            "usable_audio": False,
            "is_reliable": False,
            "predicted_label": "NO_SPEECH" if status == "no_speech" else "INSUFFICIENT",
            "raw_top_candidate": None,
            "confidence": 0.0,
            "top2_margin": 0.0,
            "uncertainty_reason": reason,
            "probabilities": {"UNCERTAIN": 1.0},
            "raw_probabilities": {},
            "calibration_temperature": round(self._temperature, 4),
            "audio_qc": qc,
            "temporal_smoothing": None,
            "timing_ms": {
                "decode_ms": 0.0,
                "preprocess_ms": round(prep_ms, 3),
                "onnx_ms": 0.0,
                "f198_sequential_ms": 0.0,
                "head_and_calibration_ms": 0.0,
                "pipeline_processing_ms": round(total_ms, 3),
                "total_ai_processing_ms": round(total_ms, 3),
                "audio_recording_duration_ms": round(qc.get("duration_sec", 0.0) * 1000.0, 1),
            },
            "artifact_size_mb": self._artifact_size_mb,
            "scientific_boundary": (
                "Experimental 5-class voice emotion engine trained on RAVDESS acted English speech; "
                "NOT validated for genuine Sinhala elderly speech and NOT a clinical diagnostic tool."
            ),
        }


# ---------------------------------------------------------------------------
# Backward-Compatible Production API Contract Adapter Proposal (Unconnected)
# ---------------------------------------------------------------------------
_API_PROFILE_META: Dict[str, Dict[str, Any]] = {
    "HAP": {"label": "Warm / Cheerful Vocal Affect", "wellness_score": 82.0, "valence": 0.85},
    "NEU": {"label": "Calm / Neutral Vocal Affect", "wellness_score": 74.0, "valence": 0.60},
    "SAD": {"label": "Low-Energy / Sad Vocal Affect", "wellness_score": 42.0, "valence": 0.25},
    "FEA": {"label": "Anxious / Fearful Vocal Affect", "wellness_score": 38.0, "valence": 0.22},
    "ANG": {"label": "Tense / Angry Vocal Affect", "wellness_score": 35.0, "valence": 0.20},
    "UNCERTAIN": {"label": "Uncertain Vocal Affect (Low Confidence)", "wellness_score": 50.0, "valence": 0.50},
    "NO_SPEECH": {"label": "No Clear Speech Detected", "wellness_score": 0.0, "valence": 0.50},
    "INSUFFICIENT": {"label": "Insufficient Audio", "wellness_score": 0.0, "valence": 0.50},
}


def adapt_to_carevora_api_contract(v39_result: Dict[str, Any]) -> Dict[str, Any]:
    """
    Non-destructive proposal adapter mapping `FastVoiceEmotionEngine` output to CAREVORA's
    existing `/api/ml/analyze-audio` JSON contract (`audio_analyzer.py:L1421-1536`).
    NOT wired to production. Preserves all legacy Flutter client keys cleanly.
    """
    code = str(v39_result.get("predicted_label", "UNCERTAIN"))
    meta = _API_PROFILE_META.get(code, _API_PROFILE_META["UNCERTAIN"])
    qc = v39_result.get("audio_qc", {})
    status = str(v39_result.get("status", "low_confidence_uncertain"))
    api_status = (
        "ok"
        if status == "ok"
        else ("low_confidence" if status == "low_confidence_uncertain" else status)
    )
    return {
        "modality": "Vocal Acoustic Analysis",
        "method": f"Experimental CAREVORA V3.9 ({v39_result['model_mode']}) Calibrated 5-Class Engine",
        "grounding_dataset": "RAVDESS Audio-Only Speech Actors 01-24 (English Acted Speech — Not Sinhala-Validated)",
        "data_source": "Live Microphone Waveform (16 kHz Mono Reference)",
        "status": api_status,
        "usable_audio": bool(v39_result.get("usable_audio", False)),
        "is_reliable": bool(v39_result.get("is_reliable", False)),
        "acoustic_profile": code,
        "profile_label": meta["label"],
        "vocal_wellness_score": meta["wellness_score"] if v39_result.get("usable_audio") else 0.0,
        "confidence": round(float(v39_result.get("confidence", 0.0)), 2),
        "probabilities": v39_result.get("probabilities", {"UNCERTAIN": 1.0}),
        "metrics": {
            "pitch_modulation": round(float(qc.get("f0_cv", 0.0)), 3),
            "cadence_stability": round(max(0.0, 1.0 - float(qc.get("pause_ratio", 0.0))), 3),
            "valence_estimate": meta["valence"],
        },
        "acoustic_features": qc,
        "model_evaluation": {
            "model_available": True,
            "used_sinhala_hybrid_model": False,
            "used_ravdess_model": True,
            "used_synthetic_pca_model": False,
            "pipeline_version": "v3_9_experimental_staged",
            "sinhala_model_quarantined": True,
            "active_speech_model": v39_result["model_mode"],
            "model_name": f"CAREVORA V3.9 {v39_result['model_mode']} (Calibrated 5-Class)",
            "trained_classes": list(CLASSES_5),
            "calibration_temperature": v39_result.get("calibration_temperature"),
            "top2_margin": v39_result.get("top2_margin"),
            "uncertainty_reason": v39_result.get("uncertainty_reason"),
            "ai_processing_ms": v39_result.get("timing_ms", {}).get("total_ai_processing_ms"),
            "limitation_note": v39_result.get("scientific_boundary"),
        },
        "contributing_insight": (
            f"Uncertain vocal expression ({v39_result.get('uncertainty_reason')}); refusing to invent an emotion."
            if code == "UNCERTAIN"
            else f"Observed vocal expression: {meta['label']} (calibrated confidence {v39_result.get('confidence', 0.0):.2f})."
        ),
        "clinical_disclaimer": (
            "Supportive vocal acoustic observation only; trained on acted English RAVDESS speech "
            "(NOT validated for Sri Lankan Sinhala elderly speech) and NOT a clinical diagnosis."
        ),
    }
