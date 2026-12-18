# CAREVORA — Phase V3.9: Integration Adapter Proposal & Production Readiness Assessment

> **PRODUCTION SAFETY VERDICT: DO NOT DEPLOY TO PRODUCTION YET.**  
> **Global Defaults Preserved:** `DEFAULT_VOICE_PIPELINE = "legacy"`, `pilot_enabled = false`.  
> **Production Files Modified:** **0** (`main.py`, `audio_analyzer.py`, `pilot_voice_config.json`, `models/`, `carevora-backend/`, and Flutter `lib/` remain 100% untouched).

---

## 1. Non-Destructive Integration Adapter Proposal (Unconnected Blueprint)

The isolated helper `adapt_to_carevora_api_contract(v39_result)` inside `experimental_phase_v3_9/phase_v3_9_fast_voice_engine.py` demonstrates how a future approved staging flag (`pipeline = "v3_9_m3_onnx_staging"`, strictly behind authenticated Spring Boot consent proxy and server-side resident allowlist) could integrate cleanly **without breaking existing Flutter or Spring Boot API contracts**:

### Preserved Existing `/api/ml/analyze-audio` Top-Level Keys (17/17 Verified)
`modality`, `method`, `grounding_dataset`, `data_source`, `status`, `usable_audio`, `is_reliable`, `acoustic_profile`, `profile_label`, `vocal_wellness_score`, `confidence`, `probabilities`, `metrics`, `acoustic_features`, `model_evaluation`, `contributing_insight`, `clinical_disclaimer`.

### Proposed Future Staging Architecture (Requires Separate Approval Before Any Code Edit)
1. **Singleton Lifespan Load (FastAPI startup only):** Instantiate `FastVoiceEmotionEngine(EngineConfig(mode="m3_onnx_int8", confidence_gating_enabled=True, min_confidence=0.50, min_margin=0.12))` once at worker startup (never per request) and run `engine.warmup()`.
2. **Feature-Flag & Consent Isolation:** Gate exclusively behind `pilot_voice_config.json` + Spring Boot HMAC-signed proxy consent check (`VOCAL` consent verified server-side); default remains `"legacy"` with instant config rollback.
3. **Explicit `UNCERTAIN` UI Mapping:** When `acoustic_profile == "UNCERTAIN"` (`status == "low_confidence"`), Flutter displays *"Uncertain vocal signal — please check in kindly or retry"* instead of inventing an emotion or altering wellness scores.
4. **Flutter AudioWorklet Direct Path:** Forward the existing `16 kHz mono PCM16` output from the 63-tap Hamming FIR AudioWorklet straight to `predict_pcm16_bytes(...)` (`0 ms` resampling overhead).

---

## 2. Production Integration Safety Assessment

| Readiness Dimension | Status | Evidence & Reason |
| :--- | :---: | :--- |
| **Engine Isolation & API Contract Compatibility** | **READY (Experimental)** | Zero production edits; 17/17 existing `/api/ml/analyze-audio` response keys verified via `adapt_to_carevora_api_contract`. |
| **Speed & Memory Engineering (CPU)** | **STRONG CANDIDATE** | `170–220 ms` warm median (`185–263 ms` P95 on 3.6 s clips; `< 400 ms` P95 even on 5.1 s clips), `389.8 MB` Peak RSS (`-42.7%` vs V3.5 baseline). |
| **English Acted Speech Accuracy & Calibration** | **RETROSPECTIVE ONLY** | `77.46%` forced / `81.87%` accepted (`87.22%` cov.) on nested GKF-24 (`ECE 0.0333`), but **zero virgin unseen external dataset** tested (RAVDESS was used in V3.3–V3.5 architecture choices; full CREMA-D audio is not provisioned locally). |
| **Real Sinhala Elderly Speech Validity** | **BLOCKED (`INSUFFICIENT_DATA`)** | `n = 0` genuine Sinhala elderly recordings; English model abstains on `63–70%` of local Sinhala clips. |
| **Quiet / Far-Field Robustness (`-12` / `-18 dB`)** | **PARTIAL / NEEDS DATA** | `100%` usable audio acceptance & `75%` SAD recall preserved, but overall accuracy drops (`75% -> 55%`) at `-12/-18 dB` due to raw-amplitude sensitivity (`do_normalize=False`). |
| **Ethics, Site Authorization & Live Infra (`V3.8.1`)** | **BLOCKED (`B1`–`B8`)** | ERC/IRB approval certificate, independent human back-translation, care-home site authorizations, and DPO/InfoSec live storage provisioning remain pending. |
| **Overall Safe for Production Integration Now?** | **NO** | Safe **only** as an isolated offline research engine. Production rollout — even as a live elderly-care pilot — is **NOT** safe until real Sinhala elderly validation, virgin external test verification, quiet-speech adaptation, and formal ERC/DPO approvals are completed. |
