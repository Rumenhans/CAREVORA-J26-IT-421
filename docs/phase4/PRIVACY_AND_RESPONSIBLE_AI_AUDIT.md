# CAREVORA – Privacy, Security & Responsible AI Audit

**Scope:** Spring Boot backend (`carevora-backend`), FastAPI AI microservice (`carevora-ai-service`), and Flutter client (`lib/`).  
**Audit Method:** Direct static inspection of source code (`SecurityConfig.java`, `AssessmentController.java`, `AiMlController.java`, `Resident.java`, `Assessment.java`, `SocialAudit.java`, `main.py`, `ralpa_engine.py`, `emotional_ralpa_trajectory_page.dart`).

---

## 1. Resident-Level Authorization & Access Control Audit

| Area | Current Implementation (Code Evidence) | Finding / Risk Level | Required Remediation Before Real-World Deployment |
|---|---|---|---|
| **Global Auth Filter** | `SecurityConfig.java:L42-53` requires JWT Bearer auth for `.anyRequest().authenticated()` with `SessionCreationPolicy.STATELESS`. | **GOOD** baseline, but see exceptions below. | Keep stateless JWT; enforce HTTPS/TLS in production. |
| **Exposed Public Endpoints** | `SecurityConfig.java:L43-51` permits all access to `/api/elder-homes/**`, `/swagger-ui/**`, `/v3/api-docs/**`, `/actuator/**`, and `/h2-console/**` (with `frameOptions().disable()` at `L63`). | **HIGH** — `/actuator/**` and `/h2-console/**` must never be public in production. | Disable H2 console in prod profile; restrict `/actuator/**` and Swagger to `ADMIN` role or internal network. |
| **Resident-Level Authorization (IDOR)** | `AiMlController.java:L24-28` (`GET /api/ai/trajectory/{residentId}`) and `AssessmentController.java:L24-38` (`POST /api/assessments/submit`, `GET /api/assessments/resident/{residentId}`) have **no `@PreAuthorize` role or resident/elder-home ownership checks**. | **CRITICAL** — Any authenticated user (including another resident or caregiver from a different facility) can read or submit emotional wellness data for arbitrary `residentId` values. | Enforce RBAC + facility/assignment checks: `ELDER` may only access their own `residentId`; `CAREGIVER`/`ADMIN` may only access residents assigned to their `elderHomeId`. |
| **FastAPI Internal Trust Boundary** | `carevora-ai-service/main.py` has CORS regex for localhost (`L33-35`) but **no API key / mTLS authentication** on `/api/ml/*` endpoints. | **MEDIUM** — Acceptable only if bound strictly to `127.0.0.1` inside a private VPC/container network. | Add shared-secret / mTLS service-to-service auth header between Spring Boot and FastAPI. |

---

## 2. Sensitive Data Storage, Logging, Retention & Deletion

1. **Biometric & Emotional Data Storage:**
   - Raw facial frames and audio WAV buffers are processed transiently in FastAPI and are **not** written permanently to the relational database (good data minimization).
   - However, `Resident.java` stores direct PII (`roomNumber`, `dateOfBirth`, `emergencyContact`) alongside emotional/social/cognitive scores, and `face_auth.py` handles face embeddings for authentication.
2. **Logging Hygiene:**
   - Backend services log resident IDs and exception messages (`AiMlService.java`), which is acceptable if no raw questionnaire answers, caregiver notes, or biometric vectors are logged; enforce structured log scrubbing before production.
3. **Retention & Right-to-Erasure (Deletion):**
   - **Not yet implemented:** There is no automated retention schedule (e.g., 12/24-month archive/purge policy) or cascade-verified resident deletion / export workflow (`DELETE /api/residents/{id}/erasure`) covering `assessments`, `assessment_answers`, `social_audits`, and biometric templates.

---

## 3. Responsible AI, Explainability & Non-Diagnostic Safeguards

| Safeguard | Current Status | Evidence |
|---|---|---|
| **Non-Diagnostic Framing** | **IMPLEMENTED** | `ralpa_engine.py` explicitly labels outputs as non-diagnostic wellness early-warning indicators; `forecast_metadata` includes a non-diagnostic disclaimer (`is_ml_forecast: False`, bounded linear extrapolation). |
| **No Fabricated Fallbacks** | **IMPLEMENTED (Phase 1 & 3)** | Fake `[74, 76, 75, 78, 80, 82, 85]` trajectory fallback and hardcoded UI benchmark numbers (`91.4% / 6.2%`) were removed; explicit unavailable/error states are shown when services are offline. |
| **Explainable Caregiver Outputs** | **IMPLEMENTED (Phase 2)** | `ralpa_engine.py` returns `baseline_score`, `baseline_deviation`, `longitudinal_slope`, `effective_weights`, `trajectory_harmonization` (including explicit `CONFLICT_EMPIRICAL_PRIORITY` flags), and calibrated `confidence_score` (`[0.30, 0.88]`). |
| **Dataset Transparency in UI** | **IMPLEMENTED (Phase 3)** | `emotional_ralpa_trajectory_page.dart` displays an amber disclosure banner explicitly stating `SYNTHETIC_LONGITUDINAL_COHORT`, `Real: 0`, and `PENDING_REAL_DATA_COLLECTION`. |
| **Human-in-the-Loop Oversight** | **DOCUMENTED / PROCESS REQUIRED** | All `HIGH` risk and `DETERIORATING` alerts must be reviewed by a trained caregiver or clinician; CAREVORA must never trigger automated clinical interventions or replace professional assessment. |
| **Persisted Granular Consent** | **PENDING IMPLEMENTATION** | Runtime camera consent exists in Flutter (`AutomaticFacialCaptureService`), but persistent auditable consent records per modality and revocation timestamps are required prior to real resident deployment. |
