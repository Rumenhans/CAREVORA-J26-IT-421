from __future__ import annotations

import math
import threading
import time
from collections import OrderedDict
from dataclasses import dataclass, field
from typing import Any, Dict, Optional

import vision_analyzer
from vision_analyzer import (
    EMOTION_CATEGORIES,
    FIVE_EMOTION_CLASSES,
    MIN_FACIAL_CONFIDENCE,
    MOOD_SUMMARY,
    analyze_facial_affect,
    compute_facial_affect_score,
    use_face_detector_override,
)


@dataclass(frozen=True)
class TemporalSmootherConfig:
    """Configuration for experimental temporal emotion probability smoothing."""

    mode: str = "ema_hysteresis"  # "raw" | "ema" | "ema_hysteresis"
    alpha: float = 0.35
    hysteresis_margin: float = 0.08
    confidence_aware: bool = True
    low_conf_threshold: float = MIN_FACIAL_CONFIDENCE
    low_conf_alpha_scale: float = 0.35
    reset_on_no_face: bool = True
    max_stale_seconds: float = 30.0
    max_tracked_sessions: int = 512

    def __post_init__(self) -> None:
        if self.mode not in ("raw", "ema", "ema_hysteresis"):
            raise ValueError(f"Unsupported temporal mode: {self.mode}")
        if not (0.0 < self.alpha <= 1.0):
            raise ValueError(f"alpha must be in (0, 1], got {self.alpha}")
        if self.hysteresis_margin < 0.0:
            raise ValueError(f"hysteresis_margin must be >= 0, got {self.hysteresis_margin}")


@dataclass
class _SessionState:
    ema_probs: Dict[str, float]
    active_label: str
    last_updated_monotonic: float
    frames_seen: int = 1
    no_face_resets: int = 0


def _extract_normalized_5class_probs(analysis: Dict[str, Any]) -> Dict[str, float]:
    pct_map = analysis.get("emotion_5class_percent") or {}
    probs = {}
    for cls in FIVE_EMOTION_CLASSES:
        probs[cls] = max(0.0, float(pct_map.get(cls, 0.0))) / 100.0
    total = sum(probs.values())
    if total <= 0.0:
        dom = analysis.get("dominant_emotion")
        conf = float(analysis.get("confidence") or 0.0)
        if dom in FIVE_EMOTION_CLASSES and len(FIVE_EMOTION_CLASSES) > 1:
            rem = max(0.0, 1.0 - conf) / (len(FIVE_EMOTION_CLASSES) - 1)
            for cls in FIVE_EMOTION_CLASSES:
                probs[cls] = conf if cls == dom else rem
        else:
            uniform = 1.0 / float(len(FIVE_EMOTION_CLASSES))
            probs = {cls: uniform for cls in FIVE_EMOTION_CLASSES}
    else:
        probs = {cls: val / total for cls, val in probs.items()}
    return probs


def _project_5class_to_7class_percent(p5: Dict[str, float]) -> Dict[str, float]:
    """Mirror existing 5-to-7 mapping in vision_analyzer.py without modifying production weights."""
    happy = float(p5.get("happy", 0.0))
    sad = float(p5.get("sad", 0.0))
    angry = float(p5.get("angry", 0.0))
    fear = float(p5.get("fear", 0.0))
    calm = float(p5.get("calm", 0.0))

    raw7 = {
        "happy": happy,
        "sad": sad * 0.85,
        "angry": angry * 0.88,
        "disgust": sad * 0.15 + angry * 0.12,
        "fear": fear * 0.78,
        "surprise": fear * 0.22 + calm * 0.08,
        "neutral": calm * 0.92,
    }
    total = sum(raw7.values()) or 1.0
    return {k: round((raw7[k] / total) * 100.0, 1) for k in EMOTION_CATEGORIES}


