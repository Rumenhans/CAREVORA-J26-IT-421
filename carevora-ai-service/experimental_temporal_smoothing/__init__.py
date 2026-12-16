"""
Experimental Phase 3 module for Temporal Emotion Prediction Stability.
Kept strictly isolated from production inference until reviewed and approved.
"""

from .temporal_smoother import (
    TemporalSmootherConfig,
    SessionScopedTemporalSmoother,
    analyze_frame_with_temporal_smoothing,
)

__all__ = [
    "TemporalSmootherConfig",
    "SessionScopedTemporalSmoother",
    "analyze_frame_with_temporal_smoothing",
]
