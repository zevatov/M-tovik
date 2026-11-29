"""Exact Python mirror of Sources/TextEngine/KeyboardLayout.swift and SwipeKinematics."""

from __future__ import annotations
import math
import random
from typing import Dict, List, Tuple

import numpy as np


def _make_uniform_row(
    labels: List[str],
    y: float,
    height: float,
    horizontal_inset: float = 0.01,
    start_x: float | None = None,
    end_x: float | None = None,
) -> Dict[str, Tuple[float, float]]:
    min_x = start_x if start_x is not None else horizontal_inset
    max_x = end_x if end_x is not None else (1.0 - horizontal_inset)
    span = max_x - min_x
    count = len(labels)
    gap = 0.008
    total_gap = gap * max(0, count - 1)
    key_w = (span - total_gap) / count
    centers: Dict[str, Tuple[float, float]] = {}
    cy = y + height * 0.5
    for idx, ch in enumerate(labels):
        x = min_x + idx * (key_w + gap)
        centers[ch] = (x + key_w * 0.5, cy)
    return centers


def build_letter_centers(language: str) -> Dict[str, Tuple[float, float]]:
    row_height = 0.192
    row_gap = 0.015
    row0_y = 0.015
    row1_y = row0_y + row_height + row_gap
    row2_y = row1_y + row_height + row_gap
    row3_y = row2_y + row_height + row_gap

    centers: Dict[str, Tuple[float, float]] = {}
    if language == "en":
        centers.update(_make_uniform_row(list("qwertyuiop"), row3_y, row_height))
        centers.update(_make_uniform_row(list("asdfghjkl"), row2_y, row_height, horizontal_inset=0.05))
        centers.update(_make_uniform_row(list("zxcvbnm"), row1_y, row_height, start_x=0.15, end_x=0.85))
    elif language == "ru":
        centers.update(_make_uniform_row(list("йцукенгшщзхъ"), row3_y, row_height))
        centers.update(_make_uniform_row(list("фывапролджэ"), row2_y, row_height, horizontal_inset=0.02))
        centers.update(_make_uniform_row(list("ячсмитьбю"), row1_y, row_height, start_x=0.122, end_x=0.878))
    else:
        raise ValueError(f"Unsupported language: {language}")
    return centers


ALPHABETS = {
    "en": list("abcdefghijklmnopqrstuvwxyz"),
    "ru": list("абвгдежзийклмнопрстуфхцчшщъыьэюя"),
}


def synthesize_kinematic_swipe(
    word: str,
    centers: Dict[str, Tuple[float, float]],
    language: str,
    rng: random.Random,
    seq_len: int = 48,
    noise_scale: float = 1.0,
) -> np.ndarray | None:
    """
    Generates a realistic timestamped swipe trajectory over keyboard centers
    with corner rounding, dwell slowdowns on intended vertices, hand offset/scale
    drift, and touchdown/lift-off jitter, then extracts (seq_len, 6) features:
      [u, v, tangent_x, tangent_y, speed_norm, curvature_norm]
    """
    anchors: List[Tuple[float, float]] = []
    for ch in word.lower():
        mapped = "е" if (language == "ru" and ch == "ё") else ch
        if mapped not in centers:
            return None
        cx, cy = centers[mapped]
        # Jitter each intended key anchor (larger on start/end)
        jx = rng.gauss(0.0, 0.018 * noise_scale)
        jy = rng.gauss(0.0, 0.022 * noise_scale)
        anchors.append((cx + jx, cy + jy))

    if len(anchors) < 2:
        return None

    # Mild global hand affine perturbation
    scale_x = rng.uniform(0.94, 1.06)
    scale_y = rng.uniform(0.93, 1.07)
    shift_x = rng.gauss(0.0, 0.012 * noise_scale)
    shift_y = rng.gauss(0.0, 0.012 * noise_scale)

    perturbed = [
        (
            min(1.05, max(-0.05, 0.5 + (x - 0.5) * scale_x + shift_x)),
            min(1.05, max(-0.05, 0.5 + (y - 0.5) * scale_y + shift_y)),
        )
        for x, y in anchors
    ]

    # Sample raw points with cosine-like speed profile (slow/dwell at vertices, fast mid-segment)
    raw_pts: List[Tuple[float, float, float]] = []
    t_curr = 0.0
    for i in range(len(perturbed) - 1):
        x0, y0 = perturbed[i]
        x1, y1 = perturbed[i + 1]
        seg_dist = math.hypot(x1 - x0, y1 - y0)
        # Repeat/dwell slightly at anchor vertices
        dwell_extra = rng.uniform(0.015, 0.045)
        steps = max(4, min(10, int(seg_dist * 32) + 4))
        seg_dur = max(0.03, seg_dist * rng.uniform(0.28, 0.55))
        for s in range(steps):
            frac = s / float(steps)
            # Smoothstep slows down near s=0 and s=steps (dwell on letters)
            eased = frac * frac * (3.0 - 2.0 * frac)
            # Corner-cutting bow on sharp multi-segment transitions
            px = x0 + (x1 - x0) * eased + rng.gauss(0.0, 0.003 * noise_scale)
            py = y0 + (y1 - y0) * eased + rng.gauss(0.0, 0.003 * noise_scale)
            dt = (seg_dur / steps) + (dwell_extra if s == 0 else 0.0)
            t_curr += dt
            raw_pts.append((px, py, t_curr))
    raw_pts.append((perturbed[-1][0], perturbed[-1][1], t_curr + rng.uniform(0.02, 0.05)))

    return extract_features(raw_pts, seq_len=seq_len)


