package com.carevora.service;

import com.carevora.dto.ApiResponse;
import com.carevora.entity.*;
import com.carevora.exception.BadRequestException;
import com.carevora.exception.ResourceNotFoundException;
import com.carevora.repository.*;
import com.carevora.security.ResidentAccessControlService;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.util.*;

/**
 * Clinician External Reference Validation (UCLA-3 / GDS-15) &
 * Pseudonymized Research Longitudinal Export Service (carevora_real_longitudinal_v1).
 *
 * Logging rule: Logs numeric IDs only (never PII or clinical notes).
 */
@Service
@RequiredArgsConstructor
@Slf4j
public class ClinicalValidationAndResearchService {

    private final ResidentRepository residentRepository;
    private final AssessmentRepository assessmentRepository;
    private final SocialAuditRepository socialAuditRepository;
    private final ClinicianReferenceAssessmentRepository clinicianReferenceRepository;
    private final ResidentAccessControlService accessControlService;
    private final ConsentAndErasureService consentAndErasureService;
    private final ObjectMapper objectMapper;

    @Transactional
    public ApiResponse<Map<String, Object>> recordClinicalReference(
            Long residentId,
            Integer ucla3Score,
            Integer gds15Score,
            Long linkedAssessmentId,
            String clinicalNotes,
            String assessedAtUtcStr
    ) {
        User actor = accessControlService.assertCanAccessResident(residentId);
        consentAndErasureService.assertActiveConsent(residentId, "QUESTIONNAIRE");

        if (ucla3Score == null && gds15Score == null) {
            throw new BadRequestException("At least one external scale score (ucla3Score or gds15Score) is required.");
        }
        if (ucla3Score != null && (ucla3Score < 3 || ucla3Score > 9)) {
            throw new BadRequestException("UCLA-3 score must be between 3 and 9.");
        }
        if (gds15Score != null && (gds15Score < 0 || gds15Score > 15)) {
            throw new BadRequestException("GDS-15 score must be between 0 and 15.");
        }

        Resident resident = residentRepository.findById(residentId)
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found with id: " + residentId));

        Assessment linkedAssessment = null;
        if (linkedAssessmentId != null) {
            linkedAssessment = assessmentRepository.findById(linkedAssessmentId)
                    .filter(a -> a.getResident() != null && residentId.equals(a.getResident().getId()))
                    .orElseThrow(() -> new BadRequestException("Linked assessment does not belong to residentId=" + residentId));
        }

        Instant assessedAt = Instant.now();
        if (assessedAtUtcStr != null && !assessedAtUtcStr.isBlank()) {
            try {
                assessedAt = Instant.parse(assessedAtUtcStr.trim());
            } catch (Exception ex) {
                throw new BadRequestException("assessedAtUtc must be a valid ISO-8601 UTC timestamp.");
            }
        }

        String scaleType = (ucla3Score != null && gds15Score != null)
                ? "BOTH"
                : (ucla3Score != null ? "UCLA_3" : "GDS_15");
        String severityLabel = buildClinicalSeverityLabel(ucla3Score, gds15Score);

        ClinicianReferenceAssessment saved = clinicianReferenceRepository.save(
                ClinicianReferenceAssessment.builder()
                        .resident(resident)
                        .linkedAssessment(linkedAssessment)
                        .recordedByUserId(actor.getId())
                        .recordedByName(actor.getFullName())
                        .recordedByRole(actor.getRole() != null ? actor.getRole().name() : "CLINICIAN")
                        .scaleType(scaleType)
                        .ucla3Score(ucla3Score)
                        .gds15Score(gds15Score)
                        .clinicalSeverityLabel(severityLabel)
                        .clinicalNotes(clinicalNotes != null ? clinicalNotes.trim() : null)
                        .assessedAtUtc(assessedAt)
                        .build()
        );

        log.info("Recorded clinical reference {} for residentId={} by userId={}", scaleType, residentId, actor.getId());
        return ApiResponse.ok(toDto(saved), "Clinical validation reference score recorded");
    }

    @Transactional(readOnly = true)
    public ApiResponse<List<Map<String, Object>>> getClinicalReferences(Long residentId) {
        accessControlService.assertCanAccessResident(residentId);
        List<Map<String, Object>> items = clinicianReferenceRepository
                .findByResidentIdOrderByAssessedAtUtcDesc(residentId)
                .stream()
                .map(this::toDto)
                .toList();
        return ApiResponse.ok(items, "Retrieved " + items.size() + " clinician reference record(s)");
    }

