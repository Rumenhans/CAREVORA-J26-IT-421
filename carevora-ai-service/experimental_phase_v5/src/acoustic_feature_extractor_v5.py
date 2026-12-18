"""
CAREVORA Phase V5 — Branch B: Age-Adaptive Acoustic & Prosodic Feature Extractor
=================================================================================
Fully implemented, deterministic, standalone acoustic extractor (zero production imports,
zero pretrained weight downloads). Preserves V3.6.1/V3.9/V4.1 acoustic safety lessons:
  - Target 16 kHz mono float64 reference audio, DC-offset removal ONLY.
  - ZERO test-time fixed-RMS gain matching.
  - ZERO 65 Hz high-pass filtering.
  - Strict signal QC distinguishing valid speech from `INVALID_AUDIO` and `NO_SPEECH`.

Extracts:
  1. 84 explicitly named utterance-level acoustic features covering ALL Phase V5 Section 4 cues:
     - MFCC (13 mean, 13 std, 13 delta mean = 39)
     - Fundamental Frequency F0 (mean, median, std, IQR st, range st, voiced ratio = 6)
     - Jitter (local relative F0 period perturbation = 1)
     - Shimmer (local amplitude perturbation dB = 1)
     - Harmonic-to-Noise Ratio HNR (mean dB, std dB = 2) — key elderly presbyphonia cue
     - Energy & Intensity (active RMS, RMS dB mean/std/dynamic range, crest factor = 5)
     - Speech Rate (syllable-nucleus rate Hz, articulation rate Hz = 2)
     - Pause Duration (pause ratio, pauses/sec, mean pause ms, max pause ms = 4)
     - Spectral Features (centroid mean/std, rolloff 85%, bandwidth, flatness, tilt,
       low/high ratio dB, spectral kurtosis, ZCR mean/IQR = 10)
     - V4.1 SAD vs. NEU Discriminators (F1/F2/F3 proxies, F1/F2 std, F2/F1 ratio,
       H1-H2 glottal breathiness dB, 2nd-vs-1st-half energy/F1/centroid deltas,
       voiced-segment mean/max ms, frame energy entropy, low-energy voiced ratio = 14)
  2. Frame-level temporal acoustic tensor `(T, 32)` sampled at exact `50 Hz` (`20 ms` hop =
     320 samples at 16 kHz) so Branch B aligns frame-for-frame with WavLM / HuBERT / XLS-R!
"""

from __future__ import annotations

import io
import math
import wave
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Tuple

import numpy as np
from scipy.fft import dct
from scipy.signal import resample_poly

SR_TARGET = 16000
WIN_LEN = 512      # 32 ms window at 16 kHz
HOP_LEN = 320      # 20 ms hop (50 Hz) — exact stride match to WavLM/HuBERT/XLS-R!
N_MFCC = 13
N_MELS = 40
FRAME_TEMPORAL_DIM = 32

_HANN_512 = np.hanning(WIN_LEN).astype(np.float64)
_FREQS_512 = np.fft.rfftfreq(WIN_LEN, d=1.0 / SR_TARGET)