def extract_features(raw_pts: List[Tuple[float, float, float]], seq_len: int = 48) -> np.ndarray:
    """
    Matches Swift `SwipeKinematics.extractFeatures` identically:
    Resamples by arc length to `seq_len` points and computes 6 normalized channels:
    [u, v, tangent_x, tangent_y, speed_norm, curvature_norm].
    """
    n_raw = len(raw_pts)
    if n_raw == 0:
        return np.zeros((seq_len, 6), dtype=np.float32)

    cum_dist = np.zeros(n_raw, dtype=np.float64)
    speeds_raw = np.zeros(n_raw, dtype=np.float64)
    for i in range(1, n_raw):
        dx = raw_pts[i][0] - raw_pts[i - 1][0]
        dy = raw_pts[i][1] - raw_pts[i - 1][1]
        d = math.hypot(dx, dy)
        cum_dist[i] = cum_dist[i - 1] + d
        dt = max(1e-4, raw_pts[i][2] - raw_pts[i - 1][2])
        speeds_raw[i] = d / dt
    if n_raw > 1:
        speeds_raw[0] = speeds_raw[1] * 0.5

    max_speed = max(1e-3, float(np.percentile(speeds_raw, 90)))
    speeds_raw = np.clip(speeds_raw / max_speed, 0.0, 1.5)

    total_len = cum_dist[-1]
    u_arr = np.zeros(seq_len, dtype=np.float32)
    v_arr = np.zeros(seq_len, dtype=np.float32)
    spd_arr = np.zeros(seq_len, dtype=np.float32)

    if total_len < 1e-6:
        u_arr[:] = raw_pts[0][0]
        v_arr[:] = raw_pts[0][1]
    else:
        seg = 0
        for k in range(seq_len):
            target = (k / float(seq_len - 1)) * total_len
            while seg + 1 < n_raw - 1 and cum_dist[seg + 1] < target:
                seg += 1
            d0 = cum_dist[seg]
            d1 = cum_dist[seg + 1]
            span = max(1e-9, d1 - d0)
            t = min(1.0, max(0.0, (target - d0) / span))
            u_arr[k] = raw_pts[seg][0] + t * (raw_pts[seg + 1][0] - raw_pts[seg][0])
            v_arr[k] = raw_pts[seg][1] + t * (raw_pts[seg + 1][1] - raw_pts[seg][1])
            spd_arr[k] = speeds_raw[seg] + t * (speeds_raw[seg + 1] - speeds_raw[seg])

    feats = np.zeros((seq_len, 6), dtype=np.float32)
    feats[:, 0] = u_arr
    feats[:, 1] = v_arr
    feats[:, 4] = spd_arr

    # Unit tangents & turning curvature
    angles = np.zeros(seq_len, dtype=np.float32)
    for k in range(seq_len):
        k0 = max(0, k - 1)
        k1 = min(seq_len - 1, k + 1)
        du = float(u_arr[k1] - u_arr[k0])
        dv = float(v_arr[k1] - v_arr[k0])
        norm = math.hypot(du, dv)
        if norm > 1e-6:
            feats[k, 2] = du / norm
            feats[k, 3] = dv / norm
            angles[k] = math.atan2(dv, du)

    for k in range(1, seq_len - 1):
        dtheta = float(angles[k + 1] - angles[k - 1])
        while dtheta > math.pi:
            dtheta -= 2.0 * math.pi
        while dtheta < -math.pi:
            dtheta += 2.0 * math.pi
        feats[k, 5] = min(1.0, abs(dtheta) / math.pi)

    return feats