    /**
     * Generates a strictly pseudonymized longitudinal dataset matching carevora_real_longitudinal_v1.
     * Enforces RESEARCH_EXPORT active opt-in consent and strips direct PII (name, DOB, room, notes).
     */
    @Transactional
    public ApiResponse<Map<String, Object>> exportDeidentifiedDataset(Long residentId) {
        accessControlService.assertCanAccessResident(residentId);
        consentAndErasureService.assertActiveConsent(residentId, "RESEARCH_EXPORT");

        Resident resident = residentRepository.findById(residentId)
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found with id: " + residentId));

        if (resident.getResearchSubjectId() == null || resident.getResearchSubjectId().isBlank()) {
            resident.setResearchSubjectId("SUBJ-" + UUID.randomUUID().toString().replace("-", "").substring(0, 12).toUpperCase());
            resident = residentRepository.save(resident);
        }

        List<Assessment> assessmentsDesc = assessmentRepository.findByResidentIdOrderByCreatedAtDesc(residentId);
        List<Assessment> assessmentsAsc = new ArrayList<>(assessmentsDesc);
        Collections.reverse(assessmentsAsc);

        List<SocialAudit> auditsDesc = socialAuditRepository.findByResidentIdOrderByAuditDateDesc(residentId);
        List<SocialAudit> auditsAsc = new ArrayList<>(auditsDesc);
        Collections.reverse(auditsAsc);

        List<ClinicianReferenceAssessment> refs = clinicianReferenceRepository
                .findByResidentIdOrderByAssessedAtUtcDesc(residentId);

        String ageBand = deriveAgeBand(resident);
        String siteId = resident.getElderHome() != null && resident.getElderHome().getId() != null
                ? "SITE-" + resident.getElderHome().getId()
                : "SITE-UNKNOWN";

        List<Map<String, Object>> rows = new ArrayList<>();
        for (int i = 0; i < assessmentsAsc.size(); i++) {
            Assessment a = assessmentsAsc.get(i);
            Instant tsUtc = resolveAssessmentInstant(a);
            LocalDateTime localTs = a.getCreatedAt() != null
                    ? a.getCreatedAt()
                    : LocalDateTime.ofInstant(tsUtc, ZoneOffset.UTC);

            SocialAudit causalAudit = findCausalAudit(auditsAsc, localTs);
            ClinicianReferenceAssessment pairedRef = findNearestClinicalReference(refs, a.getId(), tsUtc);

            Double lagDays = a.getSocialAuditLagDays();
            if (lagDays == null && causalAudit != null && causalAudit.getAuditDate() != null) {
                long hours = Math.max(0L, Duration.between(causalAudit.getAuditDate(), localTs).toHours());
                lagDays = Math.round((hours / 24.0) * 100.0) / 100.0;
            }

            Double familyContacts = null;
            Double participationRatio = null;
            Double hoursAlone = null;
            if (causalAudit != null) {
                if (!Boolean.TRUE.equals(causalAudit.getExternalContactUnknown())) {
                    int visits = causalAudit.getFamilyInPersonVisits() != null ? causalAudit.getFamilyInPersonVisits() : 0;
                    int calls = causalAudit.getFamilyPhoneVideoContacts() != null ? causalAudit.getFamilyPhoneVideoContacts() : 0;
                    familyContacts = (double) (visits + calls);
                }
                if (causalAudit.getActivitiesAvailable() != null && causalAudit.getActivitiesAvailable() > 0 && causalAudit.getActivitiesAttended() != null) {
                    participationRatio = Math.round(Math.min(1.0, (double) causalAudit.getActivitiesAttended() / causalAudit.getActivitiesAvailable()) * 1000.0) / 1000.0;
                }
                hoursAlone = causalAudit.getEstimatedHoursAlonePerDay();
            }

            List<Integer> qAnswers = Collections.emptyList();
            if (a.getAnswers() != null && !a.getAnswers().isEmpty()) {
                qAnswers = a.getAnswers().stream()
                        .sorted(Comparator.comparingInt(ans -> parseQuestionOrder(ans.getQuestionId())))
                        .map(AssessmentAnswer::getSelectedIndex)
                        .toList();
            }

            Map<String, Double> facialProbs = parseProbabilities(a.getFacialProbabilitiesJson());
            Double fusedWellness = a.getOverallScore();
            Double fusedRisk = fusedWellness != null ? Math.round(Math.max(0.0, Math.min(100.0, 100.0 - fusedWellness)) * 10.0) / 10.0 : null;

            Map<String, Object> row = new LinkedHashMap<>();
            row.put("research_subject_id", resident.getResearchSubjectId());
            row.put("site_id", siteId);
            row.put("session_id", "ASSESS-" + a.getId());
            row.put("assessment_timestamp_utc", tsUtc.toString());
            row.put("visit_index", i + 1);
            row.put("age_band", ageBand);
            row.put("questionnaire_version", a.getQuestionnaireVersion() != null ? a.getQuestionnaireVersion() : "UCLA-CAREVORA-Q10-V1");
            row.put("language_code", a.getLanguageCode() != null ? a.getLanguageCode() : "en");
            row.put("q_answers_10", qAnswers);
            row.put("questionnaire_score_0_100", a.getEmotionalScore());
            row.put("social_score_0_100", a.getSocialScore() != null ? a.getSocialScore() : (causalAudit != null ? causalAudit.getSocialScore() : null));
            row.put("social_audit_lag_days", lagDays);
            row.put("family_contacts_per_week", familyContacts);
            row.put("activity_participation_ratio", participationRatio);
            row.put("estimated_hours_alone_per_day", hoursAlone);
            row.put("facial_affect_score_0_100", a.getFacialScore());
            row.put("facial_probs_5", facialProbs);
            row.put("facial_confidence", a.getFacialConfidence());
            row.put("facial_missing_reason", resolveFacialMissingReason(a));
            row.put("vocal_wellness_score_0_100", a.getVocalScore());
            row.put("speech_rate_words_per_sec", a.getSpeechRateWordsPerSec());
            row.put("response_latency_sec", a.getResponseLatencySec());
            row.put("vocal_missing_reason", resolveVocalMissingReason(a));
            row.put("fused_wellness_score_0_100", fusedWellness);
            row.put("fused_risk_score_0_100", fusedRisk);
            row.put("ucla3_reference_score", pairedRef != null ? pairedRef.getUcla3Score() : null);
            row.put("gds15_reference_score", pairedRef != null ? pairedRef.getGds15Score() : null);
            row.put("consent_verified", true);
            rows.add(row);
        }

        String csv = buildCsv(rows);
        Map<String, Object> payload = new LinkedHashMap<>();
        payload.put("schemaVersion", "carevora_real_longitudinal_v1");
        payload.put("researchSubjectId", resident.getResearchSubjectId());
        payload.put("rowCount", rows.size());
        payload.put("piiStripped", true);
        payload.put("consentVerified", true);
        payload.put("rows", rows);
        payload.put("csv", csv);

        log.info("Exported de-identified dataset (schema=carevora_real_longitudinal_v1, rows={}) for residentId={}",
                rows.size(), residentId);
        return ApiResponse.ok(payload, "Exported pseudonymized research dataset");
    }