class SessionScopedTemporalSmoother:
    """
    Experimental resident/session-isolated temporal smoother implementing:
      - Confidence-aware Exponential Moving Average (EMA) probability smoothing
      - Optional margin-based label hysteresis
      - Immediate state reset on no_face / error frames
      - Strict (resident_id, session_id) state isolation (no cross-leakage)
    """

    def __init__(self, config: Optional[TemporalSmootherConfig] = None) -> None:
        self.config = config or TemporalSmootherConfig()
        self._lock = threading.Lock()
        self._states: OrderedDict[tuple[str, str], _SessionState] = OrderedDict()
        self._total_no_face_resets: int = 0

    def _session_key(self, resident_id: Optional[str], session_id: Optional[str]) -> tuple[str, str]:
        r = str(resident_id).strip() if resident_id is not None and str(resident_id).strip() else "__anon_resident__"
        s = str(session_id).strip() if session_id is not None and str(session_id).strip() else "__default_session__"
        return (r, s)

    def reset_session(self, resident_id: Optional[str], session_id: Optional[str] = None) -> bool:
        key = self._session_key(resident_id, session_id)
        with self._lock:
            existed = self._states.pop(key, None) is not None
            if existed:
                self._total_no_face_resets += 1
            return existed

    def reset_all(self) -> None:
        with self._lock:
            self._states.clear()
            self._total_no_face_resets = 0

    def active_session_count(self) -> int:
        with self._lock:
            return len(self._states)

    def get_session_snapshot(self, resident_id: Optional[str], session_id: Optional[str] = None) -> Optional[dict]:
        key = self._session_key(resident_id, session_id)
        with self._lock:
            st = self._states.get(key)
            if st is None:
                return None
            return {
                "active_label": st.active_label,
                "ema_probs": dict(st.ema_probs),
                "frames_seen": st.frames_seen,
            }

    def get_reset_count(self) -> int:
        with self._lock:
            return self._total_no_face_resets

    def _compute_effective_alpha(self, raw_confidence: float) -> float:
        base_alpha = float(self.config.alpha)
        if not self.config.confidence_aware:
            return base_alpha
        if raw_confidence < self.config.low_conf_threshold:
            # Down-weight uncertain predictions while preserving non-zero adaptability
            conf_ratio = max(0.15, raw_confidence / max(1e-6, self.config.low_conf_threshold))
            return max(0.03, min(1.0, base_alpha * self.config.low_conf_alpha_scale * conf_ratio))
        # High-confidence readings can smoothly track near base_alpha -> slightly faster above 0.70
        boost = 1.0 + 0.25 * max(0.0, (raw_confidence - self.config.low_conf_threshold) / (1.0 - self.config.low_conf_threshold))
        return max(0.05, min(1.0, base_alpha * boost))

    def update(
        self,
        analysis: Dict[str, Any],
        resident_id: Optional[str] = None,
        session_id: Optional[str] = None,
        include_temporal_metadata: bool = False,
    ) -> Dict[str, Any]:
        """
        Apply temporal smoothing to a raw analyze_facial_affect response dict while
        preserving exact API compatibility.
        """
        result = dict(analysis)
        status = result.get("status")
        key = self._session_key(resident_id, session_id)
        now = time.monotonic()

        # Immediate reset on no_face or frame decode error prevents stale priors lingering
        if status != "success" or not result.get("face_detected", False):
            reset_triggered = False
            if self.config.reset_on_no_face:
                with self._lock:
                    if self._states.pop(key, None) is not None:
                        self._total_no_face_resets += 1
                        reset_triggered = True
            if include_temporal_metadata:
                result["temporal_metadata"] = {
                    "mode": self.config.mode,
                    "session_key": f"{key[0]}::{key[1]}",
                    "state_reset": reset_triggered,
                }
            return result

        if self.config.mode == "raw":
            if include_temporal_metadata:
                result["temporal_metadata"] = {
                    "mode": "raw",
                    "session_key": f"{key[0]}::{key[1]}",
                    "effective_alpha": 1.0,
                    "hysteresis_blocked_flip": False,
                    "state_reset": False,
                }
            return result

        raw_probs = _extract_normalized_5class_probs(result)
        raw_dom = result.get("dominant_emotion")
        if raw_dom not in FIVE_EMOTION_CLASSES:
            raw_dom = max(FIVE_EMOTION_CLASSES, key=lambda c: raw_probs[c])
        raw_conf = float(result.get("confidence") if result.get("confidence") is not None else raw_probs[raw_dom])
        eff_alpha = self._compute_effective_alpha(raw_conf)
        hysteresis_blocked = False
        stale_reset = False

        with self._lock:
            prev = self._states.get(key)
            if prev is not None and (now - prev.last_updated_monotonic) > self.config.max_stale_seconds:
                self._states.pop(key, None)
                self._total_no_face_resets += 1
                prev = None
                stale_reset = True

            if prev is None:
                # First frame after startup, session change, or no_face reset initializes cleanly without lag
                smoothed_probs = dict(raw_probs)
                selected_label = max(FIVE_EMOTION_CLASSES, key=lambda c: smoothed_probs[c])
                frames_seen = 1
            else:
                smoothed_probs = {
                    cls: eff_alpha * raw_probs[cls] + (1.0 - eff_alpha) * prev.ema_probs[cls]
                    for cls in FIVE_EMOTION_CLASSES
                }
                norm = sum(smoothed_probs.values()) or 1.0
                smoothed_probs = {cls: smoothed_probs[cls] / norm for cls in FIVE_EMOTION_CLASSES}

                candidate_label = max(FIVE_EMOTION_CLASSES, key=lambda c: smoothed_probs[c])
                prev_label = prev.active_label
                if (
                    self.config.mode == "ema_hysteresis"
                    and candidate_label != prev_label
                    and prev_label in smoothed_probs
                ):
                    margin = smoothed_probs[candidate_label] - smoothed_probs[prev_label]
                    if margin < self.config.hysteresis_margin:
                        selected_label = prev_label
                        hysteresis_blocked = True
                    else:
                        selected_label = candidate_label
                else:
                    selected_label = candidate_label
                frames_seen = prev.frames_seen + 1

            self._states[key] = _SessionState(
                ema_probs=smoothed_probs,
                active_label=selected_label,
                last_updated_monotonic=now,
                frames_seen=frames_seen,
            )
            self._states.move_to_end(key)
            while len(self._states) > self.config.max_tracked_sessions:
                self._states.popitem(last=False)

        smoothed_conf = float(smoothed_probs[selected_label])
        affect_score, is_reliable = compute_facial_affect_score(smoothed_probs, smoothed_conf)
        mood = MOOD_SUMMARY.get(selected_label, selected_label.upper())

        result["dominant_emotion"] = selected_label
        result["five_class_emotion"] = selected_label
        result["mood_summary"] = mood
        result["is_happy"] = selected_label == "happy"
        result["is_sad"] = selected_label == "sad"
        result["confidence"] = round(smoothed_conf, 4)
        result["affect_score"] = affect_score
        result["is_reliable"] = is_reliable
        result["emotion_5class_percent"] = {
            cls: round(float(smoothed_probs[cls] * 100.0), 1)
            for cls in FIVE_EMOTION_CLASSES
        }
        result["emotion_breakdown_percent"] = _project_5class_to_7class_percent(smoothed_probs)
        result["contributing_insight"] = (
            f"Ensemble analysis indicates {mood} with {round(smoothed_conf * 100, 1)}% confidence."
            if is_reliable
            else f"Low-confidence facial reading ({round(smoothed_conf * 100, 1)}% < {int(MIN_FACIAL_CONFIDENCE * 100)}% threshold); excluded from wellness fusion."
        )

        if include_temporal_metadata:
            result["temporal_metadata"] = {
                "mode": self.config.mode,
                "session_key": f"{key[0]}::{key[1]}",
                "effective_alpha": round(eff_alpha, 4),
                "raw_dominant_emotion": raw_dom,
                "raw_confidence": round(raw_conf, 4),
                "hysteresis_blocked_flip": hysteresis_blocked,
                "state_reset": stale_reset,
                "frames_seen": frames_seen,
            }
        return result


def analyze_frame_with_temporal_smoothing(
    image_bytes: bytes,
    smoother: SessionScopedTemporalSmoother,
    resident_id: Optional[str] = None,
    session_id: Optional[str] = None,
    detector_override: Optional[str] = None,
    include_temporal_metadata: bool = False,
) -> Dict[str, Any]:
    """
    Experimental wrapper calling preserved production `analyze_facial_affect` and passing
    its prediction through the session-isolated temporal smoother. Zero image bytes stored.
    """
    with use_face_detector_override(detector_override):
        raw_res = analyze_facial_affect(image_bytes=image_bytes)
    return smoother.update(
        raw_res,
        resident_id=resident_id,
        session_id=session_id,
        include_temporal_metadata=include_temporal_metadata,
    )
