"""
CAREVORA Phase V3.1 Controlled Voice Reliability Helpers
========================================================
Modular signal-quality gates, None-safe numerical accessors, adaptive VAD/SNR
extraction, and connected-speech non-bypass logic promoted from validated Phase V2
experiments (`experimental_voice_pipeline/audio_quality_gates.py`) without altering
any trained model weights or legacy production defaults.
"""

import math
from typing import Any, Callable, Dict, Tuple

import numpy as np


def safe_float(mapping: Dict[str, Any], key: str, default: float = 0.0) -> float:
    """Explicit None check so exact numeric 0.0 never coerces via `or default`."""
    raw = mapping.get(key)
    if raw is None:
        return float(default)
    try:
        val = float(raw)
        if not math.isfinite(val):
            return float(default)
        return val
    except (TypeError, ValueError):
        return float(default)


def safe_int(mapping: Dict[str, Any], key: str, default: int = 0) -> int:
    """Explicit None check so exact integer 0 never coerces via `or default`."""
    raw = mapping.get(key)
    if raw is None:
        return int(default)
    try:
        return int(raw)
    except (TypeError, ValueError):
        return int(default)


def extract_adaptive_summary_v2(samples: np.ndarray, sample_rate: int) -> Dict[str, Any]:
    """
    Noise-adaptive 16 kHz vectorized acoustic summary using percentile noise-floor
    tracking (`max(0.0005, est_floor * 2.1)`) instead of hardcoded 0.0045/0.0085 RMS
    floors, preserving quiet and far-field speech while tracking SNR and harmonicity.
    """
    if samples is None or len(samples) < 64 or sample_rate <= 0:
        return {
            "duration_sec": 0.0,
            "voiced_duration_sec": 0.0,
            "voiced_ratio": 0.0,
            "pause_ratio": 1.0,
            "rms_mean": 0.0,
            "rms_cv": 0.0,
            "noise_floor_rms": 0.0005,
            "snr_ratio": 0.0,
            "zcr_mean": 0.0,
            "zcr_std": 0.0,
            "f0_mean_hz": 0.0,
            "f0_std_hz": 0.0,
            "f0_cv": 0.0,
            "f0_jitter": 0.0,
            "f0_slope_hz_per_sec": 0.0,
            "harmonicity_mean": 0.0,
            "spectral_centroid_mean_hz": 0.0,
            "spectral_flatness_mean": 1.0,
            "high_freq_ratio_mean": 0.0,
            "burst_count": 0,
            "burst_rate_hz": 0.0,
            "active_burst_rate_hz": 0.0,
            "mean_burst_duration_ms": 0.0,
            "envelope_modulation": 0.0,
            "usable_audio": False,
            "has_non_zero_signal": False,
        }

    x = np.asarray(samples, dtype=np.float64)
    if sample_rate != 16000:
        from scipy.signal import resample_poly

        g = math.gcd(int(sample_rate), 16000)
        x = resample_poly(x, 16000 // g, int(sample_rate) // g)
    sr = 16000

    win_len = 512
    hop_len = 256
    hop_sec = hop_len / float(sr)
    if len(x) < win_len:
        pad = np.zeros(win_len, dtype=np.float64)
        pad[: len(x)] = x
        x = pad

    n_frames = 1 + (len(x) - win_len) // hop_len
    idx = np.arange(win_len)[None, :] + (np.arange(n_frames) * hop_len)[:, None]
    frames = x[idx]
    rms_arr = np.sqrt(np.mean(frames * frames, axis=1))
    has_non_zero = bool(np.any(rms_arr > 0.0002))
    total_dur = max(len(x) / float(sr), n_frames * hop_sec)

    if not has_non_zero:
        return {
            "duration_sec": round(total_dur, 3),
            "voiced_duration_sec": 0.0,
            "voiced_ratio": 0.0,
            "pause_ratio": 1.0,
            "rms_mean": 0.0,
            "rms_cv": 0.0,
            "noise_floor_rms": 0.0004,
            "snr_ratio": 0.0,
            "zcr_mean": 0.0,
            "zcr_std": 0.0,
            "f0_mean_hz": 0.0,
            "f0_std_hz": 0.0,
            "f0_cv": 0.0,
            "f0_jitter": 0.0,
            "f0_slope_hz_per_sec": 0.0,
            "harmonicity_mean": 0.0,
            "spectral_centroid_mean_hz": 0.0,
            "spectral_flatness_mean": 1.0,
            "high_freq_ratio_mean": 0.0,
            "burst_count": 0,
            "burst_rate_hz": 0.0,
            "active_burst_rate_hz": 0.0,
            "mean_burst_duration_ms": 0.0,
            "envelope_modulation": 0.0,
            "usable_audio": False,
            "has_non_zero_signal": False,
        }

    signs = frames >= 0.0
    zcr_arr = np.sum(signs[:, 1:] != signs[:, :-1], axis=1) / float(win_len - 1)

    hann = np.hanning(win_len)[None, :]
    spec = np.fft.rfft(frames * hann, n=512, axis=1)
    pow_spec = (np.abs(spec) ** 2) + 1e-12
    freqs = np.fft.rfftfreq(512, d=1.0 / sr)
    bmask = (freqs >= 75.0) & (freqs <= 6000.0)
    hmask = bmask & (freqs >= 1500.0)
    bfreqs = freqs[bmask][None, :]
    bpow = pow_spec[:, bmask]
    tot_p = np.sum(bpow, axis=1)
    bmag = np.sqrt(bpow)
    centroid_arr = np.sum(bfreqs * bmag, axis=1) / np.maximum(np.sum(bmag, axis=1), 1e-12)
    flatness_arr = np.clip(
        np.exp(np.mean(np.log(bpow), axis=1)) / np.maximum(np.mean(bpow, axis=1), 1e-12),
        0.0,
        1.0,
    )
    high_ratio_arr = np.clip(np.sum(pow_spec[:, hmask], axis=1) / np.maximum(tot_p, 1e-12), 0.0, 1.0)

    f_centered = frames - np.mean(frames, axis=1, keepdims=True)
    fft_ac = np.fft.rfft(f_centered, n=1024, axis=1)
    ac = np.fft.irfft(fft_ac * np.conj(fft_ac), n=1024, axis=1)
    ac0 = np.maximum(ac[:, 0], 1e-12)
    min_lag = int(sr // 420)
    max_lag = int(sr // 75)
    lags = np.arange(min_lag, max_lag + 1)
    norm_ac = ac[:, lags] / ac0[:, None]
    best_rel = np.argmax(norm_ac, axis=1)
    harm_arr = np.clip(norm_ac[np.arange(n_frames), best_rel], 0.0, 1.0)
    f0_arr = sr / lags[best_rel].astype(np.float64)

    quiet_or_flat = rms_arr[(rms_arr > 0.0001) & ((flatness_arr > 0.55) | (rms_arr <= np.percentile(rms_arr, 25)))]
    if len(quiet_or_flat) > 0:
        est_floor = max(0.00025, float(np.percentile(quiet_or_flat, 25)))
    else:
        est_floor = max(0.00025, float(np.percentile(rms_arr, 10)) * 0.4)
    active_thresh = max(0.0005, est_floor * 2.1)

    voiced_mask = (rms_arr >= active_thresh) & ((harm_arr >= 0.30) | (flatness_arr <= 0.52))
    v_idx = np.where(voiced_mask)[0]
    voiced_dur = len(v_idx) * hop_sec
    voiced_ratio = len(v_idx) / float(n_frames)
    pause_ratio = 1.0 - voiced_ratio

    if len(v_idx) == 0:
        return {
            "duration_sec": round(total_dur, 3),
            "voiced_duration_sec": 0.0,
            "voiced_ratio": 0.0,
            "pause_ratio": 1.0,
            "rms_mean": round(float(np.median(rms_arr)), 5),
            "rms_cv": 0.0,
            "noise_floor_rms": round(est_floor, 5),
            "snr_ratio": round(float(np.max(rms_arr)) / est_floor, 2),
            "zcr_mean": round(float(np.mean(zcr_arr)), 4),
            "zcr_std": round(float(np.std(zcr_arr)), 5),
            "f0_mean_hz": 0.0,
            "f0_std_hz": 0.0,
            "f0_cv": 0.0,
            "f0_jitter": 0.0,
            "f0_slope_hz_per_sec": 0.0,
            "harmonicity_mean": round(float(np.mean(harm_arr)), 3),
            "spectral_centroid_mean_hz": 0.0,
            "spectral_flatness_mean": round(float(np.mean(flatness_arr)), 3),
            "high_freq_ratio_mean": 0.0,
            "burst_count": 0,
            "burst_rate_hz": 0.0,
            "active_burst_rate_hz": 0.0,
            "mean_burst_duration_ms": 0.0,
            "envelope_modulation": 0.0,
            "usable_audio": False,
            "has_non_zero_signal": True,
        }

    v_rms = rms_arr[v_idx]
    rms_mean = float(np.mean(v_rms))
    rms_cv = float(np.std(v_rms) / rms_mean) if rms_mean > 1e-8 else 0.0
    snr_val = rms_mean / est_floor

    vf0_idx = v_idx[harm_arr[v_idx] >= 0.30]
    if len(vf0_idx) > 0:
        vf0 = f0_arr[vf0_idx]
        vts = vf0_idx.astype(np.float64) * hop_sec
        f0_mean = float(np.mean(vf0))
        f0_std = float(np.std(vf0))
        f0_cv = float(f0_std / f0_mean) if f0_mean > 1.0 else 0.0
        f0_jitter = float(np.mean(np.abs(np.diff(vf0))) / max(f0_mean, 1.0)) if len(vf0) >= 2 else 0.0
        tm = float(np.mean(vts))
        den = float(np.sum((vts - tm) ** 2))
        f0_slope = float(np.sum((vts - tm) * (vf0 - f0_mean)) / den) if den > 1e-6 else 0.0
    else:
        f0_mean = f0_std = f0_cv = f0_jitter = f0_slope = 0.0

    peak_rms = float(np.max(v_rms))
    b_on = max(active_thresh, peak_rms * 0.42)
    b_off = max(active_thresh * 0.75, peak_rms * 0.25)
    burst_count = 0
    in_b = False
    st = 0
    first_st = None
    last_en = 0.0
    b_durs = []
    for i in range(n_frames):
        if not in_b and voiced_mask[i] and rms_arr[i] >= b_on:
            in_b = True
            st = i
            if first_st is None:
                first_st = i * hop_sec
            burst_count += 1
        elif in_b and ((not voiced_mask[i]) or rms_arr[i] < b_off):
            in_b = False
            last_en = i * hop_sec
            b_durs.append(max(hop_sec * 1000.0, (i - st) * hop_sec * 1000.0))
    if in_b:
        last_en = n_frames * hop_sec
        b_durs.append(max(hop_sec * 1000.0, (n_frames - st) * hop_sec * 1000.0))

    mean_burst_dur = float(np.mean(b_durs)) if b_durs else 0.0
    burst_rate = burst_count / total_dur if total_dur > 0.2 else 0.0
    active_span = max(0.6, last_en - first_st) if (first_st is not None and last_en > first_st) else total_dur
    active_burst_rate = burst_count / active_span if active_span > 0.2 else burst_rate

    p10 = float(np.percentile(rms_arr, 10))
    p90 = float(np.percentile(rms_arr, 90))
    env_mod = float(np.clip((p90 - p10) / p90, 0.0, 1.0)) if p90 > 1e-8 else 0.0

    summary = {
        "duration_sec": round(total_dur, 3),
        "voiced_duration_sec": round(voiced_dur, 3),
        "voiced_ratio": round(voiced_ratio, 3),
        "pause_ratio": round(pause_ratio, 3),
        "rms_mean": round(rms_mean, 5),
        "rms_cv": round(rms_cv, 3),
        "noise_floor_rms": round(est_floor, 5),
        "snr_ratio": round(snr_val, 2),
        "zcr_mean": round(float(np.mean(zcr_arr[v_idx])), 4),
        "zcr_std": round(float(np.std(zcr_arr[v_idx])), 5),
        "f0_mean_hz": round(f0_mean, 1),
        "f0_std_hz": round(f0_std, 1),
        "f0_cv": round(f0_cv, 4),
        "f0_jitter": round(f0_jitter, 4),
        "f0_slope_hz_per_sec": round(f0_slope, 2),
        "harmonicity_mean": round(float(np.mean(harm_arr[v_idx])), 3),
        "spectral_centroid_mean_hz": round(float(np.mean(centroid_arr[v_idx])), 1),
        "spectral_flatness_mean": round(float(np.mean(flatness_arr[v_idx])), 3),
        "high_freq_ratio_mean": round(float(np.mean(high_ratio_arr[v_idx])), 3),
        "burst_count": int(burst_count),
        "burst_rate_hz": round(burst_rate, 2),
        "active_burst_rate_hz": round(active_burst_rate, 2),
        "mean_burst_duration_ms": round(mean_burst_dur, 1),
        "envelope_modulation": round(env_mod, 3),
        "usable_audio": True,
        "has_non_zero_signal": True,
    }
    ok, _ = check_audio_quality_gate_v2(summary)
    summary["usable_audio"] = bool(ok)
    return summary


def check_audio_quality_gate_v2(feats: Dict[str, Any]) -> Tuple[bool, str]:
    """
    Adaptive speech-quality gate (V3.1 P2): admits quiet/far-field voiced speech
    while strictly rejecting digital silence, broadband noise, 50/60 Hz hum, and
    micro-clicks. Uses explicit None checks so zero values never falsy-coerce.
    """
    if not bool(feats.get("has_non_zero_signal", True)):
        return False, "no_non_zero_signal"

    rms_mean = safe_float(feats, "rms_mean", 0.0)
    snr_val = safe_float(feats, "snr_ratio", 0.0)
    voiced_dur = safe_float(feats, "voiced_duration_sec", 0.0)
    voiced_ratio = safe_float(feats, "voiced_ratio", 0.0)
    harm_mean = safe_float(feats, "harmonicity_mean", 0.0)
    flatness_mean = safe_float(feats, "spectral_flatness_mean", 1.0)
    zcr_mean = safe_float(feats, "zcr_mean", 0.0)
    f0_cv = safe_float(feats, "f0_cv", 0.0)
    rms_cv = safe_float(feats, "rms_cv", 0.0)
    env_mod = safe_float(feats, "envelope_modulation", 0.0)
    burst_count = safe_int(feats, "burst_count", 0)

    if rms_mean < 0.0005:
        return False, "below_quantization_floor"
    if voiced_dur < 0.40:
        return False, "insufficient_voiced_duration"
    if snr_val < 3.2:
        return False, "low_snr"
    if flatness_mean > 0.60 or (harm_mean < 0.35 and flatness_mean > 0.48):
        return False, "non_tonal_broadband_noise"
    if zcr_mean > 0.36:
        return False, "excessive_high_zcr_noise"
    if burst_count <= 1 and voiced_ratio > 0.82 and rms_cv < 0.06 and f0_cv < 0.012 and env_mod < 0.15:
        return False, "stationary_hum"
    if (f0_cv < 0.014 and snr_val < 12.0 and burst_count <= 2) or (f0_cv < 0.008 and burst_count <= 2):
        return False, "mechanical_drone"

    return True, "ok"


def should_bypass_ml_for_laughter_v2(
    feats: Dict[str, Any],
    dsp_cls_res: Dict[str, Any],
) -> Tuple[bool, str]:
    """
    Connected speech priority (L2_ml_priority_no_bypass): avoids letting
    multi-syllable conversational speech get hijacked by DSP laughter rules,
    while preserving genuine narrowband/staccato synthetic laughter fixtures.
    """
    zcr_std = safe_float(feats, "zcr_std", 0.0)
    flatness = safe_float(feats, "spectral_flatness_mean", 0.0)
    has_rich_vocal_timbre = (zcr_std >= 0.008) or (flatness >= 0.004)
    if has_rich_vocal_timbre:
        return False, "ml_allowed_connected_speech"

    hit = bool(dsp_cls_res.get("is_laughing_pattern", False))
    return hit, ("synthetic_narrowband_laughter" if hit else "ml_allowed")


def classify_from_acoustic_features_v3_1(
    feats: Dict[str, Any],
    legacy_classifier_fn: Callable[[Dict[str, Any]], Dict[str, Any]],
) -> Dict[str, Any]:
    """
    Wraps legacy DSP feature classification with None-safe zero preservation so
    `spectral_flatness_mean = 0.0` (pure harmonic tone) is never coerced to 1.0,
    and rejects low-SNR / broadband noise strictly before returning emotion scores.
    """
    if not feats:
        return legacy_classifier_fn(feats)

    normalized = dict(feats)
    raw_flat = normalized.get("spectral_flatness_mean")
    flatness = 1.0 if raw_flat is None else safe_float(normalized, "spectral_flatness_mean", 1.0)
    harm = safe_float(normalized, "harmonicity_mean", 0.0)
    voiced_dur = safe_float(normalized, "voiced_duration_sec", 0.0)
    has_non_zero = bool(normalized.get("has_non_zero_signal", True))

    if (not has_non_zero) or (not bool(normalized.get("usable_audio", False))) or (voiced_dur < 0.45):
        reason = (
            "No active microphone signal detected."
            if not has_non_zero
            else (
                "Background noise without clear vocal periodicity; cannot classify emotion reliably."
                if (flatness > 0.58 or harm < 0.28)
                else "Insufficient clear vocal duration to estimate emotion."
            )
        )
        return {
            "profile": "INSUFFICIENT",
            "label": "Insufficient Audio" if has_non_zero else "No Audio Input",
            "score": 0.0,
            "confidence": 0.0,
            "is_reliable": False,
            "is_laughing_pattern": False,
            "status": "no_speech" if not has_non_zero else "insufficient_audio",
            "status_note": reason,
            "probabilities": {"INSUFFICIENT": 1.0},
        }

    # If spectral_flatness_mean is exact 0.0, legacy `or 1.0` would treat it as 1.0 (white noise).
    # Pass an epsilon > 0.0 only inside the legacy call when flatness == 0.0 so pure harmonics aren't mislabeled.
    if flatness == 0.0:
        normalized["spectral_flatness_mean"] = 1e-6

    return legacy_classifier_fn(normalized)
