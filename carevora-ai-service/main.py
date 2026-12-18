import os
import json
import math
from pathlib import Path
from typing import List, Literal, Optional, Dict, Any, Union

from fastapi import FastAPI, HTTPException, Request, UploadFile, File, Form
from fastapi.concurrency import run_in_threadpool
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

# LightGBM must load its OpenMP runtime before torch does; importing torch first makes the
# RALPA LightGBM models segfault on load on macOS (two libomp copies in one process).
import lightgbm  # noqa: F401  pyrefly: ignore [missing-import]

from vision_analyzer import (
    analyze_facial_affect,
    get_configured_face_detector,
    get_detector_telemetry,
    use_face_detector_override,
)
from audio_analyzer import (
    analyze_vocal_affect,
    enroll_speaker_voice,
    get_configured_voice_pipeline,
    get_voice_quarantine_sinhala,
    get_voice_telemetry,
    use_voice_pipeline_override,
)
from ralpa_engine import RALPAEngine
from cognitive_engine import CognitiveEngine, CognitiveValidationError
from carevora_risk.predictor import RiskPredictor
from metabolic_report_ocr import (
    MAX_REPORT_BYTES, OcrUnavailableError, ReportReadError, extract_from_report,
)
from face_auth import extract_face_embedding, decode_base64_image
from behaviour_analyzer import behaviour_router

app = FastAPI(
    title="CAREVORA AI/ML Microservice",
    description="Multimodal Emotion Recognition, RALPA Trajectory Forecasting, ACRF Cognitive Scoring "
                "& Metabolic Risk Tiers Engine",
    version="1.2.0"
)

# Enable CORS for Flutter Web & Mobile Clients (localhost, 127.0.0.1, and Android emulators)
# Avoiding wildcard allow_origins=["*"] with allow_credentials=True to comply with CORS specification
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=r"^https?://(localhost|127\.0\.0\.1|10\.0\.2\.2)(:\d+)?$",
    allow_credentials=True,
    allow_methods=["GET", "POST", "PUT", "DELETE", "OPTIONS"],
    allow_headers=["*"],
)


_VOICE_CONSENT_PATHS = (
    "/api/ml/analyze-audio",
    "/api/ml/analyze-audio-json",
    "/api/ml/enroll-voice",
)


def _is_trusted_internal_request(request: Request) -> bool:
    import hmac

    expected_key = os.environ.get("CAREVORA_AI_API_KEY", "").strip()
    if not expected_key:
        return False
    provided = request.headers.get("X-Carevora-Internal-Key", "")
    return bool(provided) and hmac.compare_digest(provided, expected_key)


@app.middleware("http")
async def internal_service_api_key_guard(request: Request, call_next):
    """
    Phase 4C/4D & Phase V3.1 service-to-service & consent boundary guard for /api/ml/* endpoints:
      1. When CAREVORA_AI_API_KEY is configured, requires matching X-Carevora-Internal-Key.
      2. For sensitive biometric/prediction endpoints (/analyze-photo, /analyze-audio*, /enroll-voice, /predict-ralpa):
         - Explicitly rejects X-Carevora-Consent-Verified: false with HTTP 403.
         - On voice endpoints under strict consent (CAREVORA_STRICT_CONSENT=true or
           CAREVORA_STRICT_VOICE_CONSENT=true), requires BOTH a valid internal service key
           AND X-Carevora-Consent-Verified: true (never trusting client-supplied consent headers).
    """
    expected_key = os.environ.get("CAREVORA_AI_API_KEY", "").strip()
    if expected_key and request.method != "OPTIONS" and request.url.path.startswith("/api/ml/"):
        if not _is_trusted_internal_request(request):
            return JSONResponse(
                status_code=401,
                content={
                    "success": False,
                    "detail": "Unauthorized: missing or invalid X-Carevora-Internal-Key header.",
                },
            )

    consent_sensitive_paths = (
        "/api/ml/analyze-photo",
        "/api/ml/analyze-audio",
        "/api/ml/analyze-audio-json",
        "/api/ml/enroll-voice",
        "/api/ml/predict-ralpa",
    )
    if request.method == "POST" and request.url.path in consent_sensitive_paths:
        hdr_val = request.headers.get("X-Carevora-Consent-Verified")
        strict_mode = os.environ.get("CAREVORA_STRICT_CONSENT", "").strip().lower() == "true"
        strict_voice_mode = os.environ.get("CAREVORA_STRICT_VOICE_CONSENT", "").strip().lower() == "true"
        if hdr_val is not None and hdr_val.strip().lower() == "false":
            return JSONResponse(
                status_code=403,
                content={"success": False, "detail": "Consent denied or withdrawn (X-Carevora-Consent-Verified: false)."},
            )
        if request.url.path in _VOICE_CONSENT_PATHS and (strict_mode or strict_voice_mode):
            if not _is_trusted_internal_request(request):
                return JSONResponse(
                    status_code=403,
                    content={
                        "success": False,
                        "detail": "Untrusted consent assertion rejected: voice processing requires server-verified Spring Boot DB consent.",
                    },
                )
            if hdr_val is None or hdr_val.strip().lower() != "true":
                return JSONResponse(
                    status_code=403,
                    content={"success": False, "detail": "Strict opt-in consent required: server-verified X-Carevora-Consent-Verified: true missing."},
                )
        elif strict_mode and (hdr_val is None or hdr_val.strip().lower() != "true"):
            return JSONResponse(
                status_code=403,
                content={"success": False, "detail": "Strict opt-in consent required: X-Carevora-Consent-Verified: true header missing."},
            )
    return await call_next(request)

