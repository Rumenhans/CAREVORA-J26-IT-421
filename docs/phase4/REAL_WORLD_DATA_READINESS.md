# CAREVORA – Real-World Data Readiness Audit & Longitudinal Dataset Schema

**Status:** `PENDING REAL DATA` / `PENDING ETHICAL APPROVAL`  
**Component:** J26-IT-421 (Emotional Wellness & RALPA Longitudinal Prediction Engine)  
**Important Disclosure:** Zero real elderly-care resident records are currently stored or evaluated in this repository. All experiments conducted in Phases 3 and 4 used reproducible synthetic longitudinal cohorts. No real resident data collection may begin without Ethics Review Committee (ERC/IRB) approval, institutional care-home authorization, and documented informed consent.

---

## 1. Code-Level Audit of Current Multimodal Data Collection Pipeline

| Modality | Current Implementation | What Is Persisted in DB (`Assessment` / `SocialAudit`) | Gaps Blocking Real-World Longitudinal Research |
|---|---|---|---|
| **Facial Data** | Real PyTorch CNN inference (`vision_analyzer.py` → `facial_emotion_ai_service.dart` → `automatic_facial_capture_service.dart`). Phase 2 added probability-weighted scoring (`compute_facial_affect_score`) and low-confidence (`< 0.35`) exclusion. | `Assessment.facialCheckIncluded` (boolean only) in `Assessment.java:L55-57`. | Per-assessment numeric `facialScore`, 5-class probability vector (`happy/calm/sad/angry/fear`), `confidence`, `validFrameCount`, and `modelVersion` are **not persisted** in `assessments` table. |
| **Vocal Data** | Real WAV recording + acoustic/MFCC + RAVDESS ensemble (`audio_analyzer.py`, `vocal_emotion_ai_service.dart`). | `Assessment.voiceCheckIncluded` (boolean only) in `Assessment.java:L59-61`. | Per-assessment numeric `vocalScore`, `vocal_positive_score`, `vocal_stress_score`, `speech_rate_words_per_sec`, `response_latency_sec`, and SNR/quality flags are **not persisted** in `assessments` table. |
| **Questionnaire Data** | 10-item structured questionnaire with positive (Q1–Q3, Q6–Q10) and reverse-scored (Q4, Q5) items. Phase 1 enforces all 10 answered (no silent null-to-1 conversion). | `Assessment.emotionalScore`, `Assessment.overallScore`, `AssessmentAnswer` rows (10 answers), `createdAt`. | Ready for real-world collection; add `questionnaire_version` and `language_code` (`en`/`si`/`ta`) for multilingual research traceability. |
| **Social-Behavioral Data** | `SocialAudit.java` captures `auditDate`, `reportingPeriodDays`, `familyInPersonVisits`, `familyPhoneVideoContacts`, `peerInteractionLevel`, `activitiesAvailable`, `activitiesAttended`, `activityParticipationLevel`, `estimatedHoursAlonePerDay`, `aloneTimeContext`, `healthMobilityBarriers`, `socialScore`, `scoreProvenance`. | Full structured longitudinal records in `social_audits` table; Phase 1 causally matches `auditDate <= assessment.createdAt`. | Ready for real-world collection; add inter-rater caregiver ID tracking and standardized weekly cadence reminders. |

---

## 2. Missing-Data, Timestamp, Identity Protection & Consent Requirements

1. **Missing-Data Handling:**
   - Implemented in Phase 1 & Phase 2: missing or low-confidence (`< 0.35`) modalities are passed as `null`/`None` and excluded via mathematical renormalization (`0.40 Q, 0.25 S, 0.20 F, 0.15 V`), never fabricated as `80.0` or `0.0`.
   - Real-world requirement: record explicit missingness reason codes (`CONSENT_DECLINED`, `CAMERA_UNAVAILABLE`, `NO_FACE_DETECTED`, `LOW_CONFIDENCE`, `MIC_UNAVAILABLE`, `AMBIENT_NOISE`, `AUDIT_NOT_YET_COMPLETED`) so Missing-Completely-At-Random (MCAR) vs. Missing-Not-At-Random (MNAR) bias can be audited.
2. **Timestamp Requirements:**
   - Implemented in Phase 2: `AiMlService.java` forwards ISO-8601 `createdAt` timestamps for every historical assessment and `current_timestamp`, and `ralpa_engine.py` computes elapsed-day OLS slopes (`pts_per_day`) with duplicate-timestamp collapsing.
   - Real-world requirement: store timezone-aware UTC timestamps (`Instant` / `TIMESTAMPTZ`) rather than timezone-naive `LocalDateTime` (`Assessment.java:L69`, `SocialAudit.java:L39`) to prevent DST/device-clock drift.
