"""
CAREVORA Phase V3.4 — Fused Vectorized 198-Dim Feature Extractor, Spectral Dereverberation & Synthetic RIR Simulator
====================================================================================================================
Strictly isolated inside `experimental_phase_v3_4/scripts/`.
Zero modifications to production `vocal_feature_extractor.py` or `audio_analyzer.py`.
"""

import math
import sys
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

import numpy as np
from scipy.fft import dct
from scipy.signal import butter, fftconvolve, sosfilt

SCRIPTS_DIR = Path(__file__).resolve().parent
V34_DIR = SCRIPTS_DIR.parent
AI_DIR = V34_DIR.parent
V33_DIR = AI_DIR / "experimental_phase_v3_3"

for p in (str(AI_DIR), str(V33_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

import vocal_feature_extractor as vfe
import features_v3_3 as f33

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
_CONTRAST_MASKS = [(_FREQS_512 >= _CONTRAST_EDGES[b]) & (_FREQS_512 < _CONTRAST_EDGES[b + 1]) for b in range(6)]
_MEL_FB_16K = vfe._get_mel_filterbank(16000, 512, 40)


def _estimate_f0_batch(frames: np.ndarray, sr: int = 16000) -> Tuple[np.ndarray, np.ndarray]:
    """
    Batched vectorized autocorrelation F0 + harmonicity estimator matching
    `vfe._estimate_f0_autocorr` numerically while eliminating 200+ Python FFT loops/clip.
    """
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
    for r in np.where(good)[0]:
        c_row = corr[r]
        thresh = gmax[r] * 0.85
        best_idx = int(np.argmax(c_row))
        # First prominent peak above 0.85 * global_max
        p_idx = np.where((c_row[1:-1] >= thresh) & (c_row[1:-1] >= c_row[:-2]) & (c_row[1:-1] >= c_row[2:]))[0]
        if len(p_idx) > 0:
            best_idx = int(p_idx[0] + 1)
        f0_sub[r] = float(sr) / float(lags[best_idx])

    f0_out[valid_rms] = f0_sub
    harm_out[valid_rms] = np.where(good, h_sub, h_sub)
    return f0_out, harm_out


def extract_features_198_fused(samples: np.ndarray, sample_rate: int = 16000) -> Optional[Tuple[np.ndarray, Dict[str, Any]]]:
    """
    Single-pass fused extractor returning the exact 198-dim vector (`177` base + `21` V3.3 SAD-NEU)
    using one FFT, precomputed masks/filterbanks, and batched F0 estimation.
    """
    y, sr = vfe.preprocess_waveform(samples, sample_rate)
    if len(y) < 512:
        return None

    win_len = 512
    hop_len = 160
    hop_sec = hop_len / float(sr)
    n_frames = 1 + (len(y) - win_len) // hop_len
    raw_frames = np.lib.stride_tricks.sliding_window_view(y, win_len)[::hop_len][:n_frames]
    raw_rms = np.sqrt(np.mean(raw_frames * raw_frames, axis=1))
    if float(np.max(raw_rms)) <= 0.0012:
        return None

    raw_peak = float(np.percentile(raw_rms, 95))
    raw_active = raw_rms[raw_rms >= max(0.0025, raw_peak * 0.18)]
    raw_active_rms = float(np.mean(raw_active)) if len(raw_active) > 0 else float(np.mean(raw_rms))
    norm_gain = float(np.clip(0.08 / max(raw_active_rms, 1e-4), 0.15, 25.0))
    yn = np.clip(y * norm_gain, -1.0, 1.0)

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
        soft_mask = (rms_arr >= max(0.0015, peak_rms_global * 0.06)) & (flatness_arr <= 0.58)
        voiced_indices = np.where(soft_mask)[0]
        voiced_mask = soft_mask
    if len(voiced_indices) == 0:
        return None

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
    burst_durs = []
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

    # Shared-pass 21 V3.3 SAD-NEU cues (without recomputing FFT or F0 loop!)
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

    # Harmonicity & F0 contour reused cleanly from batched array!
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

    raw_act_21 = float(np.mean(raw_rms[raw_rms >= max(0.0020, raw_peak * 0.15)])) if np.any(raw_rms >= max(0.0020, raw_peak * 0.15)) else float(np.mean(raw_rms))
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
    feat = np.nan_to_num(np.concatenate([vec_177, vec_21]), nan=0.0, posinf=0.0, neginf=0.0)
    return feat, {"duration_sec": round(total_dur, 3), "voiced_ratio": round(voiced_ratio, 3)}


def generate_synthetic_room_ir(
    rt60: float,
    room_dims: Tuple[float, float, float],
    mic_dist_m: float,
    sr: int = 16000,
    seed: int = 0,
) -> np.ndarray:
    """
    Synthetic Allen-Berkley style early-reflection image-source + exponential late reverberation IR.
    Strictly synthetic acoustic simulation (disjoint training vs test room configs).
    """
    rng = np.random.default_rng(seed)
    c = 343.0
    ir_len = max(int(rt60 * 1.15 * sr), int(0.15 * sr))
    ir = np.zeros(ir_len, dtype=np.float64)
    # Direct arrival placed at index 0 to preserve temporal alignment + early 1st/2nd order reflections
    direct_gain = 1.0 / max(mic_dist_m, 0.4)
    ir[0] = direct_gain
    Lx, Ly, Lz = room_dims
    mean_free_path = 4.0 * (Lx * Ly * Lz) / (2.0 * (Lx * Ly + Lx * Lz + Ly * Lz))
    wall_refl = math.exp(-6.908 * mean_free_path / (2.0 * c * max(rt60, 0.08)))
    for m_ord in range(1, 9):
        delay_s = (m_ord * mean_free_path * rng.uniform(0.75, 1.35)) / c
        idx = int(delay_s * sr)
        if 0 < idx < ir_len:
            ir[idx] += (wall_refl ** m_ord) / max(mic_dist_m + m_ord * mean_free_path, 0.5) * rng.choice([-1.0, 1.0])

    # Diffuse late reverberant tail starting after first wall bounce
    t = np.arange(ir_len, dtype=np.float64) / float(sr)
    start_tail = max(int((mean_free_path / c) * sr), int(0.012 * sr))
    tau = max(rt60, 0.08) / 6.908
    tail = rng.normal(0.0, 1.0, ir_len) * np.exp(-t / tau) * (0.28 * direct_gain)
    tail[:start_tail] = 0.0
    ir = ir + tail
    norm = float(np.linalg.norm(ir))
    return ir / max(norm, 1e-8)


def apply_rir_and_noise(
    samples_16k: np.ndarray,
    rt60: float,
    room_dims: Tuple[float, float, float],
    mic_dist_m: float,
    snr_db: Optional[float],
    air_cutoff_hz: Optional[float],
    gain_att_db: float,
    seed: int,
) -> np.ndarray:
    x = np.asarray(samples_16k, dtype=np.float64)
    if rt60 > 0.05:
        ir = generate_synthetic_room_ir(rt60, room_dims, mic_dist_m, sr=16000, seed=seed)
        y = fftconvolve(x, ir, mode="full")[: len(x)]
    else:
        y = x.copy()
    if air_cutoff_hz is not None and 500.0 < air_cutoff_hz < 7600.0:
        sos = butter(3, float(air_cutoff_hz), btype="lowpass", fs=16000, output="sos")
        y = sosfilt(sos, y)
    if gain_att_db != 0.0:
        y = y * (10.0 ** (gain_att_db / 20.0))
    if snr_db is not None:
        rng = np.random.default_rng(seed + 999)
        sig_rms = float(np.sqrt(np.mean(y * y))) + 1e-8
        pink = f33._pink_noise(len(y), rng)
        y = y + pink * (sig_rms / (10.0 ** (snr_db / 20.0)))
    return np.clip(y, -1.0, 1.0)


def spectral_dereverb_tail_suppress(samples_16k: np.ndarray, alpha_decay: float = 0.84, strength: float = 0.65) -> np.ndarray:
    """
    Lightweight (~1.5 ms) CPU STFT late-reverberant tail suppression filter:
    tracks causal exponentially-decayed spectral power from prior frames and attenuates
    smearing late-tail energy without distorting clean direct speech.
    """
    x = np.asarray(samples_16k, dtype=np.float64)
    n = len(x)
    if n < 512:
        return x
    n_fft = 512
    hop = 160
    win = _HANN_512
    # Pad & overlap-add STFT
    n_frames = 1 + (n - n_fft) // hop
    if n_frames < 4:
        return x
    out = np.zeros(n, dtype=np.float64)
    norm_win = np.zeros(n, dtype=np.float64)
    late_pow = np.zeros(n_fft // 2 + 1, dtype=np.float64)

    for i in range(n_frames):
        st = i * hop
        frame = x[st : st + n_fft] * win
        S = np.fft.rfft(frame, n=n_fft)
        P = np.abs(S) ** 2
        # Gain suppresses smeared previous-frame late tail while keeping >=0.20 floor
        gain = np.sqrt(np.maximum(1.0 - (strength * late_pow / (P + 1e-12)), 0.04))
        y_rec = np.fft.irfft(S * gain, n=n_fft) * win
        out[st : st + n_fft] += y_rec
        norm_win[st : st + n_fft] += win * win
        late_pow = alpha_decay * late_pow + (1.0 - alpha_decay) * P

    # Handle trailing tail
    valid = norm_win > 1e-8
    out[valid] = out[valid] / norm_win[valid]
    if not np.all(valid):
        out[~valid] = x[~valid]
    return np.clip(out, -1.0, 1.0)
