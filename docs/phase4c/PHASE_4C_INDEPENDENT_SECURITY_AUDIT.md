# CAREVORA – Phase 4C Independent Security Verification & Pilot Readiness Audit

**Audit Scope:** Full-surface controller, service, security configuration, consent enforcement, data erasure, and Spring Boot ↔ FastAPI boundary audit across `carevora-backend`, `carevora-ai-service`, and `lib/`.  
**Independence Principle:** Every item is classified strictly as `VERIFIED`, `PARTIALLY VERIFIED`, `NOT IMPLEMENTED`, or `REQUIRES EXTERNAL REVIEW` based solely on code inspection and executed automated tests. No production readiness or legal compliance is claimed without independent evidence.

---

## 1. Full Backend Controller Authorization Audit (All 15 Controllers)

| Controller | Sensitive Endpoints | Controller / Service Authorization Status | Classification |
|---|---|---|---|
| `AiMlController` | `GET /api/ai/trajectory/{residentId}`, `GET /api/ai/ralpa-evaluation` | `ResidentAccessControlService` + `@PreAuthorize("hasAnyRole('CAREGIVER','DOCTOR','ADMIN')")` verified by integration tests. | **VERIFIED** |
| `AssessmentController` | `POST /api/assessments/submit`, `GET /api/assessments/resident/{residentId}` | `ResidentAccessControlService` + withdrawn-consent guard verified by integration tests. | **VERIFIED** |
| `SocialAuditController` | `POST/GET /api/residents/{residentId}/social-audits/**` | `@PreAuthorize`, `SocialAuditService` elder-home scoping, `ResidentAccessControlService` on `/{auditId}`, and withdrawn-consent guard verified. | **VERIFIED** |
| `SocialAuditDashboardController` | `GET /api/social-audits/dashboard-summary`, `/residents` | `@PreAuthorize("hasAnyRole('CAREGIVER','DOCTOR','ADMIN')")` + caregiver home scoping. | **VERIFIED** |
| `ConsentAndErasureController` | `/api/residents/{residentId}/consents/**`, `DELETE /erasure` | `ResidentAccessControlService` on consents; `@PreAuthorize("hasRole('ADMIN')")` + `assertCanEraseResidentData` on erasure. | **VERIFIED** |
| `ResidentController` | `GET /api/residents`, `GET /api/residents/{id}` | Service-layer role & elder-home scoping verified in `EmotionalWellnessIntegrationTest`. | **VERIFIED** |
| `UserController` | `GET /api/users`, `GET /api/doctor/all-users` | **Gap found & fixed in Phase 4C:** previously had no `@PreAuthorize`; now `@PreAuthorize("hasAnyRole('ADMIN','DOCTOR')")` verified by test. | **VERIFIED** |
| `ElderHomeController` | `POST /assign-resident/*`, `/assign-caregiver/*`, `GET /{id}/caregivers` | **Gap found & fixed in Phase 4C:** `/api/elder-homes/**` was `permitAll()`; now assign endpoints require `ADMIN`, caregivers list requires staff roles, verified by test. | **VERIFIED** |
| `CognitiveAssessmentController` | `/api/cognitive/assessments/**` | Dedicated security tests exist (`CognitiveAssessmentSecurityIntegrationTest`), but does not share `ResidentAccessControlService`. | **PARTIALLY VERIFIED** |
| `MetabolicAssessmentController` | `/api/residents/{residentId}/metabolic-assessments/**` | Authenticated via global JWT filter; resident-level IDOR scoping should be unified onto `ResidentAccessControlService`. | **PARTIALLY VERIFIED** |
| `AlertController`, `DashboardController`, `MedicationController`, `MemoryGameController` | `/api/alerts/**`, `/api/dashboard/**`, `/api/medications/**`, `/api/memory-games/**` | Protected by global JWT filter (`401` anonymous), but lack unified `ResidentAccessControlService` cross-resident/facility checks on all endpoints. | **PARTIALLY VERIFIED** |
| **Doctor Privilege Boundaries** | Cross-facility `DOCTOR` access | **Structural Gap Identified:** No `Doctor` assignment entity exists; `DOCTOR` role currently has global read/write access across all elder homes. Must add a `doctor_facility_assignments` / `doctor_resident_assignments` table before multi-site pilot. | **NOT IMPLEMENTED** |

---

## 2. Master Phase 4C Verification Classification Matrix

| Audit Area | Classification | Concrete Evidence / Blocking Requirement |
|---|---|---|
| Anonymous access denied on protected emotional/RALPA/consent/erasure/admin endpoints | **VERIFIED** | `Phase4BSecurityAndConsentIntegrationTest` (`401` across 9 endpoints). |
| Cross-resident IDOR (`ELDER`) & cross-facility IDOR (`CAREGIVER`) on Emotional/RALPA/Assessment/Consent | **VERIFIED** | `Phase4BSecurityAndConsentIntegrationTest` (`403` across all tested cross-resident & cross-home vectors). |
| Vertical privilege escalation (`UserController`, `ElderHomeController` assign, `/erasure`, `/h2-console`, `/actuator`) | **VERIFIED** | Hardened in Phase 4C & verified (`401`/`403`) in `Phase4BSecurityAndConsentIntegrationTest`. |
| Doctor facility/patient-level scoping (preventing unrelated facility access) | **NOT IMPLEMENTED** | Requires new `doctor_elder_home` / care-team assignment schema & service checks. |
| Consent withdrawal runtime blocking (`AssessmentController`, `SocialAuditController`) | **VERIFIED** | `ConsentAndErasureService.assertConsentNotWithdrawn` blocks `WITHDRAWN` scopes (`403`), verified by integration test. |
| Strict opt-in consent gate (blocking collection when *no* consent record exists yet) | **PARTIALLY VERIFIED** | Currently blocks explicit `WITHDRAWN` consents; strict opt-in (`requireExplicitGrantedConsent=true`) must be enabled before real resident enrollment. |
| Server-side DB erasure (`assessments`, `assessment_answers`, `social_audits`, `faceEmbedding`, `avatarUrl`, scores) | **VERIFIED** | Verified in `adminDataErasureWorkflowClearsSensitiveData`. |
| Complete multi-layer erasure (Flutter `SharedPreferences` local cache, external cloud storage, DB backups) | **PARTIALLY VERIFIED** | Server DB verified; Flutter client cache (`carevora_elder_assessment_summaries_v1`) and backup retention purge are not automatically triggered by server erasure. |
| FastAPI service-to-service authentication (`X-Carevora-Internal-Key`) | **VERIFIED** | Middleware implemented in `main.py` & verified (`401`/`200`) in `test_phase4_reliability.py`; requires `CAREVORA_AI_API_KEY` env var in deployment. |
| Production security profile (`application-prod.properties`) | **PARTIALLY VERIFIED** | Profile created (disables H2 & Swagger, restricts Actuator to `health`, externalizes secrets); not yet deployed/tested against live TLS PostgreSQL infrastructure. |
| Legal / PDPA / GDPR / HIPAA compliance & ERC/IRB ethical approval | **REQUIRES EXTERNAL REVIEW** | Requires independent legal counsel, institutional data-protection officer, and Ethics Review Committee sign-off. |
