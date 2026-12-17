"""
CAREVORA Phase V3.3 — Targeted SAD-NEU Acoustic Features, Active-Frame W2V Pooling & Stress Suite
=================================================================================================
Purely isolated research module. Zero edits to production `vocal_feature_extractor.py` or
`audio_analyzer.py`.
"""

import io
import math
import sys
import wave
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np
from scipy.signal import butter, fftconvolve, sosfilt

CURRENT_DIR = Path(__file__).resolve().parent
AI_DIR = CURRENT_DIR.parent
if str(AI_DIR) not in sys.path:
    sys.path.insert(0, str(AI_DIR))

import vocal_feature_extractor as vfe
import voice_pipeline_v3_1 as vp31

PROSODY_21_NAMES: List[str] = [
    "v33_pause_ratio",
    "v33_pause_count_rate_hz",
    "v33_mean_pause_ms",
    "v33_max_pause_ms",
    "v33_active_span_ratio",
    "v33_rms_decay_slope_db_per_s",
    "v33_shimmer_db",
    "v33_shimmer_apq3",
    "v33_rms_skew",
    "v33_low_high_ratio_db",
    "v33_spectral_tilt_slope",
    "v33_subband_100_300_ratio",
    "v33_harm_p25",
    "v33_harm_p75",
    "v33_f0_p10_st",
    "v33_f0_p90_st",
    "v33_f0_declination_st_per_s",
    "v33_f0_micro_var_st",
    "v33_log_raw_active_rms",
    "v33_mfcc1_std",
    "v33_mfcc2_mean",
]

FEATURES_198_NAMES: List[str] = list(vfe.FEATURE_NAMES) + PROSODY_21_NAMES


