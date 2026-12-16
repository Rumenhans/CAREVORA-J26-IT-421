"""Five-point facial landmark affine alignment utilities for tilted/angled face normalization."""

import math
import cv2
import numpy as np
from PIL import Image


def align_face_5point(
    pil_img: Image.Image,
    landmarks_px: dict,
    output_size: int = 160,
) -> tuple[Image.Image, float]:
    """
    Applies similarity transform (roll normalization + canonical eye placement) using
    detected right_eye and left_eye coordinates (in pixel space) plus nose/mouth span.

    Canonical eye target positions in `output_size x output_size`:
      - right_eye (viewer's left):  (0.34 * S, 0.36 * S)
      - left_eye  (viewer's right): (0.66 * S, 0.36 * S)
    Returns (aligned_rgb_pil, roll_angle_degrees).
    """
    re = landmarks_px.get("right_eye")
    le = landmarks_px.get("left_eye")
    if re is None or le is None:
        return pil_img.convert("RGB").resize((output_size, output_size), Image.Resampling.BILINEAR), 0.0

    rx, ry = float(re[0]), float(re[1])
    lx, ly = float(le[0]), float(le[1])

    # Ensure right_eye is on viewer-left (smaller x); swap if image convention flips
    if rx > lx:
        rx, ry, lx, ly = lx, ly, rx, ry

    dx = lx - rx
    dy = ly - ry
    ipd = math.hypot(dx, dy)
    if ipd < 6.0:
        return pil_img.convert("RGB").resize((output_size, output_size), Image.Resampling.BILINEAR), 0.0

    angle_deg = math.degrees(math.atan2(dy, dx))
    desired_ipd = 0.32 * float(output_size)
    scale = desired_ipd / ipd

    eye_cx = 0.5 * (rx + lx)
    eye_cy = 0.5 * (ry + ly)

    M = cv2.getRotationMatrix2D((eye_cx, eye_cy), angle_deg, scale)
    M[0, 2] += (0.50 * output_size - eye_cx)
    M[1, 2] += (0.36 * output_size - eye_cy)

    rgb = np.asarray(pil_img.convert("RGB"), dtype=np.uint8)
    aligned = cv2.warpAffine(
        rgb,
        M,
        (output_size, output_size),
        flags=cv2.INTER_LINEAR,
        borderMode=cv2.BORDER_REPLICATE,
    )
    return Image.fromarray(aligned), round(angle_deg, 2)
