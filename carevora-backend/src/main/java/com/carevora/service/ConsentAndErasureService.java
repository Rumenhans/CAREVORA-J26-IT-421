package com.carevora.service;

import com.carevora.dto.ApiResponse;
import com.carevora.entity.Assessment;
import com.carevora.entity.Resident;
import com.carevora.entity.ResidentConsent;
import com.carevora.entity.SocialAudit;
import com.carevora.entity.User;
import com.carevora.exception.BadRequestException;
import com.carevora.exception.ResourceNotFoundException;
import com.carevora.repository.*;
import com.carevora.security.ResidentAccessControlService;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;

/**
 * Strict Opt-In Consent Enforcement & Right-to-Erasure Data Governance Service (Phase 4B/4D).
 * Strictly logs numeric IDs only (never logs resident PII, guardian names, or notes).
 */
@Service
@RequiredArgsConstructor
@Slf4j
public class ConsentAndErasureService {

    private static final Set<String> VALID_SCOPES = Set.of(
            "ALL", "QUESTIONNAIRE", "FACIAL", "VOCAL", "SOCIAL_AUDIT", "RESEARCH_EXPORT"
    );
    private static final Set<String> VALID_AUTH_TYPES = Set.of(
            "RESIDENT", "LEGAL_GUARDIAN", "POWER_OF_ATTORNEY"
    );

    private final ResidentConsentRepository consentRepository;
    private final ResidentRepository residentRepository;
    private final AssessmentRepository assessmentRepository;
    private final SocialAuditRepository socialAuditRepository;
    private final UserRepository userRepository;
    private final ResidentAccessControlService accessControlService;

    private CognitiveAssessmentRepository cognitiveAssessmentRepository;
    private CognitiveAssessmentSessionRepository cognitiveAssessmentSessionRepository;
    private MetabolicAssessmentRepository metabolicAssessmentRepository;
    private AlertRepository alertRepository;
    private MemoryGameSessionRepository memoryGameSessionRepository;
    private DoctorAssignmentRepository doctorAssignmentRepository;
    private RecommendationRepository recommendationRepository;
    private ClinicianReferenceAssessmentRepository clinicianReferenceAssessmentRepository;

    @Autowired(required = false)
    public void setCognitiveAssessmentRepository(CognitiveAssessmentRepository repo) {
        this.cognitiveAssessmentRepository = repo;
    }

    @Autowired(required = false)
    public void setCognitiveAssessmentSessionRepository(CognitiveAssessmentSessionRepository repo) {
        this.cognitiveAssessmentSessionRepository = repo;
    }

    @Autowired(required = false)
    public void setMetabolicAssessmentRepository(MetabolicAssessmentRepository repo) {
        this.metabolicAssessmentRepository = repo;
    }

    @Autowired(required = false)
    public void setAlertRepository(AlertRepository repo) {
        this.alertRepository = repo;
    }

    @Autowired(required = false)
    public void setMemoryGameSessionRepository(MemoryGameSessionRepository repo) {
        this.memoryGameSessionRepository = repo;
    }

    @Autowired(required = false)
    public void setDoctorAssignmentRepository(DoctorAssignmentRepository repo) {
        this.doctorAssignmentRepository = repo;
    }

    @Autowired(required = false)
    public void setRecommendationRepository(RecommendationRepository repo) {
        this.recommendationRepository = repo;
    }

    @Autowired(required = false)
    public void setClinicianReferenceAssessmentRepository(ClinicianReferenceAssessmentRepository repo) {
        this.clinicianReferenceAssessmentRepository = repo;
    }

    @Transactional
    public ApiResponse<Map<String, Object>> recordConsent(
            Long residentId,
            String consentVersion,
            String modalityScope,
            String authorizedBy,
            String guardianName,
            String ercProtocolId
    ) {
        return recordConsent(residentId, consentVersion, modalityScope, authorizedBy, guardianName, ercProtocolId, null);
    }

