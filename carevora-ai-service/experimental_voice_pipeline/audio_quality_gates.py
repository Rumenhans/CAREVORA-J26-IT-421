"""
Isolated Audio Pipeline Ablations (Workstream 1 - Evaluation Only)
=================================================================
Provides clean experimental ablations without modifying production `audio_analyzer.py`
or `vocal_feature_extractor.py`:
  - Connected-speech laughing override handling (L0 vs L1 vs L2)
  - Unnormalized raw RMS gate (Q0: hardcoded 0.0045 frame / 0.0085 clip floor)
    vs truly noise-adaptive SNR frame VAD (Q1: frame floor max(0.0005, 2.1*noise_floor))
    vs Q2 soft far-field gain normalization + confidence damping
  - Low-volume & far-field elderly speech recovery
"""

import time
from typing import Any, Dict, Optional, Tuple

import numpy as np

import audio_analyzer
import vocal_feature_extractor as vfe


def extract_prod_summary(samples: np.ndarray, sample_rate: int) -> Dict[str, Any]:
    """Exact production summary (inherits hardcoded 0.0045 frame & 0.0085 clip RMS thresholds)."""
    return dict(audio_analyzer.extract_acoustic_summary_from_waveform(samples, sample_rate))


def extract_adaptive_summary(samples: np.ndarray, sample_rate: int) -> Dict[str, Any]:
    """
    Truly loudness-independent SNR-adaptive DSP summary for Q1/Q2 ablations.
    Uses adaptive ambient noise-floor tracking (`max(0.00035, 2.1 * est_floor)`) instead
    of production `audio_analyzer.py:286`'s hardcoded `0.0045` frame RMS floor, enabling
    clean quiet speech (`rms ~ 0.002-0.008`, SNR >= 3.2) to pass VAD while preserving
    rejection of digital silence, broadband white noise, and stationary 60 Hz hum.
    """
    if samples is None or len(samples) < 64 or sample_rate <= 0:
        return {
            "duration_sec": 0.0, "voiced_duration_sec": 0.0, "voiced_ratio": 0.0,
            "pause_ratio": 1.0, "rms_mean": 0.0, "rms_cv": 0.0, "noise_floor_rms": 0.0005,
            "snr_ratio": 0.0, "zcr_mean": 0.0, "zcr_std": 0.0, "f0_mean_hz": 0.0,
            "f0_cv": 0.0, "f0_jitter": 0.0, "f0_slope_hz_per_sec": 0.0,
            "harmonicity_mean": 0.0, "spectral_centroid_mean_hz": 0.0,
            "spectral_flatness_mean": 1.0, "high_freq_ratio_mean": 0.0,
            "burst_count": 0, "burst_rate_hz": 0.0, "active_burst_rate_hz": 0.0,
            "mean_burst_duration_ms": 0.0, "envelope_modulation": 0.0,
            "usable_audio": False, "has_non_zero_signal": False,
        }

    x = np.asarray(samples, dtype=np.float64)
    # Resample to 16 kHz cleanly for consistent frame math if needed
    if sample_rate != 16000:
        from scipy.signal import resample_poly
        import math
        g = math.gcd(int(sample_rate), 16000)
        x = resample_poly(x, 16000 // g, int(sample_rate) // g)
        sr = 16000
    else:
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
            "duration_sec": round(total_dur, 3), "voiced_duration_sec": 0.0, "voiced_ratio": 0.0,
            "pause_ratio": 1.0, "rms_mean": 0.0, "rms_cv": 0.0, "noise_floor_rms": 0.0004,
            "snr_ratio": 0.0, "zcr_mean": 0.0, "zcr_std": 0.0, "f0_mean_hz": 0.0,
            "f0_cv": 0.0, "f0_jitter": 0.0, "f0_slope_hz_per_sec": 0.0,
            "harmonicity_mean": 0.0, "spectral_centroid_mean_hz": 0.0,
            "spectral_flatness_mean": 1.0, "high_freq_ratio_mean": 0.0,
            "burst_count": 0, "burst_rate_hz": 0.0, "active_burst_rate_hz": 0.0,
            "mean_burst_duration_ms": 0.0, "envelope_modulation": 0.0,
            "usable_audio": False, "has_non_zero_signal": False,
        }

    # Vectorized ZCR + FFT spectral metrics across all frames at once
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
    flatness_arr = np.clip(np.exp(np.mean(np.log(bpow), axis=1)) / np.maximum(np.mean(bpow, axis=1), 1e-12), 0.0, 1.0)
    high_ratio_arr = np.clip(np.sum(pow_spec[:, hmask], axis=1) / np.maximum(tot_p, 1e-12), 0.0, 1.0)

    # Vectorized normalized autocorrelation pitch + harmonicity on active candidates
    f_centered = frames - np.mean(frames, axis=1, keepdims=True)
    fft_ac = np.fft.rfft(f_centered, n=1024, axis=1)
    ac = np.fft.irfft(fft_ac * np.conj(fft_ac), n=1024, axis=1)
    ac0 = np.maximum(ac[:, 0], 1e-12)
    min_lag = int(sr // 420)  # 38
    max_lag = int(sr // 75)   # 213
    lags = np.arange(min_lag, max_lag + 1)
    norm_ac = ac[:, lags] / ac0[:, None]
    best_rel = np.argmax(norm_ac, axis=1)
    harm_arr = np.clip(norm_ac[np.arange(n_frames), best_rel], 0.0, 1.0)
    f0_arr = sr / (lags[best_rel]).astype(np.float64)

    # Noise-floor estimation WITHOUT hardcoded 0.0045 clip clamp!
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
            "duration_sec": round(total_dur, 3), "voiced_duration_sec": 0.0, "voiced_ratio": 0.0,
            "pause_ratio": 1.0, "rms_mean": round(float(np.median(rms_arr)), 5), "rms_cv": 0.0,
            "noise_floor_rms": round(est_floor, 5), "snr_ratio": round(float(np.max(rms_arr)) / est_floor, 2),
            "zcr_mean": round(float(np.mean(zcr_arr)), 4), "zcr_std": round(float(np.std(zcr_arr)), 5),
            "f0_mean_hz": 0.0, "f0_cv": 0.0, "f0_jitter": 0.0, "f0_slope_hz_per_sec": 0.0,
            "harmonicity_mean": round(float(np.mean(harm_arr)), 3), "spectral_centroid_mean_hz": 0.0,
            "spectral_flatness_mean": round(float(np.mean(flatness_arr)), 3), "high_freq_ratio_mean": 0.0,
            "burst_count": 0, "burst_rate_hz": 0.0, "active_burst_rate_hz": 0.0,
            "mean_burst_duration_ms": 0.0, "envelope_modulation": 0.0,
            "usable_audio": False, "has_non_zero_signal": True,
        }

    v_rms = rms_arr[v_idx]
    rms_mean = float(np.mean(v_rms))
    rms_cv = float(np.std(v_rms) / rms_mean) if rms_mean > 1e-8 else 0.0
    snr_val = rms_mean / est_floor

    vf0_idx = v_idx[(harm_arr[v_idx] >= 0.30)]
    if len(vf0_idx) > 0:
        vf0 = f0_arr[vf0_idx]
        vts = vf0_idx.astype(np.float64) * hop_sec
        f0_mean = float(np.mean(vf0))
        f0_cv = float(np.std(vf0) / f0_mean) if f0_mean > 1.0 else 0.0
        f0_jitter = float(np.mean(np.abs(np.diff(vf0))) / max(f0_mean, 1.0)) if len(vf0) >= 2 else 0.0
        tm = float(np.mean(vts))
        den = float(np.sum((vts - tm) ** 2))
        f0_slope = float(np.sum((vts - tm) * (vf0 - f0_mean)) / den) if den > 1e-6 else 0.0
    else:
        f0_mean = f0_cv = f0_jitter = f0_slope = 0.0

    # Bursts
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

    return {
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


def check_laughter_override(
    feats: Dict[str, Any],
    mode: str = "L0_prod_override",
) -> Tuple[bool, str]:
    if mode == "L0_prod_override":
        cls_dsp = audio_analyzer.classify_from_acoustic_features(feats)
        hit = bool(cls_dsp.get("is_laughing_pattern", False))
        return hit, "prod_laugh_override" if hit else "ml_allowed"

    if mode == "L1_strict_staccato":
        burst_count = int(feats.get("burst_count", 0) or 0)
        active_burst_rate = float(feats.get("active_burst_rate_hz", feats.get("burst_rate_hz", 0.0)) or 0.0)
        burst_dur_ms = float(feats.get("mean_burst_duration_ms", 0.0) or 0.0)
        pause_ratio = float(feats.get("pause_ratio", 0.0) or 0.0)
        env_mod = float(feats.get("envelope_modulation", 0.0) or 0.0)
        rms_cv = float(feats.get("rms_cv", 0.0) or 0.0)
        f0_mean = float(feats.get("f0_mean_hz", 0.0) or 0.0)
        f0_jitter = float(feats.get("f0_jitter", 0.0) or 0.0)
        f0_slope = float(feats.get("f0_slope_hz_per_sec", 0.0) or 0.0)
        centroid = float(feats.get("spectral_centroid_mean_hz", 0.0) or 0.0)
        high_ratio = float(feats.get("high_freq_ratio_mean", 0.0) or 0.0)

        strict_hit = (
            burst_count >= 7
            and active_burst_rate >= 3.5
            and burst_dur_ms <= 145.0
            and pause_ratio >= 0.42
            and env_mod >= 0.65
            and rms_cv >= 0.58
            and f0_mean >= 185.0
            and f0_jitter < 0.060
            and f0_slope > -5.0
            and centroid >= 500.0
            and high_ratio >= 0.25
        )
        return bool(strict_hit), "strict_staccato_laughter" if strict_hit else "ml_allowed"

    if mode == "L2_ml_priority_no_bypass":
        has_rich_vocal_timbre = (
            float(feats.get("zcr_std", 0.0) or 0.0) >= 0.008
            or float(feats.get("spectral_flatness_mean", 0.0) or 0.0) >= 0.004
        )
        if has_rich_vocal_timbre:
            return False, "ml_allowed_connected_speech"
        cls_dsp = audio_analyzer.classify_from_acoustic_features(feats)
        hit = bool(cls_dsp.get("is_laughing_pattern", False))
        return hit, "synthetic_narrowband_laughter" if hit else "ml_allowed"

    raise ValueError(f"Unknown laugh mode: {mode}")


def check_audio_quality_gate(
    feats: Dict[str, Any],
    mode: str = "Q0_prod_raw_rms",
) -> Tuple[bool, str]:
    if not feats.get("has_non_zero_signal", True):
        return False, "no_non_zero_signal"

    if mode == "Q0_prod_raw_rms":
        ok = bool(feats.get("usable_audio", False))
        return ok, "ok" if ok else "prod_usable_audio_false"

    if mode in ("Q1_vad_snr_adaptive", "Q2_vad_snr_soft_norm"):
        rms_mean = float(feats.get("rms_mean", 0.0) or 0.0)
        snr_val = float(feats.get("snr_ratio", 0.0) or 0.0)
        voiced_dur = float(feats.get("voiced_duration_sec", 0.0) or 0.0)
        voiced_ratio = float(feats.get("voiced_ratio", 0.0) or 0.0)
        harm_mean = float(feats.get("harmonicity_mean", 0.0) or 0.0)
        raw_flat = feats.get("spectral_flatness_mean")
        flatness_mean = 1.0 if raw_flat is None else float(raw_flat)
        zcr_mean = float(feats.get("zcr_mean", 0.0) or 0.0)
        f0_cv = float(feats.get("f0_cv", 0.0) or 0.0)
        rms_cv = float(feats.get("rms_cv", 0.0) or 0.0)
        env_mod = float(feats.get("envelope_modulation", 0.0) or 0.0)
        burst_count = int(feats.get("burst_count", 0) or 0)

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

        if mode == "Q2_vad_snr_soft_norm" and rms_mean < 0.014:
            return True, "soft_far_field_admitted"
        return True, "ok"

    raise ValueError(f"Unknown quality mode: {mode}")


def run_experimental_inference(
    samples: np.ndarray,
    sr: int,
    model_payload: Dict[str, Any],
    quality_mode: str = "Q1_vad_snr_adaptive",
    laugh_mode: str = "L2_ml_priority_no_bypass",
    apply_ambient_gate: bool = False,
    precomputed_feats: Optional[Dict[str, Any]] = None,
    precomputed_vec: Optional[np.ndarray] = None,
) -> Dict[str, Any]:
    t0 = time.perf_counter()
    if precomputed_feats is not None:
        feats = precomputed_feats
    elif quality_mode == "Q0_prod_raw_rms":
        feats = extract_prod_summary(samples, sr)
    else:
        feats = extract_adaptive_summary(samples, sr)

    q_ok, q_reason = check_audio_quality_gate(feats, mode=quality_mode)
    if not q_ok:
        return {
            "accepted": False,
            "profile": "INSUFFICIENT",
            "reason": q_reason,
            "confidence": 0.0,
            "probabilities": {},
            "latency_ms": (time.perf_counter() - t0) * 1000.0,
        }

    is_soft_far_field = q_reason == "soft_far_field_admitted"
    laugh_hit, laugh_reason = check_laughter_override(feats, mode=laugh_mode)
    if laugh_hit:
        cls_dsp = audio_analyzer.classify_from_acoustic_features(feats)
        return {
            "accepted": True,
            "profile": cls_dsp["profile"],
            "reason": laugh_reason,
            "confidence": float(cls_dsp["confidence"]),
            "probabilities": dict(cls_dsp["probabilities"]),
            "used_ml": False,
            "latency_ms": (time.perf_counter() - t0) * 1000.0,
        }

    if quality_mode == "Q2_vad_snr_soft_norm" and is_soft_far_field:
        raw_rms = max(float(feats.get("rms_mean", 0.0) or 0.0), 1e-5)
        gain = min(18.0, max(1.0, 0.055 / raw_rms))
        proc_samples = np.clip(samples.astype(np.float64) * gain, -1.0, 1.0)
        feat_res = vfe.extract_features_from_waveform(proc_samples, sr)
        vec = feat_res[0] if feat_res is not None else None
    elif precomputed_vec is not None:
        vec = precomputed_vec
    else:
        feat_res = vfe.extract_features_from_waveform(samples, sr)
        vec = feat_res[0] if feat_res is not None else None

    if vec is None:
        return {
            "accepted": False,
            "profile": "INSUFFICIENT",
            "reason": "feature_extraction_failed",
            "confidence": 0.0,
            "probabilities": {},
            "latency_ms": (time.perf_counter() - t0) * 1000.0,
        }

    pipe = model_payload["model"]
    classes = list(model_payload.get("classes", pipe.classes_))
    probs = pipe.predict_proba(vec.reshape(1, -1))[0].astype(np.float64)

    if quality_mode == "Q2_vad_snr_soft_norm" and is_soft_far_field:
        probs = np.power(np.maximum(probs, 1e-9), 0.85)
        probs = probs / np.sum(probs)

    sorted_idx = np.argsort(probs)[::-1]
    top_idx = int(sorted_idx[0])
    second_idx = int(sorted_idx[1]) if len(sorted_idx) > 1 else top_idx
    top_prob = float(probs[top_idx])
    margin = top_prob - float(probs[second_idx])

    if apply_ambient_gate:
        snr_cur = float(feats.get("snr_ratio", 0.0) or 0.0)
        rms_cur = float(feats.get("rms_mean", 0.0) or 0.0)
        bursts_cur = int(feats.get("burst_count", 0) or 0)
        low_evidence = (
            (top_prob < 0.42 and (snr_cur < 5.0 or bursts_cur < 1 or margin < 0.08))
            or (snr_cur < 4.5 or rms_cur < 0.0085)
        )
        if (top_prob < 0.28 and margin < 0.04 and float(feats.get("voiced_duration_sec", 0.0)) < 0.8) or low_evidence:
            return {
                "accepted": False,
                "profile": "INSUFFICIENT",
                "reason": "prod_low_evidence_ambient",
                "confidence": 0.0,
                "probabilities": {},
                "latency_ms": (time.perf_counter() - t0) * 1000.0,
            }

    pmap = {str(c): float(p) for c, p in zip(classes, probs)}
    return {
        "accepted": True,
        "profile": str(classes[top_idx]),
        "reason": q_reason,
        "confidence": top_prob,
        "probabilities": pmap,
        "used_ml": True,
        "latency_ms": (time.perf_counter() - t0) * 1000.0,
    }
