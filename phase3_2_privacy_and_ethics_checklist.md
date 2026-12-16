# CAREVORA – Phase 3.2: Privacy, Consent & Ethics Compliance Checklist

**Study ID:** `CAREVORA-PHASE3-2-ELDERLY-TEMPORAL-VALIDATION`  
**Current Gate Status:** **`BLOCKED — PENDING IRB/ERC APPROVAL & CONSENTED PARTICIPANT ENROLLMENT`**

This checklist must have **every mandatory item marked `[x]` with verifiable governance evidence** before any Phase 3.2 human data collection or model evaluation executes.

---

## 1. Institutional & Ethical Approval
- [ ] **ERC / IRB Formal Approval**: Written protocol approval on file (`ethics_and_governance.irb_erc_approved = true` and valid `irb_protocol_id` recorded in `phase3_2_dataset_manifest.json`).
- [ ] **Care-Home Institutional Authorization**: Signed site MOU from each participating elderly-care facility (`>= 2` sites recommended).
- [ ] **Independent Ethics Oversight**: Protocol explicitly defines non-diagnostic observational scope (no automated clinical decisions triggered from experimental smoothing arms).

## 2. Explicit Informed Consent & Capacity Safeguards
- [ ] **Written/Recorded Informed Consent**: Explicit opt-in consent collected from each resident (or legally authorized representative/guardian where cognitive impairment limits capacity), separate from general care-home admission.
- [ ] **Opt-In Technical Enforcement**: Inference requests enforce `CAREVORA_STRICT_CONSENT=true` (`X-Carevora-Consent-Verified: true`; HTTP `403` when denied or missing).
- [ ] **No Coercion / Care Parity**: Explicit statement that declining participation or withdrawing consent has zero impact on care quality, caregiver attention, or access to services.

## 3. Data Minimization & RAM-Only Inference
- [ ] **Minimum Required Data Only**: Collect only pseudonymous participant/session IDs, timestamped probability vectors/predictions, blinded human labels, and coarse environmental tags (`lighting`, `camera_angle`, `glasses`).
- [ ] **Volatile RAM Frame Processing**: Camera frames decoded and scored strictly in volatile memory (`ram_only_inference_required = true`) with immediate buffer release after inference.
- [ ] **Zero Unapproved Image Retention**: Identifiable facial photos or raw videos are **never** written to disk (`identifiable_frames_stored = false`) unless a separate IRB amendment explicitly authorizes short-term blinded human annotation review in an encrypted air-gapped vault followed by verified destruction.

## 4. Pseudonymization & Separation of Identity
- [ ] **Pseudonymous Participant Keys**: All manifests, logs, and annotation files use randomly generated non-reversible `pseudonymous_participant_id` tokens (e.g., `RES-P32-001`).
- [ ] **Separated Linkage Table**: The mapping between `pseudonymous_participant_id` and resident identity (stored in Carevora's clinical DB) is kept physically/access-control isolated under site PI stewardship and never exported to ML research folders or version control.
- [ ] **Strict No-Synthetic-Substitute Rule**: Unconsented public datasets or augmented/synthetic composites are never added to `phase3_2_dataset_manifest.json` (`synthetic_substitution_used = false`).

## 5. Consent Withdrawal & Data Deletion SOP
- [ ] **Immediate Inference Halt**: Upon verbal or written withdrawal by resident, family proxy, or care staff, `consent_withdrawn` is immediately set to `true` (`X-Carevora-Consent-Verified: false`), blocking any further capture/scoring (`HTTP 403`).
- [ ] **Cascade Research Erasure**: Within `72 hours` of withdrawal, all annotation records, probability logs, and manifest entries linked via `pseudonymous_participant_id` (plus any IRB-authorized temporary annotation clip if present) are permanently purged, and an erasure audit log entry is generated aligned with CAREVORA's Phase 4B erasure mechanism (`docs/phase4b/CONSENT_AND_DATA_ERASURE_IMPLEMENTATION.md`).

## 6. Global Production Rollout Lock
- [x] **Global Default Unchanged (`haar`)**: `DEFAULT_FACE_DETECTOR` in `carevora-ai-service/vision_analyzer.py` remains `"haar"`.
- [x] **No Emotion Model / Calibration Edits**: Protected SHA-256 checksums unchanged across all 6 emotion models.
- [x] **No Production Smoothing Integration**: All Phase 3.2 artifacts remain confined to `carevora-ai-service/experimental_temporal_smoothing/`.