ralpa = RALPAEngine()
cognitive_engine = CognitiveEngine()

# Metabolic risk tiers: logistic regression models trained on NHANES 2013-2018 (see ML/README.md),
# shipped as portable JSON and scored without scikit-learn.
METABOLIC_MODEL_DIR = Path(os.environ.get(
    "CAREVORA_METABOLIC_MODEL_DIR", Path(__file__).resolve().parent / "models" / "metabolic"))
try:
    metabolic_predictor: Optional[RiskPredictor] = RiskPredictor(METABOLIC_MODEL_DIR)
    metabolic_load_error: Optional[str] = None
except (OSError, ValueError, KeyError) as exc:
    metabolic_predictor = None
    metabolic_load_error = f"Metabolic models could not be loaded from {METABOLIC_MODEL_DIR}: {exc}"


# ============================================================================
# Request / Response Schemas: Emotional & Multimodal RALPA
# ============================================================================

class MultimodalAssessmentRequest(BaseModel):
    resident_id: int
    questionnaire_score: Optional[float] = None
    facial_cues: Optional[Dict[str, Any]] = None
    vocal_cues: Optional[Dict[str, Any]] = None
    social_score: Optional[float] = None
    history_scores: Optional[List[Any]] = None
    score_domain: Optional[str] = "wellness"
    raw_features: Optional[Dict[str, Any]] = None
    current_timestamp: Optional[str] = None
    consent_verified: Optional[bool] = None
    consent_version: Optional[str] = None
    intervention_history: Optional[List[Dict[str, Any]]] = None



# ============================================================================
# Request / Response Schemas: Cognitive Wellness & ACRF Scoring
# ============================================================================

class CognitiveCategoryScores(BaseModel):
    memory: float = Field(..., ge=0.0, le=100.0, description="Memory assessment score on 0-100 scale")
    attention: float = Field(..., ge=0.0, le=100.0, description="Attention assessment score on 0-100 scale")
    orientation: float = Field(..., ge=0.0, le=100.0, description="Orientation assessment score on 0-100 scale")
    recall: float = Field(..., ge=0.0, le=100.0, description="Recall assessment score on 0-100 scale")
    reasoning: float = Field(..., ge=0.0, le=100.0, description="Reasoning assessment score on 0-100 scale")

    @field_validator("memory", "attention", "orientation", "recall", "reasoning", mode="after")
    @classmethod
    def check_finite(cls, v: float) -> float:
        if math.isnan(v):
            raise ValueError("Category score cannot be NaN")
        if math.isinf(v):
            raise ValueError("Category score cannot be infinite")
        return v


class CognitiveAssessmentRequest(BaseModel):
    resident_id: Optional[int] = Field(None, description="Resident identifier")
    scores: Optional[CognitiveCategoryScores] = Field(None, description="Cognitive subcategory scores object")

    memory: Optional[float] = Field(None, ge=0.0, le=100.0)
    attention: Optional[float] = Field(None, ge=0.0, le=100.0)
    orientation: Optional[float] = Field(None, ge=0.0, le=100.0)
    recall: Optional[float] = Field(None, ge=0.0, le=100.0)
    reasoning: Optional[float] = Field(None, ge=0.0, le=100.0)

    # Optional demographic & task features for Random Forest ML inference (synthetic data experiment)
    age: Optional[float] = Field(None, gt=0.0, le=130.0, description="Resident age in years")
    education_years: Optional[float] = Field(None, ge=0.0, le=40.0, description="Years of formal education")
    accuracies: Optional[Dict[str, float]] = Field(None, description="Per-domain task accuracies (0.0 to 1.0 or 0 to 100)")
    response_times: Optional[Dict[str, float]] = Field(None, description="Per-domain task response times in seconds")
    assessment_number: Optional[int] = Field(None, ge=1, description="Sequential assessment index")
    history: Optional[List[Dict[str, Any]]] = Field(None, description="Historical assessments for longitudinal tracking")

    @model_validator(mode="after")
    def populate_and_validate_scores(self) -> "CognitiveAssessmentRequest":
        if self.scores is not None:
            return self

        flat = [self.memory, self.attention, self.orientation, self.recall, self.reasoning]
        if any(f is not None for f in flat):
            if any(f is None for f in flat):
                raise ValueError(
                    "All 5 cognitive categories (memory, attention, orientation, recall, reasoning) "
                    "are required when submitting flat scores."
                )
            self.scores = CognitiveCategoryScores(
                memory=self.memory,  # type: ignore[arg-type]
                attention=self.attention,  # type: ignore[arg-type]
                orientation=self.orientation,  # type: ignore[arg-type]
                recall=self.recall,  # type: ignore[arg-type]
                reasoning=self.reasoning,  # type: ignore[arg-type]
            )
            return self

        raise ValueError(
            "Cognitive scores required. Supply 'scores' object or top-level 'memory', 'attention', "
            "'orientation', 'recall', and 'reasoning' fields."
        )


