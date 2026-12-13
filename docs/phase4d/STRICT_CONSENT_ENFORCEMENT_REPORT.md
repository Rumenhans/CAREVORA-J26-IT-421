# CAREVORA – Strict Opt-In Consent Enforcement Report (Phase 4D)

**Classification:** `VERIFIED` (Spring Boot API, FastAPI AI service, Flutter service helpers) / `PARTIALLY VERIFIED` (Flutter UI consent onboarding screens)

## 1. Consent States Enforced (`MISSING`, `EXPIRED`, `WITHDRAWN`, `ACTIVE`)

Implemented in [ResidentConsent.java](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-backend/src/main/java/com/carevora/entity/ResidentConsent.java) and [ConsentAndErasureService.java](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-backend/src/main/java/com/carevora/service/ConsentAndErasureService.java):

| State | Backend Behavior (`assertActiveConsent`) | FastAPI Behavior (`CAREVORA_STRICT_CONSENT=true`) |
|---|---|---|
| **MISSING** (no consent rows) | Throws `AccessDeniedException` -> `403 FORBIDDEN` (`NO_CONSENT_ON_FILE`). | Rejects `/api/ml/analyze-photo`, `/analyze-audio*`, `/predict-ralpa` with `403` if `X-Carevora-Consent-Verified: true` missing. |
| **EXPIRED** (`expiresAtUtc < now`) | Throws `AccessDeniedException` -> `403 FORBIDDEN`; `GET /consents/status` returns `state: "EXPIRED"`. | Blocked upstream by Spring Boot & Flutter; `consent_verified: false` returns `403`. |
| **WITHDRAWN** (`status == "WITHDRAWN"`) | Throws `AccessDeniedException` -> `403 FORBIDDEN`; withdrawal blocks even if an older `ALL` grant existed. | `consent_verified: false` / `X-Carevora-Consent-Verified: false` always returns `403`. |
| **ACTIVE** (`status == "GRANTED"`, non-expired, specific scope or `ALL`) | Permits collection/processing (`200 OK`). Unconsented modalities remain blocked (`403`, e.g., `QUESTIONNAIRE` grant still blocks `FACIAL`). | Permits processing (`200 OK`). |

## 2. Verified Tests Across All Three Tiers

- **Spring Boot:** `Phase4DFinalSecurityIntegrationTest::strictOptInConsentMissingExpiredActiveWithdrawnStates` (**PASSED**) — verifies `MISSING` (`403`), `EXPIRED` (`403`), `ACTIVE` `QUESTIONNAIRE` (`200`), unconsented `FACIAL` (`403`), and `WITHDRAWN` (`403`) on assessments, social audits, and RALPA trajectory.
- **FastAPI:** `test_phase4_reliability.py::test_06_fastapi_strict_opt_in_consent_enforcement` (**PASSED**) — verifies `403` on explicit `false`, `403` on missing header under `CAREVORA_STRICT_CONSENT=true`, and `200` when explicitly verified.
- **Flutter:** `emotional_assessment_service_test.dart::withdrawResidentConsent & fetchConsentStatus` (**PASSED**).
