# CAREVORA – Production Security Readiness Assessment (Phase 4C)

**Verdict:** `NOT YET PRODUCTION-READY` — Critical application-layer security controls are now implemented and verified in code, but live infrastructure, secret management, TLS termination, and external legal/ethical reviews remain required before any real elderly-care pilot.

---

## Production Security Checklist

| Control | Implementation Evidence | Classification |
|---|---|---|
| **Spring Boot ↔ FastAPI Service Auth** | Implemented constant-time `X-Carevora-Internal-Key` middleware in `carevora-ai-service/main.py` (enforced on `/api/ml/*` when `CAREVORA_AI_API_KEY` env var is set). Verified `401` (missing/wrong key) and `200` (valid key) in `test_phase4_reliability.py::test_05`. | **VERIFIED (Code)** / **REQUIRES OPS DEPLOYMENT** |
| **Production Profile (`application-prod.properties`)** | Created `carevora-backend/src/main/resources/application-prod.properties`: disables H2 console (`false`), disables Swagger/OpenAPI (`false`), exposes only Actuator `health` with `show-details=never`, externalizes DB/JWT/AI secrets via env vars, sets 1-hour default JWT expiry. | **PARTIALLY VERIFIED** (Not yet tested against live TLS DB) |
| **Hardcoded Dev Secret Removal** | `application.properties:L33` and `JwtService.java:L20` still contain a dev default JWT secret for local H2 testing. In `prod` profile, `${CAREVORA_JWT_SECRET_KEY}` overrides it, but `JwtService.java` should remove the hardcoded fallback in production builds. | **PARTIALLY VERIFIED** |
| **HTTPS / TLS Enforcement** | `application-prod.properties` configures `server.forward-headers-strategy=framework` and `server.ssl.enabled=${CAREVORA_SSL_ENABLED:false}`. Actual TLS certificates / reverse proxy (Nginx/ALB) must be provisioned in deployment. | **REQUIRES EXTERNAL REVIEW** |
| **Database Encryption at Rest & Secret Management** | Local dev uses unencrypted H2 file (`./data/carevora_db`, blank password). Production requires encrypted PostgreSQL/MySQL with KMS-managed secrets (AWS Secrets Manager / Azure Key Vault / GCP Secret Manager). | **NOT IMPLEMENTED (Infra)** |
| **JWT Expiry & Role Validation** | `JwtService.java` validates HMAC-SHA signature and expiration (`24h` dev, `1h` prod profile); `SecurityConfig.java` enforces stateless JWT + `@EnableMethodSecurity` role checks. Token revocation/refresh-token rotation not yet implemented. | **PARTIALLY VERIFIED** |
| **CORS & CSRF Configuration** | CORS restricted to explicit localhost origins in dev and `${CAREVORA_ALLOWED_ORIGINS}` in prod; CSRF disabled appropriately for stateless Bearer-JWT APIs (`SessionCreationPolicy.STATELESS`). | **VERIFIED** |
| **PII-Safe Logging** | Phase 4B/4C security and consent logs emit numeric IDs only (`userId`, `residentId`, `consentId`). Legacy controllers/services should undergo a full log-scrubbing pass before production. | **PARTIALLY VERIFIED** |

---

## Automated Verification Summary Executed in Phase 4C

1. **Python Security & RALPA Suite (`24 / 24 passed`, 3.038s):**
   - `py -W ignore::UserWarning -m unittest -v tests/test_phase4_reliability.py tests/test_ralpa_benchmark.py tests/test_ralpa_regression.py`
   - Includes `test_05_fastapi_rejects_unauthorized_requests_when_internal_key_configured` (`401` missing/wrong key, `200` valid key).
2. **Spring Boot Security, Consent & Emotional Wellness Suite (`53 / 53 passed`, `BUILD SUCCESSFUL` in 38s):**
   - `.\gradlew.bat --offline test --tests "com.carevora.controller.Phase4BSecurityAndConsentIntegrationTest" --tests "com.carevora.controller.EmotionalWellnessIntegrationTest" --tests "com.carevora.service.AssessmentServiceTest" --tests "com.carevora.service.SocialAuditServiceTest" --tests "com.carevora.controller.SocialAuditControllerTest" --tests "com.carevora.service.AiMlServiceTest"`
   - Includes `Phase4BSecurityAndConsentIntegrationTest` (`8 / 8 passed`): anonymous `401`, cross-resident IDOR `403`, cross-facility IDOR `403`, role enforcement `403`, vertical privilege escalation blocked on `/api/users` & `/api/elder-homes/*/assign-*`, consent creation/withdrawal/audit history, withdrawn-consent assessment blocking `403`, and `ADMIN` data erasure.