class CategoryContributionDto(BaseModel):
    category: str
    score: float
    weight: float
    contribution: float
    weight_percentage: str


class AcrfAssessmentDto(BaseModel):
    acrf_score: float
    raw_weighted_score: float
    scale: str
    scoring_direction: str
    weights_applied: Dict[str, float]
    category_scores: Dict[str, float]
    category_contributions: List[CategoryContributionDto]
    methodology: str
    clinical_disclaimer: str


class MlModelStatusDto(BaseModel):
    available: bool
    model_type: str
    status_message: str
    prediction: Optional[Any] = None
    probabilities: Optional[Dict[str, float]] = None
    alert_threshold: Optional[float] = None
    alert_triggered: Optional[bool] = None
    feature_set: Optional[str] = None
    missing_features: Optional[List[str]] = None
    feature_count_expected: Optional[int] = None
    experimental_label: Optional[str] = None
    disclaimer: Optional[str] = None


class CognitiveAssessmentData(BaseModel):
    resident_id: Optional[int] = None
    acrf_assessment: AcrfAssessmentDto
    ml_model_evaluation: MlModelStatusDto


class CognitiveAssessmentResponse(BaseModel):
    success: bool
    data: CognitiveAssessmentData


# ============================================================================
# Request Schema: Metabolic Health Risk Tiers
# ============================================================================

class MetabolicRiskRequest(BaseModel):
    """Inputs for the metabolic risk models. Every field is optional: the service picks the
    highest tier (home < clinic < extended) whose inputs are complete and says what is missing.
    Out-of-range values are ignored and reported in `input_warnings`."""
    model_config = ConfigDict(extra="allow")   # unknown keys are returned in `inputs_not_used`

    resident_id: Optional[int] = Field(None, description="Resident identifier (not used by the model)")

    # Home tier
    age: Optional[float] = Field(None, description="Years")
    sex: Optional[Literal["male", "female"]] = None
    height_cm: Optional[float] = None
    weight_kg: Optional[float] = None
    bmi: Optional[float] = Field(None, description="kg/m2")
    waist_cm: Optional[float] = None
    systolic_bp: Optional[Union[float, List[float]]] = Field(None, description="mmHg; one reading or several")
    diastolic_bp: Optional[Union[float, List[float]]] = Field(None, description="mmHg; one reading or several")
    resting_hr: Optional[float] = Field(None, description="Beats per minute")
    resting_hr_avg: Optional[float] = Field(None, description="Wearable alias of resting_hr")
    smoking_status: Optional[Literal["never", "former", "current"]] = None
    drinks_per_week: Optional[float] = None
    vigorous_min_week: Optional[float] = None
    moderate_min_week: Optional[float] = Field(None, description="Includes walking and cycling")
    sedentary_hours: Optional[float] = Field(None, description="Hours per day sitting")
    on_bp_meds: Optional[bool] = None
    on_cholesterol_meds: Optional[bool] = None
    on_diabetes_meds: Optional[bool] = None
    told_hypertension: Optional[bool] = None
    told_high_cholesterol: Optional[bool] = None
    told_diabetes: Optional[bool] = None

    # Clinic tier
    fasting_glucose: Optional[float] = Field(None, description="mg/dL")
    hba1c: Optional[float] = Field(None, description="%")
    hdl: Optional[float] = Field(None, description="mg/dL")
    ldl: Optional[float] = Field(None, description="mg/dL")
    total_cholesterol: Optional[float] = Field(None, description="mg/dL")
    triglycerides: Optional[float] = Field(None, description="mg/dL")

    # Extended tier
    alt: Optional[float] = Field(None, description="U/L")
    ast: Optional[float] = Field(None, description="U/L")
    ggt: Optional[float] = Field(None, description="U/L")
    creatinine: Optional[float] = Field(None, description="mg/dL")


# ============================================================================
# API Endpoints
# ============================================================================