def extract_v33_prosody_21(samples: np.ndarray, sample_rate: int, f177: np.ndarray) -> np.ndarray:
    """
    Extracts 21 targeted pause-architecture, shimmer, spectral-tilt, energy-decay,
    and pitch-declination cues designed specifically to disambiguate SAD vs. NEU.
    """
    y, sr = vfe.preprocess_waveform(samples, sample_rate)
    if len(y) < 512:
        return np.zeros(21, dtype=np.float64)

    win_len = 512
    hop_len = 160
    hop_sec = hop_len / float(sr)
    n_frames = 1 + (len(y) - win_len) // hop_len
    if n_frames < 4:
        return np.zeros(21, dtype=np.float64)

    raw_frames = np.lib.stride_tricks.sliding_window_view(y, win_len)[::hop_len][:n_frames]
    raw_rms = np.sqrt(np.mean(raw_frames * raw_frames, axis=1))
    raw_peak = float(np.percentile(raw_rms, 95))
    raw_active = raw_rms[raw_rms >= max(0.0020, raw_peak * 0.15)]
    raw_active_rms = float(np.mean(raw_active)) if len(raw_active) > 0 else float(np.mean(raw_rms))
    norm_gain = float(np.clip(0.08 / max(raw_active_rms, 1e-4), 0.15, 25.0))
    yn = np.clip(y * norm_gain, -1.0, 1.0)

    frames = np.lib.stride_tricks.sliding_window_view(yn, win_len)[::hop_len][:n_frames]
    rms = np.sqrt(np.mean(frames * frames, axis=1))
    hann = np.hanning(win_len)[None, :]
    spec = np.fft.rfft(frames * hann, n=512, axis=1)
    pow_spec = (np.abs(spec) ** 2) + 1e-12
    freqs = np.fft.rfftfreq(512, d=1.0 / sr)

    bmask = (freqs >= 75.0) & (freqs <= 6500.0)
    bpow = pow_spec[:, bmask]
    geo = np.exp(np.mean(np.log(bpow), axis=1))
    arith = np.mean(bpow, axis=1)
    flatness = np.clip(geo / np.maximum(arith, 1e-12), 0.0, 1.0)

    # Adaptive active/pause segmentation
    p95 = float(np.percentile(rms, 95))
    qmask = (flatness > 0.58) | (rms <= max(0.002, p95 * 0.10))
    floor = max(0.0008, float(np.percentile(rms[qmask], 25))) if np.any(qmask) else max(0.0008, float(np.percentile(rms, 10)) * 0.5)
    act_th = max(0.0020, floor * 1.8, p95 * 0.10)
    speech_mask = (rms >= act_th) & (flatness <= 0.62)

    if int(np.sum(speech_mask)) < 4:
        speech_mask = rms >= max(0.0012, p95 * 0.08)

    pause_mask = ~speech_mask
    pause_ratio = float(np.mean(pause_mask))
    total_dur = max(len(y) / float(sr), n_frames * hop_sec)

    # Internal pause durations (only between first and last speech frame so edge trim doesn't dominate)
    sp_idx = np.where(speech_mask)[0]
    pause_durs_ms: List[float] = []
    if len(sp_idx) >= 2:
        i0, i1 = int(sp_idx[0]), int(sp_idx[-1])
        active_span_ratio = float((i1 - i0 + 1) / float(n_frames))
        cur_p = 0
        for idx in range(i0, i1 + 1):
            if pause_mask[idx]:
                cur_p += 1
            elif cur_p > 0:
                if cur_p >= 3:  # >= 30 ms real pause
                    pause_durs_ms.append(cur_p * hop_sec * 1000.0)
                cur_p = 0
    else:
        active_span_ratio = float(np.mean(speech_mask))

    pause_count_rate = float(len(pause_durs_ms) / max(total_dur, 0.2))
    mean_pause_ms = float(np.mean(pause_durs_ms)) if pause_durs_ms else 0.0
    max_pause_ms = float(np.max(pause_durs_ms)) if pause_durs_ms else 0.0

    # Shimmer & energy declination across active frames
    v_idx = sp_idx if len(sp_idx) >= 4 else np.arange(n_frames)
    v_rms = np.maximum(rms[v_idx], 1e-5)
    v_db = 20.0 * np.log10(v_rms)
    v_ts = v_idx.astype(np.float64) * hop_sec
    if len(v_db) >= 4:
        t_c = v_ts - float(np.mean(v_ts))
        den = float(np.sum(t_c * t_c))
        rms_decay_slope = float(np.sum(t_c * (v_db - float(np.mean(v_db)))) / den) if den > 1e-6 else 0.0
        diffs = np.abs(np.diff(v_db))
        shimmer_db = float(np.mean(diffs))
        if len(v_rms) >= 5:
            smooth3 = np.convolve(v_rms, np.ones(3) / 3.0, mode="valid")
            shimmer_apq3 = float(np.mean(np.abs(v_rms[1:-1] - smooth3)) / max(float(np.mean(v_rms)), 1e-5))
        else:
            shimmer_apq3 = 0.0
        v_std = float(np.std(v_db))
        rms_skew = float(np.mean(((v_db - float(np.mean(v_db))) / max(v_std, 1e-4)) ** 3))
    else:
        rms_decay_slope = shimmer_db = shimmer_apq3 = rms_skew = 0.0

    # Spectral tilt & low-frequency dominance (sad speech tends toward steeper negative tilt & lower centroid)
    v_pow = pow_spec[v_idx]
    low_m = (freqs >= 100.0) & (freqs <= 450.0)
    mid_low_m = (freqs >= 100.0) & (freqs <= 300.0)
    high_m = (freqs >= 1200.0) & (freqs <= 4000.0)
    tot_b_m = (freqs >= 80.0) & (freqs <= 6500.0)
    e_low = float(np.mean(np.sum(v_pow[:, low_m], axis=1))) + 1e-12
    e_high = float(np.mean(np.sum(v_pow[:, high_m], axis=1))) + 1e-12
    e_tot = float(np.mean(np.sum(v_pow[:, tot_b_m], axis=1))) + 1e-12
    low_high_ratio_db = float(10.0 * math.log10(e_low / e_high))
    subband_100_300_ratio = float(np.mean(np.sum(v_pow[:, mid_low_m], axis=1)) / e_tot)

    tilt_m = (freqs >= 100.0) & (freqs <= 4000.0)
    log_f = np.log10(freqs[tilt_m])
    mean_log_p = np.log10(np.maximum(np.mean(v_pow[:, tilt_m], axis=0), 1e-12))
    lf_c = log_f - float(np.mean(log_f))
    spectral_tilt_slope = float(np.sum(lf_c * (mean_log_p - float(np.mean(mean_log_p)))) / max(float(np.sum(lf_c * lf_c)), 1e-9))

    # Sub-sampled harmonicity & F0 contour stats on voiced frames
    f0_list, ts_list, harm_list = [], [], []
    step = 2 if len(v_idx) > 90 else 1
    for i in v_idx[::step]:
        f0_v, h_v = vfe._estimate_f0_autocorr(frames[i], sr)
        harm_list.append(h_v)
        if 75.0 <= f0_v <= 420.0:
            f0_list.append(f0_v)
            ts_list.append(float(i) * hop_sec)

    if harm_list:
        h_arr = np.asarray(harm_list, dtype=np.float64)
        harm_p25 = float(np.percentile(h_arr, 25))
        harm_p75 = float(np.percentile(h_arr, 75))
    else:
        harm_p25 = harm_p75 = 0.0

    if len(f0_list) >= 3:
        fa = np.asarray(f0_list, dtype=np.float64)
        ta = np.asarray(ts_list, dtype=np.float64)
        f0_med = max(float(np.median(fa)), 50.0)
        semis = 12.0 * np.log2(np.maximum(fa, 50.0) / f0_med)
        f0_p10_st = float(np.percentile(semis, 10))
        f0_p90_st = float(np.percentile(semis, 90))
        tc = ta - float(np.mean(ta))
        den = float(np.sum(tc * tc))
        f0_declination = float(np.sum(tc * (semis - float(np.mean(semis)))) / den) if den > 1e-6 else 0.0
        f0_micro_var = float(np.std(np.diff(semis))) if len(semis) >= 2 else 0.0
    else:
        f0_p10_st = f0_p90_st = f0_declination = f0_micro_var = 0.0

    vec = np.asarray([
        pause_ratio,
        pause_count_rate,
        mean_pause_ms,
        max_pause_ms,
        active_span_ratio,
        rms_decay_slope,
        shimmer_db,
        shimmer_apq3,
        rms_skew,
        low_high_ratio_db,
        spectral_tilt_slope,
        subband_100_300_ratio,
        harm_p25,
        harm_p75,
        f0_p10_st,
        f0_p90_st,
        f0_declination,
        f0_micro_var,
        float(math.log10(max(raw_active_rms, 1e-5))),
        float(f177[21]) if len(f177) > 21 else 0.0,  # mfcc_std_1
        float(f177[2]) if len(f177) > 2 else 0.0,    # mfcc_mean_2
    ], dtype=np.float64)
    return np.nan_to_num(vec, nan=0.0, posinf=0.0, neginf=0.0)