def _build_mel_filterbank(sr: int = SR_TARGET, n_fft: int = WIN_LEN, n_mels: int = N_MELS) -> np.ndarray:
    fmin, fmax = 60.0, sr / 2.0
    mel_min = 2595.0 * math.log10(1.0 + fmin / 700.0)
    mel_max = 2595.0 * math.log10(1.0 + fmax / 700.0)
    mels = np.linspace(mel_min, mel_max, n_mels + 2)
    hz = 700.0 * (10.0 ** (mels / 2595.0) - 1.0)
    bins = np.floor((n_fft + 1) * hz / sr).astype(int)
    fb = np.zeros((n_mels, n_fft // 2 + 1), dtype=np.float64)
    for m in range(1, n_mels + 1):
        left, center, right = bins[m - 1], bins[m], bins[m + 1]
        if center > left:
            fb[m - 1, left:center] = (np.arange(left, center) - left) / float(center - left)
        if right > center:
            fb[m - 1, center:right] = (right - np.arange(center, right)) / float(right - center)
    return fb


_MEL_FB = _build_mel_filterbank()
_F1_MASK = (_FREQS_512 >= 250.0) & (_FREQS_512 <= 950.0)
_F2_MASK = (_FREQS_512 >= 950.0) & (_FREQS_512 <= 2600.0)
_F3_MASK = (_FREQS_512 >= 2400.0) & (_FREQS_512 <= 3800.0)
_BAND_MASK = (_FREQS_512 >= 75.0) & (_FREQS_512 <= 6500.0)
_LOW_MASK = (_FREQS_512 >= 75.0) & (_FREQS_512 <= 1000.0)
_HIGH_MASK = (_FREQS_512 >= 2000.0) & (_FREQS_512 <= 6500.0)

UTTERANCE_FEATURE_NAMES: Tuple[str, ...] = (
    tuple(f"mfcc_{i}_mean" for i in range(N_MFCC))
    + tuple(f"mfcc_{i}_std" for i in range(N_MFCC))
    + tuple(f"delta_mfcc_{i}_mean" for i in range(N_MFCC))
    + (
        "f0_mean_hz",
        "f0_median_hz",
        "f0_std_hz",
        "f0_iqr_st",
        "f0_range_st",
        "voiced_fraction",
        "jitter_local",
        "shimmer_local_db",
        "hnr_mean_db",
        "hnr_std_db",
        "active_rms_mean",
        "rms_db_mean",
        "rms_db_std",
        "rms_dynamic_range_db",
        "crest_factor",
        "syllable_nucleus_rate_hz",
        "articulation_rate_hz",
        "pause_ratio",
        "pauses_per_sec",
        "pause_mean_ms",
        "pause_max_ms",
        "spectral_centroid_mean_hz",
        "spectral_centroid_std_hz",
        "spectral_rolloff85_mean_hz",
        "spectral_bandwidth_mean_hz",
        "spectral_flatness_mean",
        "spectral_tilt_slope",
        "low_high_energy_ratio_db",
        "spectral_kurtosis_mean",
        "zcr_mean",
        "zcr_iqr",
        "f1_proxy_mean_hz",
        "f1_proxy_std_hz",
        "f2_proxy_mean_hz",
        "f2_proxy_std_hz",
        "f3_proxy_mean_hz",
        "f2_f1_ratio_mean",
        "h1_h2_glottal_proxy_db",
        "energy_half_delta_db",
        "f0_f1_half_delta_st",
        "centroid_half_delta_hz",
        "voiced_seg_mean_ms",
        "voiced_seg_max_ms",
        "frame_energy_entropy",
        "low_energy_voiced_ratio",
    )
)
assert len(UTTERANCE_FEATURE_NAMES) == 84


@dataclass
class V5AcousticExtractionResult:
    usable_audio: bool
    qc_status: str  # "ok" | "invalid_audio" | "no_speech"
    reject_reason: Optional[str]
    utterance_vector: Optional[np.ndarray]  # shape (84,), float32
    temporal_sequence: Optional[np.ndarray]  # shape (T, 32), float32 (50 Hz aligned)
    valid_frames: int
    qc_metrics: Dict[str, Any]


def decode_wav_bytes_v5(wav_bytes: bytes) -> Tuple[np.ndarray, int]:
    """Decodes PCM16/PCM8 WAV bytes into mono float64 in [-1, 1]."""
    with wave.open(io.BytesIO(wav_bytes), "rb") as wf:
        n_ch = wf.getnchannels()
        sampwidth = wf.getsampwidth()
        sr = wf.getframerate()
        raw = wf.readframes(wf.getnframes())
    if sampwidth == 2:
        arr = np.frombuffer(raw, dtype="<i2").astype(np.float64) / 32768.0
    elif sampwidth == 1:
        arr = (np.frombuffer(raw, dtype=np.uint8).astype(np.float64) - 128.0) / 128.0
    elif sampwidth == 4:
        arr = np.frombuffer(raw, dtype="<i4").astype(np.float64) / 2147483648.0
    else:
        raise ValueError(f"Unsupported WAV sample width: {sampwidth} bytes")
    if n_ch > 1:
        arr = arr.reshape(-1, n_ch).mean(axis=1)
    return arr, int(sr)


def prepare_reference_audio_v5(samples: np.ndarray, sample_rate: int) -> Tuple[np.ndarray, Dict[str, Any]]:
    """
    Converts input audio to 16 kHz mono float64 with DC-offset removal ONLY.
    Preserves true vocal loudness (NO test-time gain matching, NO 65 Hz high-pass filter).
    """
    arr = np.asarray(samples, dtype=np.float64)
    if arr.ndim > 1:
        arr = arr.mean(axis=1)
    if arr.size == 0 or not np.all(np.isfinite(arr)):
        return np.zeros(0, dtype=np.float64), {
            "sample_rate_in": int(sample_rate),
            "duration_sec": 0.0,
            "clipped_ratio": 0.0,
            "finite": False,
        }
    if int(sample_rate) <= 0:
        raise ValueError(f"Invalid sample_rate={sample_rate}")
    if int(sample_rate) != SR_TARGET:
        g = math.gcd(int(sample_rate), SR_TARGET)
        y16 = resample_poly(arr, SR_TARGET // g, int(sample_rate) // g).astype(np.float64)
    else:
        y16 = arr.copy()
    y16 = y16 - float(np.mean(y16))
    clipped_ratio = float(np.mean(np.abs(y16) >= 0.995))
    return y16, {
        "sample_rate_in": int(sample_rate),
        "sample_rate_target": SR_TARGET,
        "duration_sec": round(float(y16.size / float(SR_TARGET)), 4),
        "clipped_ratio": round(clipped_ratio, 5),
        "finite": True,
    }


def _estimate_f0_and_hnr_frame(frame: np.ndarray, sr: int = SR_TARGET) -> Tuple[float, float, float]:
    """
    Autocorrelation pitch + Harmonic-to-Noise Ratio (HNR in dB) for a single frame.
    Returns `(f0_hz, hnr_db, peak_autocorr_ratio)` where `f0_hz = 0.0` if unvoiced.
    """
    w = frame * _HANN_512
    e0 = float(np.dot(w, w))
    if e0 <= 1e-10:
        return 0.0, 0.0, 0.0
    n_fft = 1024
    spec = np.fft.rfft(w, n=n_fft)
    ac = np.fft.irfft(spec * np.conj(spec), n=n_fft)[:WIN_LEN]
    ac_norm = ac / max(ac[0], 1e-12)
    # 65 Hz to 420 Hz search range (covers older male bass voices & female voices)
    lag_min = max(1, int(sr / 420.0))
    lag_max = min(WIN_LEN - 2, int(sr / 65.0))
    sub = ac_norm[lag_min : lag_max + 1]
    if sub.size == 0:
        return 0.0, 0.0, 0.0
    rel_idx = int(np.argmax(sub))
    r_max = float(sub[rel_idx])
    lag = lag_min + rel_idx
    if r_max < 0.32:
        return 0.0, 0.0, r_max
    # Parabolic interpolation around peak lag
    if 1 <= lag < WIN_LEN - 1:
        y0, y1, y2 = ac_norm[lag - 1], ac_norm[lag], ac_norm[lag + 1]
        denom = (y0 - 2.0 * y1 + y2)
        delta = 0.5 * (y0 - y2) / denom if abs(denom) > 1e-12 else 0.0
        lag_refined = max(float(lag_min), min(float(lag_max), lag + max(-0.5, min(0.5, delta))))
    else:
        lag_refined = float(lag)
    f0_hz = float(sr / lag_refined)
    r_clamped = min(max(r_max, 1e-4), 0.9995)
    hnr_db = float(10.0 * math.log10(r_clamped / (1.0 - r_clamped)))
    return f0_hz, hnr_db, r_max


def _band_centroid(mag: np.ndarray, freqs: np.ndarray) -> np.ndarray:
    w = mag * mag
    return np.sum(w * freqs[None, :], axis=1) / np.maximum(np.sum(w, axis=1), 1e-12)


class AcousticFeatureExtractorV5:
    """
    Standalone Phase V5 Branch B acoustic & prosodic feature extractor.
    Outputs both an 84-dim utterance summary and a 50 Hz `(T, 32)` temporal sequence.
    """

    def __init__(self, min_duration_sec: float = 0.45, max_temporal_frames: int = 300) -> None:
        self.min_duration_sec = float(min_duration_sec)
        self.max_temporal_frames = int(max_temporal_frames)
        self.utterance_dim = len(UTTERANCE_FEATURE_NAMES)
        self.temporal_dim = FRAME_TEMPORAL_DIM

    def extract_from_wav_bytes(self, wav_bytes: bytes) -> V5AcousticExtractionResult:
        try:
            samples, sr = decode_wav_bytes_v5(wav_bytes)
        except Exception as exc:
            return V5AcousticExtractionResult(
                usable_audio=False,
                qc_status="invalid_audio",
                reject_reason=f"invalid_wav_payload: {exc}",
                utterance_vector=None,
                temporal_sequence=None,
                valid_frames=0,
                qc_metrics={"usable_audio": False, "duration_sec": 0.0},
            )
        return self.extract_from_waveform(samples, sample_rate=sr)

    def extract_from_waveform(
        self, samples: np.ndarray, sample_rate: int = SR_TARGET
    ) -> V5AcousticExtractionResult:
        y16, prep = prepare_reference_audio_v5(samples, sample_rate)
        if not prep["finite"] or y16.size < WIN_LEN or prep["duration_sec"] < self.min_duration_sec:
            return V5AcousticExtractionResult(
                usable_audio=False,
                qc_status="invalid_audio",
                reject_reason="audio_corrupt_or_too_short_lt_0_45s",
                utterance_vector=None,
                temporal_sequence=None,
                valid_frames=0,
                qc_metrics={**prep, "usable_audio": False},
            )

        n_frames = 1 + (y16.size - WIN_LEN) // HOP_LEN
        frames = np.lib.stride_tricks.sliding_window_view(y16, WIN_LEN)[::HOP_LEN][:n_frames]
        rms = np.sqrt(np.mean(frames * frames, axis=1))
        peak_rms = float(np.percentile(rms, 95))
        floor_rms = float(np.percentile(rms, 15))

        # Silence check (preserve quiet elderly speech down to ~0.0012 RMS while rejecting dead silence)
        if peak_rms < 0.0012:
            return V5AcousticExtractionResult(
                usable_audio=False,
                qc_status="no_speech",
                reject_reason="silence_or_near_zero_energy",
                utterance_vector=None,
                temporal_sequence=None,
                valid_frames=0,
                qc_metrics={**prep, "usable_audio": False, "peak_rms": round(peak_rms, 6)},
            )

        spec = np.fft.rfft(frames * _HANN_512[None, :], n=WIN_LEN, axis=1)
        mag = np.abs(spec)
        power = (mag * mag) + 1e-12

        # Adaptive speech activity & broadband white-noise rejection
        active_thresh = max(0.0010, max(floor_rms * 1.8, peak_rms * 0.14))
        active_mask = rms >= active_thresh
        active_idx = np.where(active_mask)[0]

        band_pow = power[:, _BAND_MASK]
        flatness_all = np.exp(np.mean(np.log(band_pow), axis=1)) / np.maximum(np.mean(band_pow, axis=1), 1e-12)
        mean_flatness = float(np.mean(flatness_all[active_idx])) if active_idx.size > 0 else float(np.mean(flatness_all))

        # Pitch & HNR across frames
        f0_arr = np.zeros(n_frames, dtype=np.float64)
        hnr_arr = np.zeros(n_frames, dtype=np.float64)
        for idx in active_idx:
            f0_v, hnr_v, _ = _estimate_f0_and_hnr_frame(frames[idx], SR_TARGET)
            f0_arr[idx] = f0_v
            hnr_arr[idx] = hnr_v

        voiced_mask = f0_arr > 0.0
        voiced_fraction = float(np.mean(voiced_mask))
        active_speech_sec = float(active_idx.size * (HOP_LEN / float(SR_TARGET)))

        # Reject pure broadband white/pink noise (high spectral flatness + virtually no voiced periodicity)
        if active_idx.size < 4 or active_speech_sec < 0.16 or (mean_flatness > 0.58 and voiced_fraction < 0.06):
            return V5AcousticExtractionResult(
                usable_audio=False,
                qc_status="no_speech",
                reject_reason="broadband_noise_or_insufficient_voiced_speech",
                utterance_vector=None,
                temporal_sequence=None,
                valid_frames=0,
                qc_metrics={
                    **prep,
                    "usable_audio": False,
                    "peak_rms": round(peak_rms, 6),
                    "spectral_flatness_mean": round(mean_flatness, 4),
                    "voiced_fraction": round(voiced_fraction, 4),
                },
            )

        # MFCCs & Deltas
        log_mel = np.log(np.maximum(power @ _MEL_FB.T, 1e-10))
        mfcc = dct(log_mel, type=2, axis=1, norm="ortho")[:, :N_MFCC]
        delta_mfcc = np.vstack([np.zeros((1, N_MFCC)), np.diff(mfcc, axis=0)])

        mfcc_a = mfcc[active_idx]
        dmfcc_a = delta_mfcc[active_idx]
        mfcc_mean = np.mean(mfcc_a, axis=0)
        mfcc_std = np.std(mfcc_a, axis=0)
        dmfcc_mean = np.mean(dmfcc_a, axis=0)

        # F0, Jitter, Shimmer, HNR
        v_f0 = f0_arr[voiced_mask]
        v_hnr = hnr_arr[voiced_mask]
        if v_f0.size >= 3:
            f0_mean = float(np.mean(v_f0))
            f0_med = float(np.median(v_f0))
            f0_std = float(np.std(v_f0))
            f0_st = 12.0 * np.log2(np.maximum(v_f0, 50.0) / 50.0)
            f0_iqr_st = float(np.percentile(f0_st, 75) - np.percentile(f0_st, 25))
            f0_range_st = float(np.percentile(f0_st, 95) - np.percentile(f0_st, 5))
            periods = 1.0 / np.maximum(v_f0, 50.0)
            jitter_local = float(np.mean(np.abs(np.diff(periods))) / max(float(np.mean(periods)), 1e-6))
            v_rms = rms[voiced_mask]
            shimmer_local_db = float(np.mean(np.abs(20.0 * np.log10(np.maximum(v_rms[1:], 1e-6) / np.maximum(v_rms[:-1], 1e-6)))))
            hnr_mean_db = float(np.mean(v_hnr))
            hnr_std_db = float(np.std(v_hnr))
        else:
            f0_mean = f0_med = f0_std = f0_iqr_st = f0_range_st = 0.0
            jitter_local = shimmer_local_db = hnr_mean_db = hnr_std_db = 0.0

        # Energy & Intensity
        rms_a = rms[active_idx]
        rms_db_a = 20.0 * np.log10(np.maximum(rms_a, 1e-6))
        active_rms_mean = float(np.mean(rms_a))
        rms_db_mean = float(np.mean(rms_db_a))
        rms_db_std = float(np.std(rms_db_a))
        rms_dyn_range_db = float(np.percentile(rms_db_a, 95) - np.percentile(rms_db_a, 10))
        crest_factor = float(np.max(np.abs(y16)) / max(float(np.sqrt(np.mean(y16 * y16))), 1e-6))

        # Speech rate (syllable nuclei spaced >= 120 ms = 6 frames at 20 ms hop)
        kernel = np.array([0.1, 0.2, 0.4, 0.2, 0.1], dtype=np.float64)
        smooth_rms = np.convolve(rms, kernel, mode="same") if n_frames >= 5 else rms
        peak_floor = max(active_thresh * 1.15, float(np.percentile(smooth_rms, 55)))
        min_gap = 6
        nuc_count = 0
        last_nuc = -min_gap
        for i in range(1, n_frames - 1):
            if (
                smooth_rms[i] >= peak_floor
                and smooth_rms[i] >= smooth_rms[i - 1]
                and smooth_rms[i] > smooth_rms[i + 1]
                and (i - last_nuc) >= min_gap
            ):
                nuc_count += 1
                last_nuc = i
        total_dur = max(float(prep["duration_sec"]), 0.2)
        syllable_rate_hz = float(nuc_count / total_dur)
        articulation_rate_hz = float(nuc_count / max(active_speech_sec, 0.2))

        # Pause & contiguous voiced-segment duration statistics
        hop_ms = (HOP_LEN / float(SR_TARGET)) * 1000.0
        pause_durs: List[float] = []
        voiced_durs: List[float] = []
        cur_p, cur_v = 0, 0
        for is_act in active_mask:
            if is_act:
                if cur_p >= 3:
                    pause_durs.append(cur_p * hop_ms)
                cur_p = 0
                cur_v += 1
            else:
                if cur_v >= 2:
                    voiced_durs.append(cur_v * hop_ms)
                cur_v = 0
                cur_p += 1
        if cur_p >= 3:
            pause_durs.append(cur_p * hop_ms)
        if cur_v >= 2:
            voiced_durs.append(cur_v * hop_ms)

        pause_ratio = float(1.0 - np.mean(active_mask))
        pauses_per_sec = float(len(pause_durs) / total_dur)
        pause_mean_ms = float(np.mean(pause_durs)) if pause_durs else 0.0
        pause_max_ms = float(np.max(pause_durs)) if pause_durs else 0.0
        voiced_seg_mean_ms = float(np.mean(voiced_durs)) if voiced_durs else 0.0
        voiced_seg_max_ms = float(np.max(voiced_durs)) if voiced_durs else 0.0

        # Spectral features on active frames
        band_mag_a = mag[active_idx][:, _BAND_MASK]
        band_freqs = _FREQS_512[_BAND_MASK]
        mag_sum = np.maximum(np.sum(band_mag_a, axis=1), 1e-12)
        cent_a = np.sum(band_mag_a * band_freqs[None, :], axis=1) / mag_sum
        bw_a = np.sqrt(np.sum(band_mag_a * ((band_freqs[None, :] - cent_a[:, None]) ** 2), axis=1) / mag_sum)
        pow_a = power[active_idx]
        cum_p = np.cumsum(pow_a, axis=1)
        roll_idx = np.argmax(cum_p >= 0.85 * cum_p[:, -1:], axis=1)
        roll85_mean = float(np.mean(_FREQS_512[roll_idx]))

        low_e = float(np.mean(np.sum(pow_a[:, _LOW_MASK], axis=1))) + 1e-12
        high_e = float(np.mean(np.sum(pow_a[:, _HIGH_MASK], axis=1))) + 1e-12
        low_high_db = float(10.0 * math.log10(low_e / high_e))

        log_f = np.log10(np.maximum(band_freqs, 1.0))
        mean_log_p = np.mean(10.0 * np.log10(pow_a[:, _BAND_MASK]), axis=0)
        tilt_slope = float(np.polyfit(log_f, mean_log_p, 1)[0])

        p_norm = pow_a[:, _BAND_MASK] / np.maximum(np.sum(pow_a[:, _BAND_MASK], axis=1, keepdims=True), 1e-12)
        mu_f = np.sum(p_norm * band_freqs[None, :], axis=1, keepdims=True)
        diff_f = band_freqs[None, :] - mu_f
        var_f = np.maximum(np.sum(p_norm * (diff_f ** 2), axis=1), 1.0)
        spec_kurt = float(np.mean(np.clip(np.sum(p_norm * (diff_f ** 4), axis=1) / (var_f ** 2), 0.0, 50.0)))

        signs = frames >= 0.0
        zcr_all = np.sum(signs[:, 1:] != signs[:, :-1], axis=1) / float(WIN_LEN - 1)
        zcr_a = zcr_all[active_idx]
        zcr_mean = float(np.mean(zcr_a))
        zcr_iqr = float(np.percentile(zcr_a, 75) - np.percentile(zcr_a, 25))

        # V4.1 SAD vs. NEU Discriminators: Formants, H1-H2 Glottal Breathiness, Half-Utterance Deltas
        mag_a = mag[active_idx]
        f1_a = _band_centroid(mag_a[:, _F1_MASK], _FREQS_512[_F1_MASK])
        f2_a = _band_centroid(mag_a[:, _F2_MASK], _FREQS_512[_F2_MASK])
        f3_a = _band_centroid(mag_a[:, _F3_MASK], _FREQS_512[_F3_MASK])
        f1_mean, f1_std = float(np.mean(f1_a)), float(np.std(f1_a))
        f2_mean, f2_std = float(np.mean(f2_a)), float(np.std(f2_a))
        f3_mean = float(np.mean(f3_a))
        f2_f1_ratio = float(np.mean(f2_a / np.maximum(f1_a, 120.0)))

        if 75.0 <= f0_med <= 400.0:
            h1_m = (_FREQS_512 >= f0_med * 0.78) & (_FREQS_512 <= f0_med * 1.28)
            h2_m = (_FREQS_512 >= f0_med * 1.72) & (_FREQS_512 <= f0_med * 2.35)
            if np.any(h1_m) and np.any(h2_m):
                e_h1 = float(np.mean(np.max(pow_a[:, h1_m], axis=1))) + 1e-12
                e_h2 = float(np.mean(np.max(pow_a[:, h2_m], axis=1))) + 1e-12
                h1_h2_db = float(10.0 * math.log10(e_h1 / e_h2))
            else:
                h1_h2_db = 0.0
        else:
            h1_h2_db = 0.0

        mid = active_idx.size // 2
        if mid >= 2:
            energy_half_delta_db = float(np.mean(rms_db_a[mid:]) - np.mean(rms_db_a[:mid]))
            f0_f1_half_delta_st = float(
                12.0 * math.log2(max(float(np.median(f1_a[mid:])), 80.0) / max(float(np.median(f1_a[:mid])), 80.0))
            )
            centroid_half_delta_hz = float(np.mean(cent_a[mid:]) - np.mean(cent_a[:mid]))
        else:
            energy_half_delta_db = f0_f1_half_delta_st = centroid_half_delta_hz = 0.0

        e_norm = (rms * rms) + 1e-12
        p_e = e_norm / float(np.sum(e_norm))
        energy_entropy = float(-np.sum(p_e * np.log(p_e)) / max(math.log(max(n_frames, 2)), 1e-9))
        low_energy_ratio = float(np.mean(rms_a <= (0.45 * float(np.median(rms_a)))))

        utt_vec = np.concatenate(
            [
                mfcc_mean,
                mfcc_std,
                dmfcc_mean,
                np.array(
                    [
                        f0_mean, f0_med, f0_std, f0_iqr_st, f0_range_st, voiced_fraction,
                        jitter_local, shimmer_local_db, hnr_mean_db, hnr_std_db,
                        active_rms_mean, rms_db_mean, rms_db_std, rms_dyn_range_db, crest_factor,
                        syllable_rate_hz, articulation_rate_hz,
                        pause_ratio, pauses_per_sec, pause_mean_ms, pause_max_ms,
                        float(np.mean(cent_a)), float(np.std(cent_a)), roll85_mean, float(np.mean(bw_a)),
                        mean_flatness, tilt_slope, low_high_db, spec_kurt, zcr_mean, zcr_iqr,
                        f1_mean, f1_std, f2_mean, f2_std, f3_mean, f2_f1_ratio,
                        h1_h2_db, energy_half_delta_db, f0_f1_half_delta_st, centroid_half_delta_hz,
                        voiced_seg_mean_ms, voiced_seg_max_ms, energy_entropy, low_energy_ratio,
                    ],
                    dtype=np.float64,
                ),
            ]
        )
        utt_vec = np.nan_to_num(utt_vec, nan=0.0, posinf=0.0, neginf=0.0).astype(np.float32)

        # Build 50 Hz aligned temporal acoustic sequence `(T, 32)` for Branch B -> BiLSTM/Attention
        t_use = min(n_frames, self.max_temporal_frames)
        rms_db_all = 20.0 * np.log10(np.maximum(rms[:t_use], 1e-6))
        rms_db_norm = (rms_db_all - np.mean(rms_db_all)) / max(float(np.std(rms_db_all)), 1.0)
        d_rms = np.concatenate(([0.0], np.diff(rms_db_norm)))
        f0_log_norm = np.where(f0_arr[:t_use] > 0.0, np.log2(np.maximum(f0_arr[:t_use], 50.0) / 150.0), 0.0)
        hnr_norm = np.clip(hnr_arr[:t_use] / 25.0, -1.0, 1.5)
        cent_all = np.sum(mag[:t_use, _BAND_MASK] * band_freqs[None, :], axis=1) / np.maximum(
            np.sum(mag[:t_use, _BAND_MASK], axis=1), 1e-12
        )
        cent_norm = (cent_all - 1500.0) / 1500.0

        mfcc_norm = (mfcc[:t_use] - np.mean(mfcc[:t_use], axis=0, keepdims=True)) / np.maximum(
            np.std(mfcc[:t_use], axis=0, keepdims=True), 1e-4
        )
        dmfcc_norm = (delta_mfcc[:t_use] - np.mean(delta_mfcc[:t_use], axis=0, keepdims=True)) / np.maximum(
            np.std(delta_mfcc[:t_use], axis=0, keepdims=True), 1e-4
        )

        seq = np.hstack(
            [
                mfcc_norm,
                dmfcc_norm,
                rms_db_norm[:, None],
                d_rms[:, None],
                f0_log_norm[:, None],
                hnr_norm[:, None],
                zcr_all[:t_use, None],
                cent_norm[:, None],
            ]
        )
        seq = np.nan_to_num(seq, nan=0.0, posinf=0.0, neginf=0.0).astype(np.float32)

        return V5AcousticExtractionResult(
            usable_audio=True,
            qc_status="ok",
            reject_reason=None,
            utterance_vector=utt_vec,
            temporal_sequence=seq,
            valid_frames=int(t_use),
            qc_metrics={
                **prep,
                "usable_audio": True,
                "active_speech_duration_sec": round(active_speech_sec, 4),
                "voiced_fraction": round(voiced_fraction, 4),
                "hnr_mean_db": round(hnr_mean_db, 2),
                "h1_h2_glottal_proxy_db": round(h1_h2_db, 2),
                "f0_median_hz": round(f0_med, 1),
                "pause_ratio": round(pause_ratio, 4),
                "spectral_flatness_mean": round(mean_flatness, 4),
            },
        )
