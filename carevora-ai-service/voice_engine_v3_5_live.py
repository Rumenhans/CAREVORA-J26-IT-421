"""
CAREVORA V3.5 Live Microphone Voice Emotion & Speaker Verification Engine
=========================================================================
High-sensitivity, gain-normalized real-time voice emotion engine designed for
real laptop/mobile microphones in Sinhala and English:

  1. 65 Hz high-pass rumble removal + adaptive noise-floor VAD (admits quiet
     and far-field speech down to RMS 0.00035 while rejecting silence/white noise).
  2. Active-speech island trimming on long sessions (>4.5s, e.g., 1-2 minute
     recordings) so pauses never dilute embeddings or slow down CPU inference.
  3. Studio Active-RMS Gain Matching (target ~0.038 RMS, up to 60x boost) so
     quiet laptop mics match Wav2Vec2 (`do_normalize=False`) & 198-dim prosody
     training distributions.
  4. M3 6-Layer Wav2Vec2 INT8 ONNX (`m3_w2v_6l_int8.onnx`) + 198-Dim Prosody
     Soft-Voting Ensemble (`m3_head_6l.joblib` / `rir_models_v3_5.joblib` with
     blind reverberation tail detection & spectral dereverberation), falling back
     cleanly to M1 198-Dim Fast Acoustic (`m1_fast_5c.joblib`) if ONNX Runtime is
     absent.
  5. Full 6-class calibration (`HAP` Happy, `SAD` Sad, `ANG` Angry, `NEU` Calm,
     `FEA` Fear, `DIS` Confused) combining deep acoustic representations,
     prosodic disambiguation, and bilingual Sinhala/Singlish/English transcript
     soft-fusion.
  6. Emotion-tolerant Elder Speaker Lock (`enroll_speaker_v3_5_live` and
     `verify_speaker_v3_5_live`) that tolerates sad whispers, angry projection,
     laughter, and fearful pitch shifts from the enrolled speaker while blocking
     distinct background speakers.

All 16 protected model artifacts remain strictly read-only.
"""

from __future__ import annotations

import math
import os
import re
import threading
import warnings
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import joblib
import numpy as np
from scipy.fft import dct
from scipy.signal import butter, resample_poly, sosfilt

import vocal_feature_extractor as vfe

warnings.filterwarnings("ignore", category=UserWarning)

_AI_DIR = Path(__file__).resolve().parent
_M3_ONNX_PATH = _AI_DIR / "experimental_phase_v3_5" / "artifacts" / "m3_w2v_6l_int8.onnx"
_M3_HEAD_PATH = _AI_DIR / "experimental_phase_v3_4" / "artifacts" / "m3_head_6l.joblib"
_M1_FAST_PATH = _AI_DIR / "experimental_phase_v3_4" / "artifacts" / "m1_fast_5c.joblib"
_RIR_BUNDLE_PATH = _AI_DIR / "experimental_phase_v3_5" / "cache" / "rir_models_v3_5.joblib"
_RAVDESS_6C_PATH = _AI_DIR / "models" / "carevora_vocal_ravdess_model.joblib"

CLASSES_5 = ["ANG", "FEA", "HAP", "NEU", "SAD"]
CLASSES_6 = ["ANG", "DIS", "FEA", "HAP", "NEU", "SAD"]

ACOUSTIC_PROFILES_6 = {
    "HAP": {"valence": 0.90, "label": "Happy"},
    "NEU": {"valence": 0.72, "label": "Calm"},
    "SAD": {"valence": 0.30, "label": "Sad"},
    "FEA": {"valence": 0.40, "label": "Fear"},
    "ANG": {"valence": 0.25, "label": "Angry"},
    "DIS": {"valence": 0.36, "label": "Confused"},
    "INSUFFICIENT": {"valence": 0.50, "label": "Insufficient Audio"},
}

_MODEL_LOCK = threading.Lock()
_ORT_SESSION = None
_ORT_UNAVAILABLE = False
_M3_HEAD = None
_M1_HEAD = None
_RIR_BUNDLE = None
_RAV_6C = None

_HP_SOS_16K = butter(2, 65.0, btype="highpass", fs=16000, output="sos")
_HANN_512 = np.hanning(512).astype(np.float64)
_FREQS_512 = np.fft.rfftfreq(512, d=1.0 / 16000.0)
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
_MEL_FB_16K = vfe._get_mel_filterbank(16000, 512, 40)


