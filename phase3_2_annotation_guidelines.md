# CAREVORA – Phase 3.2: Independent Human Annotation Guidelines

**Applies To:** Consented Phase 3.2 elderly-care video/session streams (`CAREVORA-PHASE3-2-ELDERLY-TEMPORAL-VALIDATION`)  
**Principle:** Annotate *observable facial expression* carefully without clinical over-interpretation, forced labeling, or exposure of resident identity.

---

## 1. Annotator Independence & Blinding

1. Each evaluation session is annotated independently by **at least two trained human annotators** who are completely blinded to:
   - CAREVORA model predictions, smoothing arm outputs, and confidence scores.
   - Resident clinical charts, RALPA risk tiers, and caregiver social audit notes.
2. Any disagreement on visible expression onset or label between Annotator A and Annotator B is routed to a **third blinded adjudicator** (and both raw independent labels are preserved to compute inter-annotator agreement).

---

## 2. Permitted Label Set (No Forced Categorization)

Every sampled timestamp / segment is assigned one primary visible-expression code from the explicit 8-category set below:

| Label Code | Operational Visible Facial Criteria (Observable Action Units / Configuration) |
|---|---|
| `happy` | Visible lip corner puller (smile), cheek raise, relaxed/brightened eye aperture |
| `sad` | Visible inner brow raise, brow furrow or lip corner depressor, downward gaze/droop not attributable solely to resting ptosis |
| `angry` | Brow lowerer, tightened eyelids, pressed/tense lips or glare/frown tension |
| `fear` | Widened eyes / upper lid raiser with tense stretched lips or startled brow raise |
| `calm` | Relaxed, neutral facial musculature without overt positive or negative affective display |
| `uncertain` | Subtle, fleeting, mixed, or partially obscured facial cues where annotator confidence is below threshold (`< 70%` certainty) |
| `ambiguous` | Conflicting simultaneous cues (e.g., nervous smile + furrowed brow, speaking/chewing mouth movements resembling affect) |
| `no_visible_face` | Resident turned away (`> 45°`), occluded by hand/cup/blanket, left frame, or severe camera blackout |

**Strict Rule — Do Not Force Every Frame**: Annotators must select `uncertain` or `ambiguous` whenever visible facial cues are unclear (for example due to talking, eating, resting facial wrinkles, denture movement, eyeglasses glare, or Parkinsonian/hypomimic reduced expressivity). Evaluating accuracy excludes or separately stratifies `uncertain`/`ambiguous` segments rather than penalizing or guessing ground truth.

---

## 3. Visible Expression vs. Internal Emotional State (Non-Diagnostic Framing)

- Annotators record **observable outward facial appearance only** (`visible_facial_expression`), **never** a resident's verified internal feeling (`actual_emotional_state`) and **never** a medical, psychological, or psychiatric diagnosis (depression, anxiety disorder, loneliness diagnosis, cognitive decline).
- Older adult facial anatomy commonly exhibits age-related folds, ptosis, resting downturned mouth corners, and reduced upper-face mobility that can look like `sad` or `angry` at baseline. Annotators should inspect a brief baseline neutral segment of the same session when judging change from resting posture.

---

## 4. Event-Level & Frame-Level Annotation Schema

Annotations are stored strictly under **`pseudonymous_participant_id`** and **`session_id`** with **zero direct PII** (`name`, `room_number`, `date_of_birth`):

- `segment_transitions`: `(start_ts_ms, end_ts_ms, from_label, to_label)` marking visible expression onset for **transition detection delay** and **false persistence** scoring.
- `per_frame_labels`: `(frame_index, timestamp_ms, annotator_1_label, annotator_2_label, consensus_label, illumination_tag, head_angle_tag, glasses_tag, speaking_or_chewing_flag)`.

---

## 5. Inter-Annotator Agreement & Quality Control

Before model evaluation begins on any batch:
1. Compute pairwise **Cohen's kappa** (`compute_cohens_kappa` in `phase3_2_validation_harness.py`) and **exact percentage agreement** across all 8 labels and across the 5 evaluable affect labels.
2. Flag and audit any site or lighting stratum where inter-annotator kappa falls below `0.60` (`moderate agreement`) prior to pooling data—low human kappa reflects genuine visual ambiguity that no smoothing filter can invent ground truth for.
3. Explicitly report the proportion of frames labeled `uncertain`, `ambiguous`, and `no_visible_face` per participant and per environmental stratum.