    @Transactional
    public ApiResponse<Map<String, Object>> recordConsent(
            Long residentId,
            String consentVersion,
            String modalityScope,
            String authorizedBy,
            String guardianName,
            String ercProtocolId,
            String expiresAtUtc
    ) {
        User actor = accessControlService.assertCanAccessResident(residentId);
        Resident resident = residentRepository.findById(residentId)
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found with id: " + residentId));

        if (consentVersion == null || consentVersion.isBlank()) {
            throw new BadRequestException("consentVersion is required");
        }
        String scope = modalityScope != null ? modalityScope.trim().toUpperCase() : "";
        if (!VALID_SCOPES.contains(scope)) {
            throw new BadRequestException("Invalid modalityScope. Allowed: " + VALID_SCOPES);
        }
        String authType = authorizedBy != null ? authorizedBy.trim().toUpperCase() : "";
        if (!VALID_AUTH_TYPES.contains(authType)) {
            throw new BadRequestException("Invalid authorizedBy. Allowed: " + VALID_AUTH_TYPES);
        }
        if (("LEGAL_GUARDIAN".equals(authType) || "POWER_OF_ATTORNEY".equals(authType))
                && (guardianName == null || guardianName.isBlank())) {
            throw new BadRequestException("guardianName is required when authorizedBy is " + authType);
        }

        Instant expiresAt = null;
        if (expiresAtUtc != null && !expiresAtUtc.isBlank()) {
            try {
                expiresAt = Instant.parse(expiresAtUtc.trim());
            } catch (Exception ex) {
                throw new BadRequestException("Invalid expiresAtUtc ISO-8601 timestamp: " + expiresAtUtc);
            }
        }

        ResidentConsent saved = consentRepository.save(ResidentConsent.builder()
                .resident(resident)
                .consentVersion(consentVersion.trim())
                .modalityScope(scope)
                .authorizedBy(authType)
                .guardianName(guardianName != null && !guardianName.isBlank() ? guardianName.trim() : null)
                .recordedByUserId(actor.getId())
                .status("GRANTED")
                .grantedAt(Instant.now())
                .expiresAt(expiresAt)
                .ercProtocolId(ercProtocolId != null && !ercProtocolId.isBlank() ? ercProtocolId.trim() : null)
                .build());

        log.info("Recorded consent id={} for residentId={} scope={} version={} by userId={}",
                saved.getId(), residentId, scope, saved.getConsentVersion(), actor.getId());

        return ApiResponse.ok(toConsentDto(saved), "Resident consent recorded");
    }

    @Transactional
    public ApiResponse<Map<String, Object>> withdrawConsent(Long residentId, Long consentId, String reason) {
        User actor = accessControlService.assertCanAccessResident(residentId);
        ResidentConsent consent = consentRepository.findById(consentId)
                .orElseThrow(() -> new ResourceNotFoundException("Consent record not found with id: " + consentId));

        if (!consent.getResident().getId().equals(residentId)) {
            throw new BadRequestException("Consent record does not belong to residentId=" + residentId);
        }
        if ("WITHDRAWN".equals(consent.getStatus())) {
            throw new BadRequestException("Consent record is already withdrawn");
        }

        consent.setStatus("WITHDRAWN");
        consent.setWithdrawnAt(Instant.now());
        consent.setWithdrawalReason(reason != null && !reason.isBlank() ? reason.trim() : "Withdrawn upon request");
        ResidentConsent saved = consentRepository.save(consent);

        log.info("Withdrew consent id={} for residentId={} by userId={}",
                saved.getId(), residentId, actor.getId());

        return ApiResponse.ok(toConsentDto(saved), "Resident consent withdrawn");
    }

    @Transactional(readOnly = true)
    public ApiResponse<List<Map<String, Object>>> getConsentHistory(Long residentId) {
        accessControlService.assertCanAccessResident(residentId);
        List<Map<String, Object>> history = consentRepository.findByResidentIdOrderByGrantedAtDesc(residentId)
                .stream()
                .map(this::toConsentDto)
                .toList();
        return ApiResponse.ok(history, "Retrieved " + history.size() + " consent audit record(s)");
    }

