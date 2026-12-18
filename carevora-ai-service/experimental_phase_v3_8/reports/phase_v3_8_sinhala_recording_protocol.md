# CAREVORA — Phase V3.8: Sinhala Elderly Voice Recording Protocol (Proposed Standard Operating Procedure)

> **MANDATORY GOVERNANCE NOTICE:** This SOP is a **proposed research protocol for ERC/IRB review only**. **DO NOT initiate any participant-facing recording** until written ERC/IRB approval, care-home site authorization, signed bilingual informed consent (or verified proxy consent + verbal assent), and verified encrypted storage infrastructure are in place.

---

## 1. Pre-Session Consent & Comfort Verification

1. **Active Consent Verification:** Confirm the participant's signed ERC-approved `VOCAL` research consent (and proxy documentation where applicable) in the offline Consent Registry before bringing recording hardware into the room.
2. **Ongoing Verbal Assent:** Greet the participant warmly in natural Sinhala, remind them the session is voluntary and non-medical, and confirm they feel rested and comfortable speaking today. If they appear tired, unwell, or hesitant, reschedule without pressure.
3. **Pseudonym Assignment Only:** Enter **only** the pre-assigned pseudonymous ID (`SIN_ELDER_XXX`) and unique `session_id` (`SIN_ELDER_XXX_S01`) into the offline capture tool. **Never** type participant names, NICs, room numbers, or medical diagnoses into filenames or session logs.
4. **Participant Comfort & Breaks:**
   - Seat the participant comfortably in their preferred chair or bedside posture with drinking water within reach.
   - Keep each recording session **under 12–15 minutes total** (active speaking `<= 6–8 minutes`), offering an explicit rest break every `3–4 minutes` or immediately upon any sign of vocal strain, breathlessness, or emotional fatigue.
   - **Immediate Distress-Stop Rule:** If a participant becomes genuinely upset, tearful, agitated, or uncomfortable during any reflective prompt, stop recording immediately, switch to warm supportive conversation, notify designated care staff if needed, and ask later (without pressure) whether they wish to delete the clip.

---

## 2. Quiet Recording Environment & Acoustic Documentation

