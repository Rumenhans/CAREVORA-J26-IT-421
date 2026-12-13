# CAREVORA – Complete Data Erasure Verification Report (Phase 4C)

**Honesty Rule:** Complete erasure is **NOT** claimed across all storage layers until every storage location below is verified.

---

## Storage Location Erasure Audit Matrix

| Storage Location / Artifact | Current Erasure Behavior (`DELETE /api/residents/{id}/erasure`) | Verification Status | Required Action Before Real Pilot |
|---|---|---|---|
| **1. `assessments` & `assessment_answers` (DB)** | Deleted transactionally (`assessmentRepository.deleteAll(...)`, cascades answers); verified in `adminDataErasureWorkflowClearsSensitiveData`. | **VERIFIED** | None for emotional assessments; extend to `cognitive_assessments`, `metabolic_assessments`, `alerts`, and `memory_game_sessions` for full-platform erasure. |
| **2. `social_audits` (DB)** | Deleted transactionally (`socialAuditRepository.deleteAll(...)`); verified by test. | **VERIFIED** | Complete. |
| **3. Facial images & `face_embedding` (DB & AI Service)** | Raw facial frames are processed transiently in FastAPI (not stored on disk/DB). `User.faceEmbedding` and `User.avatarUrl` are nulled during erasure (`biometricTemplatesCleared: true`). | **VERIFIED** | Verify no debug frame dumps are enabled in FastAPI deployment. |
| **4. Voice recordings & derived features** | Raw WAV audio is processed transiently in FastAPI memory (not persisted). | **VERIFIED** | Confirm OS `/tmp` multipart upload temp files are cleaned immediately after request completion. |
| **5. Cloudinary / External Object Storage** | Grep audit confirmed **zero** active Cloudinary SDK or external bucket integration in current backend/AI/Flutter code (`avatarUrl` is stored as DB `LONGTEXT` and nulled on erasure). | **VERIFIED (Not Used)** | If Cloudinary/S3 is added later, hook object-key deletion into `ConsentAndErasureService.eraseResidentData`. |
| **6. Flutter Client-Side Local Cache (`SharedPreferences`)** | `emotional_assessment_service.dart` caches recent summaries in device `SharedPreferences` (`carevora_elder_assessment_summaries_v1`). **Server erasure does NOT remotely wipe device caches.** | **NOT IMPLEMENTED** | Add a client cache-invalidation check (e.g., `erasureEpoch` / logout wipe) so erased resident data is purged from caregiver/elder devices on next sync. |
| **7. Exported Reports & Research Datasets** | No automated propagation of erasure requests to previously exported PDFs/CSVs. | **NOT IMPLEMENTED** | Maintain an institutional export register and define a Standard Operating Procedure (SOP) for de-identified vs. identifiable exports. |
| **8. Database Backups & Retention Copies** | Dev uses local H2 file (`./data/carevora_db`); no encrypted backup rotation or cryptographic-shredding policy exists yet. | **REQUIRES EXTERNAL REVIEW** | Define encrypted backup retention window (e.g., 30-day rolling backups) and document post-restore erasure replay procedures with IT/legal. |

---

## Records Legitimately Retained for Audit & Legal Compliance

- **`resident_consents` (Withdrawn Audit Trail):** During erasure, active consents are transitioned to `WITHDRAWN` with `withdrawnAtUtc` and `withdrawalReason` rather than hard-deleted, preserving statutory proof that consent was withdrawn and erasure was executed.
- **Numeric Erasure Receipt Log:** Logs only `residentId`, `adminUserId`, UTC timestamp, and deleted record counts (zero PII).