    private String resolveFacialMissingReason(Assessment a) {
        if (a.getFacialScore() != null) return "NONE";
        if (a.getFacialMissingReason() != null && !a.getFacialMissingReason().isBlank()) return a.getFacialMissingReason();
        return Boolean.TRUE.equals(a.getFacialCheckIncluded()) ? "LOW_CONFIDENCE" : "NOT_INCLUDED";
    }

    private String resolveVocalMissingReason(Assessment a) {
        if (a.getVocalScore() != null) return "NONE";
        if (a.getVocalMissingReason() != null && !a.getVocalMissingReason().isBlank()) return a.getVocalMissingReason();
        return Boolean.TRUE.equals(a.getVoiceCheckIncluded()) ? "LOW_SNR" : "NOT_INCLUDED";
    }

    private Map<String, Double> parseProbabilities(String json) {
        if (json == null || json.isBlank()) return null;
        try {
            return objectMapper.readValue(json, new TypeReference<>() {});
        } catch (Exception ignored) {
            return null;
        }
    }

    private int parseQuestionOrder(String qId) {
        if (qId == null) return 999;
        try {
            return Integer.parseInt(qId.replaceAll("[^0-9]", ""));
        } catch (Exception ignored) {
            return 999;
        }
    }

    private Instant resolveAssessmentInstant(Assessment a) {
        if (a.getAssessedAtUtc() != null) return a.getAssessedAtUtc();
        if (a.getCreatedAt() != null) return a.getCreatedAt().toInstant(ZoneOffset.UTC);
        return Instant.now();
    }

    private SocialAudit findCausalAudit(List<SocialAudit> auditsAsc, LocalDateTime target) {
        SocialAudit matched = null;
        for (SocialAudit audit : auditsAsc) {
            if (audit.getAuditDate() != null && !audit.getAuditDate().isAfter(target)) {
                matched = audit;
            }
        }
        return matched;
    }

