# CAREVORA – Flutter Cache & Data Erasure Propagation Report (Phase 4D)

**Audit Target:** `SharedPreferences` key `carevora_elder_assessment_summaries_v1`  
**Classification:** `VERIFIED` (Local device logout, account switch, consent withdrawal & admin erasure) / `NOT IMPLEMENTED` (Remote multi-device cache invalidation push) / `REQUIRES EXTERNAL REVIEW` (Manual PDF/CSV exports & DB backup retention)

---

## 1. Findings & Remediations Implemented

1. **Prior Gap Identified:** `AuthNotifier.logout()` (`auth_controller.dart`) cleared auth tokens and `carevora_resident_id`, leaving `carevora_elder_assessment_summaries_v1` and `EmotionalAssessmentService.liveElderSummariesNotifier.value` populated on shared caregiver/tablet devices.
2. **Logout Wipe (`VERIFIED`):** `auth_controller.dart::logout()` now invokes `await EmotionalAssessmentService.clearLocalCachedSummaries()`, removing `carevora_elder_assessment_summaries_v1`, `carevora_elder_assessment_summaries_owner_v1`, in-memory `_localSubmittedAssessments`, and `liveElderSummariesNotifier.value`.
3. **Account Switching Isolation (`VERIFIED`):** `EmotionalAssessmentService.bindCacheToSession(ownerEmail: ...)` is called on login (`auth_controller.dart`) and verified inside `loadElderAssessmentSummaries()`. If the authenticated email changes on the same device without clean logout, all prior cached summaries are wiped automatically.
4. **Consent Withdrawal & Erasure Purge (`VERIFIED` on triggering device):** `EmotionalAssessmentService.withdrawResidentConsent(...)` and `executeAdminResidentErasure(...)` call `clearLocalCachedSummaries(residentId: residentId)` immediately upon backend `200 OK`.
5. **Honest Remote-Device & External Limitations:**
   - **Multi-device propagation:** If an `ADMIN` erases Resident X from Device A, Device B's local `SharedPreferences` cache is **not** remotely wiped until Device B logs out, switches accounts, or triggers re-sync (`NOT IMPLEMENTED` for push-based remote wipe).
   - **Cloudinary / External Storage:** Grep inspection confirmed Cloudinary/S3 buckets are not currently integrated (`avatarUrl` is DB `LONGTEXT`, wiped server-side).
   - **Exported Reports (PDF/CSV):** Offline user-downloaded exports remain outside application control (`NOT IMPLEMENTED`; governed by institutional SOP).

## 2. Flutter Verification Tests (`emotional_assessment_service_test.dart`)

- `clearLocalCachedSummaries wipes full cache or specific resident summaries on withdrawal/erasure` — **PASSED**
- `bindCacheToSession wipes previous user cache on account switch` — **PASSED**
- `withdrawResidentConsent & fetchConsentStatus enforce consent lifecycle and purge cache` — **PASSED**
