"""Photometric enhancement helpers for low-light and uneven-illumination face detection."""

import math
import cv2
import numpy as np
from PIL import Image


def apply_clahe_lab(pil_img: Image.Image, clip_limit: float = 2.4, tile_grid_size: tuple[int, int] = (8, 8)) -> Image.Image:
    """
    Applies Contrast Limited Adaptive Histogram Equalization (CLAHE) strictly to the
    perceptual lightness channel (CIE LAB L*) to preserve skin chromaticity.
    """
    rgb = np.asarray(pil_img.convert("RGB"), dtype=np.uint8)
    lab = cv2.cvtColor(rgb, cv2.COLOR_RGB2LAB)
    l_chan, a_chan, b_chan = cv2.split(lab)
    clahe = cv2.createCLAHE(clipLimit=clip_limit, tileGridSize=tile_grid_size)
    l_eq = clahe.apply(l_chan)
    merged = cv2.merge((l_eq, a_chan, b_chan))
    rgb_out = cv2.cvtColor(merged, cv2.COLOR_LAB2RGB)
    return Image.fromarray(rgb_out)


def apply_adaptive_gamma(pil_img: Image.Image, target_mean: float = 115.0) -> Image.Image:
    """
    Applies scene-adaptive gamma correction based on global mean luminance.
    Brightens dim/low-light scenes smoothly while leaving normal lighting near gamma=1.0
    and gently attenuating severe overexposure. Blank/flat uniform frames are skipped to
    avoid amplifying empty-wall sensor noise.
    """
    rgb = np.asarray(pil_img.convert("RGB"), dtype=np.uint8)
    gray = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]
    std_lum = float(np.std(gray))
    mean_lum = float(np.mean(gray))

    # Preserve production blank-wall / flat-frame safety: do not stretch flat uniform textures
    if std_lum < 3.5 or mean_lum < 2.0:
        return pil_img.convert("RGB")

    # Skip near-normal illumination band [95, 165] to prevent unnecessary distortion
    if 95.0 <= mean_lum <= 165.0:
        return pil_img.convert("RGB")

    norm_mean = max(0.03, min(0.96, mean_lum / 255.0))
    norm_target = max(0.20, min(0.65, target_mean / 255.0))
    gamma = math.log(norm_target) / math.log(norm_mean)
    gamma = float(np.clip(gamma, 0.32, 1.85))

    table = np.array([((i / 255.0) ** gamma) * 255.0 for i in range(256)], dtype=np.uint8)
    corrected = cv2.LUT(rgb, table)
    return Image.fromarray(corrected)


def apply_gamma_then_clahe(pil_img: Image.Image) -> Image.Image:
    """Two-stage low-light normalization: adaptive gamma followed by LAB CLAHE."""
    return apply_clahe_lab(apply_adaptive_gamma(pil_img))