    /**
     * Strict Opt-In Consent Enforcement (Phase 4D):
     * Requires a non-withdrawn, non-expired GRANTED consent covering `modalityScope` (or `ALL`).
     * Blocks collection when consent is MISSING, EXPIRED, or WITHDRAWN.
     */
    @Transactional(readOnly = true)
    public ResidentConsent assertActiveConsent(Long residentId, String modalityScope) {
        String scope = modalityScope != null ? modalityScope.trim().toUpperCase() : "ALL";
        List<ResidentConsent> history = consentRepository.findByResidentIdOrderByGrantedAtDesc(residentId);
        if (history.isEmpty()) {
            log.warn("Blocked data collection for residentId={} scope={}: NO_CONSENT_ON_FILE", residentId, scope);
            throw new AccessDeniedException(
                    "Strict opt-in consent required: no consent record found for residentId=" + residentId + ", scope=" + scope
            );
        }

        Instant now = Instant.now();

        // 1. Specific modality latest decision (takes precedence if present)
        Optional<ResidentConsent> specificLatest = history.stream()
                .filter(c -> scope.equalsIgnoreCase(c.getModalityScope()))
                .findFirst();

        // 2. Broad 'ALL' latest decision
        Optional<ResidentConsent> allLatest = history.stream()
                .filter(c -> "ALL".equalsIgnoreCase(c.getModalityScope()))
                .findFirst();

        if (specificLatest.isPresent()) {
            ResidentConsent c = specificLatest.get();
            if ("WITHDRAWN".equalsIgnoreCase(c.getStatus())) {
                log.warn("Blocked data collection for residentId={} scope={}: consent id={} WITHDRAWN",
                        residentId, scope, c.getId());
                throw new AccessDeniedException("Data collection blocked: consent for scope " + scope + " has been withdrawn.");
            }
            if (isExpired(c, now)) {
                log.warn("Blocked data collection for residentId={} scope={}: consent id={} EXPIRED",
                        residentId, scope, c.getId());
                throw new AccessDeniedException("Data collection blocked: consent for scope " + scope + " has expired.");
            }
            // Specific GRANTED is active unless a newer ALL consent was explicitly WITHDRAWN after it
            if (allLatest.isPresent()
                    && "WITHDRAWN".equalsIgnoreCase(allLatest.get().getStatus())
                    && !allLatest.get().getGrantedAt().isBefore(c.getGrantedAt())) {
                log.warn("Blocked data collection for residentId={} scope={}: blanket ALL consent withdrawn",
                        residentId, scope);
                throw new AccessDeniedException("Data collection blocked: blanket ALL consent has been withdrawn.");
            }
            return c;
        }

        // Fall back to 'ALL' scope when no modality-specific consent row exists
        if (allLatest.isPresent()) {
            ResidentConsent all = allLatest.get();
            if ("WITHDRAWN".equalsIgnoreCase(all.getStatus())) {
                log.warn("Blocked data collection for residentId={} scope={}: ALL consent id={} WITHDRAWN",
                        residentId, scope, all.getId());
                throw new AccessDeniedException("Data collection blocked: blanket ALL consent has been withdrawn.");
            }
            if (isExpired(all, now)) {
                log.warn("Blocked data collection for residentId={} scope={}: ALL consent id={} EXPIRED",
                        residentId, scope, all.getId());
                throw new AccessDeniedException("Data collection blocked: blanket ALL consent has expired.");
            }
            return all;
        }

        log.warn("Blocked data collection for residentId={} scope={}: MISSING_SCOPE_CONSENT", residentId, scope);
        throw new AccessDeniedException(
                "Strict opt-in consent required: no active consent covering scope " + scope + " for residentId=" + residentId
        );
    }

    /**
     * Backward-compatible delegate for callers checking withdrawal state.
     */
    @Transactional(readOnly = true)
    public void assertConsentNotWithdrawn(Long residentId, String modalityScope) {
        assertActiveConsent(residentId, modalityScope);
    }

