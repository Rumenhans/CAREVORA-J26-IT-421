"""
Resampling Ablation Experiment (Workstream 1.3)
===============================================
Compares:
  1. Legacy ScriptProcessor box-averaging (`live_voice_capture_web.dart:192-200`)
  2. Windowed-sinc FIR + fractional interpolation (matching `worklet_resampler_spec.js`)
  3. Reference SciPy polyphase anti-aliased FIR resampling (`scipy.signal.resample_poly`)

Measures aliasing rejection above 8 kHz, 177-dim acoustic feature fidelity, latency,
and downstream prediction consistency on RAVDESS 48 kHz WAVs.
"""

import math
import time
from typing import Any, Dict, List

import numpy as np
from scipy.signal import resample_poly


def box_average_downsample(samples: np.ndarray, src_sr: int, dst_sr: int = 16000) -> np.ndarray:
    """Exact NumPy replica of `WebLiveVoiceCaptureService` ScriptProcessor loop (no LPF)."""
    if src_sr == dst_sr or len(samples) == 0:
        return samples.astype(np.float64)
    ratio = float(src_sr) / float(dst_sr)
    cursor = 0.0
    out = []
    n = len(samples)
    while cursor < n:
        s_idx = int(math.floor(cursor))
        next_cursor = cursor + ratio
        e_idx = min(n, max(s_idx + 1, int(math.floor(next_cursor))))
        out.append(float(np.mean(samples[s_idx:e_idx])))
        cursor = next_cursor
    return np.clip(np.asarray(out, dtype=np.float64), -1.0, 1.0)


def design_hamming_sinc_lpf(src_sr: int, cutoff_hz: float = 7200.0, num_taps: int = 63) -> np.ndarray:
    fc = cutoff_hz / float(src_sr)
    mid = (num_taps - 1) / 2.0
    n = np.arange(num_taps, dtype=np.float64)
    m = n - mid
    sinc = np.where(np.abs(m) < 1e-9, 2.0 * fc, np.sin(2.0 * np.pi * fc * np.where(np.abs(m) < 1e-9, 1.0, m)) / (np.pi * np.where(np.abs(m) < 1e-9, 1.0, m)))
    win = 0.54 - 0.46 * np.cos(2.0 * np.pi * n / float(num_taps - 1))
    h = sinc * win
    return h / np.sum(h)


def worklet_fir_downsample(samples: np.ndarray, src_sr: int, dst_sr: int = 16000, num_taps: int = 63) -> np.ndarray:
    """Python numeric counterpart to `CarevoraAntiAliased16kProcessor` AudioWorklet."""
    if src_sr == dst_sr or len(samples) == 0:
        return samples.astype(np.float64)
    h = design_hamming_sinc_lpf(src_sr, cutoff_hz=dst_sr * 0.45, num_taps=num_taps)
    filtered = np.convolve(samples.astype(np.float64), h, mode="same")
    ratio = float(src_sr) / float(dst_sr)
    pos = np.arange(0.0, len(filtered) - 1, ratio)
    i0 = np.floor(pos).astype(np.int64)
    frac = pos - i0
    i1 = np.minimum(i0 + 1, len(filtered) - 1)
    y = filtered[i0] + frac * (filtered[i1] - filtered[i0])
    return np.clip(y, -1.0, 1.0)


def polyphase_reference_downsample(samples: np.ndarray, src_sr: int, dst_sr: int = 16000) -> np.ndarray:
    if src_sr == dst_sr or len(samples) == 0:
        return samples.astype(np.float64)
    g = math.gcd(int(src_sr), int(dst_sr))
    up = int(dst_sr) // g
    down = int(src_sr) // g
    y = resample_poly(samples.astype(np.float64), up, down)
    return np.clip(y, -1.0, 1.0)


def measure_aliasing_rejection_48k_to_16k() -> Dict[str, Any]:
    """
    Tests stopband aliasing suppression by injecting an out-of-band 12 kHz + 14.5 kHz
    tone sum (above 16 kHz Nyquist = 8 kHz) plus a clean 440 Hz vocal tone at 48 kHz.
    Measures residual aliased energy (dB) between 1 kHz and 7.8 kHz after downsampling.
    """
    sr = 48000
    dur = 1.0
    t = np.linspace(0.0, dur, sr, endpoint=False)
    inband = 0.25 * np.sin(2.0 * np.pi * 440.0 * t)
    outband = 0.35 * np.sin(2.0 * np.pi * 12000.0 * t) + 0.35 * np.sin(2.0 * np.pi * 14500.0 * t)
    x = inband + outband

    results = {}
    for name, fn in [
        ("legacy_box_average_scriptprocessor", lambda s: box_average_downsample(s, sr, 16000)),
        ("worklet_hamming_fir_63tap", lambda s: worklet_fir_downsample(s, sr, 16000, num_taps=63)),
        ("scipy_polyphase_reference", lambda s: polyphase_reference_downsample(s, sr, 16000)),
    ]:
        t0 = time.perf_counter()
        y = None
        for _ in range(25):
            y = fn(x)
        lat_ms = ((time.perf_counter() - t0) / 25.0) * 1000.0

        # Measure energy inside 1000-7800 Hz (which MUST be near zero; any energy there is aliased!)
        spec = np.abs(np.fft.rfft(y * np.hanning(len(y)))) ** 2
        freqs = np.fft.rfftfreq(len(y), d=1.0 / 16000.0)
        sig_e = float(np.sum(spec[(freqs >= 350) & (freqs <= 550)])) + 1e-12
        alias_e = float(np.sum(spec[(freqs >= 1000) & (freqs <= 7800)])) + 1e-18
        sfdr_db = 10.0 * math.log10(sig_e / alias_e)
        alias_rms = float(np.sqrt(np.mean((y - polyphase_reference_downsample(inband, sr, 16000)[:len(y)]) ** 2)))
        results[name] = {
            "inband_to_alias_sfdr_db": round(sfdr_db, 2),
            "waveform_rmse_vs_clean_inband": round(alias_rms, 5),
            "latency_ms_per_1s_audio": round(lat_ms, 3),
        }
    return results
