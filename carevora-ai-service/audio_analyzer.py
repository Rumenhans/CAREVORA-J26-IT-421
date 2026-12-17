import io
import math
import os
import re
import wave
import contextlib
import contextvars
import threading
import joblib
import numpy as np
from typing import Optional

from voice_pipeline_v3_1 import (
    check_audio_quality_gate_v2,
    classify_from_acoustic_features_v3_1,
    extract_adaptive_summary_v2,
    safe_float as _v31_safe_float,
    should_bypass_ml_for_laughter_v2,
)

# Set thread constraints to prevent Windows OpenBLAS memory allocation error
os.environ["OPENBLAS_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"
os.environ["OMP_NUM_THREADS"] = "1"

# CREMA-D Emotion Acoustic Reference Norms: ANG, DIS, FEA, HAP, NEU, SAD, plus INSUFFICIENT
ACOUSTIC_PROFILES = {
    'HAP': {'pitch_variability': 0.85, 'speech_rate': 0.78, 'valence': 0.90, 'label': 'Happy'},
    'NEU': {'pitch_variability': 0.65, 'speech_rate': 0.60, 'valence': 0.70, 'label': 'Calm'},
    'SAD': {'pitch_variability': 0.35, 'speech_rate': 0.38, 'valence': 0.30, 'label': 'Sad'},
    'FEA': {'pitch_variability': 0.75, 'speech_rate': 0.82, 'valence': 0.40, 'label': 'Fear'},
    'ANG': {'pitch_variability': 0.90, 'speech_rate': 0.88, 'valence': 0.25, 'label': 'Angry'},
    'DIS': {'pitch_variability': 0.50, 'speech_rate': 0.45, 'valence': 0.20, 'label': 'Confused'},
    'INSUFFICIENT': {'pitch_variability': 0.0, 'speech_rate': 0.0, 'valence': 0.50, 'label': 'Insufficient Audio'},
}

# CREMA-D grounded 30-dim centroids directly derived from train.csv (only for explicit 30-PCA vector tests/demo)
PCA_CENTROIDS = {
    'HAP': [12.9367, 6.5247, -1.7251, -3.1493, -0.4824, -0.58, 1.6963, -0.6212, 0.6283, -0.2003, -0.7032, 0.6176, 0.0739, -0.0697, 0.9088, -0.5686, -0.1907, -0.4346, -0.1886, -0.1372, -0.5231, 0.3175, 0.6243, 0.251, 0.2596, -0.8061, -0.3706, 0.1008, 0.1282, -0.1513],
    'NEU': [-13.2904, 2.0243, -2.8665, 0.7958, -0.6923, -0.506, -0.6722, 2.0207, 0.818, -0.0531, -0.1764, 0.2818, -1.3357, 0.1279, 0.4925, -0.305, 0.0229, -0.2576, -0.8404, 0.7331, 0.9398, 0.75, -0.0598, 0.2509, 0.3134, 0.3626, -0.3183, -0.9274, -0.2958, -0.0877],
    'SAD': [-33.0869, -7.6806, 0.6931, 0.8801, 0.4602, 0.407, 0.3405, -0.5974, 0.3499, -0.1709, -0.2201, -0.2905, 0.2209, 0.0674, -0.2195, 0.2713, 0.0119, 0.0721, -0.151, -0.2109, -0.0159, -0.0275, -0.0671, -0.1144, 0.0237, 0.0159, 0.217, -0.0546, 0.1763, 0.2181],
    'ANG': [44.8664, -2.0976, 0.5762, 1.307, 0.5901, 0.1482, -2.1339, 1.1256, -0.8351, 1.0377, 0.9607, -0.6397, 0.7077, -0.2034, -0.6022, 0.2589, 0.3291, 0.6839, 0.3405, 0.2262, 0.4875, -0.0185, -0.3693, 0.2316, -0.2581, 0.0907, 0.4553, 0.2756, 0.1118, 0.3007],
    'FEA': [-3.9249, -1.6006, 2.2355, -0.1721, 1.2217, 0.9165, 1.2107, -2.3782, 0.1381, -0.6668, 0.3426, 0.0683, 0.9375, 0.1729, -0.3243, 0.6961, 0.4712, -0.5238, -0.5086, -0.8529, -0.4887, -0.1545, 0.3169, -0.6304, 0.1926, -0.0321, -0.4158, 0.0359, 0.1967, 0.0464],
    'DIS': [-9.7283, 3.3158, 0.851, 0.4104, -1.5233, -0.6982, -0.6864, 0.6669, -0.7786, 0.1854, -0.3962, 0.2281, -0.5938, 0.107, 0.1094, -0.5999, -0.3996, 0.7719, 0.949, 0.1267, -0.268, -0.7287, -0.4901, 0.2132, -0.2839, 0.5266, 0.3441, 0.4246, 0.039, 0.1226],
}

from vocal_feature_extractor import (
    extract_features_from_waveform as extract_ravdess_features_from_waveform,
    extract_speaker_embedding_from_feature_vector,
    verify_speaker_against_profile,
)

MODEL_PATH = os.path.join(os.path.dirname(__file__), "models", "carevora_vocal_model.joblib")
RAVDESS_MODEL_PATH = os.path.join(os.path.dirname(__file__), "models", "carevora_vocal_ravdess_model.joblib")
SINHALA_HYBRID_MODEL_PATH = os.path.join(os.path.dirname(__file__), "models", "carevora_vocal_sinhala_model.joblib")
_VOCAL_MODEL_DATA = None
_RAVDESS_MODEL_DATA = None
_SINHALA_HYBRID_MODEL_DATA = None

DEFAULT_VOICE_PIPELINE = "legacy"
_VALID_VOICE_PIPELINES = ("legacy", "v3_1_p2")

_voice_pipeline_override_ctx: contextvars.ContextVar[Optional[str]] = contextvars.ContextVar(
    "_carevora_voice_pipeline_override",
    default=None,
)
_voice_quarantine_sinhala_ctx: contextvars.ContextVar[Optional[bool]] = contextvars.ContextVar(
    "_carevora_voice_quarantine_sinhala",
    default=None,
)
_voice_flags_ctx: contextvars.ContextVar[Optional[dict]] = contextvars.ContextVar(
    "_carevora_voice_flags_override",
    default=None,
)

_voice_telemetry_lock = threading.Lock()
_voice_telemetry = {
    "legacy_calls": 0,
    "v3_1_calls": 0,
    "v3_1_accepted": 0,
    "v3_1_rejected_gate": 0,
    "v3_1_rejected_low_confidence": 0,
    "v3_1_laughter_bypass_prevented": 0,
    "v3_1_sinhala_quarantined": 0,
    "v3_1_ravdess_used": 0,
    "v3_1_sinhala_used": 0,
    "enroll_v3_1_calls": 0,
    "enroll_v3_1_success": 0,
    "enroll_v3_1_rejected": 0,
}


def _record_voice_telemetry(key: str) -> None:
    with _voice_telemetry_lock:
        _voice_telemetry[key] = _voice_telemetry.get(key, 0) + 1


def reset_voice_telemetry() -> None:
    with _voice_telemetry_lock:
        for k in list(_voice_telemetry.keys()):
            _voice_telemetry[k] = 0


def get_voice_telemetry() -> dict:
    with _voice_telemetry_lock:
        return dict(_voice_telemetry)


@contextlib.contextmanager
def use_voice_pipeline_override(
    pipeline: Optional[str] = None,
    quarantine_sinhala: Optional[bool] = None,
    use_adaptive_vad: Optional[bool] = None,
    use_laughter_fix: Optional[bool] = None,
    use_flatness_fix: Optional[bool] = None,
):
    """
    Request-scoped ContextVar override for controlled V3.1 pilot traffic & ablations.
    Concurrent requests execute in isolated contexts without cross-request leakage.
    """
    normalized = pipeline.strip().lower() if isinstance(pipeline, str) else None
    if normalized not in _VALID_VOICE_PIPELINES:
        normalized = None

    flags_dict = None
    if any(x is not None for x in (use_adaptive_vad, use_laughter_fix, use_flatness_fix)):
        flags_dict = {
            "use_adaptive_vad": use_adaptive_vad,
            "use_laughter_fix": use_laughter_fix,
            "use_flatness_fix": use_flatness_fix,
        }

    t1 = _voice_pipeline_override_ctx.set(normalized)
    t2 = _voice_quarantine_sinhala_ctx.set(quarantine_sinhala)
    t3 = _voice_flags_ctx.set(flags_dict)
    try:
        yield
    finally:
        _voice_flags_ctx.reset(t3)
        _voice_quarantine_sinhala_ctx.reset(t2)
        _voice_pipeline_override_ctx.reset(t1)


def get_configured_voice_pipeline() -> str:
    ctx_val = _voice_pipeline_override_ctx.get()
    if ctx_val in _VALID_VOICE_PIPELINES:
        return ctx_val

    env_val = os.environ.get("CAREVORA_VOICE_PIPELINE", "").strip().lower()
    if env_val in _VALID_VOICE_PIPELINES:
        return env_val

    if os.environ.get("CAREVORA_ENABLE_VOICE_P2", "").strip().lower() == "true":
        return "v3_1_p2"

    return DEFAULT_VOICE_PIPELINE


def get_voice_quarantine_sinhala(pipeline: Optional[str] = None) -> bool:
    pipe = pipeline or get_configured_voice_pipeline()
    if pipe != "v3_1_p2":
        ctx_q = _voice_quarantine_sinhala_ctx.get()
        return bool(ctx_q) if ctx_q is not None else False
    ctx_q = _voice_quarantine_sinhala_ctx.get()
    if ctx_q is not None:
        return bool(ctx_q)
    env_q = os.environ.get("CAREVORA_VOICE_QUARANTINE_SINHALA", "").strip().lower()
    if env_q in ("false", "0", "no"):
        return False
    return True


def _resolve_v31_feature_flags() -> dict:
    pipe = get_configured_voice_pipeline()
    base = (pipe == "v3_1_p2")
    ctx_flags = _voice_flags_ctx.get() or {}
    return {
        "pipeline": pipe,
        "use_adaptive_vad": base if ctx_flags.get("use_adaptive_vad") is None else bool(ctx_flags["use_adaptive_vad"]),
        "use_laughter_fix": base if ctx_flags.get("use_laughter_fix") is None else bool(ctx_flags["use_laughter_fix"]),
        "use_flatness_fix": base if ctx_flags.get("use_flatness_fix") is None else bool(ctx_flags["use_flatness_fix"]),
        "quarantine_sinhala": get_voice_quarantine_sinhala(pipe),
    }


def _load_vocal_model():
    global _VOCAL_MODEL_DATA
    if _VOCAL_MODEL_DATA is None and os.path.exists(MODEL_PATH):
        try:
            _VOCAL_MODEL_DATA = joblib.load(MODEL_PATH)
        except Exception:
            _VOCAL_MODEL_DATA = None
    return _VOCAL_MODEL_DATA


def _load_ravdess_model():
    global _RAVDESS_MODEL_DATA
    if _RAVDESS_MODEL_DATA is None and os.path.exists(RAVDESS_MODEL_PATH):
        try:
            _RAVDESS_MODEL_DATA = joblib.load(RAVDESS_MODEL_PATH)
        except Exception:
            _RAVDESS_MODEL_DATA = None
    return _RAVDESS_MODEL_DATA


def _load_sinhala_hybrid_model():
    global _SINHALA_HYBRID_MODEL_DATA
    if _SINHALA_HYBRID_MODEL_DATA is None and os.path.exists(SINHALA_HYBRID_MODEL_PATH):
        try:
            _SINHALA_HYBRID_MODEL_DATA = joblib.load(SINHALA_HYBRID_MODEL_PATH)
        except Exception:
            _SINHALA_HYBRID_MODEL_DATA = None
    return _SINHALA_HYBRID_MODEL_DATA


def _decode_audio_bytes(audio_bytes: bytes) -> tuple[np.ndarray, int, str]:
    """
    Decodes RIFF WAV bytes (8/16/32-bit PCM, mono or multi-channel) or raw signed int8 PCM
    into a normalized mono float64 waveform in [-1.0, 1.0].
    """
    if len(audio_bytes) >= 12 and audio_bytes[:4] == b"RIFF" and audio_bytes[8:12] == b"WAVE":
        with wave.open(io.BytesIO(audio_bytes), "rb") as wf:
            n_channels = wf.getnchannels()
            sampwidth = wf.getsampwidth()
            sample_rate = wf.getframerate() or 16000
            n_frames = wf.getnframes()
            raw = wf.readframes(n_frames)

        if sampwidth == 1:
            arr = (np.frombuffer(raw, dtype=np.uint8).astype(np.float64) - 128.0) / 128.0
        elif sampwidth == 2:
            arr = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
        elif sampwidth == 4:
            arr = np.frombuffer(raw, dtype="<i4").astype(np.float64) / 2147483648.0
        else:
            raise ValueError(f"Unsupported WAV sample width: {sampwidth} bytes")

        if n_channels > 1:
            usable_len = (len(arr) // n_channels) * n_channels
            arr = arr[:usable_len].reshape(-1, n_channels).mean(axis=1)

        return np.clip(arr, -1.0, 1.0), int(sample_rate), "wav_pcm"

    # Raw PCM fallback (e.g., raw int8 buffers in legacy test fixtures)
    samples = np.frombuffer(audio_bytes[:min(len(audio_bytes), 16000 * 30)], dtype=np.int8).astype(np.float64) / 128.0
    return np.clip(samples, -1.0, 1.0), 16000, "raw_pcm"


def _estimate_pitch_autocorr(frame: np.ndarray, sample_rate: int) -> tuple[float, float]:
    """Normalized autocorrelation F0 estimation (75-420 Hz) with subharmonic octave guard."""
    n = len(frame)
    if n < 32:
        return 0.0, 0.0

    centered = frame - float(np.mean(frame))
    rms = float(np.sqrt(np.mean(centered * centered)))
    if rms <= 0.0015:
        return 0.0, 0.0

    min_lag = max(2, int(math.floor(sample_rate / 420.0)))
    max_lag = min(n // 2, int(math.ceil(sample_rate / 75.0)))
    if max_lag <= min_lag:
        return 0.0, 0.0

    corr = np.zeros(max_lag + 1, dtype=np.float64)
    for lag in range(min_lag, max_lag + 1):
        a = centered[:n - lag]
        b = centered[lag:]
        denom = float(np.sqrt(np.dot(a, a) * np.dot(b, b)))
        if denom > 1e-12:
            corr[lag] = float(np.dot(a, b)) / denom

    global_max = float(np.max(corr[min_lag:max_lag + 1]))
    if global_max <= 0.20:
        return 0.0, float(np.clip(global_max, 0.0, 1.0))

    threshold = global_max * 0.85
    best_lag = min_lag
    found_peak = False
    for lag in range(min_lag + 1, max_lag):
        if corr[lag] >= threshold and corr[lag] >= corr[lag - 1] and corr[lag] >= corr[lag + 1]:
            best_lag = lag
            found_peak = True
            break
    if not found_peak:
        best_lag = min_lag + int(np.argmax(corr[min_lag:max_lag + 1]))

    f0_hz = float(sample_rate) / float(best_lag)
    return f0_hz, float(np.clip(global_max, 0.0, 1.0))


def extract_acoustic_summary_from_waveform(samples: np.ndarray, sample_rate: int) -> dict:
    """
    Extracts short-time frame-level DSP metrics and aggregates temporal prosody features:
    RMS, adaptive noise floor, SNR, ZCR, F0 (Hz, CV, jitter, slope), harmonicity,
    spectral centroid, spectral flatness, and voiced burst rate / duration.
    """
    if samples is None or len(samples) < 64 or sample_rate <= 0:
        return {
            "duration_sec": 0.0,
            "voiced_duration_sec": 0.0,
            "voiced_ratio": 0.0,
            "pause_ratio": 1.0,
            "rms_mean": 0.0,
            "rms_cv": 0.0,
            "noise_floor_rms": 0.004,
            "snr_ratio": 0.0,
            "zcr_mean": 0.0,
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
            "mean_burst_duration_ms": 0.0,
            "envelope_modulation": 0.0,
            "usable_audio": False,
            "has_non_zero_signal": False,
        }

    win_len = max(256, int(round(sample_rate * 0.032)))
    hop_len = max(128, int(round(sample_rate * 0.016)))
    hop_sec = hop_len / float(sample_rate)

    if len(samples) < win_len:
        padded = np.zeros(win_len, dtype=np.float64)
        padded[:len(samples)] = samples
        frame_starts = [0]
        src_samples = padded
    else:
        frame_starts = list(range(0, len(samples) - win_len + 1, hop_len))
        src_samples = samples

    fft_len = 512 if win_len <= 512 else 1024
    freqs = np.fft.rfftfreq(fft_len, d=1.0 / sample_rate)
    band_mask = (freqs >= 75.0) & (freqs <= min(6000.0, sample_rate * 0.48))
    high_mask = band_mask & (freqs >= 1500.0)
    band_freqs = freqs[band_mask]

    frames = []
    for start in frame_starts:
        frame = src_samples[start:start + win_len]
        ts = start / float(sample_rate)
        rms = float(np.sqrt(np.mean(frame * frame)))
        if len(frame) > 1:
            signs = frame >= 0
            zcr = float(np.sum(signs[1:] != signs[:-1])) / float(len(frame) - 1)
        else:
            zcr = 0.0

        f0_hz, harm = _estimate_pitch_autocorr(frame, sample_rate)

        windowed = frame * np.hanning(len(frame))
        spec = np.fft.rfft(windowed, n=fft_len)
        power = (np.abs(spec) ** 2) + 1e-12
        band_pow = power[band_mask]
        total_pow = float(np.sum(band_pow))
        if total_pow > 1e-10 and len(band_pow) > 0:
            band_mag = np.sqrt(band_pow)
            centroid = float(np.sum(band_freqs * band_mag) / max(float(np.sum(band_mag)), 1e-12))
            geo_mean = float(np.exp(np.mean(np.log(band_pow))))
            arith_mean = float(np.mean(band_pow))
            flatness = float(np.clip(geo_mean / max(arith_mean, 1e-12), 0.0, 1.0))
            high_ratio = float(np.clip(np.sum(power[high_mask]) / total_pow, 0.0, 1.0))
        else:
            centroid = 0.0
            flatness = 1.0
            high_ratio = 0.0

        frames.append({
            "ts": ts,
            "rms": rms,
            "zcr": zcr,
            "f0": f0_hz,
            "harm": harm,
            "centroid": centroid,
            "flatness": flatness,
            "high_ratio": high_ratio,
        })

    rms_vals = np.array([f["rms"] for f in frames], dtype=np.float64)
    has_non_zero = bool(np.any(rms_vals > 0.0005))
    if not has_non_zero:
        return {
            "duration_sec": round(len(samples) / float(sample_rate), 3),
            "voiced_duration_sec": 0.0,
            "voiced_ratio": 0.0,
            "pause_ratio": 1.0,
            "rms_mean": 0.0,
            "rms_cv": 0.0,
            "noise_floor_rms": 0.004,
            "snr_ratio": 0.0,
            "zcr_mean": 0.0,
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
            "mean_burst_duration_ms": 0.0,
            "envelope_modulation": 0.0,
            "usable_audio": False,
            "has_non_zero_signal": False,
        }

    # Estimate noise floor from quiet or flat-noise frames so continuous speech does not skew VAD,
    # while remaining sensitive enough for quiet laptop microphones and soft calm speakers.
    quiet_or_flat = [f["rms"] for f in frames if f["flatness"] > 0.55 or f["rms"] <= 0.015]
    if quiet_or_flat:
        est_floor = max(0.0008, float(np.percentile(quiet_or_flat, 25)))
    else:
        est_floor = max(0.0008, min(0.006, float(np.percentile(rms_vals, 10)) * 0.4))
    active_rms_thresh = max(0.0045, est_floor * 2.2)

    voiced_flags = []
    voiced_frames = []
    for f in frames:
        is_voiced = (f["rms"] >= active_rms_thresh) and (f["harm"] >= 0.30 or f["flatness"] <= 0.52)
        voiced_flags.append(is_voiced)
        if is_voiced:
            voiced_frames.append(f)

    total_duration = max(len(samples) / float(sample_rate), hop_sec * len(frames))
    voiced_duration = len(voiced_frames) * hop_sec
    voiced_ratio = len(voiced_frames) / float(len(frames))
    pause_ratio = 1.0 - voiced_ratio

    if not voiced_frames:
        return {
            "duration_sec": round(total_duration, 3),
            "voiced_duration_sec": 0.0,
            "voiced_ratio": 0.0,
            "pause_ratio": 1.0,
            "rms_mean": round(float(np.median(rms_vals)), 5),
            "rms_cv": 0.0,
            "noise_floor_rms": round(est_floor, 5),
            "snr_ratio": round(float(np.max(rms_vals)) / est_floor, 2),
            "zcr_mean": round(float(np.mean([f["zcr"] for f in frames])), 4),
            "f0_mean_hz": 0.0,
            "f0_std_hz": 0.0,
            "f0_cv": 0.0,
            "f0_jitter": 0.0,
            "f0_slope_hz_per_sec": 0.0,
            "harmonicity_mean": round(float(np.mean([f["harm"] for f in frames])), 3),
            "spectral_centroid_mean_hz": 0.0,
            "spectral_flatness_mean": round(float(np.mean([f["flatness"] for f in frames])), 3),
            "high_freq_ratio_mean": 0.0,
            "burst_count": 0,
            "burst_rate_hz": 0.0,
            "mean_burst_duration_ms": 0.0,
            "envelope_modulation": 0.0,
            "usable_audio": False,
            "has_non_zero_signal": True,
        }

    v_rms = np.array([f["rms"] for f in voiced_frames], dtype=np.float64)
    rms_mean = float(np.mean(v_rms))
    rms_cv = float(np.std(v_rms) / rms_mean) if rms_mean > 1e-6 else 0.0
    zcr_arr = np.array([f["zcr"] for f in voiced_frames], dtype=np.float64)
    zcr_mean = float(np.mean(zcr_arr))
    zcr_std = float(np.std(zcr_arr))
    harm_mean = float(np.mean([f["harm"] for f in voiced_frames]))
    centroid_mean = float(np.mean([f["centroid"] for f in voiced_frames]))
    flatness_mean = float(np.mean([f["flatness"] for f in voiced_frames]))
    high_ratio_mean = float(np.mean([f["high_ratio"] for f in voiced_frames]))

    pitched = [f for f in voiced_frames if 75.0 <= f["f0"] <= 420.0]
    f0_mean = f0_std = f0_cv = f0_jitter = f0_slope = 0.0
    if pitched:
        f0_arr = np.array([f["f0"] for f in pitched], dtype=np.float64)
        ts_arr = np.array([f["ts"] for f in pitched], dtype=np.float64)
        f0_mean = float(np.mean(f0_arr))
        f0_std = float(np.std(f0_arr))
        f0_cv = f0_std / f0_mean if f0_mean > 1.0 else 0.0
        if len(f0_arr) >= 2:
            # Contiguous-frame median F0 jitter (ignores word pauses & octave flips)
            jumps = []
            max_dt = max(0.08, hop_sec * 2.5)
            for i in range(1, len(pitched)):
                prev_f, curr_f = pitched[i - 1], pitched[i]
                if (curr_f["ts"] - prev_f["ts"]) <= max_dt and prev_f["harm"] >= 0.42 and curr_f["harm"] >= 0.42:
                    ratio = curr_f["f0"] / max(prev_f["f0"], 1.0)
                    if 0.65 <= ratio <= 1.55:
                        jumps.append(abs(curr_f["f0"] - prev_f["f0"]) / max(f0_mean, 1.0))
            f0_jitter = float(np.percentile(jumps, 75)) if jumps else 0.0
            t_mean = float(np.mean(ts_arr))
            den = float(np.sum((ts_arr - t_mean) ** 2))
            if den > 1e-6:
                f0_slope = float(np.sum((ts_arr - t_mean) * (f0_arr - f0_mean)) / den)

    peak_rms = float(np.max(v_rms))
    burst_on = max(active_rms_thresh, peak_rms * 0.42)
    burst_off = max(active_rms_thresh * 0.75, peak_rms * 0.25)

    burst_count = 0
    in_burst = False
    cur_start = 0.0
    first_burst_start = None
    last_burst_end = 0.0
    burst_durs_ms = []
    for f, v in zip(frames, voiced_flags):
        if not in_burst and v and f["rms"] >= burst_on:
            in_burst = True
            cur_start = f["ts"]
            if first_burst_start is None:
                first_burst_start = cur_start
            burst_count += 1
        elif in_burst and ((not v) or f["rms"] < burst_off):
            in_burst = False
            last_burst_end = f["ts"]
            burst_durs_ms.append(max(hop_sec * 1000.0, (f["ts"] - cur_start) * 1000.0))
    if in_burst:
        last_burst_end = frames[-1]["ts"] + hop_sec
        burst_durs_ms.append(max(hop_sec * 1000.0, (frames[-1]["ts"] - cur_start + hop_sec) * 1000.0))

    mean_burst_dur_ms = float(np.mean(burst_durs_ms)) if burst_durs_ms else 0.0
    burst_rate_hz = (burst_count / total_duration) if total_duration > 0.2 else 0.0
    if first_burst_start is not None and last_burst_end > first_burst_start:
        active_span_sec = max(0.6, last_burst_end - first_burst_start)
        active_burst_rate_hz = burst_count / active_span_sec
    else:
        active_burst_rate_hz = burst_rate_hz

    p10 = float(np.percentile(rms_vals, 10))
    p90 = float(np.percentile(rms_vals, 90))
    envelope_mod = float(np.clip((p90 - p10) / p90, 0.0, 1.0)) if p90 > 1e-6 else 0.0

    snr_val = (rms_mean / est_floor) if est_floor > 1e-8 else 0.0
    strong_pitched_dur = len([f for f in pitched if f["harm"] >= 0.42]) * hop_sec
    is_stationary_hum = (
        burst_count <= 1
        and voiced_ratio > 0.82
        and (
            (rms_cv < 0.06 and f0_cv < 0.012 and envelope_mod < 0.15)
            or (rms_cv < 0.24 and envelope_mod < 0.45 and snr_val < 10.0)
        )
    )
    is_mechanical_drone = (f0_cv < 0.016 and snr_val < 15.0) or (f0_cv < 0.010 and burst_count <= 2)

    usable = (
        (not is_stationary_hum)
        and (not is_mechanical_drone)
        and (voiced_duration >= 0.45)
        and (strong_pitched_dur >= 0.20)
        and (harm_mean >= 0.45)
        and (flatness_mean <= 0.58)
        and (zcr_mean <= 0.34)
        and (rms_mean >= 0.0085)
        and (snr_val >= 4.0)
        and not (snr_val < 5.5 and rms_mean < 0.014)
    )

    return {
        "duration_sec": round(total_duration, 3),
        "voiced_duration_sec": round(voiced_duration, 3),
        "voiced_ratio": round(voiced_ratio, 3),
        "pause_ratio": round(pause_ratio, 3),
        "rms_mean": round(rms_mean, 5),
        "rms_cv": round(rms_cv, 3),
        "noise_floor_rms": round(est_floor, 5),
        "snr_ratio": round(rms_mean / est_floor, 2),
        "zcr_mean": round(zcr_mean, 4),
        "zcr_std": round(zcr_std, 5),
        "f0_mean_hz": round(f0_mean, 1),
        "f0_std_hz": round(f0_std, 1),
        "f0_cv": round(f0_cv, 4),
        "f0_jitter": round(f0_jitter, 4),
        "f0_slope_hz_per_sec": round(f0_slope, 2),
        "harmonicity_mean": round(harm_mean, 3),
        "spectral_centroid_mean_hz": round(centroid_mean, 1),
        "spectral_flatness_mean": round(flatness_mean, 3),
        "high_freq_ratio_mean": round(high_ratio_mean, 3),
        "burst_count": int(burst_count),
        "burst_rate_hz": round(burst_rate_hz, 2),
        "active_burst_rate_hz": round(active_burst_rate_hz, 2),
        "mean_burst_duration_ms": round(mean_burst_dur_ms, 1),
        "envelope_modulation": round(envelope_mod, 3),
        "usable_audio": bool(usable),
        "has_non_zero_signal": True,
    }


def classify_from_acoustic_features(feats: dict) -> dict:
    """
    Classifies measured acoustic features into calibrated supportive emotional indicators.
    Explicitly returns 'INSUFFICIENT' for silence, stationary noise, or low-evidence signals.
    """
    has_non_zero = bool(feats.get("has_non_zero_signal", True))
    usable = bool(feats.get("usable_audio", False))
    voiced_dur = float(feats.get("voiced_duration_sec", 0.0) or 0.0)
    flatness = float(feats.get("spectral_flatness_mean", 1.0) or 1.0)
    harm = float(feats.get("harmonicity_mean", 0.0) or 0.0)

    if (not has_non_zero) or (not usable) or (voiced_dur < 0.45):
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
            "status": "insufficient_audio",
            "status_note": reason,
            "probabilities": {"INSUFFICIENT": 1.0},
        }

    rms_mean = float(feats.get("rms_mean", 0.0) or 0.0)
    rms_cv = float(feats.get("rms_cv", 0.0) or 0.0)
    zcr_mean = float(feats.get("zcr_mean", 0.0) or 0.0)
    f0_cv = float(feats.get("f0_cv", 0.0) or 0.0)
    f0_jitter = float(feats.get("f0_jitter", 0.0) or 0.0)
    f0_slope = float(feats.get("f0_slope_hz_per_sec", 0.0) or 0.0)
    centroid = float(feats.get("spectral_centroid_mean_hz", 0.0) or 0.0)
    burst_count = int(feats.get("burst_count", 0) or 0)
    burst_rate = float(feats.get("burst_rate_hz", 0.0) or 0.0)
    burst_dur_ms = float(feats.get("mean_burst_duration_ms", 0.0) or 0.0)
    env_mod = float(feats.get("envelope_modulation", 0.0) or 0.0)
    pause_ratio = float(feats.get("pause_ratio", 0.0) or 0.0)

    happy_s = 0.0
    sad_s = 0.0
    calm_s = 0.0
    anxious_s = 0.0

    f0_mean = float(feats.get("f0_mean_hz", 0.0) or 0.0)
    active_burst_rate = float(feats.get("active_burst_rate_hz", burst_rate) or burst_rate)
    is_rhythmic_laughter = (
        burst_count >= 5
        and (3.2 <= active_burst_rate <= 8.5 or 3.0 <= burst_rate <= 7.5)
        and burst_dur_ms <= 170.0
        and pause_ratio >= 0.36
        and env_mod >= 0.40
        and rms_cv >= 0.40
        and f0_mean >= 95.0
        and f0_jitter < 0.075
        and f0_slope > -15.0
        and centroid >= 380.0
    )
    if is_rhythmic_laughter:
        happy_s += 3.2

    # Animated upbeat speech: strong melodic F0 modulation, bright spectral centroid, low tremor
    if rms_mean >= 0.011 and f0_cv >= 0.085 and f0_jitter < 0.055 and centroid >= 400.0 and f0_slope >= -10.0:
        happy_s += 2.2
    if f0_cv >= 0.105 and rms_mean >= 0.065 and f0_jitter < 0.048 and f0_slope >= -8.0:
        happy_s += 1.0
    if f0_slope >= 8.0 and rms_mean >= 0.012:
        happy_s += 0.9

    # Sad / Crying: quiet low-energy weeping (muted dark timbre / drooping pitch) OR heavy slow sobbing
    if (
        0.010 <= rms_mean < 0.055
        and f0_jitter < 0.085
        and (
            (0.0 < centroid < 520.0 and (f0_slope <= -3.0 or pause_ratio >= 0.32))
            or (f0_slope <= -8.0 and f0_cv <= 0.12 and rms_mean < 0.025)
        )
    ):
        sad_s += 2.4
    is_upbeat_bright = f0_cv >= 0.095 and f0_slope > -6.0 and centroid >= 420.0
    # Do not treat genuine downward drooping crying sobs (f0_slope <= -8 Hz/s) as purely tense anxiety
    is_tense_tremor = f0_jitter >= 0.065 and centroid >= 440.0 and f0_slope > -8.0
    if (
        (not is_rhythmic_laughter)
        and (not is_upbeat_bright)
        and (not is_tense_tremor)
        and burst_rate <= 2.3
        and (f0_slope <= -8.5 or burst_dur_ms >= 300.0)
        and (f0_slope <= -8.5 or f0_jitter >= 0.055 or (pause_ratio >= 0.28 and rms_mean < 0.085))
    ):
        sad_s += 2.5
    if f0_slope <= -10.0 and rms_cv > 0.10 and (not is_tense_tremor):
        sad_s += 1.3
    if 0.0 < centroid < 480.0 and rms_mean < 0.075:
        sad_s += 0.8

    # Anxious speech: contiguous pitch tremor / instability & rapid broken bursts
    if f0_jitter >= 0.085:
        anxious_s += 2.9
    elif f0_jitter >= 0.055:
        anxious_s += 2.3
    if rms_mean >= 0.045 and f0_cv >= 0.075 and f0_jitter >= 0.055 and not is_rhythmic_laughter:
        anxious_s += 0.8
    if centroid >= 420.0 and f0_jitter >= 0.055 and rms_mean >= 0.045 and not is_rhythmic_laughter:
        anxious_s += 0.7
    if zcr_mean >= 0.15 and f0_cv >= 0.14 and not is_rhythmic_laughter:
        anxious_s += 1.0
    if burst_rate >= 2.0 and f0_jitter >= 0.055 and not is_rhythmic_laughter:
        anxious_s += 0.9

    # Calm / Relaxed speech: comfortable or soft fluent energy, low pitch jitter, smooth sustained phrases
    if (
        rms_mean >= 0.011
        and f0_jitter < 0.052
        and f0_cv <= 0.21
        and abs(f0_slope) <= 15.0
        and burst_rate <= 2.2
        and not is_rhythmic_laughter
        and not is_upbeat_bright
    ):
        calm_s += 2.6
    if burst_dur_ms >= 260.0 and rms_cv <= 0.45 and f0_jitter < 0.052 and burst_rate <= 2.2:
        calm_s += 0.8

    raw = {
        "HAP": max(happy_s, 0.05),
        "SAD": max(sad_s, 0.05),
        "NEU": max(calm_s, 0.05),
        "FEA": max(anxious_s, 0.05),
    }
    temp = 1.15
    exp_vals = {k: math.exp(v / temp) for k, v in raw.items()}
    s_exp = sum(exp_vals.values())
    probs = {k: round(v / s_exp, 3) for k, v in exp_vals.items()}

    ordered = sorted(raw.items(), key=lambda kv: kv[1], reverse=True)
    top_k, top_v = ordered[0]
    second_v = ordered[1][1]

    if top_v < 1.2:
        return {
            "profile": "INSUFFICIENT",
            "label": "Unclear / Neutral Tone",
            "score": 55.0,
            "confidence": 0.35,
            "is_reliable": False,
            "is_laughing_pattern": False,
            "status": "insufficient_audio",
            "status_note": "Mixed or brief acoustic cues; supportive estimate has low certainty.",
            "probabilities": probs,
        }

    margin = max(0.0, min(4.0, top_v - second_v))
    dur_bonus = max(0.0, min(1.0, voiced_dur / 2.5)) * 0.14
    conf = max(0.50, min(0.92, 0.52 + (margin / 4.0) * 0.28 + dur_bonus))

    if top_k == "HAP":
        label = "Happy (Laughter Detected)" if is_rhythmic_laughter else "Happy"
        score = float(np.clip(76.0 + conf * 18.0, 74.0, 94.0))
    elif top_k == "SAD":
        label = "Sad (Quiet / Low Energy)" if rms_mean < 0.055 else "Sad"
        score = float(np.clip(42.0 - conf * 18.0, 22.0, 45.0))
    elif top_k == "FEA":
        label = "Fear"
        score = float(np.clip(54.0 - conf * 16.0, 34.0, 54.0))
    else:
        top_k = "NEU"
        label = "Calm"
        score = float(np.clip(68.0 + conf * 10.0, 66.0, 80.0))

    return {
        "profile": top_k,
        "label": label,
        "score": round(score, 1),
        "confidence": round(conf, 2),
        "is_reliable": True,
        "is_laughing_pattern": bool(is_rhythmic_laughter and top_k == "HAP"),
        "status": "success",
        "status_note": "Estimated from real acoustic prosody features (non-diagnostic).",
        "probabilities": probs,
    }


def enroll_speaker_voice(audio_bytes: bytes) -> dict:
    """
    Creates an emotion-tolerant speaker voiceprint baseline from ~3s of clear elder speech.
    Requires usable vocal audio (>= 0.40s/0.45s voiced speech); refuses silence/background noise.
    """
    flags = _resolve_v31_feature_flags()
    is_v31 = (flags["pipeline"] == "v3_1_p2") or flags["use_adaptive_vad"]
    if is_v31:
        _record_voice_telemetry("enroll_v3_1_calls")

    if audio_bytes is None or len(audio_bytes) <= 64:
        if is_v31:
            _record_voice_telemetry("enroll_v3_1_rejected")
        return {
            "success": False,
            "enrolled": False,
            "status": "insufficient_audio",
            "message": "No microphone audio recorded. Please speak clearly for ~3 seconds.",
        }

    try:
        samples, sample_rate, _ = _decode_audio_bytes(audio_bytes)
        if flags["use_adaptive_vad"]:
            extracted_feats = extract_adaptive_summary_v2(samples, sample_rate)
            gate_ok, _ = check_audio_quality_gate_v2(extracted_feats)
            voiced_dur = _v31_safe_float(extracted_feats, "voiced_duration_sec", 0.0)
            usable_ok = gate_ok and voiced_dur >= 0.40
        else:
            extracted_feats = extract_acoustic_summary_from_waveform(samples, sample_rate)
            voiced_dur = float(extracted_feats.get("voiced_duration_sec", 0.0) or 0.0)
            usable_ok = bool(extracted_feats.get("usable_audio", False)) and voiced_dur >= 0.45

        if not usable_ok:
            if is_v31:
                _record_voice_telemetry("enroll_v3_1_rejected")
            return {
                "success": False,
                "enrolled": False,
                "status": "insufficient_audio",
                "message": "Could not hear clear elder speech. Move closer to the mic and speak for ~3 seconds.",
            }

        feat_res = extract_ravdess_features_from_waveform(samples, sample_rate)
        if feat_res is None:
            if is_v31:
                _record_voice_telemetry("enroll_v3_1_rejected")
            return {
                "success": False,
                "enrolled": False,
                "status": "insufficient_audio",
                "message": "Speech signal too weak to extract vocal baseline.",
            }
        feat_vec, _ = feat_res
        profile = extract_speaker_embedding_from_feature_vector(feat_vec, extracted_feats)
        if profile is None:
            if is_v31:
                _record_voice_telemetry("enroll_v3_1_rejected")
            return {
                "success": False,
                "enrolled": False,
                "status": "insufficient_audio",
                "message": "Could not compute stable MFCC + pitch profile from enrollment audio.",
            }

        if is_v31:
            _record_voice_telemetry("enroll_v3_1_success")
        return {
            "success": True,
            "enrolled": True,
            "status": "enrolled",
            "speaker_profile": profile,
            "message": "Elder voice baseline enrolled cleanly.",
        }
    except Exception as e:
        if is_v31:
            _record_voice_telemetry("enroll_v3_1_rejected")
        return {
            "success": False,
            "enrolled": False,
            "status": "error",
            "message": f"Speaker enrollment failed: {e}",
        }


_SINHALA_EMOTION_STEMS = {
    "HAP": [
        "සතුටු", "සතුටින්", "සතුටක්", "සතුට", "සැප", "සනීප", "සැනසීම", "සැනසිලි",
        "හොඳින්", "හොඳයි", "ප්‍රීති", "ප්‍රබෝධ", "සැහැල්ලු", "හිනා", "ලස්සන", "සුබ",
        "ආසයි", "විනෝද", "ආදර", "happy", "glad", "joy", "cheerful", "wonderful",
        "great", "good", "fine", "laugh", "smile", "blessed", "grateful", "sathutu",
        "sathutin", "hondin", "hodin", "sanipa", "hari shok",
    ],
    "SAD": [
        "දුකයි", "දුකක්", "දුක", "පාළුයි", "පාළු", "තනිකම", "තනියම", "අමාරුයි",
        "වේදනා", "වේදනයි", "කඳුළු", "අඬන", "ඇඬෙන", "කණගාටු", "කළකිර", "මහන්සි",
        "වෙහෙස", "බරයි", "දුර්වල", "sad", "lonely", "alone", "cry", "crying", "tired",
        "hopeless", "depressed", "grief", "sorrow", "unhappy", "dukai", "paalui", "palui",
        "thanikama", "amarui",
    ],
    "FEA": [
        "බයයි", "බයක්", "බිය", "බය", "කලබල", "තිගැස්", "චකිත", "නොසන්සුන්",
        "වෙව්ල", "ගැහෙන", "සැක", "හදිසි", "අඳුර", "fear", "scared", "afraid",
        "worried", "worry", "anxious", "nervous", "panic", "stress", "bayai", "kalabala",
    ],
    "ANG": [
        "තරහයි", "තරහක්", "තරහ", "කේන්ති", "කෝප", "අප්‍රිය", "එපා වෙලා", "බැන්න",
        "රණ්ඩු", "වැරදි", "නාස්ති", "කරදර කර", "angry", "mad", "furious", "hate",
        "annoyed", "shout", "taraha", "tarahai", "kenthii", "kenthi",
    ],
    "NEU": [
        "සන්සුන්", "සාමාන්‍ය", "නිස්කලංක", "නිදහස්", "විශේෂයක් නෑ", "විවේක",
        "calm", "relaxed", "peaceful", "normal", "steady", "okay", "sansun",
    ],
}


def _extract_transcript_emotion_prior(spoken_text: str | None) -> tuple[dict[str, float], int] | None:
    """
    Computes a soft 5-class bilingual Sinhala/Singlish/English emotional prior
    from recognized speech text, handling simple Sinhala/English negations.
    Returns (prob_dict, total_hits) or None when no emotional cues are detected.
    """
    if not spoken_text or not str(spoken_text).strip():
        return None
    text = str(spoken_text).lower().strip()
    tokens = re.findall(r"[\w\u0d80-\u0dff]+", text)
    if not tokens:
        return None

    negators = {"නෑ", "නැත", "නැහැ", "නොවේ", "නෙවෙයි", "epaa", "na", "nae", "not", "no", "never"}
    hits = {"ANG": 0.0, "FEA": 0.0, "HAP": 0.0, "NEU": 0.0, "SAD": 0.0}

    for i, tok in enumerate(tokens):
        window_after = set(tokens[i + 1 : i + 3])
        window_before = set(tokens[max(0, i - 2) : i])
        is_negated = bool((window_after | window_before) & negators)

        for cls, stems in _SINHALA_EMOTION_STEMS.items():
            matched = False
            for st in stems:
                if " " in st:
                    continue
                if len(st) >= 3 and st in tok:
                    matched = True
                    break
            if matched:
                if is_negated:
                    if cls == "HAP":
                        hits["SAD"] += 1.0
                    # Negated negative cue (e.g. "දුක නෑ", "බය නෑ") shifts mildly toward NEU
                    elif cls in ("SAD", "FEA", "ANG"):
                        hits["NEU"] += 0.6
                else:
                    hits[cls] += 1.2 if tok in stems else 1.0

    # Multi-word phrase boosts
    for cls, stems in _SINHALA_EMOTION_STEMS.items():
        for st in stems:
            if " " in st and st in text:
                hits[cls] += 1.5

    total_hits = sum(hits.values())
    if total_hits < 0.8:
        return None

    raw = {k: max(v, 0.05) for k, v in hits.items()}
    s = sum(raw.values())
    probs = {k: v / s for k, v in raw.items()}
    return probs, int(round(total_hits))


def analyze_vocal_affect(
    audio_bytes: bytes = None,
    simulated_cues: dict = None,
    features: list = None,
    acoustic_features: dict = None,
    speaker_profile: dict = None,
    spoken_text: str = None,
) -> dict:
    """
    Analyzes vocal acoustic properties from real recorded WAV/PCM audio bytes or
    measured acoustic DSP features, preserving backward compatibility for legacy
    PCA-vector or explicit preset-cue inputs without fabricating Calm on empty speech.
    """
    flags = _resolve_v31_feature_flags()
    is_v31_mode = (flags["pipeline"] == "v3_1_p2") or any([
        flags["use_adaptive_vad"],
        flags["use_laughter_fix"],
        flags["use_flatness_fix"],
        flags["quarantine_sinhala"],
    ])
    if is_v31_mode:
        _record_voice_telemetry("v3_1_calls")
    else:
        _record_voice_telemetry("legacy_calls")

    model_data = _load_vocal_model()
    sinhala_data = _load_sinhala_hybrid_model()
    ravdess_data = _load_ravdess_model()
    quarantine_sinhala = bool(flags["quarantine_sinhala"])
    if quarantine_sinhala:
        if is_v31_mode:
            _record_voice_telemetry("v3_1_sinhala_quarantined")
        active_speech_model_data = ravdess_data
    else:
        active_speech_model_data = sinhala_data if (sinhala_data is not None and "model" in sinhala_data) else ravdess_data
    has_real_audio = audio_bytes is not None and len(audio_bytes) > 64

    # Track explicitly which analysis path ran (Sinhala+RAVDESS ML, RAVDESS ML, DSP prosody, or legacy 30-PCA)
    extracted_feats = None
    used_real_dsp = False
    used_ravdess_ml = False
    used_sinhala_hybrid_ml = False
    is_reliable = True
    status = "success"
    status_note = ""
    detected_profile = "INSUFFICIENT"
    label = "Insufficient Audio"
    acoustic_score = 0.0
    confidence = 0.0
    ml_probabilities = {}
    speaker_verification = None
    pitch_mod = 0.0
    rhythm_calmness = 0.0

    # 1. Path A: Real Audio Waveform Bytes (WAV or Raw PCM)
    if has_real_audio:
        try:
            samples, sample_rate, encoding_kind = _decode_audio_bytes(audio_bytes)
            if flags["use_adaptive_vad"]:
                extracted_feats = extract_adaptive_summary_v2(samples, sample_rate)
                gate_ok, gate_reason = check_audio_quality_gate_v2(extracted_feats)
            else:
                extracted_feats = extract_acoustic_summary_from_waveform(samples, sample_rate)
                gate_ok = bool(extracted_feats.get("usable_audio", False))
                gate_reason = "ok" if gate_ok else "legacy_usable_audio_false"

            if flags["use_flatness_fix"]:
                cls_res = classify_from_acoustic_features_v3_1(extracted_feats, classify_from_acoustic_features)
            else:
                cls_res = classify_from_acoustic_features(extracted_feats)
            used_real_dsp = True

            has_enrolled_speaker = speaker_profile is not None

            if flags["use_laughter_fix"]:
                bypass_for_laughter, _laugh_reason = should_bypass_ml_for_laughter_v2(extracted_feats, cls_res)
                if bool(cls_res.get("is_laughing_pattern", False)) and not bypass_for_laughter:
                    _record_voice_telemetry("v3_1_laughter_bypass_prevented")
            else:
                bypass_for_laughter = bool(cls_res.get("is_laughing_pattern", False))

            if flags["use_flatness_fix"]:
                zcr_std_val = _v31_safe_float(extracted_feats, "zcr_std", 0.0)
                flat_val = _v31_safe_float(extracted_feats, "spectral_flatness_mean", 0.0)
            else:
                zcr_std_val = float(extracted_feats.get("zcr_std", 0.0))
                flat_val = float(extracted_feats.get("spectral_flatness_mean", 0.0))

            can_run_speech_ml = (
                active_speech_model_data is not None
                and "model" in active_speech_model_data
                and gate_ok
                and (zcr_std_val >= 0.008 or flat_val >= 0.004)
                and not bypass_for_laughter
            )
            speech_res = extract_ravdess_features_from_waveform(samples, sample_rate) if can_run_speech_ml else None

            # Optional Elder Speaker Enrollment Verification Gate
            if has_enrolled_speaker and gate_ok:
                speaker_feat_res = speech_res if speech_res is not None else extract_ravdess_features_from_waveform(samples, sample_rate)
                if speaker_feat_res is not None:
                    speaker_verification = verify_speaker_against_profile(
                        speaker_feat_res[0],
                        extracted_feats,
                        speaker_profile,
                    )
                    if not speaker_verification.get("verified", False):
                        return {
                            "modality": "Vocal Acoustic Analysis",
                            "method": "Speaker Identity Verification + Vocal Acoustic Validation",
                            "grounding_dataset": "Enrolled Elder Voice Baseline (MFCC + Pitch Verification)",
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
                            "acoustic_features": extracted_feats,
                            "speaker_verification": speaker_verification,
                            "model_evaluation": {
                                "model_available": active_speech_model_data is not None,
                                "used_sinhala_hybrid_model": False,
                                "used_ravdess_model": False,
                                "used_synthetic_pca_model": False,
                                "pipeline_version": "v3_1_p2" if is_v31_mode else "legacy",
                                "sinhala_model_quarantined": bool(quarantine_sinhala),
                                "active_speech_model": "none",
                                "model_name": "Carevora Elder Speaker Guard",
                            },
                            "contributing_insight": speaker_verification.get(
                                "reason",
                                "Background voice detected / Ignored.",
                            ),
                            "clinical_disclaimer": "Non-diagnostic speaker isolation filter active.",
                        }

            if speech_res is not None:
                feat_vec, _ = speech_res
                pipe = active_speech_model_data["model"]
                classes = list(active_speech_model_data.get("classes", pipe.classes_))
                probs = pipe.predict_proba(feat_vec.reshape(1, -1))[0]
                ml_probabilities = {str(cls): round(float(p), 4) for cls, p in zip(classes, probs)}
                sorted_idx = np.argsort(probs)[::-1]
                best_idx = int(sorted_idx[0])
                second_idx = int(sorted_idx[1]) if len(sorted_idx) > 1 else best_idx
                top_prob = float(probs[best_idx])
                margin = top_prob - float(probs[second_idx])
                best_cls = str(classes[best_idx])

                used_sinhala_hybrid_ml = (active_speech_model_data is sinhala_data)
                if is_v31_mode:
                    used_ravdess_ml = (not used_sinhala_hybrid_ml) and (active_speech_model_data is ravdess_data)
                    _record_voice_telemetry("v3_1_sinhala_used" if used_sinhala_hybrid_ml else "v3_1_ravdess_used")
                else:
                    # Preserve legacy telemetry contract when V3.1 feature flags are disabled
                    used_ravdess_ml = True

                snr_cur = _v31_safe_float(extracted_feats, "snr_ratio", 0.0)
                rms_cur = _v31_safe_float(extracted_feats, "rms_mean", 0.0)
                bursts_cur = int(extracted_feats.get("burst_count") or 0)
                voiced_cur = _v31_safe_float(extracted_feats, "voiced_duration_sec", 0.0)

                if flags["use_adaptive_vad"]:
                    low_evidence_ambient = (
                        (top_prob < 0.34 and margin < 0.06 and snr_cur < 4.5)
                        or snr_cur < 3.2
                        or bursts_cur < 1
                    )
                    is_uncertain_ml = (top_prob < 0.28 and margin < 0.04 and voiced_cur < 0.8)
                else:
                    low_evidence_ambient = (
                        (top_prob < 0.42 and (snr_cur < 5.0 or bursts_cur < 1 or margin < 0.08))
                        or (snr_cur < 4.5 or rms_cur < 0.0085)
                    )
                    is_uncertain_ml = (top_prob < 0.28 and margin < 0.04 and voiced_cur < 0.8)

                if is_uncertain_ml or low_evidence_ambient:
                    if is_v31_mode:
                        _record_voice_telemetry("v3_1_rejected_low_confidence")
                    detected_profile = "INSUFFICIENT"
                    label = "Low Confidence / Unclear Audio" if is_v31_mode else "Listening for clear voice..."
                    acoustic_score = 0.0
                    confidence = round(top_prob, 2) if is_v31_mode else 0.0
                    is_reliable = False
                    status = "low_confidence" if (is_v31_mode and is_uncertain_ml and gate_ok) else "insufficient_audio"
                    status_note = "Ambient room sound or uncertain vocal confidence; refusing to fabricate emotion."
                else:
                    if is_v31_mode:
                        _record_voice_telemetry("v3_1_accepted")
                    detected_profile = best_cls
                    base_label = ACOUSTIC_PROFILES.get(best_cls, {"label": best_cls})["label"]
                    label = (
                        f"{base_label} (Quiet / Low Energy)"
                        if (best_cls == "SAD" and rms_cur < 0.016)
                        else base_label
                    )
                    weighted_valence = sum(
                        ml_probabilities.get(c, 0.0) * ACOUSTIC_PROFILES.get(c, {}).get("valence", 0.5)
                        for c in classes
                    )
                    acoustic_score = float(np.clip(weighted_valence * 100.0, 22.0, 95.0))
                    confidence = round(float(np.clip(top_prob, 0.20, 0.98)), 2)
                    is_reliable = True
                    status = "success"
                    status_note = (
                        f"Predicted by CAREVORA Bilingual Sinhala+RAVDESS Classifier "
                        f"({active_speech_model_data.get('selected_algorithm', 'Bilingual_SoftVoting_Ensemble')})."
                        if used_sinhala_hybrid_ml
                        else f"Predicted by CAREVORA RAVDESS Speech Classifier ({active_speech_model_data.get('selected_algorithm', 'SVM_RBF_Calibrated')})."
                    )
            else:
                if is_v31_mode and not gate_ok:
                    _record_voice_telemetry("v3_1_rejected_gate")
                    detected_profile = "INSUFFICIENT"
                    label = "No Speech Detected" if not bool(extracted_feats.get("has_non_zero_signal", True)) else "Insufficient Audio"
                    acoustic_score = 0.0
                    confidence = 0.0
                    is_reliable = False
                    status = "no_speech" if not bool(extracted_feats.get("has_non_zero_signal", True)) else "insufficient_audio"
                    status_note = f"Audio rejected by adaptive quality gate ({gate_reason})."
                    ml_probabilities = {"INSUFFICIENT": 1.0}
                else:
                    if is_v31_mode and cls_res.get("is_reliable", False):
                        _record_voice_telemetry("v3_1_accepted")
                    elif is_v31_mode:
                        _record_voice_telemetry("v3_1_rejected_gate")
                    detected_profile = cls_res["profile"]
                    label = cls_res["label"]
                    acoustic_score = cls_res["score"]
                    confidence = cls_res["confidence"]
                    is_reliable = cls_res["is_reliable"]
                    status = cls_res["status"]
                    status_note = cls_res["status_note"]
                    ml_probabilities = cls_res["probabilities"]

            # Multimodal Bilingual Transcript + Acoustic Soft Fusion when live transcript exists
            transcript_prior = _extract_transcript_emotion_prior(spoken_text)
            if transcript_prior is not None and (is_reliable or float(extracted_feats.get("voiced_duration_sec", 0.0) or 0.0) >= 0.45):
                t_probs, t_hits = transcript_prior
                base_classes = ["ANG", "FEA", "HAP", "NEU", "SAD"]
                a_probs = {c: float(ml_probabilities.get(c, 0.0)) for c in base_classes}
                a_sum = sum(a_probs.values())
                if a_sum <= 1e-6:
                    a_probs = {c: (0.65 if c == detected_profile else 0.0875) for c in base_classes}
                    a_sum = sum(a_probs.values())
                a_probs = {c: v / a_sum for c, v in a_probs.items()}

                alpha = 0.58 if t_hits >= 2 else 0.48
                fused = {
                    c: ((1.0 - alpha) * a_probs[c] + alpha * float(t_probs.get(c, 0.0)))
                    for c in base_classes
                }
                f_sum = sum(fused.values()) or 1.0
                fused = {c: round(v / f_sum, 4) for c, v in fused.items()}
                best_fused = max(fused.items(), key=lambda kv: kv[1])[0]
                best_prob = float(fused[best_fused])

                detected_profile = best_fused
                ml_probabilities = fused
                label = ACOUSTIC_PROFILES.get(best_fused, {"label": best_fused})["label"]
                weighted_valence = sum(
                    fused.get(c, 0.0) * ACOUSTIC_PROFILES.get(c, {}).get("valence", 0.5)
                    for c in base_classes
                )
                acoustic_score = float(np.clip(weighted_valence * 100.0, 22.0, 95.0))
                confidence = round(float(np.clip(max(best_prob, 0.68 if t_hits >= 2 else 0.60), 0.50, 0.96)), 2)
                is_reliable = True
                status = "success"
                status_note = (
                    f"{status_note} Fused with live Sinhala/English speech meaning ({label})."
                    if status_note
                    else f"Fused vocal acoustics with live speech sentiment ({label})."
                )

            pitch_mod = round(float(np.clip(extracted_feats["f0_cv"] * 4.5 + extracted_feats["harmonicity_mean"] * 0.35, 0.0, 0.98)), 2) if extracted_feats["usable_audio"] else 0.0
            rhythm_calmness = round(float(np.clip(1.0 - min(extracted_feats["burst_rate_hz"] / 6.0, 0.8), 0.15, 0.95)), 2) if extracted_feats["usable_audio"] else 0.0
            source = "Acoustic Feature Extraction from Recorded Audio"
        except Exception as e:
            return {
                "modality": "Vocal Acoustic Analysis",
                "method": "Rule-Based Acoustic Feature Extraction & Signal Validation",
                "data_source": f"Audio Decoding Failed ({e})",
                "status": "error",
                "usable_audio": False,
                "is_reliable": False,
                "acoustic_profile": "INSUFFICIENT",
                "profile_label": "Audio Error",
                "vocal_wellness_score": 0.0,
                "confidence": 0.0,
                "probabilities": {"INSUFFICIENT": 1.0},
                "metrics": {"pitch_modulation": 0.0, "cadence_stability": 0.0, "valence_estimate": 0.5},
                "model_evaluation": {
                    "model_available": model_data is not None,
                    "used_synthetic_pca_model": False,
                    "limitation_note": "Could not decode uploaded audio stream.",
                },
                "clinical_disclaimer": "Non-diagnostic acoustic observation only; audio decoding error occurred.",
            }

    # 2. Path B: Real Browser/Client Measured DSP Acoustic Features
    elif acoustic_features and isinstance(acoustic_features, dict):
        extracted_feats = dict(acoustic_features)
        if speaker_profile is not None:
            return {
                "modality": "Vocal Acoustic Analysis",
                "method": "Speaker Identity Verification Required",
                "data_source": "Speaker verification requires recorded WAV audio",
                "status": "speaker_verification_unavailable",
                "usable_audio": False,
                "is_reliable": False,
                "acoustic_profile": "INSUFFICIENT",
                "profile_label": "Cannot verify elder voice",
                "vocal_wellness_score": 0.0,
                "confidence": 0.0,
                "probabilities": {"INSUFFICIENT": 1.0},
                "metrics": {"pitch_modulation": 0.0, "cadence_stability": 0.0, "valence_estimate": 0.5},
                "acoustic_features": extracted_feats,
                "speaker_verification": {
                    "verified": False,
                    "similarity": 0.0,
                    "reason": "Recorded audio is required to verify the enrolled elder voice.",
                },
                "clinical_disclaimer": "No emotion was estimated because speaker identity could not be verified.",
            }
        cls_res = (
            classify_from_acoustic_features_v3_1(extracted_feats, classify_from_acoustic_features)
            if flags["use_flatness_fix"]
            else classify_from_acoustic_features(extracted_feats)
        )
        used_real_dsp = True

        detected_profile = cls_res["profile"]
        label = cls_res["label"]
        acoustic_score = cls_res["score"]
        confidence = cls_res["confidence"]
        is_reliable = cls_res["is_reliable"]
        status = cls_res["status"]
        status_note = cls_res["status_note"]
        ml_probabilities = cls_res["probabilities"]

        f0_cv_v = float(extracted_feats.get("f0_cv", 0.0) or 0.0)
        harm_v = float(extracted_feats.get("harmonicity_mean", 0.0) or 0.0)
        burst_v = float(extracted_feats.get("burst_rate_hz", 0.0) or 0.0)
        pitch_mod = round(float(np.clip(f0_cv_v * 4.5 + harm_v * 0.35, 0.0, 0.98)), 2) if is_reliable else 0.0
        rhythm_calmness = round(float(np.clip(1.0 - min(burst_v / 6.0, 0.8), 0.15, 0.95)), 2) if is_reliable else 0.0
        source = "Client-Measured Multi-Feature Acoustic Prosody"

    # 3. Path C: Explicit 30-dim PCA vector OR explicit preset/RALPA simulation cues
    elif (features and len(features) == 30) or (simulated_cues and isinstance(simulated_cues, dict) and (simulated_cues.get("spoken_text") or "pc1" in simulated_cues or "pitch_modulation" in simulated_cues)):
        spoken_text = str((simulated_cues or {}).get("spoken_text", "")).lower().strip()
        target_cue = None
        default_pitch = 0.65
        default_rhythm = 0.60

        if spoken_text:
            words = set(re.findall(r"[\w\u0d80-\u0dff]+", spoken_text.lower()))

            def has_match(kw_list):
                for kw in kw_list:
                    kw_lower = kw.lower()
                    if " " in kw_lower:
                        if kw_lower in spoken_text:
                            return True
                    elif kw_lower in words:
                        return True
                return False

            if has_match(["happy", "good", "great", "fine", "peace", "joy", "wonderful", "smile", "cheerful", "grateful", "blessed", "love", "hondin", "hodin", "hari", "sathutu", "sathutin", "yes", "ow", "හොඳින්", "හොඳයි", "සතුටින්", "සතුටුයි", "සැනසීමක්", "සුවෙන්", "ඔව්"]):
                target_cue, default_pitch, default_rhythm, confidence = "HAP", 0.85, 0.78, 0.86
            elif has_match(["sad", "lonely", "alone", "cry", "crying", "tired", "bad", "pain", "hopeless", "depressed", "grief", "duk", "dukai", "paalu", "amarui", "thanikama", "දුකයි", "දුක", "පාළුයි", "පාළු", "තනිකම", "තනියම", "අමාරුයි"]):
                target_cue, default_pitch, default_rhythm, confidence = "SAD", 0.35, 0.38, 0.85
            elif has_match(["angry", "hate", "shout", "mad", "annoyed", "furious", "taraha", "tarahai", "තරහයි", "කේන්තියි"]):
                target_cue, default_pitch, default_rhythm, confidence = "ANG", 0.90, 0.88, 0.84
            elif has_match(["confused", "puzzled", "dont know", "what happened", "තේරෙන්නෙ නෑ", "තේරෙන්නේ නෑ", "කරදරයි"]):
                target_cue, default_pitch, default_rhythm, confidence = "DIS", 0.55, 0.45, 0.82
            elif has_match(["fear", "scared", "worry", "worried", "nervous", "anxious", "panic", "afraid", "baya", "bayai", "බයයි", "බියයි", "කලබලයි"]):
                target_cue, default_pitch, default_rhythm, confidence = "FEA", 0.75, 0.82, 0.83
            else:
                target_cue, default_pitch, default_rhythm, confidence = "NEU", 0.65, 0.60, 0.70

            pitch_mod = float((simulated_cues or {}).get("pitch_modulation", default_pitch))
            rhythm_calmness = float((simulated_cues or {}).get("rhythm_calmness", default_rhythm))
            acoustic_score = float(np.clip((pitch_mod * 0.45 + rhythm_calmness * 0.55) * 100.0, 30.0, 95.0))
            source = f"Preset/Transcript Text Cue ('{spoken_text[:30]}')"
        elif features and len(features) == 30 or (simulated_cues and "pc1" in simulated_cues):
            source = "30-Dim Synthetic PCA Feature Vector"
            pitch_mod = float((simulated_cues or {}).get("pitch_modulation", 0.65))
            rhythm_calmness = float((simulated_cues or {}).get("rhythm_calmness", 0.60))
        else:
            # Explicit legacy pitch_modulation-only caller (e.g. RALPA test fixtures)
            p_in = float(simulated_cues.get("pitch_modulation", 0.60))
            if p_in >= 0.82:
                target_cue = "ANG"
            elif p_in <= 0.42:
                target_cue = "SAD"
            else:
                target_cue = "NEU"
            pitch_mod = p_in
            rhythm_calmness = float(simulated_cues.get("rhythm_calmness", 0.60))
            acoustic_score = float(np.clip((pitch_mod * 0.45 + rhythm_calmness * 0.55) * 100.0, 30.0, 95.0))
            confidence = 0.68
            source = "Legacy Numeric Vocal Cues"

        # Use trained synthetic PCA model ONLY when real 30-dim PCA vector was passed
        if model_data and "model" in model_data and ((features and len(features) == 30) or (simulated_cues and "pc1" in simulated_cues)):
            try:
                pipeline = model_data["model"]
                classes = model_data.get("classes", ["ANG", "DIS", "FEA", "HAP", "NEU", "SAD"])
                if features and len(features) == 30:
                    feat_vec = np.array(features, dtype=float).reshape(1, -1)
                else:
                    feat_vec = np.array([float(simulated_cues.get(f"pc{i+1}", 0.0)) for i in range(30)], dtype=float).reshape(1, -1)
                probs = pipeline.predict_proba(feat_vec)[0]
                ml_probabilities = {cls: round(float(p), 4) for cls, p in zip(classes, probs)}
                best_idx = int(np.argmax(probs))
                detected_profile = classes[best_idx]
                weighted_valence = sum(
                    ml_probabilities.get(cls, 0.0) * ACOUSTIC_PROFILES.get(cls, {}).get("valence", 0.5)
                    for cls in classes
                )
                acoustic_score = float(np.clip(weighted_valence * 100.0, 25.0, 96.0))
                confidence = float(np.clip(probs[best_idx], 0.55, 0.99))
            except Exception:
                detected_profile = target_cue or "NEU"
        else:
            detected_profile = target_cue or "NEU"
            ml_probabilities = {detected_profile: round(confidence, 3)}

        label = ACOUSTIC_PROFILES.get(detected_profile, ACOUSTIC_PROFILES["NEU"])["label"]
        status_note = "Note: Preset text cue used (no live microphone waveform provided)."

    # 4. Path D: Empty / No Audio / Empty spoken_text -> Do NOT fabricate Calm (75%)!
    else:
        return {
            "modality": "Vocal Acoustic Analysis",
            "method": "Rule-Based Acoustic Feature Extraction & Signal Validation",
            "grounding_dataset": "Real-time DSP Prosody Norms (Non-Diagnostic)",
            "data_source": "No Audio Signal Provided",
            "status": "insufficient_audio",
            "usable_audio": False,
            "is_reliable": False,
            "acoustic_profile": "INSUFFICIENT",
            "profile_label": "Insufficient Audio",
            "vocal_wellness_score": 0.0,
            "confidence": 0.0,
            "probabilities": {"INSUFFICIENT": 1.0},
            "metrics": {
                "pitch_modulation": 0.0,
                "cadence_stability": 0.0,
                "valence_estimate": 0.5,
            },
            "model_evaluation": {
                "model_available": model_data is not None,
                "used_synthetic_pca_model": False,
                "model_name": "Carevora Acoustic Prosody DSP Analyzer",
                "limitation_note": "No microphone audio or valid speech cues were supplied; refusing to fabricate a Calm baseline.",
            },
            "contributing_insight": "Insufficient vocal evidence; record clear speech or vocal sounds to analyze emotion.",
            "clinical_disclaimer": "Acoustic observation only; not a diagnostic clinical speech classifier.",
        }

    profile_info = ACOUSTIC_PROFILES.get(detected_profile, ACOUSTIC_PROFILES["INSUFFICIENT"])

    return {
        "modality": "Vocal Acoustic Analysis",
        "method": (
            "Bilingual Sinhala+RAVDESS 5-Class Real-Audio Speech Classifier + Acoustic Signal Validation"
            if used_sinhala_hybrid_ml
            else (
                "RAVDESS Real-Audio Speech Emotion Classifier + Acoustic Signal Validation"
                if used_ravdess_ml
                else (
                    "Rule-Based Multi-Feature DSP Acoustic Prosody Extraction"
                    if used_real_dsp
                    else "Rule-Based Speech/Cue Evaluation (Non-Waveform Mode)"
                )
            )
        ),
        "grounding_dataset": (
            "Carevora Bilingual Sinhala (jithara) + RAVDESS 5-Class Real Audio"
            if used_sinhala_hybrid_ml
            else (
                "RAVDESS Audio-Only Speech Actors 01-24 (Real Audio)"
                if used_ravdess_ml
                else (
                    "Acoustic DSP Signal Features (Rule-Based Prosody)"
                    if used_real_dsp
                    else "Carevora Synthetic Vocal Emotion Dataset v1 (CREMA-D PCA Norms)"
                )
            )
        ),
        "data_source": source,
        "status": status,
        "usable_audio": bool(is_reliable),
        "is_reliable": bool(is_reliable),
        "acoustic_profile": detected_profile,
        "profile_label": label,
        "vocal_wellness_score": round(float(acoustic_score), 1),
        "confidence": round(float(confidence), 2),
        "probabilities": ml_probabilities if ml_probabilities else {detected_profile: round(float(confidence), 2)},
        "metrics": {
            "pitch_modulation": round(float(pitch_mod), 2),
            "cadence_stability": round(float(rhythm_calmness), 2),
            "valence_estimate": profile_info["valence"],
        },
        "acoustic_features": extracted_feats,
        **({"speaker_verification": speaker_verification} if speaker_verification is not None else {}),
        "model_evaluation": {
            "model_available": active_speech_model_data is not None if used_real_dsp else (model_data is not None),
            "used_sinhala_hybrid_model": used_sinhala_hybrid_ml,
            "used_ravdess_model": used_ravdess_ml,
            "used_synthetic_pca_model": bool(not used_real_dsp and model_data is not None and features and len(features) == 30),
            "pipeline_version": "v3_1_p2" if is_v31_mode else "legacy",
            "sinhala_model_quarantined": bool(quarantine_sinhala),
            "active_speech_model": (
                "sinhala_hybrid"
                if used_sinhala_hybrid_ml
                else (
                    "ravdess"
                    if used_ravdess_ml
                    else (
                        "legacy_pca"
                        if bool(not used_real_dsp and model_data is not None and features and len(features) == 30)
                        else ("dsp" if used_real_dsp else "none")
                    )
                )
            ),
            "model_name": (
                f"Carevora Sinhala+RAVDESS 5-Class Classifier ({active_speech_model_data.get('selected_algorithm', 'Bilingual_SoftVoting_Ensemble')})"
                if used_sinhala_hybrid_ml
                else (
                    f"Carevora RAVDESS Speech Classifier ({active_speech_model_data.get('selected_algorithm', 'SVM_RBF_Calibrated')})"
                    if used_ravdess_ml
                    else ("Carevora Acoustic Prosody DSP Analyzer" if used_real_dsp else "Carevora Vocal Affect Classifier")
                )
            ),
            "trained_classes": (
                active_speech_model_data.get("classes", list(ACOUSTIC_PROFILES.keys()))
                if (used_ravdess_ml or used_sinhala_hybrid_ml) and active_speech_model_data
                else (model_data.get("classes", list(ACOUSTIC_PROFILES.keys())) if model_data else list(ACOUSTIC_PROFILES.keys()))
            ),
            "sinhala_held_out_accuracy": (
                active_speech_model_data.get("sinhala_held_out_metrics", {}).get("accuracy")
                if used_sinhala_hybrid_ml and active_speech_model_data
                else None
            ),
            "unseen_speaker_ravdess_accuracy": (
                active_speech_model_data.get("ravdess_unseen_speaker_metrics", {}).get("accuracy")
                if used_sinhala_hybrid_ml and active_speech_model_data
                else (
                    active_speech_model_data.get("held_out_test_metrics", {}).get("test_accuracy")
                    if used_ravdess_ml and active_speech_model_data
                    else None
                )
            ),
            "limitation_note": (
                active_speech_model_data.get("clinical_disclaimer", "")
                if (used_ravdess_ml or used_sinhala_hybrid_ml) and active_speech_model_data
                else (
                    "Existing carevora_vocal_model.joblib was trained on synthetic 30-dim CREMA-D PCA norms, not raw microphone audio. "
                    "Non-speech / heuristic path used; treat as supportive, non-diagnostic evidence."
                )
            ),
        },
        "contributing_insight": (
            status_note
            if status_note
            else f"Observed acoustic profile: {label}. Pitch modulation ({round(float(pitch_mod), 2)}) and cadence ({round(float(rhythm_calmness), 2)})."
        ),
        "clinical_disclaimer": (
            "Supportive observation from real Sinhala + RAVDESS speech acoustics with training-only elderly/mic augmentations; not a clinical diagnosis."
            if used_sinhala_hybrid_ml
            else (
                "Supportive observation from RAVDESS-trained speech acoustics (acted young-adult English corpus; NOT validated for Sinhala elderly speech); not a diagnostic clinical speech classifier."
                if used_ravdess_ml
                else "Supportive acoustic observation only (non-diagnostic); not a clinical speech classifier."
            )
        ),
    }