    @Transactional(readOnly = true)
    public ApiResponse<Map<String, Object>> getConsentStatus(Long residentId, String modalityScope) {
        accessControlService.assertCanAccessResident(residentId);
        String scope = (modalityScope == null || modalityScope.isBlank()) ? "ALL" : modalityScope.trim().toUpperCase();
        Map<String, Object> statusMap = new LinkedHashMap<>();
        statusMap.put("residentId", residentId);
        statusMap.put("scope", scope);
        try {
            ResidentConsent active = assertActiveConsent(residentId, scope);
            statusMap.put("active", true);
            statusMap.put("state", "ACTIVE");
            statusMap.put("consentId", active.getId());
            statusMap.put("consentVersion", active.getConsentVersion());
            statusMap.put("authorizedBy", active.getAuthorizedBy());
            statusMap.put("expiresAtUtc", active.getExpiresAt() != null ? active.getExpiresAt().toString() : null);
        } catch (AccessDeniedException ex) {
            statusMap.put("active", false);
            String msg = ex.getMessage() != null ? ex.getMessage().toLowerCase() : "";
            statusMap.put("state", msg.contains("withdrawn") ? "WITHDRAWN" : (msg.contains("expired") ? "EXPIRED" : "MISSING"));
            statusMap.put("reason", ex.getMessage());
        }
        return ApiResponse.ok(statusMap, "Consent enforcement status evaluated");
    }