    private ClinicianReferenceAssessment findNearestClinicalReference(
            List<ClinicianReferenceAssessment> refs,
            Long assessmentId,
            Instant assessmentInstant
    ) {
        for (ClinicianReferenceAssessment ref : refs) {
            if (ref.getLinkedAssessment() != null && Objects.equals(ref.getLinkedAssessment().getId(), assessmentId)) {
                return ref;
            }
        }
        ClinicianReferenceAssessment nearest = null;
        long bestHours = Long.MAX_VALUE;
        for (ClinicianReferenceAssessment ref : refs) {
            if (ref.getAssessedAtUtc() == null) continue;
            long diffHours = Math.abs(Duration.between(ref.getAssessedAtUtc(), assessmentInstant).toHours());
            if (diffHours <= 24L * 7L && diffHours < bestHours) {
                bestHours = diffHours;
                nearest = ref;
            }
        }
        return nearest;
    }

    private String deriveAgeBand(Resident resident) {
        Integer age = resident.getAge();
        if (age == null && resident.getDateOfBirth() != null) {
            age = LocalDate.now().getYear() - resident.getDateOfBirth().getYear();
        }
        if (age == null || age < 0) return "UNKNOWN";
        if (age < 60) return "<60";
        if (age < 70) return "60-69";
        if (age < 80) return "70-79";
        if (age < 90) return "80-89";
        return "90+";
    }

    private String buildClinicalSeverityLabel(Integer ucla3, Integer gds15) {
        List<String> parts = new ArrayList<>();
        if (ucla3 != null) {
            parts.add("UCLA-3=" + ucla3 + "/9 (" + (ucla3 >= 6 ? "Elevated Loneliness" : "Low Loneliness") + ")");
        }
        if (gds15 != null) {
            String band = gds15 >= 12 ? "Severe" : (gds15 >= 9 ? "Moderate" : (gds15 >= 5 ? "Mild" : "Normal"));
            parts.add("GDS-15=" + gds15 + "/15 (" + band + ")");
        }
        return String.join(" | ", parts);
    }

    private Map<String, Object> toDto(ClinicianReferenceAssessment r) {
        Map<String, Object> dto = new LinkedHashMap<>();
        dto.put("id", r.getId());
        dto.put("residentId", r.getResident() != null ? r.getResident().getId() : null);
        dto.put("linkedAssessmentId", r.getLinkedAssessment() != null ? r.getLinkedAssessment().getId() : null);
        dto.put("recordedByUserId", r.getRecordedByUserId());
        dto.put("recordedByName", r.getRecordedByName());
        dto.put("recordedByRole", r.getRecordedByRole());
        dto.put("scaleType", r.getScaleType());
        dto.put("ucla3Score", r.getUcla3Score());
        dto.put("gds15Score", r.getGds15Score());
        dto.put("clinicalSeverityLabel", r.getClinicalSeverityLabel());
        dto.put("clinicalNotes", r.getClinicalNotes());
        dto.put("assessedAtUtc", r.getAssessedAtUtc() != null ? r.getAssessedAtUtc().toString() : null);
        return dto;
    }

    private String buildCsv(List<Map<String, Object>> rows) {
        List<String> cols = List.of(
                "research_subject_id", "site_id", "session_id", "assessment_timestamp_utc", "visit_index",
                "age_band", "questionnaire_version", "language_code", "questionnaire_score_0_100",
                "social_score_0_100", "social_audit_lag_days", "family_contacts_per_week",
                "activity_participation_ratio", "estimated_hours_alone_per_day",
                "facial_affect_score_0_100", "facial_confidence", "facial_missing_reason",
                "vocal_wellness_score_0_100", "speech_rate_words_per_sec", "response_latency_sec", "vocal_missing_reason",
                "fused_wellness_score_0_100", "fused_risk_score_0_100",
                "ucla3_reference_score", "gds15_reference_score", "consent_verified"
        );
        StringBuilder sb = new StringBuilder();
        sb.append(String.join(",", cols)).append("\n");
        for (Map<String, Object> row : rows) {
            for (int c = 0; c < cols.size(); c++) {
                if (c > 0) sb.append(",");
                Object val = row.get(cols.get(c));
                sb.append(csvCell(val));
            }
            sb.append("\n");
        }
        return sb.toString();
    }

    private String csvCell(Object val) {
        if (val == null) return "";
        String s = String.valueOf(val);
        if (s.contains(",") || s.contains("\"") || s.contains("\n")) {
            return "\"" + s.replace("\"", "\"\"") + "\"";
        }
        return s;
    }
}
