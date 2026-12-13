# CAREVORA – Persistent Consent & Data Erasure Implementation Guide (Phase 4B)

## 1. Persistent Consent Data Model (`resident_consents`)

Implemented in [ResidentConsent.java](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-backend/src/main/java/com/carevora/entity/ResidentConsent.java) and [ResidentConsentRepository.java](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-backend/src/main/java/com/carevora/repository/ResidentConsentRepository.java):

- **`consentVersion`** (`String`, required): Version identifier of the informed consent form (e.g., `v1.0`).
- **`modalityScope`** (`ALL`, `QUESTIONNAIRE`, `FACIAL`, `VOCAL`, `SOCIAL_AUDIT`, `RESEARCH_EXPORT`).
- **`authorizedBy`** (`RESIDENT`, `LEGAL_GUARDIAN`, `POWER_OF_ATTORNEY`): When `LEGAL_GUARDIAN` or `POWER_OF_ATTORNEY` is selected, `guardianName` is strictly validated as required.
- **`recordedByUserId`** (`Long`): Authenticated staff or resident user ID who recorded the consent.
- **`status`** (`GRANTED` or `WITHDRAWN`), **`grantedAt`** (`Instant` UTC), **`withdrawnAt`** (`Instant` UTC), **`withdrawalReason`**, and optional **`ercProtocolId`**.

## 2. Consent & Erasure API Endpoints

Implemented in [ConsentAndErasureController.java](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-backend/src/main/java/com/carevora/controller/ConsentAndErasureController.java) and [ConsentAndErasureService.java](file:///c:/Users/HP/Downloads/CAREVORA-J26-IT-421-main%20(1)/CAREVORA-J26-IT-421-main/carevora-backend/src/main/java/com/carevora/service/ConsentAndErasureService.java):

| Method & Endpoint | Authorization | Behavior |
|---|---|---|
| `POST /api/residents/{residentId}/consents` | `ResidentAccessControlService` (self / assigned caregiver / doctor / admin) | Validates scope, authorization type, and guardian name; persists `GRANTED` record with UTC timestamp. |
| `POST /api/residents/{residentId}/consents/{consentId}/withdraw` | `ResidentAccessControlService` | Verifies consent belongs to `residentId`; transitions status to `WITHDRAWN` with `withdrawnAtUtc` and `withdrawalReason` without deleting history. |
| `GET /api/residents/{residentId}/consents` | `ResidentAccessControlService` | Returns complete chronological consent audit history (both active and withdrawn records). |
| `DELETE /api/residents/{residentId}/erasure` | **`ADMIN` ONLY** (`@PreAuthorize("hasRole('ADMIN')")` + `assertCanEraseResidentData`) | Transactional erasure of all `Assessment` (cascades `AssessmentAnswer`) and `SocialAudit` records, wipes `User.faceEmbedding` & `User.avatarUrl`, nulls derived resident scores, withdraws all active consents (preserving withdrawal audit trail), and returns a structured erasure receipt. |

## 3. Recommended Retention Policy (Requires Institutional / Legal Approval)

- **Raw Facial Frames & Audio Buffers:** Transient in-memory processing only (`0 days` persistent storage — already enforced).
- **Operational Assessments & Social Audits:** Retain per institutional care-home policy (typically 12–24 months active, then archive or pseudonymize upon resident discharge or erasure request).
- **Consent & Erasure Audit Trail:** Retain withdrawn consent records and erasure receipts per statutory/ERC compliance period (typically 5–7 years) to prove lawful consent withdrawal and erasure execution.
