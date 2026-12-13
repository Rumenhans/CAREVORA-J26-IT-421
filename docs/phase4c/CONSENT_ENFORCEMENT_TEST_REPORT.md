# CAREVORA – Consent Enforcement Verification & Test Report (Phase 4C)

## 1. Cross-Layer Consent Enforcement Audit

| Layer | Modality | Current Enforcement Behavior | Classification |
|---|---|---|---|
| **Flutter (`AutomaticFacialCaptureService`)** | Facial camera capture | Runtime guard blocks frame capture unless `hasConsent == true` (`automatic_facial_capture_service_test.dart`: verified). | **VERIFIED** |
| **Spring Boot (`ConsentAndErasureService`)** | `QUESTIONNAIRE`, `FACIAL`, `VOCAL`, `SOCIAL_AUDIT`, `ALL`, `RESEARCH_EXPORT` | `assertConsentNotWithdrawn(residentId, scope)` checks latest `ResidentConsent` for `ALL` and `scope`; if `WITHDRAWN`, throws `AccessDeniedException` (HTTP `403`). Invoked in `AssessmentController.submitAssessment` and `SocialAuditController.createSocialAudit`. | **VERIFIED** |
| **Spring Boot (Strict Opt-In Gate)** | All modalities before any consent row exists | Currently allows submissions when **no** consent row exists yet (to preserve backward compatibility with existing non-pilot seed tests). | **PARTIALLY VERIFIED** |
| **FastAPI (`carevora-ai-service`)** | `/api/ml/analyze-face`, `/api/ml/analyze-audio`, `/api/ml/predict-ralpa` | FastAPI is stateless and does not independently query the Spring Boot `resident_consents` table; relies on Spring Boot / Flutter consent gating. | **PARTIALLY VERIFIED** |

---

## 2. Executed Consent Enforcement Tests

- **Test Class:** `com.carevora.controller.Phase4BSecurityAndConsentIntegrationTest`
  - `consentCreationWithdrawalAndAuditHistory` — **PASSED** (verifies version `v1.0`, `grantedAtUtc`, `LEGAL_GUARDIAN` name validation -> `400`, withdrawal -> `WITHDRAWN` + `withdrawnAtUtc` + `withdrawalReason`, and chronological audit trail).
  - `consentWithdrawalBlocksSubsequentAssessmentSubmission` — **PASSED** (grants & withdraws `FACIAL` consent for Resident 1, then verifies `POST /api/assessments/submit` with `includeFacialCheck: true` is rejected with **`403 FORBIDDEN`**).
- **Test Class:** `test/features/assessment/automatic_facial_capture_service_test.dart`
  - `Does not capture if consent is not granted` & `Revoking consent immediately stops capture and resets status` — **PASSED** (verified in Phase 3 Flutter test run: 47/47).

---

## 3. Pre-Pilot Requirement

Before enrolling any real elderly-care resident, enable a strict opt-in configuration flag (`carevora.consent.require-explicit-grant=true`) so that **missing** consent (not only `WITHDRAWN` consent) blocks `POST /api/assessments/submit` and `POST /api/residents/{id}/social-audits`, and wire Flutter to sync consent state with `/api/residents/{id}/consents`.