@app.get("/")
def root():
    return {
        "status": "online",
        "service": "CAREVORA AI/ML Intelligence Microservice",
        "models": {
            "facial": "Trained PyTorch FER-2013 CNN Model",
            "vocal": "Trained Scikit-Learn Vocal Emotion Classifier (CREMA-D Grounded, 94.9% Acc)",
            "high_risk": f"Colab Heterogeneous Ensemble (2xLightGBM, LogReg, HistGB; threshold {ralpa.high_risk_threshold})",
            "trajectory": f"Colab Ensemble (2xLightGBM, LogReg; classes: {ralpa.trajectory_classes}) + RALPA Engine",
            "cognitive": "ACRF Engine & Random Forest Model (Trained on Synthetic Data - Experimental)",
            "metabolic": ("Logistic regression risk tiers (diabetes, cardiovascular disease, fatty liver; "
                          "NHANES 2013-2018)" if metabolic_predictor else "unavailable")
        }
    }


@app.get("/api/ml/model-metrics")
def get_model_metrics():
    """
    Returns empirical train & test accuracy, precision, recall, and F1-score
    evaluated on the FER-2013 benchmark dataset.
    """
    metrics_path = os.path.join(os.path.dirname(__file__), "model_metrics.json")
    if os.path.exists(metrics_path):
        with open(metrics_path, "r") as f:
            return {"success": True, "data": json.load(f)}
    return {"success": False, "message": "Metrics not found"}


_PILOT_DETECTOR_CONFIG_PATH = Path(__file__).resolve().parent / "pilot_detector_config.json"