    /**
     * Executes ADMIN-authorized right-to-erasure across all persisted resident clinical/wellness
     * tables, biometric templates, derived resident scores, and active consents.
     */
    @Transactional
    public ApiResponse<Map<String, Object>> eraseResidentData(Long residentId, String erasureReason) {
        User admin = accessControlService.assertCanEraseResidentData(residentId);
        Resident resident = residentRepository.findById(residentId)
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found with id: " + residentId));

        int deletedRecommendations = 0;
        if (recommendationRepository != null) {
            var recs = recommendationRepository.findByResidentIdOrderByCreatedAtDesc(residentId);
            deletedRecommendations = recs.size();
            recommendationRepository.deleteAll(recs);
        }
        int deletedClinicianRefs = 0;
        if (clinicianReferenceAssessmentRepository != null) {
            var refs = clinicianReferenceAssessmentRepository.findByResidentIdOrderByAssessedAtUtcDesc(residentId);
            deletedClinicianRefs = refs.size();
            clinicianReferenceAssessmentRepository.deleteAll(refs);
        }

        List<Assessment> assessments = assessmentRepository.findByResidentIdOrderByCreatedAtDesc(residentId);
        int deletedAssessments = assessments.size();
        assessmentRepository.deleteAll(assessments);

        List<SocialAudit> audits = socialAuditRepository.findByResidentIdOrderByAuditDateDesc(residentId);
        int deletedSocialAudits = audits.size();
        socialAuditRepository.deleteAll(audits);

        int deletedCognitive = 0;
        if (cognitiveAssessmentRepository != null) {
            var cogs = cognitiveAssessmentRepository.findByResidentIdOrderByCreatedAtDesc(residentId);
            deletedCognitive = cogs.size();
            cognitiveAssessmentRepository.deleteAll(cogs);
        }
        int deletedCognitiveSessions = 0;
        if (cognitiveAssessmentSessionRepository != null) {
            var sess = cognitiveAssessmentSessionRepository.findByResidentIdOrderByCreatedAtDesc(residentId);
            deletedCognitiveSessions = sess.size();
            cognitiveAssessmentSessionRepository.deleteAll(sess);
        }
        int deletedMetabolic = 0;
        if (metabolicAssessmentRepository != null) {
            var mets = metabolicAssessmentRepository.findByResidentIdOrderByCreatedAtDesc(residentId);
            deletedMetabolic = mets.size();
            metabolicAssessmentRepository.deleteAll(mets);
        }
        int deletedAlerts = 0;
        if (alertRepository != null) {
            var alts = alertRepository.findByResidentIdOrderByCreatedAtDesc(residentId);
            deletedAlerts = alts.size();
            alertRepository.deleteAll(alts);
        }
        int deletedGameSessions = 0;
        if (memoryGameSessionRepository != null) {
            var gms = memoryGameSessionRepository.findByResidentIdOrderByCompletedAtDesc(residentId);
            deletedGameSessions = gms.size();
            memoryGameSessionRepository.deleteAll(gms);
        }
        if (doctorAssignmentRepository != null) {
            doctorAssignmentRepository.deleteByResidentId(residentId);
        }

        // Withdraw all active consents while preserving immutable withdrawal audit trail
        List<ResidentConsent> consents = consentRepository.findByResidentIdOrderByGrantedAtDesc(residentId);
        int withdrawnConsents = 0;
        Instant now = Instant.now();
        for (ResidentConsent c : consents) {
            if (!"WITHDRAWN".equals(c.getStatus())) {
                c.setStatus("WITHDRAWN");
                c.setWithdrawnAt(now);
                c.setWithdrawalReason("Revoked during ADMIN data erasure: "
                        + (erasureReason != null && !erasureReason.isBlank() ? erasureReason.trim() : "Right to erasure"));
                withdrawnConsents++;
            }
        }
        consentRepository.saveAll(consents);

        // Clear biometric face embedding & avatar from associated User account
        boolean biometricCleared = false;
        User residentUser = resident.getUser();
        if (residentUser != null) {
            if (residentUser.getFaceEmbedding() != null || residentUser.getAvatarUrl() != null) {
                biometricCleared = true;
            }
            residentUser.setFaceEmbedding(null);
            residentUser.setAvatarUrl(null);
            userRepository.save(residentUser);
        }

        // Reset derived resident wellness scores & pseudonymized research key
        resident.setEmotionalScore(null);
        resident.setSocialScore(null);
        resident.setCognitiveScore(null);
        resident.setResearchSubjectId(null);
        resident.setLastAssessmentDate(null);
        residentRepository.save(resident);

        log.info("Executed ADMIN data erasure for residentId={} by adminUserId={}: assessments={}, recommendations={}, clinicianRefs={}, socialAudits={}, cognitive={}, metabolic={}, alerts={}, games={}, consentsWithdrawn={}, biometricCleared={}",
                residentId, admin.getId(), deletedAssessments, deletedRecommendations, deletedClinicianRefs, deletedSocialAudits, deletedCognitive,
                deletedMetabolic, deletedAlerts, deletedGameSessions, withdrawnConsents, biometricCleared);

        Map<String, Object> receipt = new LinkedHashMap<>();
        receipt.put("residentId", residentId);
        receipt.put("erasedAtUtc", now.toString());
        receipt.put("executedByAdminUserId", admin.getId());
        receipt.put("assessmentsDeleted", deletedAssessments);
        receipt.put("recommendationsDeleted", deletedRecommendations);
        receipt.put("clinicianReferencesDeleted", deletedClinicianRefs);
        receipt.put("socialAuditsDeleted", deletedSocialAudits);
        receipt.put("cognitiveAssessmentsDeleted", deletedCognitive);
        receipt.put("cognitiveSessionsDeleted", deletedCognitiveSessions);
        receipt.put("metabolicAssessmentsDeleted", deletedMetabolic);
        receipt.put("alertsDeleted", deletedAlerts);
        receipt.put("memoryGameSessionsDeleted", deletedGameSessions);
        receipt.put("activeConsentsWithdrawn", withdrawnConsents);
        receipt.put("biometricTemplatesCleared", biometricCleared);
        receipt.put("cacheInvalidationRequired", true);
        receipt.put("retentionNote", "Withdrawn consent audit trail preserved per regulatory compliance.");

        return ApiResponse.ok(receipt, "Resident wellness, clinical, social, and biometric data erased");
    }

    private boolean isExpired(ResidentConsent c, Instant now) {
        return c.getExpiresAt() != null && c.getExpiresAt().isBefore(now);
    }

    private Map<String, Object> toConsentDto(ResidentConsent c) {
        Map<String, Object> dto = new LinkedHashMap<>();
        dto.put("id", c.getId());
        dto.put("residentId", c.getResident().getId());
        dto.put("consentVersion", c.getConsentVersion());
        dto.put("modalityScope", c.getModalityScope());
        dto.put("authorizedBy", c.getAuthorizedBy());
        dto.put("guardianName", c.getGuardianName());
        dto.put("recordedByUserId", c.getRecordedByUserId());
        dto.put("status", c.getStatus());
        dto.put("grantedAtUtc", c.getGrantedAt() != null ? c.getGrantedAt().toString() : null);
        dto.put("expiresAtUtc", c.getExpiresAt() != null ? c.getExpiresAt().toString() : null);
        dto.put("withdrawnAtUtc", c.getWithdrawnAt() != null ? c.getWithdrawnAt().toString() : null);
        dto.put("withdrawalReason", c.getWithdrawalReason());
        dto.put("ercProtocolId", c.getErcProtocolId());
        return dto;
    }
}