def extract_features_198(samples: np.ndarray, sample_rate: int) -> Optional[Tuple[np.ndarray, Dict[str, Any]]]:
    base = vfe.extract_features_from_waveform(samples, sample_rate)
    if base is None:
        return None
    f177, summary = base
    p21 = extract_v33_prosody_21(samples, sample_rate, f177)
    return np.concatenate([f177, p21]).astype(np.float64), summary


def active_masked_w2v_pool(hidden_states_2d: np.ndarray, waveform_16k: np.ndarray) -> np.ndarray:
    """
    Replaces silent-pause-diluting uniform mean+std pooling across Wav2Vec2 time steps
    with active-speech RMS energy-weighted + threshold-masked pooling `(1536,)`.
    Wav2Vec2 CNN stride is 320 samples (20 ms) at 16 kHz.
    """
    T, D = hidden_states_2d.shape
    if T <= 1:
        mean_v = hidden_states_2d.mean(axis=0)
        return np.concatenate([mean_v, np.zeros(D, dtype=np.float32)]).astype(np.float32)

    w = np.asarray(waveform_16k, dtype=np.float64)
    # Partition waveform into T roughly equal windows aligned with CNN output steps
    edges = np.linspace(0, len(w), T + 1, dtype=np.int64)
    step_rms = np.zeros(T, dtype=np.float64)
    for t in range(T):
        seg = w[edges[t] : max(edges[t] + 1, edges[t + 1])]
        step_rms[t] = float(np.sqrt(np.mean(seg * seg))) if len(seg) > 0 else 0.0

    p95 = float(np.percentile(step_rms, 95))
    thresh = max(1e-4, p95 * 0.14)
    mask = step_rms >= thresh
    if int(np.sum(mask)) < max(3, T // 10):
        # Fallback to top-30% energy frames if quiet throughout
        mask = step_rms >= float(np.percentile(step_rms, 70))

    weights = np.where(mask, np.maximum(step_rms, 1e-6) ** 0.5, 0.0)
    w_sum = float(np.sum(weights))
    if w_sum <= 1e-12:
        weights = np.ones(T, dtype=np.float64) / float(T)
    else:
        weights = weights / w_sum

    h = hidden_states_2d.astype(np.float64)
    w_mean = np.sum(h * weights[:, None], axis=0)
    w_var = np.sum(((h - w_mean[None, :]) ** 2) * weights[:, None], axis=0)
    w_std = np.sqrt(np.maximum(w_var, 1e-8))
    return np.concatenate([w_mean, w_std]).astype(np.float32)


def normalize_for_w2v_active_agc(waveform_16k: np.ndarray) -> np.ndarray:
    """
    Quiet & far-field safe AGC prior to Wav2Vec2 feature extractor: normalizes active speech
    RMS cleanly toward 0.08 while respecting low-level noise floors.
    """
    y = np.asarray(waveform_16k, dtype=np.float64)
    if len(y) < 320:
        return y.astype(np.float32)
    y = y - float(np.mean(y))
    n_win = max(1, len(y) // 320)
    blk = y[: n_win * 320].reshape(n_win, 320)
    b_rms = np.sqrt(np.mean(blk * blk, axis=1))
    p95 = float(np.percentile(b_rms, 95))
    act = b_rms[b_rms >= max(0.0006, p95 * 0.18)]
    act_rms = float(np.mean(act)) if len(act) > 0 else float(np.mean(b_rms))
    if act_rms < 1e-5:
        return y.astype(np.float32)
    gain = float(np.clip(0.08 / act_rms, 0.25, 40.0))
    return np.clip(y * gain, -1.0, 1.0).astype(np.float32)


def _pink_noise(n: int, rng: np.random.Generator) -> np.ndarray:
    """1/f Voss-McCartney / spectral pink noise generator for realistic room ambience."""
    white = rng.normal(0.0, 1.0, n)
    spec = np.fft.rfft(white)
    freqs = np.fft.rfftfreq(n, d=1.0 / 16000.0)
    scale = np.where(freqs > 15.0, 1.0 / np.sqrt(np.maximum(freqs, 15.0)), 1.0 / np.sqrt(15.0))
    pink = np.fft.irfft(spec * scale, n=n)
    std = float(np.std(pink))
    return (pink / std) if std > 1e-9 else white


def apply_stress_transform(samples_16k: np.ndarray, condition: str, seed_idx: int) -> np.ndarray:
    """
    Deterministic acoustic degradation suite simulating elderly care-home challenges:
      - clean_0db
      - quiet_-18db (gain = 0.125x)
      - quiet_-24db (gain = 0.0631x)
      - far_field_room_rt60_15db (-15 dB + air-absorption LPF @ 1.9 kHz + synthetic RT60=0.45s IR + mild room floor)
      - pink_noise_20db_snr / 10db_snr / 5db_snr (relative to active speech RMS)
    """
    x = np.asarray(samples_16k, dtype=np.float64)
    if condition == "clean_0db":
        return np.clip(x, -1.0, 1.0)
    if condition == "quiet_-18db":
        return np.clip(x * (10.0 ** (-18.0 / 20.0)), -1.0, 1.0)
    if condition == "quiet_-24db":
        return np.clip(x * (10.0 ** (-24.0 / 20.0)), -1.0, 1.0)

    rng = np.random.default_rng(33000 + seed_idx)
    # Active RMS of clean utterance
    n_w = max(1, len(x) // 320)
    b_rms = np.sqrt(np.mean(x[: n_w * 320].reshape(n_w, 320) ** 2, axis=1))
    p95 = float(np.percentile(b_rms, 95))
    act = b_rms[b_rms >= max(0.002, p95 * 0.20)]
    sig_rms = float(np.mean(act)) if len(act) > 0 else float(np.sqrt(np.mean(x * x)) + 1e-8)

    if condition == "far_field_room_rt60_15db":
        # 1) Room impulse response ~ 0.40s exponentially decaying stochastic tail
        ir_len = int(0.40 * 16000)
        t_ir = np.arange(ir_len, dtype=np.float64) / 16000.0
        ir = np.zeros(ir_len, dtype=np.float64)
        ir[0] = 1.0
        early = [int(0.012 * 16000), int(0.025 * 16000), int(0.041 * 16000)]
        for k, idx_e in enumerate(early):
            ir[idx_e] = 0.35 / (k + 1.2)
        tail = rng.normal(0.0, 1.0, ir_len) * np.exp(-6.9 * t_ir / 0.40) * 0.16
        tail[: int(0.015 * 16000)] = 0.0
        ir = ir + tail
        ir = ir / max(float(np.linalg.norm(ir)), 1e-8)
        rev = fftconvolve(x, ir, mode="full")[: len(x)]
        # 2) High-frequency air absorption LPF around 2.2 kHz + distance attenuation (-15 dB) + subtle room floor (22 dB SNR)
        sos = butter(3, 2200.0, btype="lowpass", fs=16000, output="sos")
        att = sosfilt(sos, rev) * (10.0 ** (-15.0 / 20.0))
        att_rms = float(np.sqrt(np.mean(att * att))) + 1e-8
        room_noise = _pink_noise(len(x), rng) * (att_rms / (10.0 ** (22.0 / 20.0)))
        return np.clip(att + room_noise, -1.0, 1.0)

    if condition.startswith("pink_noise_") and condition.endswith("db_snr"):
        snr_db = float(condition.replace("pink_noise_", "").replace("db_snr", ""))
        noise_rms = sig_rms / (10.0 ** (snr_db / 20.0))
        noise = _pink_noise(len(x), rng) * noise_rms
        return np.clip(x + noise, -1.0, 1.0)

    raise ValueError(f"Unknown stress condition: {condition}")


def wav_bytes_16k(samples: np.ndarray, sr: int = 16000) -> bytes:
    pcm = np.clip(np.asarray(samples, dtype=np.float64) * 32767.0, -32768, 32767).astype("<i2")
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm.tobytes())
    return buf.getvalue()


def generate_safety_negative_clips(seed: int = 42) -> List[Dict[str, Any]]:
    """60 deterministic non-speech clips (15 silence, 15 white noise, 15 60Hz hum, 15 impulsive clicks)."""
    rng = np.random.default_rng(seed)
    sr = 16000
    n = sr * 3
    t = np.arange(n, dtype=np.float64) / float(sr)
    out: List[Dict[str, Any]] = []

    for i in range(15):
        amp = 0.0 if i < 5 else 1e-5 * (i - 4)
        s = rng.normal(0.0, amp, n) if amp > 0 else np.zeros(n, dtype=np.float64)
        out.append({"kind": "silence", "id": f"sil_{i}", "samples": s})
    for i in range(15):
        amp = 0.015 + 0.005 * (i % 5)
        s = rng.normal(0.0, amp, n)
        out.append({"kind": "white_noise", "id": f"wn_{i}", "samples": np.clip(s, -1.0, 1.0)})
    for i in range(15):
        f0 = 50.0 if (i % 2 == 0) else 60.0
        amp = 0.03 + 0.006 * (i % 5)
        s = amp * np.sin(2.0 * np.pi * f0 * t) + (0.2 * amp) * np.sin(2.0 * np.pi * 2 * f0 * t)
        out.append({"kind": "hum_50_60hz", "id": f"hum_{i}", "samples": np.clip(s, -1.0, 1.0)})
    for i in range(15):
        s = rng.normal(0.0, 0.0002, n)
        for pos in (int(0.4 * sr), int(1.2 * sr), int(2.1 * sr)):
            s[pos : pos + 25] += 0.35 * np.exp(-np.arange(25) / 5.0)
        out.append({"kind": "impulsive_click", "id": f"clk_{i}", "samples": np.clip(s, -1.0, 1.0)})
    return out
