# CAREVORA – Production Infrastructure Security & Data Retention Report (Phase 4D)

**Overall Readiness Classification:** `PARTIALLY VERIFIED` (Application & config controls implemented) / `REQUIRES EXTERNAL REVIEW` (Live TLS DB, KMS secrets, backups, and institutional legal sign-off). Do **not** start a live elderly-care pilot until external infrastructure and legal gates are completed.

---

## 1. Production Infrastructure Controls Verified in Code/Config

| Control | Implementation Evidence | Classification |
|---|---|---|
| **H2 & Swagger Disabled in Prod** | [application-prod.properties](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-backend/src/main/resources/application-prod.properties): `spring.h2.console.enabled=false`, `springdoc.swagger-ui.enabled=false`, `springdoc.api-docs.enabled=false`, `spring.jpa.hibernate.ddl-auto=validate`. | **VERIFIED (Config)** |
| **Actuator Restriction** | `SecurityConfig.java`: only `/actuator/health` public (`show-details=never` in prod); all other `/actuator/**` require `hasRole("ADMIN")`. | **VERIFIED** |
| **JWT Secret Protection & Expiration** | `JwtService.java`: `@PostConstruct validateProductionKeyConfiguration()` fails startup under `prod` profile if fallback secret is used or key < 256 bits; `application-prod.properties` defaults expiry to `3600000ms` (1h). Refresh-token rotation / server-side token revocation blocklist remain recommended for multi-month deployments. | **PARTIALLY VERIFIED** |
| **Spring Boot ↔ FastAPI Internal Auth** | `HttpClientConfig.java` + `FaceRecognitionService.java` attach `X-Carevora-Internal-Key` (`${CAREVORA_AI_API_KEY}`); `carevora-ai-service/main.py` middleware rejects missing/invalid key with `401`. Verified in `test_phase4_reliability.py::test_05`. | **VERIFIED (Code)** |
| **TLS / HTTPS Configuration** | `application-prod.properties` enables `server.ssl.enabled=true` (PKCS12 keystore externalized via `CAREVORA_SSL_KEYSTORE_*`), `TLSv1.3,TLSv1.2`, and `server.forward-headers-strategy=framework`. Requires live certificate provisioning in deployment environment. | **PARTIALLY VERIFIED (Requires Infra Deployment)** |
| **Database Encryption at Rest & Secret Management** | Requires encrypted PostgreSQL/MySQL (`sslmode=verify-full` + KMS-encrypted storage volume) and cloud secret manager (`CAREVORA_DB_PASSWORD`, `CAREVORA_JWT_SECRET_KEY`, `CAREVORA_AI_API_KEY`, `CAREVORA_SSL_KEYSTORE_PASSWORD`). | **NOT IMPLEMENTED (Infra)** / **REQUIRES EXTERNAL REVIEW** |

---

## 2. Data Retention, Backup Erasure & Audit Preservation Policy (Proposed Blueprint — `REQUIRES EXTERNAL REVIEW`)

| Data Category | Retention Target (Pending Institutional Approval) | Erasure / Restoration Procedure |
|---|---|---|
| **Transient Camera Frames & Voice Buffers** | `0 days` (in-memory inference only; never persisted to DB/object storage). | No erasure action required; ensure OS temp files disabled/cleaned. |
| **Assessments, Social Audits, Cognitive/Metabolic Records, Alerts, Games** | Active care duration + institutional archive window (recommended 12–24 months post-discharge unless erasure requested). | Transactional `DELETE /api/residents/{id}/erasure` clears all DB rows + biometrics immediately (verified in `ConsentAndErasureService`). |
| **Database Backups & Disaster Recovery** | Rolling encrypted daily backups capped at 30 days. | Maintain a non-PII `erasure_suppression_log (resident_id, erased_at_utc)` encrypted separately; any backup restoration must automatically replay suppression deletions for erased `resident_id`s before re-opening traffic. |
| **Withdrawn Consent & Erasure Audit Trail** | 5–7 years (or local statutory/ERC retention mandate). | Retained in `resident_consents` with `status="WITHDRAWN"`, `withdrawnAtUtc`, and reason — proves lawful withdrawal and compliance without retaining clinical responses. |