def _ensure_models_loaded() -> None:
    global _ORT_SESSION, _ORT_UNAVAILABLE, _M3_HEAD, _M1_HEAD, _RIR_BUNDLE, _RAV_6C
    with _MODEL_LOCK:
        if _M3_HEAD is None and _M3_HEAD_PATH.is_file():
            try:
                _M3_HEAD = joblib.load(_M3_HEAD_PATH)
            except Exception:
                _M3_HEAD = None
        if _M1_HEAD is None and _M1_FAST_PATH.is_file():
            try:
                _M1_HEAD = joblib.load(_M1_FAST_PATH)
            except Exception:
                _M1_HEAD = None
        if _RIR_BUNDLE is None and _RIR_BUNDLE_PATH.is_file():
            try:
                _RIR_BUNDLE = joblib.load(_RIR_BUNDLE_PATH)
            except Exception:
                _RIR_BUNDLE = None
        if _RAV_6C is None and _RAVDESS_6C_PATH.is_file():
            try:
                _RAV_6C = joblib.load(_RAVDESS_6C_PATH)
            except Exception:
                _RAV_6C = None
        if _ORT_SESSION is None and not _ORT_UNAVAILABLE and _M3_ONNX_PATH.is_file():
            try:
                import onnxruntime as ort

                so = ort.SessionOptions()
                so.intra_op_num_threads = min(4, max(1, (os.cpu_count() or 4) // 2))
                so.inter_op_num_threads = 1
                so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_ENABLE_ALL
                _ORT_SESSION = ort.InferenceSession(
                    str(_M3_ONNX_PATH),
                    sess_options=so,
                    providers=["CPUExecutionProvider"],
                )
            except Exception:
                _ORT_UNAVAILABLE = True
                _ORT_SESSION = None


def _temp_scale_probs(probs: np.ndarray, temperature: float) -> np.ndarray:
    t = max(float(temperature), 0.15)
    log_p = np.log(np.clip(np.asarray(probs, dtype=np.float64), 1e-7, 1.0)) / t
    log_p -= np.max(log_p)
    exp_p = np.exp(log_p)
    return exp_p / max(float(np.sum(exp_p)), 1e-12)


def _preprocess_16k_clean(samples: np.ndarray, sample_rate: int) -> np.ndarray:
    if samples is None or len(samples) == 0 or sample_rate <= 0:
        return np.zeros(0, dtype=np.float64)
    y = np.asarray(samples, dtype=np.float64)
    y = np.nan_to_num(y, nan=0.0, posinf=1.0, neginf=-1.0)
    y = y - float(np.mean(y))
    if int(sample_rate) != 16000:
        g = math.gcd(16000, int(sample_rate))
        y = resample_poly(y, 16000 // g, int(sample_rate) // g).astype(np.float64)
    if len(y) >= 256:
        y = sosfilt(_HP_SOS_16K, y).astype(np.float64)
    return np.clip(y, -1.0, 1.0)


def _adaptive_vad_and_trim(y_16k: np.ndarray) -> Tuple[np.ndarray, Dict[str, Any], bool, str]:
    """
    Runs noise-adaptive VAD on 16 kHz audio, extracts signal quality metrics,
    and trims away long dead-air regions on multi-second recordings while
    preserving natural inter-word pauses for prosody features.
    """
    sr = 16000
    win_len = 512
    hop_len = 256
    hop_sec = hop_len / float(sr)

    if len(y_16k) < win_len:
        return y_16k, {"usable_audio": False, "has_non_zero_signal": False, "voiced_duration_sec": 0.0}, False, "too_short"

    n_frames = 1 + (len(y_16k) - win_len) // hop_len
    frames = np.lib.stride_tricks.sliding_window_view(y_16k, win_len)[::hop_len][:n_frames]
    rms_arr = np.sqrt(np.mean(frames * frames, axis=1))
    total_dur = len(y_16k) / float(sr)

    if not bool(np.any(rms_arr > 0.00018)):
        return (
            y_16k,
            {
                "duration_sec": round(total_dur, 3),
                "voiced_duration_sec": 0.0,
                "voiced_ratio": 0.0,
                "pause_ratio": 1.0,
                "rms_mean": 0.0,
                "noise_floor_rms": 0.0002,
                "snr_ratio": 0.0,
                "usable_audio": False,
                "has_non_zero_signal": False,
            },
            False,
            "digital_silence",
        )

    spec = np.fft.rfft(frames * _HANN_512[None, :], n=512, axis=1)
    pow_spec = (np.abs(spec) ** 2) + 1e-12
    bpow = pow_spec[:, _BAND_MASK]
    bmag = np.sqrt(bpow)
    centroid_arr = np.sum(_BAND_FREQS[None, :] * bmag, axis=1) / np.maximum(np.sum(bmag, axis=1), 1e-12)
    flatness_arr = np.clip(
        np.exp(np.mean(np.log(bpow), axis=1)) / np.maximum(np.mean(bpow, axis=1), 1e-12),
        0.0,
        1.0,
    )
    high_ratio_arr = np.clip(
        np.sum(pow_spec[:, _HIGH_MASK], axis=1) / np.maximum(np.sum(bpow, axis=1), 1e-12),
        0.0,
        1.0,
    )

    signs = frames >= 0.0
    zcr_arr = np.sum(signs[:, 1:] != signs[:, :-1], axis=1) / float(win_len - 1)

    f_centered = frames - np.mean(frames, axis=1, keepdims=True)
    fft_ac = np.fft.rfft(f_centered, n=1024, axis=1)
    ac = np.fft.irfft(fft_ac * np.conj(fft_ac), n=1024, axis=1)
    ac0 = np.maximum(ac[:, 0], 1e-12)
    lags = np.arange(sr // 420, sr // 75 + 1)
    norm_ac = ac[:, lags] / ac0[:, None]
    best_rel = np.argmax(norm_ac, axis=1)
    harm_arr = np.clip(norm_ac[np.arange(n_frames), best_rel], 0.0, 1.0)
    f0_arr = sr / lags[best_rel].astype(np.float64)

    quiet_candidates = rms_arr[(rms_arr > 0.00008) & ((flatness_arr > 0.56) | (rms_arr <= np.percentile(rms_arr, 25)))]
    if len(quiet_candidates) > 0:
        est_floor = max(0.00015, float(np.percentile(quiet_candidates, 25)))
    else:
        est_floor = max(0.00015, float(np.percentile(rms_arr, 10)) * 0.45)

    peak_p95 = float(np.percentile(rms_arr, 95))
    active_thresh = max(0.00032, est_floor * 1.85, peak_p95 * 0.07)
    voiced_mask = (rms_arr >= active_thresh) & ((harm_arr >= 0.22) | (flatness_arr <= 0.60))
    v_idx = np.where(voiced_mask)[0]

    if len(v_idx) == 0:
        return (
            y_16k,
            {
                "duration_sec": round(total_dur, 3),
                "voiced_duration_sec": 0.0,
                "voiced_ratio": 0.0,
                "pause_ratio": 1.0,
                "rms_mean": round(float(np.median(rms_arr)), 5),
                "noise_floor_rms": round(est_floor, 5),
                "snr_ratio": round(float(np.max(rms_arr)) / est_floor, 2),
                "harmonicity_mean": round(float(np.mean(harm_arr)), 3),
                "spectral_flatness_mean": round(float(np.mean(flatness_arr)), 3),
                "usable_audio": False,
                "has_non_zero_signal": True,
            },
            False,
            "no_voiced_speech",
        )

    voiced_dur = len(v_idx) * hop_sec
    v_rms = rms_arr[v_idx]
    rms_mean = float(np.mean(v_rms))
    rms_cv = float(np.std(v_rms) / max(rms_mean, 1e-8))
    snr_val = rms_mean / max(est_floor, 1e-8)
    harm_mean = float(np.mean(harm_arr[v_idx]))
    flat_mean = float(np.mean(flatness_arr[v_idx]))
    zcr_mean = float(np.mean(zcr_arr[v_idx]))
    zcr_std = float(np.std(zcr_arr[v_idx]))
    centroid_mean = float(np.mean(centroid_arr[v_idx]))
    high_ratio_mean = float(np.mean(high_ratio_arr[v_idx]))

    vf0_idx = v_idx[harm_arr[v_idx] >= 0.25]
    if len(vf0_idx) > 0:
        vf0 = f0_arr[vf0_idx]
        vts = vf0_idx.astype(np.float64) * hop_sec
        f0_mean = float(np.mean(vf0))
        f0_std = float(np.std(vf0))
        f0_cv = float(f0_std / max(f0_mean, 1.0))
        if len(vf0) >= 2:
            jumps = np.abs(np.diff(vf0)) / max(f0_mean, 1.0)
            valid_j = jumps[jumps < 0.45]
            f0_jitter = float(np.percentile(valid_j, 70)) if len(valid_j) > 0 else 0.0
            tm = float(np.mean(vts))
            den = float(np.sum((vts - tm) ** 2))
            f0_slope = float(np.sum((vts - tm) * (vf0 - f0_mean)) / den) if den > 1e-6 else 0.0
        else:
            f0_jitter = f0_slope = 0.0
    else:
        f0_mean = f0_std = f0_cv = f0_jitter = f0_slope = 0.0

    # Trim long recordings (>4.5s) to active voiced islands (+160ms padding) up to latest 9.5s
    y_trimmed = y_16k
    if total_dur > 4.5 and len(v_idx) >= 6:
        pad_frames = 10  # 160 ms context around voiced speech so pauses/prosody stay natural
        keep_mask = np.zeros(n_frames, dtype=bool)
        for vi in v_idx:
            keep_mask[max(0, vi - pad_frames) : min(n_frames, vi + pad_frames + 1)] = True
        chunks: List[np.ndarray] = []
        in_seg = False
        seg_start = 0
        for fi in range(n_frames):
            if keep_mask[fi] and not in_seg:
                in_seg = True
                seg_start = fi * hop_len
            elif not keep_mask[fi] and in_seg:
                in_seg = False
                seg_end = min(len(y_16k), fi * hop_len + win_len)
                chunks.append(y_16k[seg_start:seg_end])
        if in_seg:
            chunks.append(y_16k[seg_start:])
        if chunks:
            joined = np.concatenate(chunks)
            max_keep = int(9.5 * sr)
            if len(joined) > max_keep:
                joined = joined[-max_keep:]
            if len(joined) >= int(0.6 * sr):
                y_trimmed = joined

    active_dur_ref = max(len(y_trimmed) / float(sr), voiced_dur, 0.3)
    voiced_ratio = float(np.clip(voiced_dur / active_dur_ref, 0.0, 1.0))
    pause_ratio = float(np.clip(1.0 - voiced_ratio, 0.0, 1.0))

    peak_v = float(np.max(v_rms))
    b_on = max(active_thresh, peak_v * 0.38)
    b_off = max(active_thresh * 0.70, peak_v * 0.22)
    burst_count = 0
    in_b = False
    st_i = 0
    b_durs: List[float] = []
    for i in range(n_frames):
        if not in_b and voiced_mask[i] and rms_arr[i] >= b_on:
            in_b = True
            st_i = i
            burst_count += 1
        elif in_b and ((not voiced_mask[i]) or rms_arr[i] < b_off):
            in_b = False
            b_durs.append(max(hop_sec * 1000.0, (i - st_i) * hop_sec * 1000.0))
    if in_b:
        b_durs.append(max(hop_sec * 1000.0, (n_frames - st_i) * hop_sec * 1000.0))
    mean_burst_ms = float(np.mean(b_durs)) if b_durs else 0.0
    burst_rate = burst_count / active_dur_ref

    p10 = float(np.percentile(rms_arr, 10))
    p90 = float(np.percentile(rms_arr, 90))
    env_mod = float(np.clip((p90 - p10) / max(p90, 1e-8), 0.0, 1.0))

    gate_ok = True
    gate_reason = "ok"
    if rms_mean < 0.00030:
        gate_ok, gate_reason = False, "below_mic_floor"
    elif voiced_dur < 0.26:
        gate_ok, gate_reason = False, "brief_sound_under_260ms"
    elif snr_val < 1.95 and harm_mean < 0.34:
        gate_ok, gate_reason = False, "ambient_noise_low_snr"
    elif flat_mean > 0.65 or (harm_mean < 0.22 and flat_mean > 0.54):
        gate_ok, gate_reason = False, "broadband_non_vocal_noise"
    elif zcr_mean > 0.40:
        gate_ok, gate_reason = False, "high_frequency_static"
    elif burst_count <= 1 and voiced_ratio > 0.88 and rms_cv < 0.045 and f0_cv < 0.010 and env_mod < 0.12:
        gate_ok, gate_reason = False, "stationary_hum"

    summary = {
        "duration_sec": round(total_dur, 3),
        "analyzed_duration_sec": round(len(y_trimmed) / float(sr), 3),
        "voiced_duration_sec": round(voiced_dur, 3),
        "voiced_ratio": round(voiced_ratio, 3),
        "pause_ratio": round(pause_ratio, 3),
        "rms_mean": round(rms_mean, 5),
        "rms_cv": round(rms_cv, 3),
        "noise_floor_rms": round(est_floor, 5),
        "snr_ratio": round(snr_val, 2),
        "zcr_mean": round(zcr_mean, 4),
        "zcr_std": round(zcr_std, 5),
        "f0_mean_hz": round(f0_mean, 1),
        "f0_std_hz": round(f0_std, 1),
        "f0_cv": round(f0_cv, 4),
        "f0_jitter": round(f0_jitter, 4),
        "f0_slope_hz_per_sec": round(f0_slope, 2),
        "harmonicity_mean": round(harm_mean, 3),
        "spectral_centroid_mean_hz": round(centroid_mean, 1),
        "spectral_flatness_mean": round(flat_mean, 3),
        "high_freq_ratio_mean": round(high_ratio_mean, 3),
        "burst_count": int(burst_count),
        "burst_rate_hz": round(burst_rate, 2),
        "active_burst_rate_hz": round(burst_rate, 2),
        "mean_burst_duration_ms": round(mean_burst_ms, 1),
        "envelope_modulation": round(env_mod, 3),
        "usable_audio": bool(gate_ok),
        "has_non_zero_signal": True,
    }
    return y_trimmed, summary, gate_ok, gate_reason


def _gain_match_to_studio(y_16k: np.ndarray, target_active_rms: float = 0.038) -> np.ndarray:
    """
    Matches active speech RMS to RAVDESS studio amplitude (~0.038) so quiet
    laptop microphones (-40 dBFS) feed calibrated amplitudes into Wav2Vec2
    (`do_normalize=False`) and 198-dim prosody extractors.
    """
    if len(y_16k) < 256:
        return y_16k
    abs_y = np.abs(y_16k)
    thr = max(1e-4, float(np.percentile(abs_y, 62)))
    active = y_16k[abs_y >= thr]
    active_rms = float(np.sqrt(np.mean(active * active))) if len(active) > 0 else float(np.sqrt(np.mean(y_16k * y_16k)))
    gain = float(np.clip(target_active_rms / max(active_rms, 1e-5), 0.25, 65.0))
    # Soft tanh limiter above 0.85 prevents harsh clipping peaks on sudden plosives
    scaled = y_16k * gain
    over = np.abs(scaled) > 0.85
    if np.any(over):
        scaled[over] = np.sign(scaled[over]) * (0.85 + 0.14 * np.tanh((np.abs(scaled[over]) - 0.85) / 0.25))
    return np.clip(scaled, -1.0, 1.0)


def _reverb_tail_score(wave_16k: np.ndarray, sr: int = 16000) -> float:
    if len(wave_16k) < sr // 2:
        return 0.0
    hop = int(0.010 * sr)
    n_fr = len(wave_16k) // hop
    if n_fr < 12:
        return 0.0
    env = np.sqrt(np.mean(wave_16k[: n_fr * hop].reshape(n_fr, hop) ** 2, axis=1) + 1e-12)
    env_db = 20.0 * np.log10(env / max(float(np.max(env)), 1e-9) + 1e-6)
    dyn_range_db = float(np.percentile(env_db, 90) - np.percentile(env_db, 25))
    de = env - np.mean(env)
    denom = float(np.sum(de * de)) + 1e-12
    ac_tail = float(np.mean([np.sum(de[:-lag] * de[lag:]) / denom for lag in (6, 9, 12, 15) if len(de) > lag]))
    return float(ac_tail - 0.012 * max(dyn_range_db - 18.0, 0.0))


def _spectral_dereverb(samples_16k: np.ndarray, alpha_decay: float = 0.84, strength: float = 0.62) -> np.ndarray:
    n = len(samples_16k)
    if n < 512:
        return samples_16k
    n_fft = 512
    hop = 160
    n_frames = 1 + (n - n_fft) // hop
    if n_frames < 4:
        return samples_16k
    out = np.zeros(n, dtype=np.float64)
    norm_win = np.zeros(n, dtype=np.float64)
    late_pow = np.zeros(n_fft // 2 + 1, dtype=np.float64)
    for i in range(n_frames):
        st = i * hop
        frame = samples_16k[st : st + n_fft] * _HANN_512
        s_fft = np.fft.rfft(frame, n=n_fft)
        p_fft = np.abs(s_fft) ** 2
        gain = np.sqrt(np.maximum(1.0 - (strength * late_pow / (p_fft + 1e-12)), 0.05))
        out[st : st + n_fft] += np.fft.irfft(s_fft * gain, n=n_fft) * _HANN_512
        norm_win[st : st + n_fft] += _HANN_512 * _HANN_512
        late_pow = alpha_decay * late_pow + (1.0 - alpha_decay) * p_fft
    valid = norm_win > 1e-8
    out[valid] /= norm_win[valid]
    if not np.all(valid):
        out[~valid] = samples_16k[~valid]
    return np.clip(out, -1.0, 1.0)


def _estimate_f0_batch(frames: np.ndarray, sr: int = 16000) -> Tuple[np.ndarray, np.ndarray]:
    m_cnt, n = frames.shape
    f0_out = np.zeros(m_cnt, dtype=np.float64)
    harm_out = np.zeros(m_cnt, dtype=np.float64)
    if m_cnt == 0 or n < 64:
        return f0_out, harm_out
    centered = frames - np.mean(frames, axis=1, keepdims=True)
    rms = np.sqrt(np.mean(centered * centered, axis=1))
    valid_rms = rms > 0.0010
    if not np.any(valid_rms):
        return f0_out, harm_out
    min_lag = max(2, int(math.floor(sr / 420.0)))
    max_lag = min(n // 2, int(math.ceil(sr / 75.0)))
    sub = centered[valid_rms]
    fft_size = 1 << (2 * n - 1).bit_length()
    spec = np.fft.rfft(sub, n=fft_size, axis=1)
    acf = np.fft.irfft(spec * np.conj(spec), n=fft_size, axis=1)[:, :n]
    sq = sub * sub
    csum = np.concatenate([np.zeros((sub.shape[0], 1), dtype=np.float64), np.cumsum(sq, axis=1)], axis=1)
    lags = np.arange(min_lag, max_lag + 1)
    denom = np.sqrt(np.maximum(csum[:, n - lags] * (csum[:, n : n + 1] - csum[:, lags]), 1e-18))
    corr = acf[:, lags] / denom
    gmax = np.max(corr, axis=1)
    h_sub = np.clip(gmax, 0.0, 1.0)
    f0_sub = np.zeros(sub.shape[0], dtype=np.float64)
    for r in np.where(gmax > 0.20)[0]:
        c_row = corr[r]
        thresh = gmax[r] * 0.85
        best_idx = int(np.argmax(c_row))
        p_idx = np.where((c_row[1:-1] >= thresh) & (c_row[1:-1] >= c_row[:-2]) & (c_row[1:-1] >= c_row[2:]))[0]
        if len(p_idx) > 0:
            best_idx = int(p_idx[0] + 1)
        f0_sub[r] = float(sr) / float(lags[best_idx])
    f0_out[valid_rms] = f0_sub
    harm_out[valid_rms] = h_sub
    return f0_out, harm_out


def extract_198_features(y_16k: np.ndarray) -> Optional[np.ndarray]:
    """Extracts the exact 198-dim (177 base + 21 SAD-NEU prosody/tilt) feature vector."""
    sr = 16000
    if len(y_16k) < 512:
        return None
    win_len = 512
    hop_len = 160
    hop_sec = hop_len / float(sr)
    n_frames = 1 + (len(y_16k) - win_len) // hop_len
    raw_frames = np.lib.stride_tricks.sliding_window_view(y_16k, win_len)[::hop_len][:n_frames]
    raw_rms = np.sqrt(np.mean(raw_frames * raw_frames, axis=1))
    if float(np.max(raw_rms)) <= 0.00025:
        return None

    raw_peak = float(np.percentile(raw_rms, 95))
    raw_active = raw_rms[raw_rms >= max(0.0010, raw_peak * 0.18)]
    raw_active_rms = float(np.mean(raw_active)) if len(raw_active) > 0 else float(np.mean(raw_rms))
    norm_gain = float(np.clip(0.08 / max(raw_active_rms, 1e-5), 0.15, 50.0))
    yn = np.clip(y_16k * norm_gain, -1.0, 1.0)

    frames = np.lib.stride_tricks.sliding_window_view(yn, win_len)[::hop_len][:n_frames]
    rms_arr = np.sqrt(np.mean(frames * frames, axis=1))
    signs = frames >= 0.0
    zcr_arr = np.sum(signs[:, 1:] != signs[:, :-1], axis=1) / float(win_len - 1)

    spec = np.fft.rfft(frames * _HANN_512[None, :], n=512, axis=1)
    power = (np.abs(spec) ** 2) + 1e-12
    band_pow = power[:, _BAND_MASK]
    band_mag = np.sqrt(band_pow)
    total_pow = np.sum(band_pow, axis=1)
    total_mag = np.maximum(np.sum(band_mag, axis=1), 1e-12)
    centroid_arr = np.sum(band_mag * _BAND_FREQS[None, :], axis=1) / total_mag
    bw_arr = np.sqrt(np.sum(band_mag * ((_BAND_FREQS[None, :] - centroid_arr[:, None]) ** 2), axis=1) / total_mag)
    flatness_arr = np.clip(np.exp(np.mean(np.log(band_pow), axis=1)) / np.maximum(np.mean(band_pow, axis=1), 1e-12), 0.0, 1.0)
    high_ratio_arr = np.clip(np.sum(power[:, _HIGH_MASK], axis=1) / np.maximum(total_pow, 1e-12), 0.0, 1.0)

    cum_pow = np.cumsum(band_pow, axis=1)
    rolloff_idx = np.argmax(cum_pow >= (0.85 * cum_pow[:, -1:]), axis=1)
    rolloff_arr = _BAND_FREQS[rolloff_idx]

    peak_rms_global = float(np.percentile(rms_arr, 95))
    qf = rms_arr[(flatness_arr > 0.58) | (rms_arr <= max(0.002, peak_rms_global * 0.10))]
    est_floor = max(0.0008, float(np.percentile(qf, 25))) if len(qf) > 0 else max(0.0008, float(np.percentile(rms_arr, 10)) * 0.5)
    active_thresh = max(0.0020, est_floor * 1.8, peak_rms_global * 0.08)

    cand_indices = np.where((rms_arr >= active_thresh * 0.65) & (flatness_arr <= 0.72))[0]
    f0_arr = np.zeros(n_frames, dtype=np.float64)
    harm_arr = np.zeros(n_frames, dtype=np.float64)
    if len(cand_indices) > 0:
        f0_c, harm_c = _estimate_f0_batch(frames[cand_indices], sr)
        f0_arr[cand_indices] = f0_c
        harm_arr[cand_indices] = harm_c

    voiced_mask = (rms_arr >= active_thresh) & ((harm_arr >= 0.24) | (flatness_arr <= 0.55))
    voiced_indices = np.where(voiced_mask)[0]
    if len(voiced_indices) < 8:
        soft_mask = (rms_arr >= max(0.0012, peak_rms_global * 0.06)) & (flatness_arr <= 0.62)
        voiced_indices = np.where(soft_mask)[0]
        voiced_mask = soft_mask
    if len(voiced_indices) == 0:
        voiced_indices = np.arange(n_frames)
        voiced_mask = np.ones(n_frames, dtype=bool)

    y_pre = np.append(yn[0], yn[1:] - 0.97 * yn[:-1])
    pre_frames = np.lib.stride_tricks.sliding_window_view(y_pre, win_len)[::hop_len][:n_frames]
    voiced_pre = pre_frames[voiced_indices]
    pre_rms_level = float(np.sqrt(np.mean(voiced_pre * voiced_pre)))
    voiced_pre_norm = voiced_pre * (0.10 / max(pre_rms_level, 1e-6))

    norm_spec = np.fft.rfft(voiced_pre_norm * _HANN_512[None, :], n=512, axis=1)
    norm_mag = np.abs(norm_spec)
    norm_pow = (norm_mag ** 2) + 1e-12

    if len(norm_mag) >= 2:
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
    if len(mfccs) >= 4:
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
    if len(v_f0_idx) > 0:
        vf0 = f0_arr[v_f0_idx]
        vts = v_f0_idx.astype(np.float64) * hop_sec
        f0_mean = float(np.mean(vf0))
        f0_median = float(np.median(vf0))
        semis = 12.0 * np.log2(np.maximum(vf0, 50.0) / max(f0_median, 50.0))
        f0_iqr_st = float(np.percentile(semis, 75) - np.percentile(semis, 25))
        f0_range_st = float(np.percentile(semis, 90) - np.percentile(semis, 10))
        f0_cv = float(np.std(vf0)) / max(f0_mean, 1.0)
        if len(vf0) >= 2:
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

    harm_mean = float(np.mean(harm_arr[voiced_indices]))
    harm_std = float(np.std(harm_arr[voiced_indices]))
    centroid_mean = float(np.mean(centroid_arr[voiced_indices]))
    centroid_std = float(np.std(centroid_arr[voiced_indices]))
    bw_mean = float(np.mean(bw_arr[voiced_indices]))
    rolloff_mean = float(np.mean(rolloff_arr[voiced_indices]))
    flatness_mean = float(np.mean(flatness_arr[voiced_indices]))
    high_ratio_mean = float(np.mean(high_ratio_arr[voiced_indices]))
    zcr_mean = float(np.mean(zcr_arr[voiced_indices]))
    zcr_std = float(np.std(zcr_arr[voiced_indices]))
    voiced_ratio = float(len(voiced_indices) / float(n_frames))
    total_dur = max(len(yn) / float(sr), n_frames * hop_sec)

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
    if len(sp_idx) >= 2:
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

    v_sidx = sp_idx if len(sp_idx) >= 4 else np.arange(n_frames)
    v_rms_s = np.maximum(rms_arr[v_sidx], 1e-5)
    v_db = 20.0 * np.log10(v_rms_s)
    v_ts = v_sidx.astype(np.float64) * hop_sec
    if len(v_db) >= 4:
        tc = v_ts - float(np.mean(v_ts))
        den_t = float(np.sum(tc * tc))
        rms_decay_slope = float(np.sum(tc * (v_db - float(np.mean(v_db)))) / den_t) if den_t > 1e-6 else 0.0
        shimmer_db = float(np.mean(np.abs(np.diff(v_db))))
        if len(v_rms_s) >= 5:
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
    harm_p25 = float(np.percentile(h_sub, 25)) if len(h_sub) else 0.0
    harm_p75 = float(np.percentile(h_sub, 75)) if len(h_sub) else 0.0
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
        f0_micro_var = float(np.std(np.diff(sem))) if len(sem) >= 2 else 0.0
    else:
        f0_p10_st = f0_p90_st = f0_declination = f0_micro_var = 0.0

    raw_act_21 = float(np.mean(raw_rms[raw_rms >= max(0.0010, raw_peak * 0.15)])) if np.any(raw_rms >= max(0.0010, raw_peak * 0.15)) else float(np.mean(raw_rms))
    vec_177 = np.concatenate([
        mfcc_means, mfcc_stds, mfcc_p25, mfcc_p75, dmfcc_stds, d2mfcc_stds,
        mel_band_means, mel_band_stds, contrast_means, contrast_stds,
        np.array([
            f0_mean, f0_median, f0_iqr_st, f0_range_st, f0_cv, f0_jitter, f0_slope,
            harm_mean, harm_std, centroid_mean, centroid_std, bw_mean, rolloff_mean,
            flatness_mean, flux_mean, high_ratio_mean, zcr_mean, zcr_std,
            rms_log10, rms_cv, rms_db_range, crest_factor, burst_rate_hz, mean_burst_dur, voiced_ratio,
        ], dtype=np.float64),
    ])
    vec_21 = np.array([
        pause_ratio, pause_count_rate, mean_pause_ms, max_pause_ms, active_span_ratio,
        rms_decay_slope, shimmer_db, shimmer_apq3, rms_skew, low_high_ratio_db,
        spectral_tilt_slope, subband_100_300_ratio, harm_p25, harm_p75,
        f0_p10_st, f0_p90_st, f0_declination, f0_micro_var,
        float(math.log10(max(raw_act_21, 1e-5))), float(mfcc_stds[1]), float(mfcc_means[2]),
    ], dtype=np.float64)
    return np.nan_to_num(np.concatenate([vec_177, vec_21]), nan=0.0, posinf=0.0, neginf=0.0)


_BILINGUAL_6C_STEMS: Dict[str, List[str]] = {
    "HAP": [
        "සතුටු", "සතුටින්", "සතුටක්", "සතුට", "සැප", "සනීප", "සැනසීම", "සැනසිලි",
        "හොඳින්", "හොඳයි", "ප්‍රීති", "ප්‍රබෝධ", "සැහැල්ලු", "හිනා", "ලස්සන", "සුබ",
        "ආසයි", "විනෝද", "ආදර", "වාසනා", "happy", "glad", "joy", "cheerful", "wonderful",
        "great", "good", "fine", "laugh", "smile", "blessed", "grateful", "excited",
        "sathutu", "sathutin", "hondin", "hodin", "sanipa", "hari shok", "hina",
    ],
    "SAD": [
        "දුකයි", "දුකක්", "දුක", "පාළුයි", "පාළු", "තනිකම", "තනියම", "අමාරුයි",
        "වේදනා", "වේදනයි", "කඳුළු", "අඬන", "ඇඬෙන", "කණගාටු", "කළකිර", "මහන්සි",
        "වෙහෙස", "බරයි", "දුර්වල", "එපාවෙලා", "අසරණ", "sad", "lonely", "alone", "cry",
        "crying", "tired", "hopeless", "depressed", "grief", "sorrow", "unhappy", "pain",
        "hurt", "miss", "dukai", "duka", "paalui", "palui", "thanikama", "thaniyama", "amarui",
    ],
    "FEA": [
        "බයයි", "බයක්", "බිය", "බය", "කලබල", "තිගැස්", "චකිත", "නොසන්සුන්",
        "වෙව්ල", "ගැහෙන", "හදිසි", "අඳුර", "කම්පන", "fear", "scared", "afraid",
        "worried", "worry", "anxious", "nervous", "panic", "stress", "stressed", "terrified",
        "bayai", "baya", "kalabala", "kalabalai",
    ],
    "ANG": [
        "තරහයි", "තරහක්", "තරහ", "කේන්ති", "කෝප", "අප්‍රිය", "එපා වෙලා", "බැන්න",
        "රණ්ඩු", "වැරදි", "නාස්ති", "කරදර", "රිදෙනවා", "angry", "mad", "furious", "hate",
        "annoyed", "shout", "frustrated", "upset", "irritated", "taraha", "tarahai",
        "kenthii", "kenthi", "kenthiyi",
    ],
    "DIS": [
        "තේරෙන්නේ නෑ", "තේරෙන්නෑ", "මතක නෑ", "දන්නේ නෑ", "දන්නෑ", "පැටලි", "ව්‍යාකූල",
        "අමතක", "මොකක්ද", "කොහොමද", "කොහෙද", "හිතාගන්න බෑ", "සැකයි", "ප්‍රශ්න",
        "confused", "confusing", "puzzled", "unsure", "not sure", "dont understand",
        "don't understand", "dont know", "don't know", "forgot", "forget", "lost", "unclear",
        "therenne na", "mathaka na", "danne na", "patalila", "amathaka",
    ],
    "NEU": [
        "සන්සුන්", "සාමාන්‍ය", "නිස්කලංක", "නිදහස්", "විශේෂයක් නෑ", "විවේක", "වරදක් නෑ",
        "calm", "relaxed", "peaceful", "normal", "steady", "okay", "alright", "sansun",
        "samanya",
    ],
}


def _extract_transcript_6c_prior(spoken_text: Optional[str]) -> Optional[Tuple[Dict[str, float], int]]:
    if not spoken_text or not str(spoken_text).strip():
        return None
    text = str(spoken_text).lower().strip()
    tokens = re.findall(r"[\w\u0d80-\u0dff]+", text)
    if not tokens:
        return None

    negators = {"නෑ", "නැත", "නැහැ", "නොවේ", "නෙවෙයි", "බෑ", "epaa", "na", "nae", "not", "no", "never", "dont", "don"}
    hits = {c: 0.0 for c in CLASSES_6}

    # First check explicit multi-word phrases (especially DIS like "තේරෙන්නේ නෑ" / "don't know")
    phrase_matched_dis = False
    for cls, stems in _BILINGUAL_6C_STEMS.items():
        for st in stems:
            if " " in st and st in text:
                hits[cls] += 1.8
                if cls == "DIS":
                    phrase_matched_dis = True

    for i, tok in enumerate(tokens):
        window_after = set(tokens[i + 1 : i + 3])
        window_before = set(tokens[max(0, i - 2) : i])
        is_negated = bool((window_after | window_before) & negators)

        for cls, stems in _BILINGUAL_6C_STEMS.items():
            matched = False
            for st in stems:
                if " " in st:
                    continue
                if len(st) >= 3 and st in tok:
                    matched = True
                    break
            if matched:
                if cls == "DIS":
                    hits["DIS"] += 1.3 if not phrase_matched_dis else 0.5
                elif is_negated:
                    if cls == "HAP":
                        hits["SAD"] += 1.1
                    elif cls in ("SAD", "FEA", "ANG"):
                        hits["NEU"] += 0.65
                else:
                    hits[cls] += 1.25 if tok in stems else 1.0

    total_hits = sum(hits.values())
    if total_hits < 0.8:
        return None

    raw = {k: max(v, 0.04) for k, v in hits.items()}
    s = sum(raw.values())
    return {k: v / s for k, v in raw.items()}, int(round(total_hits))


def _prosody_6c_prior(summary: Dict[str, Any], f198: np.ndarray) -> Tuple[Dict[str, float], bool]:
    """
    Computes a soft 6-class acoustic prosody prior tailored to natural (non-actor)
    microphone speech so subtle Sad, Fear, Angry, Happy, Calm, and Confused vocal
    patterns are cleanly disambiguated alongside Wav2Vec2.
    """
    rms_raw = float(summary.get("rms_mean", 0.0))
    rms_cv = float(summary.get("rms_cv", 0.0))
    f0_mean = float(summary.get("f0_mean_hz", 0.0))
    f0_cv = float(summary.get("f0_cv", 0.0))
    f0_jitter = float(summary.get("f0_jitter", 0.0))
    f0_slope = float(summary.get("f0_slope_hz_per_sec", 0.0))
    centroid = float(summary.get("spectral_centroid_mean_hz", 0.0))
    high_ratio = float(summary.get("high_freq_ratio_mean", 0.0))
    pause_ratio = float(summary.get("pause_ratio", 0.0))
    burst_count = int(summary.get("burst_count", 0))
    burst_rate = float(summary.get("burst_rate_hz", 0.0))
    burst_ms = float(summary.get("mean_burst_duration_ms", 0.0))
    env_mod = float(summary.get("envelope_modulation", 0.0))

    # V3.3 specialized prosody indices inside f198 (vec_177 + vec_21)
    spectral_tilt = float(f198[187]) if len(f198) >= 198 else -1.5
    f0_declination = float(f198[193]) if len(f198) >= 198 else 0.0
    shimmer_db = float(f198[183]) if len(f198) >= 198 else 0.0
    crest = float(f198[173]) if len(f198) >= 177 else 3.0

    scores = {"ANG": 0.15, "DIS": 0.10, "FEA": 0.15, "HAP": 0.15, "NEU": 0.20, "SAD": 0.15}

    is_laughter = (
        burst_count >= 4
        and 2.8 <= burst_rate <= 8.8
        and burst_ms <= 190.0
        and pause_ratio >= 0.30
        and env_mod >= 0.36
        and rms_cv >= 0.34
        and f0_mean >= 95.0
        and f0_slope > -14.0
    )
    if is_laughter:
        scores["HAP"] += 2.6

    # Happy: melodic pitch modulation, upward/ lively contour, warm-bright timbre
    if f0_cv >= 0.085 and f0_jitter < 0.060 and centroid >= 420.0 and f0_slope >= -6.0:
        scores["HAP"] += 1.25
    if f0_slope >= 7.0 and f0_cv >= 0.065:
        scores["HAP"] += 0.65

    # Sad: low vocal effort / steeper negative spectral tilt / downward pitch declination / slow pauses
    if (f0_slope <= -4.5 or f0_declination <= -0.8) and high_ratio < 0.22:
        scores["SAD"] += 1.30
    if centroid < 560.0 and pause_ratio >= 0.30 and f0_cv < 0.13 and high_ratio < 0.18:
        scores["SAD"] += 0.95
    if rms_raw < 0.012 and spectral_tilt < -1.6 and f0_slope <= 1.5:
        scores["SAD"] += 0.75

    # Angry: strong high-frequency vocal effort (1.5-4 kHz), sharp attack / crest, firm rapid bursts
    if high_ratio >= 0.20 and centroid >= 650.0 and (rms_cv >= 0.28 or crest >= 4.2):
        scores["ANG"] += 1.35
    if spectral_tilt > -1.25 and burst_rate >= 1.6 and f0_jitter < 0.075 and centroid >= 600.0:
        scores["ANG"] += 0.85

    # Fear / Anxious: pitch tremor (jitter + shimmer), elevated or unstable F0, rapid broken bursts
    if f0_jitter >= 0.042 or shimmer_db >= 1.85:
        scores["FEA"] += 1.35
    if f0_cv >= 0.12 and burst_rate >= 1.9 and f0_jitter >= 0.032 and not is_laughter:
        scores["FEA"] += 0.90

    # Confused (DIS): hesitant fragmented bursts with pauses + questioning/rising or uncertain contour
    if (
        burst_count >= 2
        and pause_ratio >= 0.34
        and 110.0 <= burst_ms <= 370.0
        and (f0_slope >= 3.5 or (0.065 <= f0_cv <= 0.17 and not is_laughter))
        and high_ratio < 0.24
    ):
        scores["DIS"] += 1.25

    # Calm (NEU): steady pitch, low tremor, moderate smooth phrasing, flat pitch contour
    if f0_jitter < 0.038 and f0_cv <= 0.095 and abs(f0_slope) <= 7.5 and high_ratio < 0.21 and not is_laughter:
        scores["NEU"] += 1.25

    exp_s = {k: math.exp(v / 0.95) for k, v in scores.items()}
    tot = sum(exp_s.values())
    return {k: v / tot for k, v in exp_s.items()}, is_laughter


def enroll_speaker_v3_5_live(audio_bytes: bytes, decode_fn) -> Dict[str, Any]:
    if audio_bytes is None or len(audio_bytes) <= 64:
        return {
            "success": False,
            "enrolled": False,
            "status": "insufficient_audio",
            "message": "No microphone audio recorded. Please speak clearly for ~3 seconds.",
        }
    try:
        samples, sr, _ = decode_fn(audio_bytes)
        y_16k = _preprocess_16k_clean(samples, sr)
        y_trim, summary, gate_ok, _ = _adaptive_vad_and_trim(y_16k)
        voiced_dur = float(summary.get("voiced_duration_sec", 0.0))
        if not gate_ok or voiced_dur < 0.28:
            return {
                "success": False,
                "enrolled": False,
                "status": "insufficient_audio",
                "message": "Could not hear clear speech. Please speak naturally near the mic for ~3 seconds.",
            }
        y_gm = _gain_match_to_studio(y_trim)
        feat_res = vfe.extract_features_from_waveform(y_gm, 16000)
        if feat_res is None:
            return {
                "success": False,
                "enrolled": False,
                "status": "insufficient_audio",
                "message": "Speech signal too weak to extract vocal baseline.",
            }
        profile = vfe.extract_speaker_embedding_from_feature_vector(feat_res[0], summary)
        if profile is None:
            return {
                "success": False,
                "enrolled": False,
                "status": "insufficient_audio",
                "message": "Could not compute stable voiceprint profile from enrollment audio.",
            }
        return {
            "success": True,
            "enrolled": True,
            "status": "enrolled",
            "speaker_profile": profile,
            "message": "Elder voice baseline enrolled cleanly.",
        }
    except Exception as exc:
        return {
            "success": False,
            "enrolled": False,
            "status": "error",
            "message": f"Speaker enrollment failed: {exc}",
        }


def verify_speaker_v3_5_live(
    y_gm_16k: np.ndarray,
    raw_summary: Dict[str, Any],
    enrolled_profile: Dict[str, Any],
) -> Dict[str, Any]:
    """
    Emotion-tolerant speaker verification: allows wide emotional pitch swings
    (+/- 14 semitones) and soft sad speech from the enrolled speaker while
    filtering distinct background voices.
    """
    feat_res = vfe.extract_features_from_waveform(y_gm_16k, 16000)
    if feat_res is None:
        return {"verified": True, "similarity": 0.65, "threshold": 0.44, "reason": "Short vocal segment."}

    cur_prof = vfe.extract_speaker_embedding_from_feature_vector(feat_res[0], raw_summary)
    base_raw = enrolled_profile.get("embedding") if isinstance(enrolled_profile, dict) else None
    if cur_prof is None or not base_raw or len(base_raw) != 14:
        return {"verified": True, "similarity": 0.65, "threshold": 0.44, "reason": "Fallback verification."}

    cur_emb = np.asarray(cur_prof["embedding"], dtype=np.float64)
    base_emb = np.asarray(base_raw, dtype=np.float64)
    bn = float(np.linalg.norm(base_emb))
    if bn < 1e-8:
        return {"verified": True, "similarity": 0.65, "threshold": 0.44, "reason": "Fallback baseline."}
    base_emb = base_emb / bn

    sim = float(np.clip(np.dot(cur_emb, base_emb), -1.0, 1.0))

    base_rms = float(enrolled_profile.get("rms_mean", 0.0) or 0.0)
    cur_rms = float(raw_summary.get("rms_mean", 0.0) or 0.0)
    # Only reject distant chatter if BOTH >26 dB quieter AND cepstral match is weak
    if base_rms >= 0.018 and cur_rms < (base_rms * 0.045) and sim < 0.56:
        return {
            "verified": False,
            "similarity": round(sim * 0.75, 3),
            "threshold": 0.44,
            "reason": "Background voice detected / Ignored (distant background sound).",
        }

    base_f0 = float(enrolled_profile.get("f0_median_hz", 0.0) or 0.0)
    cur_f0 = float(cur_prof.get("f0_median_hz", 0.0) or 0.0)
    if base_f0 > 45.0 and cur_f0 > 45.0:
        semitones = abs(12.0 * math.log2(cur_f0 / base_f0))
        if semitones > 14.0:
            sim *= max(0.68, 1.0 - 0.035 * (semitones - 14.0))

    threshold = 0.44
    verified = sim >= threshold
    return {
        "verified": bool(verified),
        "similarity": round(sim, 3),
        "threshold": threshold,
        "reason": (
            "Voice matched enrolled elder profile."
            if verified
            else "Background voice detected / Ignored (speaker differs from enrolled elder baseline)."
        ),
    }


def analyze_vocal_v3_5_live(
    audio_bytes: bytes,
    decode_fn,
    speaker_profile: Optional[Dict[str, Any]] = None,
    spoken_text: Optional[str] = None,
) -> Dict[str, Any]:
    _ensure_models_loaded()
    samples, sample_rate, _ = decode_fn(audio_bytes)
    y_16k = _preprocess_16k_clean(samples, sample_rate)
    y_trim, summary, gate_ok, gate_reason = _adaptive_vad_and_trim(y_16k)

    # Even if audio is very brief/quiet, if rich emotional spoken_text was captured by STT, honor it
    transcript_prior = _extract_transcript_6c_prior(spoken_text)

    if not gate_ok and transcript_prior is None:
        has_sig = bool(summary.get("has_non_zero_signal", False))
        return {
            "modality": "Vocal Acoustic Analysis",
            "method": "CAREVORA V3.5 ONNX Wav2Vec2 + 198-Dim Prosody Multimodal Engine",
            "grounding_dataset": "RAVDESS Speaker-Independent 6-Fold + Adaptive Prosody Calibration",
            "data_source": "Acoustic Feature Extraction from Recorded Audio",
            "status": "no_speech" if not has_sig else "insufficient_audio",
            "usable_audio": False,
            "is_reliable": False,
            "acoustic_profile": "INSUFFICIENT",
            "profile_label": "No Audio Input" if not has_sig else "Listening for clear voice...",
            "vocal_wellness_score": 0.0,
            "confidence": 0.0,
            "probabilities": {"INSUFFICIENT": 1.0},
            "metrics": {"pitch_modulation": 0.0, "cadence_stability": 0.0, "valence_estimate": 0.5},
            "acoustic_features": summary,
            "model_evaluation": {
                "model_available": True,
                "used_sinhala_hybrid_model": False,
                "used_ravdess_model": False,
                "used_synthetic_pca_model": False,
                "used_v3_5_onnx_model": _ORT_SESSION is not None,
                "pipeline_version": "v3_5_live",
                "sinhala_model_quarantined": True,
                "active_speech_model": "M3_Wav2Vec2_6L_ONNX_INT8" if _ORT_SESSION is not None else "M1_Fast_Acoustic_198D",
                "gate_reason": gate_reason,
            },
            "contributing_insight": f"Waiting for clear vocal phrase ({gate_reason}).",
            "clinical_disclaimer": "Non-diagnostic supportive vocal emotion indicator.",
        }

    y_gm = _gain_match_to_studio(y_trim, target_active_rms=0.038)

    speaker_verification = None
    if speaker_profile is not None and gate_ok:
        speaker_verification = verify_speaker_v3_5_live(y_gm, summary, speaker_profile)
        if not speaker_verification.get("verified", True):
            return {
                "modality": "Vocal Acoustic Analysis",
                "method": "Speaker Identity Verification + V3.5 Vocal Validation",
                "grounding_dataset": "Enrolled Elder Voice Baseline (Emotion-Tolerant MFCC + Pitch Guard)",
                "data_source": "Acoustic Feature Extraction from Recorded Audio",
                "status": "background_voice_ignored",
                "usable_audio": False,
                "is_reliable": False,
                "acoustic_profile": "BACKGROUND_VOICE",
                "profile_label": "Background voice detected / Ignored",
                "vocal_wellness_score": 0.0,
                "confidence": 0.0,
                "probabilities": {"BACKGROUND_VOICE": 1.0},
                "metrics": {"pitch_modulation": 0.0, "cadence_stability": 0.0, "valence_estimate": 0.5},
                "acoustic_features": summary,
                "speaker_verification": speaker_verification,
                "model_evaluation": {
                    "model_available": True,
                    "used_sinhala_hybrid_model": False,
                    "used_ravdess_model": False,
                    "used_synthetic_pca_model": False,
                    "used_v3_5_onnx_model": False,
                    "pipeline_version": "v3_5_live",
                    "sinhala_model_quarantined": True,
                    "active_speech_model": "none",
                    "model_name": "Carevora Elder Speaker Guard",
                },
                "contributing_insight": speaker_verification.get("reason", "Background voice detected / Ignored."),
                "clinical_disclaimer": "Non-diagnostic speaker isolation filter active.",
            }

    # Check room reverberation for blind RIR model routing
    tail_score = _reverb_tail_score(y_gm, 16000)
    gate_thresh = float(_RIR_BUNDLE.get("gate_thresh", 0.215)) if isinstance(_RIR_BUNDLE, dict) else 0.215
    is_reverberant = tail_score >= gate_thresh
    y_model = _spectral_dereverb(y_gm) if is_reverberant else y_gm

    f198 = extract_198_features(y_model)
    if f198 is None:
        f198 = np.zeros(198, dtype=np.float64)

    active_model_name = "M1_Fast_Acoustic_198D"
    used_onnx = False
    probs_5c: Dict[str, float] = {c: 0.20 for c in CLASSES_5}

    if _ORT_SESSION is not None and (_M3_HEAD is not None or _RIR_BUNDLE is not None):
        try:
            inp = y_model.astype(np.float32)[None, :]
            h6 = _ORT_SESSION.run(["last_hidden_state"], {"input_values": inp})[0][0]
            w_emb = np.concatenate([h6.mean(axis=0), h6.std(axis=0)]).astype(np.float64)
            x_full = np.concatenate([f198, w_emb])[None, :]

            if is_reverberant and isinstance(_RIR_BUNDLE, dict) and "m3_rir" in _RIR_BUNDLE:
                raw_p = _RIR_BUNDLE["m3_rir"].predict_proba(x_full)[0]
                cal_p = _temp_scale_probs(raw_p, float(_RIR_BUNDLE.get("t_m3_r", 1.0)))
                active_model_name = "M3_Wav2Vec2_6L_ONNX_INT8_RIR"
            else:
                clf = _M3_HEAD["model"]
                temp = float(_M3_HEAD.get("temperature", 0.95))
                cal_p = _temp_scale_probs(clf.predict_proba(x_full)[0], temp)
                active_model_name = "M3_Wav2Vec2_6L_ONNX_INT8"
            probs_5c = {c: float(p) for c, p in zip(CLASSES_5, cal_p)}
            used_onnx = True
        except Exception:
            used_onnx = False

    if not used_onnx and _M1_HEAD is not None:
        x198 = f198.reshape(1, -1)
        if is_reverberant and isinstance(_RIR_BUNDLE, dict) and "m1_rir" in _RIR_BUNDLE:
            raw_p = _RIR_BUNDLE["m1_rir"].predict_proba(x198)[0]
            cal_p = _temp_scale_probs(raw_p, float(_RIR_BUNDLE.get("t_m1_r", 1.0)))
            active_model_name = "M1_Fast_Acoustic_198D_RIR"
        else:
            cal_p = _temp_scale_probs(_M1_HEAD["model"].predict_proba(x198)[0], float(_M1_HEAD.get("temperature", 1.0)))
            active_model_name = "M1_Fast_Acoustic_198D"
        probs_5c = {c: float(p) for c, p in zip(CLASSES_5, cal_p)}

    # Optional gated DIS (Confused) signal from 6-class RAVDESS model + acoustic prosody
    rav_dis_prob = 0.0
    if _RAV_6C is not None and "model" in _RAV_6C:
        try:
            f177_res = vfe.extract_features_from_waveform(y_model, 16000)
            if f177_res is not None:
                rp = _RAV_6C["model"].predict_proba(f177_res[0].reshape(1, -1))[0]
                r_cls = [str(c) for c in _RAV_6C.get("classes", CLASSES_6)]
                if "DIS" in r_cls:
                    rav_dis_prob = float(rp[r_cls.index("DIS")])
        except Exception:
            rav_dis_prob = 0.0

    pros_prior, is_laughter = _prosody_6c_prior(summary, f198)

    # Lift 5-class M3 distribution to 6-class with carefully gated DIS (Confused) mass
    # so RAVDESS's raw DIS bias on SAD/FEA never hijacks clear SAD/FEA predictions
    m3_sorted = sorted(probs_5c.values(), reverse=True)
    m3_top = m3_sorted[0]
    m3_entropy_high = m3_top < 0.54
    dis_hesitation = pros_prior["DIS"] >= 0.21
    if dis_hesitation and (m3_entropy_high or rav_dis_prob >= 0.20):
        dis_mass = min(0.46, 0.55 * pros_prior["DIS"] + 0.22 * min(rav_dis_prob, 0.55))
    elif m3_entropy_high and rav_dis_prob >= 0.32 and probs_5c.get("SAD", 0.0) < 0.42:
        dis_mass = min(0.30, 0.35 * pros_prior["DIS"] + 0.18 * rav_dis_prob)
    else:
        dis_mass = 0.03 * pros_prior["DIS"]

    rem = max(0.10, 1.0 - dis_mass)
    base_6c = {c: probs_5c[c] * rem for c in CLASSES_5}
    base_6c["DIS"] = dis_mass

    # Blend deep M3 probabilities (0.76) with microphone-domain prosody calibration (0.24)
    w_pros = 0.36 if is_laughter else 0.24
    fused_6c = {
        c: (1.0 - w_pros) * base_6c[c] + w_pros * pros_prior[c]
        for c in CLASSES_6
    }

    # Soft-fuse live Sinhala / Singlish / English speech transcript cues when present
    transcript_note = ""
    if transcript_prior is not None:
        t_probs, t_hits = transcript_prior
        alpha = 0.60 if t_hits >= 2 else 0.50
        if not gate_ok:
            alpha = 0.82
        fused_6c = {
            c: (1.0 - alpha) * fused_6c[c] + alpha * t_probs[c]
            for c in CLASSES_6
        }
        transcript_note = " + Bilingual Speech Meaning Fusion"

    tot_p = sum(fused_6c.values()) or 1.0
    probs_final = {c: round(v / tot_p, 4) for c, v in fused_6c.items()}
    ordered = sorted(probs_final.items(), key=lambda kv: kv[1], reverse=True)
    best_cls, top_prob = ordered[0]
    second_prob = ordered[1][1] if len(ordered) > 1 else 0.0
    margin = top_prob - second_prob

    base_label = ACOUSTIC_PROFILES_6[best_cls]["label"]
    if best_cls == "HAP" and is_laughter:
        label = "Happy (Laughter Detected)"
    elif best_cls == "SAD" and float(summary.get("rms_mean", 0.0)) < 0.010:
        label = "Sad (Quiet / Low Energy)"
    else:
        label = base_label

    weighted_valence = sum(
        probs_final[c] * ACOUSTIC_PROFILES_6[c]["valence"]
        for c in CLASSES_6
    )
    wellness_score = round(float(np.clip(weighted_valence * 100.0, 20.0, 95.0)), 1)
    # Calibrated display confidence accounting for 6-class prior (uniform = 0.167)
    calib_conf = float(np.clip(top_prob + 0.18 * min(margin, 0.35), 0.38, 0.97))

    f0_cv_v = float(summary.get("f0_cv", 0.0))
    harm_v = float(summary.get("harmonicity_mean", 0.0))
    br_v = float(summary.get("burst_rate_hz", 0.0))
    pitch_mod = round(float(np.clip(f0_cv_v * 4.5 + harm_v * 0.35, 0.08, 0.98)), 2)
    rhythm_calm = round(float(np.clip(1.0 - min(br_v / 6.0, 0.8), 0.15, 0.95)), 2)

    return {
        "modality": "Vocal Acoustic Analysis",
        "method": f"CAREVORA V3.5 {active_model_name}{transcript_note}",
        "grounding_dataset": "RAVDESS Speaker-Independent Wav2Vec2-SUPERB-ER + 198D Prosody + RIR Calibration",
        "data_source": "Acoustic Feature Extraction from Recorded Audio",
        "status": "success",
        "usable_audio": True,
        "is_reliable": True,
        "acoustic_profile": best_cls,
        "profile_label": label,
        "vocal_wellness_score": wellness_score,
        "confidence": round(calib_conf, 2),
        "probabilities": probs_final,
        "metrics": {
            "pitch_modulation": pitch_mod,
            "cadence_stability": rhythm_calm,
            "valence_estimate": round(weighted_valence, 3),
        },
        "acoustic_features": summary,
        "speaker_verification": speaker_verification,
        "model_evaluation": {
            "model_available": True,
            "used_sinhala_hybrid_model": False,
            "used_ravdess_model": True,
            "used_synthetic_pca_model": False,
            "used_v3_5_onnx_model": used_onnx,
            "reverberation_adapted": bool(is_reverberant),
            "pipeline_version": "v3_5_live",
            "sinhala_model_quarantined": True,
            "active_speech_model": active_model_name,
        },
        "contributing_insight": f"Predicted by {active_model_name}{transcript_note} ({label}, {round(calib_conf * 100)}%).",
        "clinical_disclaimer": "Non-diagnostic supportive vocal emotion indicator.",
    }