def _load_pilot_detector_config() -> Dict[str, Any]:
    default_cfg: Dict[str, Any] = {
        "global_default": "haar",
        "pilot_enabled": False,
        "pilot_detector": "yunet",
        "pilot_header": "X-Carevora-Detector-Pilot",
        "pilot_resident_ids": [],
        "require_consent_for_pilot": True,
    }
    try:
        if _PILOT_DETECTOR_CONFIG_PATH.is_file():
            loaded = json.loads(_PILOT_DETECTOR_CONFIG_PATH.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                default_cfg.update(loaded)
    except Exception:
        pass
    return default_cfg


def _resolve_pilot_face_detector(request: Request, resident_id: Optional[str] = None) -> Optional[str]:
    """
    Resolve scoped face detector override ONLY for controlled pilot requests/sessions.
    Non-pilot traffic always returns None so global DEFAULT_FACE_DETECTOR ('haar') applies.
    """
    cfg = _load_pilot_detector_config()
    if not bool(cfg.get("pilot_enabled", False)):
        return None

    consent_hdr = request.headers.get("X-Carevora-Consent-Verified")
    if consent_hdr is not None and consent_hdr.strip().lower() == "false":
        return None
    if bool(cfg.get("require_consent_for_pilot", True)):
        strict_mode = os.environ.get("CAREVORA_STRICT_CONSENT", "").strip().lower() == "true"
        if strict_mode and (consent_hdr is None or consent_hdr.strip().lower() != "true"):
            return None

    header_name = str(cfg.get("pilot_header") or "X-Carevora-Detector-Pilot")
    pilot_hdr = (request.headers.get(header_name) or "").strip().lower()
    if pilot_hdr in ("haar", "rollback"):
        return "haar"
    if pilot_hdr in ("yunet", "true", "1", "pilot"):
        return str(cfg.get("pilot_detector") or "yunet").strip().lower()

    if resident_id:
        allowed = {str(r).strip() for r in (cfg.get("pilot_resident_ids") or []) if str(r).strip()}
        if resident_id.strip() in allowed:
            return str(cfg.get("pilot_detector") or "yunet").strip().lower()

    return None


def _run_analyze_photo_sync(contents: bytes, detector_override: Optional[str]) -> Dict[str, Any]:
    with use_face_detector_override(detector_override):
        return analyze_facial_affect(image_bytes=contents)


@app.get("/api/ml/detector-pilot-status")
def detector_pilot_status():
    """Read-only status & telemetry endpoint for controlled YuNet pilot monitoring."""
    cfg = _load_pilot_detector_config()
    return {
        "global_default_detector": get_configured_face_detector(),
        "pilot_config": cfg,
        "telemetry": get_detector_telemetry(),
    }


@app.post("/api/ml/analyze-photo")
async def analyze_photo(
    request: Request,
    file: UploadFile = File(...),
    resident_id: Optional[str] = Form(default=None),
):
    """
    Endpoint to receive a live captured photo from mobile/web camera,
    process it through trained PyTorch FER model, and return facial affect analysis.
    Explicitly reports success, no_face, unavailable, or error states.
    """
    contents = await file.read()
    detector_override = _resolve_pilot_face_detector(request, resident_id=resident_id)
    res = await run_in_threadpool(_run_analyze_photo_sync, contents, detector_override)
    is_success = res.get("status") == "success"
    return {
        "success": is_success,
        "status": res.get("status", "error"),
        "filename": file.filename,
        "analysis": res
    }


_PILOT_VOICE_CONFIG_PATH = Path(__file__).resolve().parent / "pilot_voice_config.json"


def _load_pilot_voice_config() -> Dict[str, Any]:
    """Fail-safe voice pilot config loader: missing/corrupt JSON always defaults to legacy/disabled."""
    default_cfg: Dict[str, Any] = {
        "global_default": "legacy",
        "pilot_enabled": False,
        "pilot_pipeline": "v3_1_p2",
        "pilot_resident_ids": [],
        "quarantine_sinhala_hybrid_in_pilot": True,
        "require_server_consent": True,
    }
    try:
        if _PILOT_VOICE_CONFIG_PATH.is_file():
            loaded = json.loads(_PILOT_VOICE_CONFIG_PATH.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                merged = dict(default_cfg)
                if loaded.get("global_default") in ("legacy", "v3_1_p2"):
                    merged["global_default"] = loaded["global_default"]
                merged["pilot_enabled"] = bool(loaded.get("pilot_enabled", False))
                if loaded.get("pilot_pipeline") in ("legacy", "v3_1_p2"):
                    merged["pilot_pipeline"] = loaded["pilot_pipeline"]
                raw_ids = loaded.get("pilot_resident_ids")
                if isinstance(raw_ids, list):
                    merged["pilot_resident_ids"] = [str(r).strip() for r in raw_ids if str(r).strip()]
                if isinstance(loaded.get("quarantine_sinhala_hybrid_in_pilot"), bool):
                    merged["quarantine_sinhala_hybrid_in_pilot"] = loaded["quarantine_sinhala_hybrid_in_pilot"]
                if isinstance(loaded.get("require_server_consent"), bool):
                    merged["require_server_consent"] = loaded["require_server_consent"]
                return merged
    except Exception:
        pass
    return default_cfg


def _resolve_pilot_voice_pipeline(
    request: Request,
    resident_id: Optional[Union[str, int]] = None,
) -> tuple[Optional[str], Optional[bool]]:
    """
    Resolve request-scoped Phase V3.1 voice pipeline override strictly from trusted
    server-side configuration and verified Spring Boot proxy authentication.
    Client-supplied headers (`X-Carevora-Voice-Pilot`, unverified `X-Carevora-Consent-Verified`)
    are NEVER trusted to activate the pilot or assert consent.
    """
    cfg = _load_pilot_voice_config()
    if not bool(cfg.get("pilot_enabled", False)):
        return None, None

    # Require authenticated internal Spring Boot proxy request whenever server consent is required
    is_trusted_proxy = _is_trusted_internal_request(request)
    if bool(cfg.get("require_server_consent", True)):
        consent_hdr = (request.headers.get("X-Carevora-Consent-Verified") or "").strip().lower()
        if not is_trusted_proxy or consent_hdr != "true":
            return None, None

    # Allow trusted server-authenticated proxy to force instant per-request rollback
    trusted_pilot_hdr = (request.headers.get("X-Carevora-Trusted-Voice-Pilot") or "").strip().lower() if is_trusted_proxy else ""
    if trusted_pilot_hdr in ("legacy", "rollback"):
        return "legacy", False

    quarantine_pilot = bool(cfg.get("quarantine_sinhala_hybrid_in_pilot", True))
    pilot_target = str(cfg.get("pilot_pipeline") or "v3_1_p2").strip().lower()

    if is_trusted_proxy and trusted_pilot_hdr in ("v3_1_p2", "pilot", "true", "1"):
        return pilot_target, quarantine_pilot

    if resident_id is not None:
        res_str = str(resident_id).strip()
        allowed = {str(r).strip() for r in (cfg.get("pilot_resident_ids") or []) if str(r).strip()}
        if res_str and res_str in allowed:
            return pilot_target, quarantine_pilot

    return None, None


def _run_enroll_voice_sync(
    contents: bytes,
    pipeline_override: Optional[str],
    quarantine_override: Optional[bool],
) -> Dict[str, Any]:
    with use_voice_pipeline_override(pipeline=pipeline_override, quarantine_sinhala=quarantine_override):
        return enroll_speaker_voice(audio_bytes=contents)


def _run_analyze_vocal_sync(
    *,
    pipeline_override: Optional[str],
    quarantine_override: Optional[bool],
    **kwargs: Any,
) -> Dict[str, Any]:
    with use_voice_pipeline_override(pipeline=pipeline_override, quarantine_sinhala=quarantine_override):
        return analyze_vocal_affect(**kwargs)


@app.get("/api/ml/voice-pilot-status")
def voice_pilot_status():
    """Read-only status & telemetry endpoint for controlled Phase V3.1 voice monitoring."""
    cfg = _load_pilot_voice_config()
    cur_pipe = get_configured_voice_pipeline()
    return {
        "global_default_pipeline": cur_pipe,
        "sinhala_model_quarantined": get_voice_quarantine_sinhala(cur_pipe),
        "pilot_config": cfg,
        "telemetry": get_voice_telemetry(),
    }


@app.post("/api/ml/enroll-voice")
async def enroll_voice(
    request: Request,
    file: UploadFile = File(...),
    resident_id: Optional[str] = Form(default=None),
):
    """
    Enrolls a ~3-second baseline vocal sample for the elder speaker (MFCC + pitch profile)
    so non-matching surrounding/background voices can be ignored during live emotion assessment.
    """
    contents = await file.read()
    pipe_ovr, q_ovr = _resolve_pilot_voice_pipeline(request, resident_id=resident_id)
    res = await run_in_threadpool(_run_enroll_voice_sync, contents, pipe_ovr, q_ovr)
    return {
        "success": bool(res.get("success", False)),
        "filename": file.filename,
        **res,
    }


@app.post("/api/ml/analyze-audio")
async def analyze_audio(
    request: Request,
    file: UploadFile = File(...),
    speaker_profile: Optional[str] = Form(None),
    spoken_text: Optional[str] = Form(None),
    resident_id: Optional[str] = Form(default=None),
):
    """
    Endpoint for acoustic speech feature extraction from recorded audio file/bytes.
    Supports optional enrolled `speaker_profile` JSON and live `spoken_text` transcript fusion.
    """
    contents = await file.read()
    parsed_profile = None
    if speaker_profile is not None:
        try:
            parsed_profile = json.loads(speaker_profile)
            embedding = parsed_profile.get("embedding") if isinstance(parsed_profile, dict) else None
            if (
                not isinstance(embedding, list)
                or len(embedding) != 14
                or any(not isinstance(value, (int, float)) or not math.isfinite(value) for value in embedding)
            ):
                raise ValueError("speaker profile must contain a 14-value numeric embedding")
        except (json.JSONDecodeError, ValueError) as exc:
            raise HTTPException(status_code=422, detail=f"Invalid speaker profile: {exc}") from exc
    pipe_ovr, q_ovr = _resolve_pilot_voice_pipeline(request, resident_id=resident_id)
    res = await run_in_threadpool(
        _run_analyze_vocal_sync,
        pipeline_override=pipe_ovr,
        quarantine_override=q_ovr,
        audio_bytes=contents,
        speaker_profile=parsed_profile,
        spoken_text=spoken_text,
    )
    return {
        "success": True,
        "filename": file.filename,
        "analysis": res
    }


class VocalCuesRequest(BaseModel):
    spoken_text: Optional[str] = None
    pitch_modulation: Optional[float] = None
    rhythm_calmness: Optional[float] = None
    features: Optional[List[float]] = None
    simulated_cues: Optional[Dict[str, Any]] = None
    acoustic_features: Optional[Dict[str, Any]] = None
    audio_wav_base64: Optional[str] = None
    speaker_profile: Optional[Dict[str, Any]] = None
    resident_id: Optional[int] = None

    @field_validator("speaker_profile")
    @classmethod
    def validate_speaker_profile(cls, profile: Optional[Dict[str, Any]]) -> Optional[Dict[str, Any]]:
        if profile is None:
            return profile
        embedding = profile.get("embedding")
        if (
            not isinstance(embedding, list)
            or len(embedding) != 14
            or any(not isinstance(value, (int, float)) or not math.isfinite(value) for value in embedding)
        ):
            raise ValueError("speaker profile must contain a 14-value numeric embedding")
        return profile


@app.post("/api/ml/analyze-audio-json")
def analyze_audio_json(request: Request, req: VocalCuesRequest):
    """
    Endpoint for live vocal emotion analysis from real WAV audio (base64),
    measured client acoustic DSP features, or preset cue parameters.
    """
    import base64

    pipe_ovr, q_ovr = _resolve_pilot_voice_pipeline(request, resident_id=req.resident_id)

    if req.audio_wav_base64:
        try:
            decoded_bytes = base64.b64decode(req.audio_wav_base64, validate=True)
            res = _run_analyze_vocal_sync(
                pipeline_override=pipe_ovr,
                quarantine_override=q_ovr,
                audio_bytes=decoded_bytes,
                speaker_profile=req.speaker_profile,
                spoken_text=req.spoken_text,
            )
            return {
                "success": True,
                "analysis": res,
            }
        except Exception as e:
            return {
                "success": False,
                "message": f"Invalid base64 WAV audio payload: {e}",
                "analysis": _run_analyze_vocal_sync(pipeline_override=pipe_ovr, quarantine_override=q_ovr),
            }

    if req.acoustic_features:
        res = _run_analyze_vocal_sync(
            pipeline_override=pipe_ovr,
            quarantine_override=q_ovr,
            acoustic_features=req.acoustic_features,
            features=req.features,
            speaker_profile=req.speaker_profile,
            spoken_text=req.spoken_text,
        )
        return {
            "success": True,
            "analysis": res,
        }

    if req.speaker_profile is not None:
        raise HTTPException(
            status_code=422,
            detail="An enrolled speaker profile requires recorded WAV audio for verification.",
        )

    cues = dict(req.simulated_cues or {})
    if req.spoken_text:
        cues["spoken_text"] = req.spoken_text
    if req.pitch_modulation is not None:
        cues["pitch_modulation"] = req.pitch_modulation
    if req.rhythm_calmness is not None:
        cues["rhythm_calmness"] = req.rhythm_calmness
    res = _run_analyze_vocal_sync(
        pipeline_override=pipe_ovr,
        quarantine_override=q_ovr,
        simulated_cues=cues if cues else None,
        features=req.features,
    )
    return {
        "success": True,
        "analysis": res
    }


@app.post("/api/ml/predict-ralpa")
def predict_ralpa_progression(req: MultimodalAssessmentRequest):
    if req.consent_verified is False:
        raise HTTPException(
            status_code=403,
            detail="Consent withdrawn or denied: RALPA processing blocked.",
        )
    # 1. Vision Emotion Inference
    face_score = None
    if req.facial_cues and isinstance(req.facial_cues, dict):
        face_score = req.facial_cues.get('affect_score')
        if face_score is None:
            face_score = req.facial_cues.get('facial_score')
    if face_score is None and req.raw_features and isinstance(req.raw_features, dict):
        face_score = req.raw_features.get('facial_score')

    face_res = analyze_facial_affect(simulated_cues=req.facial_cues) if req.facial_cues else {}
    if face_score is None and req.facial_cues:
        face_score = face_res.get('affect_score')

    # 2. Audio Acoustic Inference
    vocal_score = None
    if req.vocal_cues and isinstance(req.vocal_cues, dict):
        vocal_score = req.vocal_cues.get('vocal_wellness_score')
        if vocal_score is None:
            vocal_score = req.vocal_cues.get('vocal_score')
    if vocal_score is None and req.raw_features and isinstance(req.raw_features, dict):
        vocal_score = req.raw_features.get('vocal_score')

    audio_res = analyze_vocal_affect(simulated_cues=req.vocal_cues) if req.vocal_cues else {}
    if vocal_score is None and req.vocal_cues:
        vocal_score = audio_res.get('vocal_wellness_score')

    # 3. Multimodal Latent Fusion & RALPA Trajectory Progression
    scores = {
        'questionnaire': req.questionnaire_score,
        'facial': float(face_score) if face_score is not None else None,
        'vocal': float(vocal_score) if vocal_score is not None else None,
        'social': req.social_score
    }

    try:
        prediction = ralpa.predict_progression(
            resident_id=req.resident_id,
            current_scores=scores,
            history_scores=req.history_scores,
            score_domain=req.score_domain or "wellness",
            raw_features=req.raw_features,
            current_timestamp=req.current_timestamp,
            intervention_history=req.intervention_history,
        )
    except ValueError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc

    return {
        "success": True,
        "data": {
            **prediction,
            "modality_breakdown": {
                "facial": face_res,
                "vocal": audio_res
            }
        }
    }


@app.get(
    "/api/ml/ralpa-evaluation",
    summary="Return verified Phase 3 comparative benchmark, ablation study, confusion matrices, and dataset transparency metadata",
    tags=["Emotional Wellness"]
)
def get_ralpa_evaluation():
    eval_path = os.path.join(
        os.path.dirname(os.path.abspath(__file__)),
        "models",
        "ralpa_evaluation_results.json",
    )
    if not os.path.exists(eval_path):
        raise HTTPException(
            status_code=503,
            detail="RALPA comparative evaluation results file is not available. Run evaluate_ralpa_methodology.py to generate verified results.",
        )
    try:
        with open(eval_path, "r", encoding="utf-8") as f:
            report = json.load(f)
    except Exception as exc:
        raise HTTPException(
            status_code=503,
            detail=f"Failed to read RALPA evaluation results: {exc}",
        ) from exc

    if not isinstance(report, dict) or "comparative_benchmark" not in report:
        raise HTTPException(
            status_code=503,
            detail="RALPA evaluation results file has an invalid schema.",
        )

    return {"success": True, "data": report}


@app.get(
    "/api/ml/phase5-experiments",
    summary="Return verified Phase 5 weight sensitivity, social audit ablation, adaptive recommender benchmark, and RALPA calibration results",
    tags=["Emotional Wellness"]
)
def get_phase5_experiments():
    exp_path = os.path.join(
        os.path.dirname(os.path.abspath(__file__)),
        "models",
        "PHASE5_IEEE_EXPERIMENTS.json",
    )
    if not os.path.exists(exp_path):
        raise HTTPException(
            status_code=503,
            detail="Phase 5 experiments JSON not generated yet. Run evaluate_phase5_ieee_experiments.py.",
        )
    try:
        with open(exp_path, "r", encoding="utf-8") as f:
            report = json.load(f)
    except Exception as exc:
        raise HTTPException(status_code=503, detail=f"Failed to read Phase 5 experiments: {exc}") from exc
    return {"success": True, "data": report}


@app.post(
    "/api/ml/predict-cognitive",
    response_model=CognitiveAssessmentResponse,
    summary="Evaluate cognitive wellness using fixed ACRF weights and verify ML model availability",
    tags=["Cognitive Wellness"]
)
def predict_cognitive(req: CognitiveAssessmentRequest):
    """
    Evaluates cognitive wellness across the five designated categories:
    - memory (weight 0.25)
    - attention (weight 0.20)
    - orientation (weight 0.20)
    - recall (weight 0.20)
    - reasoning (weight 0.15)
    
    Returns the weighted ACRF score, category contributions, and transparent
    machine-learning status. Non-diagnostic.
    """
    if req.scores is None:
        raise HTTPException(
            status_code=422,
            detail="Category scores must be provided."
        )

    scores_dict = {
        "memory": req.scores.memory,
        "attention": req.scores.attention,
        "orientation": req.scores.orientation,
        "recall": req.scores.recall,
        "reasoning": req.scores.reasoning,
    }

    try:
        result = cognitive_engine.evaluate(
            scores_dict,
            resident_id=req.resident_id,
            age=req.age,
            education_years=req.education_years,
            accuracies=req.accuracies,
            response_times=req.response_times,
            assessment_number=req.assessment_number,
            history=req.history,
        )
    except CognitiveValidationError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc

    return {
        "success": True,
        "data": result
    }


def _require_metabolic_predictor() -> RiskPredictor:
    if metabolic_predictor is None:
        raise HTTPException(status_code=503, detail=metabolic_load_error)
    return metabolic_predictor


@app.post("/api/ml/predict-metabolic", tags=["Metabolic Health"],
          summary="Metabolic risk tiers (low / watch / high) with top reasons. Non-diagnostic.")
def predict_metabolic(req: MetabolicRiskRequest):
    """
    Estimates current-status risk of diabetes, cardiovascular disease and fatty liver.
    Uses the highest input tier whose inputs are complete (home, clinic, extended), and returns
    for each outcome the tier, probability, a plain-language range, the top three reasons,
    suggestions and the inputs that would improve the estimate.
    """
    predictor = _require_metabolic_predictor()
    payload = req.model_dump(exclude_none=True)
    payload.pop("resident_id", None)
    result = predictor.predict_risk(payload)
    return {"success": True, "data": {"resident_id": req.resident_id, **result}}


@app.get("/api/ml/metabolic/model-info", tags=["Metabolic Health"],
         summary="Metabolic model versions, required inputs, thresholds and test performance")
def metabolic_model_info():
    predictor = _require_metabolic_predictor()
    return {"success": True, "data": predictor.manifest}


@app.post("/api/ml/metabolic/extract-report", tags=["Metabolic Health"],
          summary="Read metabolic form values (labs, vitals, body measurements) from a medical report")
async def extract_metabolic_report(file: UploadFile = File(...)):
    """
    Reads a lab or check-up report (PDF, PNG or JPG) and returns the values it recognises,
    keyed by the metabolic form's camelCase input names, converted to the form's units, each
    with the report line it came from. PDFs with a text layer are read directly; scanned PDFs
    and photos go through OCR. The file is processed in memory and not stored.
    """
    contents = await file.read(MAX_REPORT_BYTES + 1)
    if len(contents) > MAX_REPORT_BYTES:
        raise HTTPException(status_code=413, detail="The report is larger than 10 MB.")
    try:
        result = await run_in_threadpool(extract_from_report, contents, file.filename)
    except ReportReadError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
    except OcrUnavailableError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc
    return {"success": True, "data": result}


# ============================================================================
# Face Recognition Authentication Endpoints (Passwordless Elder Login)
# ============================================================================

class FaceEmbeddingBase64Request(BaseModel):
    image_base64: str = Field(..., description="Base64-encoded image or data URL from live camera")


@app.post("/api/ml/face/extract-embedding", tags=["Face Authentication"],
          summary="Extract a facial embedding vector from an uploaded photo")
async def extract_face_embedding_file(file: UploadFile = File(...)):
    contents = await file.read()
    res = extract_face_embedding(contents)
    return {
        "success": res.get("status") == "success",
        **res,
    }


@app.post("/api/ml/face/extract-embedding-base64", tags=["Face Authentication"],
          summary="Extract a facial embedding vector from a base64-encoded photo")
def extract_face_embedding_base64(req: FaceEmbeddingBase64Request):
    try:
        image_bytes = decode_base64_image(req.image_base64)
    except Exception as exc:
        return {
            "success": False,
            "status": "error",
            "message": f"Invalid base64 image payload: {exc}",
        }
    res = extract_face_embedding(image_bytes)
    return {
        "success": res.get("status") == "success",
        **res,
    }


# Mount independent MediaPipe + OpenCV AI Behaviour Analysis module
app.include_router(behaviour_router)


if __name__ == "__main__":
    import uvicorn  # pyrefly: ignore [missing-import] # type: ignore
    uvicorn.run("main:app", host="0.0.0.0", port=8000, reload=True)