3. **Resident Identity Protection (De-Identification):**
   - `Resident.java` currently stores direct PII (`user`, `roomNumber`, `dateOfBirth`, `emergencyContact`) without a pseudonymized research key.
   - Real-world requirement: add a non-reversible pseudonymized `research_subject_id` (e.g., salted SHA-256 or UUIDv4 mapping table kept strictly separate from ML exports), replace `dateOfBirth` with age bands (`65-69`, `70-74`, etc.), and exclude `caregiverNotes` free text from ML datasets unless manually de-identified.
4. **Consent Status Tracking:**
   - Flutter checks runtime camera consent (`AutomaticFacialCaptureService`) before capturing frames, but consent is **not persisted** in the database.
   - Real-world requirement: add a `resident_consents` table recording `resident_id`, `consent_version`, `modality_scope` (`questionnaire`, `facial`, `vocal`, `social_audit`, `research_export`), `granted_by` (`resident` or `legal_guardian`), `granted_at_utc`, `revoked_at_utc`, and `erc_protocol_id`.

---

## 3. Proposed Real-World Longitudinal Dataset Schema (`carevora_real_longitudinal_v1`)

Each row represents one resident assessment session `(research_subject_id, session_id)` ordered strictly by `assessment_timestamp_utc`:

| Column | Type | Range / Allowed Values | Null Allowed | Notes |
|---|---|---|---|---|
| `research_subject_id` | string (UUID) | Pseudonymized resident ID | No | Primary group key for resident-level train/val/test splits |
| `site_id` | string | Care home site code | No | Required for leave-one-site-out external validation |
| `session_id` | string (UUID) | Unique assessment ID | No | — |
| `assessment_timestamp_utc` | ISO-8601 UTC | `YYYY-MM-DDTHH:MM:SSZ` | No | Used for actual elapsed-day temporal slope |
| `visit_index` | integer | `>= 1` | No | Strictly increasing per resident |
| `age_band` | categorical | `60-69`, `70-79`, `80-89`, `90+` | No | De-identified demographic covariate |
| `q_answers_10` | int[10] | `{0, 1}` per item | No | All 10 required (Phase 1 rule) |
| `questionnaire_score_0_100` | float | `[0.0, 100.0]` | No | Reverse-scored Q4 & Q5 |
| `social_score_0_100` | float | `[0.0, 100.0]` | Yes | Matched causally (`audit_timestamp_utc <= assessment_timestamp_utc`) |
| `social_audit_lag_days` | float | `>= 0.0` | Yes | Elapsed days since matched `SocialAudit` |
| `family_contacts_per_week` | float | `>= 0.0` | Yes | In-person + phone/video contacts |
| `activity_participation_ratio` | float | `[0.0, 1.0]` | Yes | `activities_attended / activities_available` |
| `estimated_hours_alone_per_day` | float | `[0.0, 24.0]` | Yes | From causal `SocialAudit` |
| `facial_affect_score_0_100` | float | `[0.0, 100.0]` | Yes | `null` if no-face or `facial_confidence < 0.35` |
| `facial_probs_5` | float[5] | `sum = 1.0` (`happy, calm, sad, angry, fear`) | Yes | Raw PyTorch softmax distribution |
| `facial_confidence` | float | `[0.0, 1.0]` | Yes | Session-averaged valid frame confidence |
| `facial_missing_reason` | enum | `NONE`, `CONSENT_DECLINED`, `NO_FACE`, `LOW_CONFIDENCE`, `ERROR` | No | Tracks missingness mechanism |
| `vocal_wellness_score_0_100` | float | `[0.0, 100.0]` | Yes | `null` if audio unavailable or rejected |
| `speech_rate_words_per_sec` | float | `[0.0, 8.0]` | Yes | Extracted acoustic prosody feature |
| `response_latency_sec` | float | `>= 0.0` | Yes | Extracted turn-taking latency |
| `vocal_missing_reason` | enum | `NONE`, `CONSENT_DECLINED`, `NO_AUDIO`, `LOW_SNR`, `ERROR` | No | Tracks missingness mechanism |
| `fused_wellness_score_0_100` | float | `[0.0, 100.0]` | No | Renormalized `0.40 Q, 0.25 S, 0.20 F, 0.15 V` |
| `fused_risk_score_0_100` | float | `[0.0, 100.0]` | No | `100.0 - fused_wellness_score_0_100` |
| `clinician_reference_scale` | float | e.g., UCLA-3 / GDS-15 | Yes | External validated reference instrument for ground-truth benchmarking |
| `consent_verified` | boolean | `true` | No | Hard filter: rows with `false` must never enter research dataset |

---

## 4. Real-World Validation Gate

- **Current Status:** `PENDING REAL DATA` & `PENDING ETHICAL APPROVAL`.
- **Prerequisites Before Data Collection:** (1) Institutional Ethics Review Committee approval, (2) Signed care-home MOU, (3) Resident / legal-guardian informed consent forms, (4) Database migration adding persisted facial/vocal scores, UTC timestamps, consent records, and pseudonymized `research_subject_id`, and (5) External validated reference scale (e.g., UCLA Loneliness Scale / GDS-15) collected alongside CAREVORA assessments for non-circular ground-truth validation.
