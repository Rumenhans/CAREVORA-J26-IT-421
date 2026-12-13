# CAREVORA – Phase 4B Pre-Pilot Security & Consent Remediation Report

**Component:** `carevora-backend` (Spring Boot Security, Authorization, Consent & Data Governance)  
**Preservation Guarantee:** All Phase 1–4 experimental scripts, benchmark JSON files (`ralpa_evaluation_results.json`, `MULTI_SEED_EXPERIMENT_RESULTS.json`), and deployed `.joblib` model artifacts were preserved untouched. Zero real resident data was collected or logged.

---

## 1. Remediations Implemented

| # | Vulnerability / Gap | File(s) Modified / Added | Concrete Remediation |
|---|---|---|---|
| **1** | **IDOR on RALPA Trajectory (`GET /api/ai/trajectory/{residentId}`)** | `ResidentAccessControlService.java`, `AiMlController.java` | Enforced `accessControlService.assertCanAccessResident(residentId)` before invoking `aiMlService.predictTrajectory`. `ELDER`/`RESIDENT` restricted to self; `CAREGIVER` restricted to assigned `elderHomeId`; `DOCTOR`/`ADMIN` permitted. |
| **2** | **IDOR on Assessments (`POST /api/assessments/submit`, `GET /api/assessments/resident/{residentId}`)** | `AssessmentController.java`, `ResidentAccessControlService.java` | Enforced `accessControlService.assertCanAccessResident(residentId)` on both submission and historical retrieval. |
| **3** | **IDOR on Single Social Audit (`GET /api/residents/{residentId}/social-audits/{auditId}`)** | `SocialAuditController.java` | Enforced `accessControlService.assertCanAccessResident(residentId)` on single-audit retrieval (closing gap left alongside existing list/latest checks). |
| **4** | **Unrestricted Benchmark Endpoint (`GET /api/ai/ralpa-evaluation`)** | `AiMlController.java` | Added `@PreAuthorize("hasAnyRole('CAREGIVER', 'DOCTOR', 'ADMIN')")` so anonymous and `ELDER` accounts cannot access internal research benchmark metrics. |
| **5** | **Public Exposure of `/actuator/**` & `/h2-console/**`** | `SecurityConfig.java` | Removed `/actuator/**` and `/h2-console/**` from `permitAll()`. Kept `/actuator/health` for liveness probes; restricted `/actuator/**` and `/h2-console/**` to `hasRole("ADMIN")`; tightened `frameOptions` from `disable()` to `sameOrigin()`; added JSON `403 FORBIDDEN` `AccessDeniedHandler`. |
| **6** | **Missing Persistent Consent Lifecycle** | `ResidentConsent.java`, `ResidentConsentRepository.java`, `ConsentAndErasureService.java`, `ConsentAndErasureController.java` | Implemented versioned, UTC-timestamped (`Instant`), modality-scoped consent creation (`RESIDENT`, `LEGAL_GUARDIAN`, `POWER_OF_ATTORNEY`), withdrawal with immutable audit history, and resident-level access control. |
| **7** | **Missing Data Erasure / Right-to-Erasure Workflow** | `ConsentAndErasureService.java`, `ConsentAndErasureController.java` | Implemented `DELETE /api/residents/{residentId}/erasure` strictly restricted to `@PreAuthorize("hasRole('ADMIN')")` + `assertCanEraseResidentData`, clearing assessments/answers, social audits, `faceEmbedding`, `avatarUrl`, and derived resident scores while preserving immutable consent-withdrawal audit records. |
| **8** | **PII Logging Hygiene** | `ResidentAccessControlService.java`, `ConsentAndErasureService.java` | All security and governance logs emit numeric IDs (`userId`, `residentId`, `consentId`) and counts only—never names, emails, guardian names, or clinical notes. |

---

## 2. Multimodal Data Access Review

- **Facial & Vocal Data:** Raw camera frames and audio WAV streams are processed transiently in FastAPI and are **not** stored in the database; biometric login templates (`User.faceEmbedding`, `User.avatarUrl`) are explicitly wiped during `ADMIN` data erasure.
- **Questionnaire & Emotional Wellness Scores:** Protected by `ResidentAccessControlService` on `AssessmentController` and `AiMlController`.
- **Social-Behavioral Data:** Protected by `@PreAuthorize("hasAnyRole('CAREGIVER', 'DOCTOR', 'ADMIN')")` on creation, elder-home scoping in `SocialAuditService`, and `ResidentAccessControlService` on single-audit lookup.

---

## 3. Remaining Items Requiring Institutional, Legal, or Production Ops Review

- **Legal / Regulatory Sign-off:** Local data protection / healthcare privacy counsel review (e.g., Sri Lanka PDPA / GDPR / HIPAA alignment) of retention durations and consent wording.
- **ERC / IRB Ethical Approval:** Required prior to enrolling real elderly-care residents or enabling `RESEARCH_EXPORT` consent scope.
- **Production Infrastructure Hardening (Pre-Deployment Ops):** Disable H2 completely in favor of encrypted PostgreSQL/MySQL with TLS; add service-to-service authentication (API key / mTLS) between Spring Boot and FastAPI; restrict `/swagger-ui/**` and `/v3/api-docs/**` in production profiles; configure automated log scrubbing and encrypted backups.