1. **Room Selection:** Use a private, familiar indoor room (resident's room or quiet lounge with door closed) so no unconsented third-party residents, visitors, or staff voices enter the recording.
2. **Noise Minimization (Without Artificial Studio Sterility):**
   - Pause television/radio playback and close windows facing heavy street traffic.
   - Turn off direct pedestal fans blowing across the microphone capsule (gentle room ambience is acceptable; direct wind/air-blast rumble is not).
3. **Mandatory 3-Second Room-Tone Check:** Record a `3-second` quiet room-floor baseline at the start of every session and log:
   - Ambient room category: `quiet (< 40 dBA)`, `normal indoor (40–52 dBA)`, or `noisy (> 52 dBA — pause/relocate if > 55 dBA)`.
   - Brief non-identifying room acoustic note (e.g., `small_bedroom_curtained`, `tiled_lounge_reverberant`).

---

## 3. Microphone Positioning & Original-Audio Capture (V3.6.1 Safeguards)

1. **Preserve Original Audio as Primary Reference:**
   - Capture uncompressed **16-bit signed PCM mono RIFF WAV** (`48,000 Hz` or `16,000 Hz` native; linear-phase polyphase downsampling to `16,000 Hz` only when needed).
   - **No destructive post-hoc DSP:** Do **not** apply per-clip fixed-RMS gain matching or causal high-pass filtering to primary reference files (V3.6.1 proved both degrade M3 clean performance and distort loudness/crest/jitter cues).
   - Set hardware/OS microphone input gain **once** at a calibrated fixed level per device and log `hardware_gain_setting` and `browser_agc_enabled = false` for the primary reference channel (`Channel A`).
2. **Paired Distance Positioning:**
   - **Channel A — Primary Reference Near-Field (`0.40–0.60 m`):** Positioned slightly off-axis (`15–30°`) below chin level on a stable stand/tabletop (never handheld by the participant, avoiding handling rustle and breath plosives).
   - **Channel B — Realistic Care-Home Far-Field (`1.20–1.80 m`, optional parallel capture):** Secondary tablet/laptop positioned at typical bedside/table distance so natural room attenuation can be benchmarked separately without altering Channel A.

---

## 4. Natural Sinhala Speech Elicitation (No Forced Acting, No Leading Questions)

1. **Prohibited Practices:**
   - **NO forced emotional acting:** Never instruct an older adult to *"shout angrily"*, *"pretend to cry"*, *"act terrified"*, or *"force a fake laugh"*. Acted theatrical speech creates unnatural prosody, risks physical/emotional discomfort, and fails to reflect real care-home communication.
   - **NO leading questions:** Never ask biasing questions such as *"ඔයාට අද හරිම දුකයි නේද?"* (*"You feel very sad today, don't you?"*) or *"මේක ගැන තරහක් එනවද?"* (*"Does this make you angry?"*).
   - **NO PII-eliciting prompts:** Never ask for full names, family members' full names, addresses, NIC numbers, or specific medical diagnoses.
2. **Approved Open-Ended Natural Sinhala Conversational Prompts:**
   - **Neutral Everyday Baseline:** *"අද උදේ ඉඳන් කාලගුණය කොහොමද? උදේ තේ බීලා මොනවද කළේ?"* (*"How has the weather been since morning? What did you do after morning tea?"*)
   - **Pleasant / Warm Everyday Topics:** *"ඔබ ආසම පරණ ගීතයක් හෝ කෑමක් ගැන පොඩ්ඩක් කියන්න පුළුවන්ද?"* (*"Could you tell me a little about an old song or meal you enjoy?"*)
   - **Open Reflective Check-In (Non-Leading):** *"මේ දවස්වල ඔබට දවස ගෙවෙන්නේ කොහොමද? මොනවා හරි හිතට දැනෙන දෙයක් තියෙනවද?"* (*"How have your days been going lately? Is there anything on your mind you'd like to share?"*)
   - **Everyday Routine / Practical Frustrations (Non-Leading):** *"මේ දවස්වල දිනපතා වැඩකටයුතු වලදී අමාරු හෝ කරදරයක් වෙන දේවල් තියෙනවද?"* (*"Are there any parts of your daily routine lately that feel difficult or inconvenient?"*)
3. **Optional Post-Block Self-Report (Layer 2 — Stored Separately):** After completing a conversational block, gently ask once in open phrasing: *"දැන් කතා කරපු වෙලාවේ ඔබට හිතට මොන වගේ හැඟීමක්ද දැනුණේ?"* (*"How were you feeling inside while we were talking just now?"*), logging Layer 2 strictly separately from blinded Layer 1 audio raters.

---

## 5. Regional Dialect & Vocal Covariate Documentation (Zero PII)

Record strictly de-identified linguistic and vocal-aging metadata per speaker at intake:
- **Sinhala Dialect Region:** `western`, `central`, `southern`, `north_central`, `north_western`, `sabaragamuwa`, `uva`, or `other`, plus whether natural Sinhala–English code-switching (`si-LK-bilingual`) occurred.
- **Non-PII Vocal Covariates:** `age_band` (`60-74`, `75-84`, `85+`), `sex`, `presbyphonia_reported` (habitually soft/breathy aging voice), `benign_vocal_tremor_reported`, `uses_hearing_aid`, and `dentures_worn`.

---

## 6. Recording Quality Control (QC) Checks

Perform immediate automated + single-listen privacy QC before archiving each segmented utterance (`2.5–8.0 s`):

| QC Check | Pass Criterion | Action on Failure |
| :--- | :--- | :--- |
| **Audio Format & Integrity** | Valid 16-bit mono PCM RIFF WAV (`16 kHz` or `48 kHz`), non-zero waveform, finite samples | Reject & verify capture device settings |
| **Clipping Check** | `< 5` consecutive frames with `|sample| >= 0.995` | Reject & adjust mic distance/fixed gain slightly |
| **Signal Audibility / SNR** | Clear speech audible above room floor (`>= 1.0 s` active speech; ambient noise logged) | Flag low-SNR clips explicitly; do **not** apply hidden gain boost |
| **Third-Party Voice Contamination** | Zero overlapping unconsented voices (caregivers, visitors, other residents) | **Delete immediately** |
| **Spoken PII Check** | Single bilingual RA pass confirms zero spoken names, locations, NIC, or medical records | Trim PII segment cleanly or **delete entire clip** |
| **Duplicate Prevention** | Compute `audio_sha256` & `waveform_perceptual_hash` immediately upon intake | Block duplicate archival |
