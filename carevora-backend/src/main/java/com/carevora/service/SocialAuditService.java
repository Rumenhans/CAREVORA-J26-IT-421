package com.carevora.service;

import com.carevora.dto.ApiResponse;
import com.carevora.dto.socialaudit.ElderActivityRecordRequest;
import com.carevora.dto.socialaudit.ResidentAuditSummaryResponse;
import com.carevora.dto.socialaudit.ResidentDailyActivitiesResponse;
import com.carevora.dto.socialaudit.SocialAuditDashboardSummary;
import com.carevora.dto.socialaudit.SocialAuditRequest;
import com.carevora.dto.socialaudit.SocialAuditResponse;
import java.time.LocalDate;
import com.carevora.entity.Assessment;
import com.carevora.entity.Caregiver;
import com.carevora.entity.CognitiveAssessment;
import com.carevora.entity.CognitiveAssessmentSession;
import com.carevora.entity.ContributingFactor;
import com.carevora.entity.ElderDailyActivity;
import com.carevora.entity.MemoryGameSession;
import com.carevora.entity.Resident;
import com.carevora.entity.SocialAudit;
import com.carevora.entity.User;
import com.carevora.enums.ActivityParticipationLevel;
import com.carevora.enums.AloneTimeContext;
import com.carevora.enums.PeerInteractionLevel;
import com.carevora.enums.RiskLevel;
import com.carevora.enums.UserRole;
import com.carevora.enums.WellnessStatus;
import com.carevora.exception.BadRequestException;
import com.carevora.exception.ResourceNotFoundException;
import com.carevora.repository.AssessmentRepository;
import com.carevora.repository.CaregiverRepository;
import com.carevora.repository.CognitiveAssessmentRepository;
import com.carevora.repository.CognitiveAssessmentSessionRepository;
import com.carevora.repository.ContributingFactorRepository;
import com.carevora.repository.ElderDailyActivityRepository;
import com.carevora.repository.MemoryGameSessionRepository;
import com.carevora.repository.ResidentRepository;
import com.carevora.repository.SocialAuditRepository;
import com.carevora.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Slf4j
public class SocialAuditService {

    private final SocialAuditRepository socialAuditRepository;
    private final ResidentRepository residentRepository;
    private final UserRepository userRepository;
    private final CaregiverRepository caregiverRepository;
    private com.carevora.security.ResidentAccessControlService accessControlService;
    private AssessmentRepository assessmentRepository;
    private ContributingFactorRepository contributingFactorRepository;
    private ElderDailyActivityRepository elderDailyActivityRepository;
    private CognitiveAssessmentRepository cognitiveAssessmentRepository;
    private CognitiveAssessmentSessionRepository cognitiveAssessmentSessionRepository;
    private MemoryGameSessionRepository memoryGameSessionRepository;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    public void setAccessControlService(com.carevora.security.ResidentAccessControlService accessControlService) {
        this.accessControlService = accessControlService;
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    public void setAssessmentRepository(AssessmentRepository assessmentRepository) {
        this.assessmentRepository = assessmentRepository;
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    public void setContributingFactorRepository(ContributingFactorRepository contributingFactorRepository) {
        this.contributingFactorRepository = contributingFactorRepository;
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    public void setElderDailyActivityRepository(ElderDailyActivityRepository elderDailyActivityRepository) {
        this.elderDailyActivityRepository = elderDailyActivityRepository;
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    public void setCognitiveAssessmentRepository(CognitiveAssessmentRepository cognitiveAssessmentRepository) {
        this.cognitiveAssessmentRepository = cognitiveAssessmentRepository;
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    public void setCognitiveAssessmentSessionRepository(CognitiveAssessmentSessionRepository cognitiveAssessmentSessionRepository) {
        this.cognitiveAssessmentSessionRepository = cognitiveAssessmentSessionRepository;
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    public void setMemoryGameSessionRepository(MemoryGameSessionRepository memoryGameSessionRepository) {
        this.memoryGameSessionRepository = memoryGameSessionRepository;
    }

    @Transactional
    public ApiResponse<SocialAuditResponse> createSocialAudit(
            Long residentId,
            SocialAuditRequest request,
            String authenticatedEmail
    ) {
        Resident resident = residentRepository.findById(residentId)
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found with id: " + residentId));

        User caregiverUser = userRepository.findByEmail(authenticatedEmail)
                .orElseThrow(() -> new ResourceNotFoundException("Authenticated user not found with email: " + authenticatedEmail));

        // Enforce authorization: only CAREGIVER, DOCTOR, or ADMIN can conduct staff social audits
        if (caregiverUser.getRole() != UserRole.CAREGIVER &&
            caregiverUser.getRole() != UserRole.DOCTOR &&
            caregiverUser.getRole() != UserRole.ADMIN) {
            throw new AccessDeniedException("User role " + caregiverUser.getRole() + " is not authorized to submit caregiver social audits");
        }

        // Verify caregiver/doctor scope
        if (caregiverUser.getRole() == UserRole.CAREGIVER) {
            Optional<Caregiver> cgOpt = caregiverRepository.findByUserId(caregiverUser.getId());
            if (cgOpt.isPresent() && cgOpt.get().getElderHome() != null && resident.getElderHome() != null) {
                Long cgHomeId = cgOpt.get().getElderHome().getId();
                Long resHomeId = resident.getElderHome().getId();
                if (!cgHomeId.equals(resHomeId)) {
                    throw new AccessDeniedException("Caregiver is not authorized to audit residents of a different elder home");
                }
            }
        } else if (caregiverUser.getRole() == UserRole.DOCTOR && accessControlService != null) {
            accessControlService.assertUserCanAccessResident(caregiverUser, resident);
        }

        // Validate activity participation consistency
        if (request.getActivitiesAvailable() != null &&
            request.getActivitiesAttended() != null &&
            request.getActivitiesAttended() > request.getActivitiesAvailable()) {
            throw new BadRequestException("Activities attended (" + request.getActivitiesAttended() +
                    ") cannot exceed activities available (" + request.getActivitiesAvailable() + ")");
        }

        // Compute observational social score with transparent provenance
        ObservationalScoreResult scoreResult = computeObservationalScore(request);

        SocialAudit audit = SocialAudit.builder()
                .resident(resident)
                .caregiverUser(caregiverUser)
                .auditDate(LocalDateTime.now())
                .reportingPeriodDays(request.getReportingPeriodDays() != null ? request.getReportingPeriodDays() : 7)
                .familyInPersonVisits(Boolean.TRUE.equals(request.getExternalContactUnknown()) ? null : request.getFamilyInPersonVisits())
                .familyPhoneVideoContacts(Boolean.TRUE.equals(request.getExternalContactUnknown()) ? null : request.getFamilyPhoneVideoContacts())
                .externalContactUnknown(Boolean.TRUE.equals(request.getExternalContactUnknown()))
                .peerInteractionLevel(request.getPeerInteractionLevel())
                .activitiesAvailable(request.getActivitiesAvailable())
                .activitiesAttended(request.getActivitiesAttended())
                .activityParticipationLevel(request.getActivityParticipationLevel())
                .healthMobilityBarriers(Boolean.TRUE.equals(request.getHealthMobilityBarriers()))
                .estimatedHoursAlonePerDay(request.getEstimatedHoursAlonePerDay())
                .aloneTimeContext(request.getAloneTimeContext())
                .caregiverNotes(request.getCaregiverNotes())
                .socialScore(scoreResult.score)
                .scoreProvenance(scoreResult.provenance)
                .build();

        SocialAudit savedAudit = socialAuditRepository.save(audit);

        // Update Resident's current verified social score snapshot and latest pending assessment
        if (scoreResult.score != null) {
            resident.setSocialScore(scoreResult.score);
            recalculatePendingAssessmentWithSocialScore(resident, scoreResult.score);
            residentRepository.save(resident);
        }

        log.info("Successfully recorded caregiver social audit #{} for resident #{} by user #{} (score: {})",
                savedAudit.getId(), residentId, caregiverUser.getId(), scoreResult.score);

        return ApiResponse.ok(mapToResponse(savedAudit), "Caregiver social audit recorded successfully");
    }

    @Transactional(readOnly = true)
    public ApiResponse<List<SocialAuditResponse>> getAuditsByResident(Long residentId) {
        return getAuditsByResident(residentId, null);
    }

    @Transactional(readOnly = true)
    public ApiResponse<List<SocialAuditResponse>> getAuditsByResident(Long residentId, String authenticatedEmail) {
        if (!residentRepository.existsById(residentId)) {
            throw new ResourceNotFoundException("Resident not found with id: " + residentId);
        }
        enforceElderScoping(residentId, authenticatedEmail);

        List<SocialAudit> audits = socialAuditRepository.findByResidentIdOrderByAuditDateDesc(residentId);
        List<SocialAuditResponse> responses = audits.stream()
                .map(this::mapToResponse)
                .collect(Collectors.toList());
        return ApiResponse.ok(responses, "Retrieved " + responses.size() + " social audit records");
    }

    @Transactional(readOnly = true)
    public ApiResponse<SocialAuditResponse> getLatestAudit(Long residentId) {
        return getLatestAudit(residentId, null);
    }

    @Transactional(readOnly = true)
    public ApiResponse<SocialAuditResponse> getLatestAudit(Long residentId, String authenticatedEmail) {
        if (!residentRepository.existsById(residentId)) {
            throw new ResourceNotFoundException("Resident not found with id: " + residentId);
        }
        enforceElderScoping(residentId, authenticatedEmail);

        SocialAudit latest = socialAuditRepository.findFirstByResidentIdOrderByAuditDateDesc(residentId)
                .orElse(null);

        if (latest == null) {
            return ApiResponse.ok(null, "No caregiver social audit recorded for this resident");
        }
        return ApiResponse.ok(mapToResponse(latest), "Latest caregiver social audit retrieved");
    }

    @Transactional(readOnly = true)
    public ApiResponse<SocialAuditResponse> getAuditById(Long residentId, Long auditId) {
        SocialAudit audit = socialAuditRepository.findByIdAndResidentId(auditId, residentId)
                .orElseThrow(() -> new ResourceNotFoundException("Social audit #" + auditId + " not found for resident #" + residentId));
        return ApiResponse.ok(mapToResponse(audit), "Social audit retrieved successfully");
    }

    @Transactional(readOnly = true)
    public ApiResponse<SocialAuditDashboardSummary> getDashboardSummary(String authenticatedEmail) {
        Long elderHomeId = resolveScopedElderHomeId(authenticatedEmail);

        List<Resident> residents;
        if (elderHomeId != null) {
            residents = residentRepository.findByElderHomeId(elderHomeId);
        } else {
            residents = residentRepository.findAll();
        }

        int totalResidents = residents.size();
        int completedCount = (int) residents.stream().filter(r -> r.getSocialScore() != null).count();
        int awaitingCount = totalResidents - completedCount;

        LocalDateTime startOfToday = LocalDate.now().atStartOfDay();
        int todayCount;
        List<SocialAudit> recentRaw;

        if (elderHomeId != null) {
            todayCount = (int) socialAuditRepository.countByResidentElderHomeIdAndAuditDateAfter(elderHomeId, startOfToday);
            recentRaw = socialAuditRepository.findTop10ByResidentElderHomeIdOrderByAuditDateDesc(elderHomeId);
        } else {
            todayCount = (int) socialAuditRepository.countByAuditDateAfter(startOfToday);
            recentRaw = socialAuditRepository.findTop10ByOrderByAuditDateDesc();
        }

        List<SocialAuditResponse> recentResponses = recentRaw.stream()
                .map(this::mapToResponse)
                .collect(Collectors.toList());

        SocialAuditDashboardSummary summary = SocialAuditDashboardSummary.builder()
                .totalResidents(totalResidents)
                .residentsWithCompletedAudit(completedCount)
                .residentsAwaitingAudit(awaitingCount)
                .auditsCompletedToday(todayCount)
                .recentAudits(recentResponses)
                .build();

        return ApiResponse.ok(summary, "Caregiver social audit dashboard metrics retrieved");
    }

    @Transactional(readOnly = true)
    public ApiResponse<List<ResidentAuditSummaryResponse>> getResidentsAuditSummary(String search, String authenticatedEmail) {
        Long elderHomeId = resolveScopedElderHomeId(authenticatedEmail);

        List<Resident> residents;
        String query = search != null ? search.trim() : "";

        if (elderHomeId != null) {
            if (!query.isEmpty()) {
                residents = residentRepository.searchResidentsByElderHomeId(query, elderHomeId);
            } else {
                residents = residentRepository.findByElderHomeId(elderHomeId);
            }
        } else {
            if (!query.isEmpty()) {
                residents = residentRepository.searchResidents(query);
            } else {
                residents = residentRepository.findAll();
            }
        }

        List<ResidentAuditSummaryResponse> items = residents.stream().map(r -> {
            Optional<SocialAudit> latestOpt = socialAuditRepository.findFirstByResidentIdOrderByAuditDateDesc(r.getId());
            long count = socialAuditRepository.countByResidentId(r.getId());
            String resName = r.getUser() != null
                    ? (r.getUser().getFirstName() + " " + r.getUser().getLastName()).trim()
                    : "Resident #" + r.getId();

            return ResidentAuditSummaryResponse.builder()
                    .residentId(r.getId())
                    .name(resName)
                    .roomNumber(r.getRoomNumber())
                    .age(r.getAge())
                    .avatarUrl(r.getUser() != null ? r.getUser().getAvatarUrl() : null)
                    .elderHomeId(r.getElderHome() != null ? r.getElderHome().getId() : null)
                    .elderHomeName(r.getElderHome() != null ? r.getElderHome().getName() : null)
                    .hasCompletedAudit(r.getSocialScore() != null || latestOpt.isPresent())
                    .latestSocialScore(r.getSocialScore() != null ? r.getSocialScore() : latestOpt.map(SocialAudit::getSocialScore).orElse(null))
                    .latestAuditDate(latestOpt.map(SocialAudit::getAuditDate).orElse(null))
                    .latestPeerInteractionLevel(latestOpt.map(SocialAudit::getPeerInteractionLevel).orElse(null))
                    .auditCount(count)
                    .build();
        }).collect(Collectors.toList());

        return ApiResponse.ok(items, "Retrieved " + items.size() + " residents for social audit directory");
    }

    private void enforceElderScoping(Long residentId, String authenticatedEmail) {
        if (authenticatedEmail == null) return;
        userRepository.findByEmail(authenticatedEmail).ifPresent(user -> {
            if (user.getRole() == UserRole.ELDER) {
                Resident elderRes = residentRepository.findByUserId(user.getId()).orElse(null);
                if (elderRes == null || !elderRes.getId().equals(residentId)) {
                    throw new AccessDeniedException("Elders are only authorized to view their own social audit records.");
                }
            } else if (user.getRole() == UserRole.DOCTOR && accessControlService != null) {
                Resident target = residentRepository.findById(residentId).orElse(null);
                if (target != null) {
                    accessControlService.assertUserCanAccessResident(user, target);
                }
            }
        });
    }

    private Long resolveScopedElderHomeId(String authenticatedEmail) {
        if (authenticatedEmail == null) return null;
        User user = userRepository.findByEmail(authenticatedEmail).orElse(null);
        if (user == null) return null;

        if (user.getRole() == UserRole.CAREGIVER) {
            Caregiver cg = caregiverRepository.findByUserId(user.getId()).orElse(null);
            if (cg != null && cg.getElderHome() != null) {
                return cg.getElderHome().getId();
            }
        }
        if (user.getRole() == UserRole.DOCTOR && accessControlService != null) {
            java.util.Set<Long> homeIds = accessControlService.getDoctorAssignedHomeIds(user.getId());
            if (homeIds.size() == 1) {
                return homeIds.iterator().next();
            }
            return homeIds.isEmpty() ? -1L : homeIds.iterator().next();
        }
        return null;
    }

    // ------------------------------------------------------------------------
    // Observational 4-Domain Standardized Scoring Algorithm
    // ------------------------------------------------------------------------
    private ObservationalScoreResult computeObservationalScore(SocialAuditRequest req) {
        double weightedSum = 0.0;
        double totalWeight = 0.0;
        List<String> activeDomains = new ArrayList<>();

        // Domain 1: Family & External Contact (Weight: 0.30)
        if (!Boolean.TRUE.equals(req.getExternalContactUnknown()) &&
            (req.getFamilyInPersonVisits() != null || req.getFamilyPhoneVideoContacts() != null)) {
            int visits = req.getFamilyInPersonVisits() != null ? req.getFamilyInPersonVisits() : 0;
            int calls = req.getFamilyPhoneVideoContacts() != null ? req.getFamilyPhoneVideoContacts() : 0;
            int totalContacts = visits + calls;

            // 0 contacts = 25.0, 1 = 50.0, 2 = 70.0, 3 = 85.0, 4+ = 100.0
            double contactScore = Math.min(100.0, 25.0 + (totalContacts * 18.75));
            weightedSum += contactScore * 0.30;
            totalWeight += 0.30;
            activeDomains.add("ExternalContact(" + totalContacts + ")");
        }

        // Domain 2: Peer Interaction Frequency (Weight: 0.30)
        if (req.getPeerInteractionLevel() != null && req.getPeerInteractionLevel() != PeerInteractionLevel.UNKNOWN) {
            double peerScore;
            switch (req.getPeerInteractionLevel()) {
                case VERY_OFTEN:
                    peerScore = 100.0;
                    break;
                case OFTEN:
                    peerScore = 80.0;
                    break;
                case SOMETIMES:
                    peerScore = 55.0;
                    break;
                case RARELY:
                default:
                    peerScore = 20.0;
                    break;
            }
            weightedSum += peerScore * 0.30;
            totalWeight += 0.30;
            activeDomains.add("PeerInteraction(" + req.getPeerInteractionLevel().name() + ")");
        }

        // Domain 3: Group Activity Participation (Weight: 0.25)
        if (req.getActivityParticipationLevel() != null && req.getActivityParticipationLevel() != ActivityParticipationLevel.UNKNOWN) {
            double actScore;
            if (Boolean.TRUE.equals(req.getHealthMobilityBarriers())) {
                // Resident has physical/mobility/illness barriers: do not penalize inability to attend
                actScore = 75.0; // Neutral/exempt baseline
            } else if (req.getActivitiesAvailable() != null && req.getActivitiesAvailable() > 0 && req.getActivitiesAttended() != null) {
                actScore = Math.min(100.0, ((double) req.getActivitiesAttended() / req.getActivitiesAvailable()) * 100.0);
            } else {
                switch (req.getActivityParticipationLevel()) {
                    case ACTIVE_ENGAGEMENT:
                        actScore = 100.0;
                        break;
                    case PASSIVE_OBSERVER:
                        actScore = 70.0;
                        break;
                    case UNABLE_HEALTH_MOBILITY:
                        actScore = 75.0;
                        break;
                    case DECLINED_PREFERS_ALONE:
                    default:
                        actScore = 35.0;
                        break;
                }
            }
            weightedSum += actScore * 0.25;
            totalWeight += 0.25;
            activeDomains.add("Activities(" + req.getActivityParticipationLevel().name() + ")");
        }

        // Domain 4: Solitude Context (Weight: 0.15)
        if (req.getAloneTimeContext() != null && req.getAloneTimeContext() != AloneTimeContext.UNKNOWN) {
            double aloneScore;
            switch (req.getAloneTimeContext()) {
                case CHOSEN_SOLITUDE:
                    aloneScore = 85.0; // Healthy, voluntary autonomous quiet time
                    break;
                case MIXED:
                    aloneScore = 55.0;
                    break;
                case INVOLUNTARY_ISOLATION:
                default:
                    aloneScore = 20.0; // Distressing, unwanted isolation
                    break;
            }
            weightedSum += aloneScore * 0.15;
            totalWeight += 0.15;
            activeDomains.add("SolitudeContext(" + req.getAloneTimeContext().name() + ")");
        }

        if (totalWeight <= 0.0) {
            return new ObservationalScoreResult(null, "UNASSESSED: No observable metrics recorded");
        }

        double normalizedScore = Math.round((weightedSum / totalWeight) * 10.0) / 10.0;
        String provenance = "CAREVORA-OBS-SOC-V1: Domains[" + String.join(", ", activeDomains) + "] (w=" +
                Math.round(totalWeight * 100.0) + "%)";

        return new ObservationalScoreResult(normalizedScore, provenance);
    }

    private SocialAuditResponse mapToResponse(SocialAudit audit) {
        Integer visits = audit.getFamilyInPersonVisits();
        Integer calls = audit.getFamilyPhoneVideoContacts();
        Integer totalContacts = (visits != null || calls != null)
                ? (visits != null ? visits : 0) + (calls != null ? calls : 0)
                : null;

        Double participationRate = null;
        if (audit.getActivitiesAvailable() != null && audit.getActivitiesAvailable() > 0 && audit.getActivitiesAttended() != null) {
            participationRate = Math.round(((double) audit.getActivitiesAttended() / audit.getActivitiesAvailable()) * 1000.0) / 10.0;
        }

        String staffCode = null;
        if (audit.getCaregiverUser() != null) {
            Optional<Caregiver> cg = caregiverRepository.findByUserId(audit.getCaregiverUser().getId());
            if (cg.isPresent()) {
                staffCode = cg.get().getStaffCode();
            }
        }

        return SocialAuditResponse.builder()
                .id(audit.getId())
                .residentId(audit.getResident() != null ? audit.getResident().getId() : null)
                .residentName(audit.getResident() != null && audit.getResident().getUser() != null ? audit.getResident().getUser().getFullName() : "Unknown Resident")
                .caregiverUserId(audit.getCaregiverUser() != null ? audit.getCaregiverUser().getId() : null)
                .caregiverName(audit.getCaregiverUser() != null ? audit.getCaregiverUser().getFullName() : "Caregiver Staff")
                .caregiverStaffCode(staffCode)
                .auditDate(audit.getAuditDate())
                .reportingPeriodDays(audit.getReportingPeriodDays())
                .familyInPersonVisits(audit.getFamilyInPersonVisits())
                .familyPhoneVideoContacts(audit.getFamilyPhoneVideoContacts())
                .totalExternalContacts(totalContacts)
                .externalContactUnknown(audit.getExternalContactUnknown())
                .peerInteractionLevel(audit.getPeerInteractionLevel())
                .activitiesAvailable(audit.getActivitiesAvailable())
                .activitiesAttended(audit.getActivitiesAttended())
                .activityParticipationRate(participationRate)
                .activityParticipationLevel(audit.getActivityParticipationLevel())
                .healthMobilityBarriers(audit.getHealthMobilityBarriers())
                .estimatedHoursAlonePerDay(audit.getEstimatedHoursAlonePerDay())
                .aloneTimeContext(audit.getAloneTimeContext())
                .caregiverNotes(audit.getCaregiverNotes())
                .socialScore(audit.getSocialScore())
                .scoreProvenance(audit.getScoreProvenance())
                .createdAt(audit.getCreatedAt())
                .build();
    }

    private void recalculatePendingAssessmentWithSocialScore(Resident resident, Double socialScore) {
        if (assessmentRepository == null || socialScore == null || socialScore.isNaN() || socialScore.isInfinite()) {
            return;
        }
        List<Assessment> assessments = assessmentRepository.findByResidentIdOrderByCreatedAtDesc(resident.getId());
        if (assessments == null || assessments.isEmpty()) {
            return;
        }
        Assessment latest = assessments.get(0);
        if (latest.getSocialScore() != null) {
            return;
        }

        double qScore = latest.getEmotionalScore() != null ? latest.getEmotionalScore() : 0.0;
        Double fScore = null;
        Double vScore = null;
        boolean hasSocialFactor = false;

        List<ContributingFactor> existingFactors = contributingFactorRepository != null
                ? contributingFactorRepository.findByAssessmentId(latest.getId())
                : List.of();
        for (ContributingFactor factor : existingFactors) {
            String cat = factor.getCategory() != null ? factor.getCategory().toLowerCase() : "";
            if ("questionnaire".equals(cat) && factor.getScore() != null) {
                qScore = factor.getScore();
            } else if ("facial".equals(cat) && Boolean.TRUE.equals(latest.getFacialCheckIncluded()) && factor.getScore() != null) {
                fScore = factor.getScore();
            } else if ("voice".equals(cat) && Boolean.TRUE.equals(latest.getVoiceCheckIncluded()) && factor.getScore() != null) {
                vScore = factor.getScore();
            } else if ("social".equals(cat)) {
                hasSocialFactor = true;
            }
        }

        double clampedSocial = Math.max(0.0, Math.min(100.0, socialScore));
        double weightedSum = qScore * 0.40 + clampedSocial * 0.25;
        double totalWeight = 0.65;
        if (fScore != null) {
            weightedSum += fScore * 0.20;
            totalWeight += 0.20;
        }
        if (vScore != null) {
            weightedSum += vScore * 0.15;
            totalWeight += 0.15;
        }

        double overall = Math.round(Math.max(0.0, Math.min(100.0, weightedSum / totalWeight)) * 10.0) / 10.0;
        WellnessStatus status = overall >= 75.0
                ? WellnessStatus.LOOKING_GOOD
                : (overall >= 60.0 ? WellnessStatus.STABLE : WellnessStatus.NEEDS_ATTENTION);
        RiskLevel risk = overall >= 75.0
                ? RiskLevel.LOW
                : (overall >= 60.0 ? RiskLevel.MODERATE : RiskLevel.HIGH);

        latest.setSocialScore(clampedSocial);
        latest.setOverallScore(overall);
        latest.setStatus(status);
        latest.setRiskLevel(risk);
        assessmentRepository.save(latest);

        resident.setCurrentStatus(status);
        resident.setRiskLevel(risk);

        if (contributingFactorRepository != null && !hasSocialFactor) {
            contributingFactorRepository.save(ContributingFactor.builder()
                    .assessment(latest)
                    .resident(resident)
                    .title("Social Engagement")
                    .score(clampedSocial)
                    .category("Social")
                    .description("Caregiver observational social audit")
                    .build());
        }
    }

    private static class ObservationalScoreResult {
        final Double score;
        final String provenance;

        ObservationalScoreResult(Double score, String provenance) {
            this.score = score;
            this.provenance = provenance;
        }
    }

    // ------------------------------------------------------------------------
    // Real-Time Elder Daily Activities Persistence & Period Aggregation
    // (Morning / Afternoon / Night) without requiring caregiver manual filing
    // ------------------------------------------------------------------------

    @Transactional
    public ApiResponse<ResidentDailyActivitiesResponse> recordElderActivity(
            ElderActivityRecordRequest request,
            String authenticatedEmail
    ) {
        if (request == null || request.getActivityType() == null || request.getActivityType().isBlank()) {
            throw new BadRequestException("Activity type is required");
        }

        User currentUser = authenticatedEmail != null
                ? userRepository.findByEmail(authenticatedEmail).orElse(null)
                : null;

        Resident resident = resolveTargetResidentForActivity(request.getResidentId(), currentUser);
        LocalDate date = request.getActivityDate() != null ? request.getActivityDate() : LocalDate.now();
        String period = normalizePeriod(request.getPeriod());
        String activityType = request.getActivityType().trim().toLowerCase();

        if (elderDailyActivityRepository != null) {
            ElderDailyActivity row = elderDailyActivityRepository
                    .findByResidentIdAndActivityDateAndPeriodAndActivityType(
                            resident.getId(), date, period, activityType
                    )
                    .orElseGet(() -> ElderDailyActivity.builder()
                            .resident(resident)
                            .activityDate(date)
                            .period(period)
                            .activityType(activityType)
                            .durationSeconds(0)
                            .completed(false)
                            .callsCount(0)
                            .peerInteractionsCount(0)
                            .build());

            int secDelta = request.getDurationSecondsDelta() != null
                    ? Math.max(0, request.getDurationSecondsDelta())
                    : 0;
            int nextSeconds = (row.getDurationSeconds() != null ? row.getDurationSeconds() : 0) + secDelta;
            row.setDurationSeconds(nextSeconds);

            int callsDelta = request.getCallsDelta() != null ? Math.max(0, request.getCallsDelta()) : 0;
            row.setCallsCount((row.getCallsCount() != null ? row.getCallsCount() : 0) + callsDelta);

            int peerDelta = request.getPeerInteractionsDelta() != null
                    ? Math.max(0, request.getPeerInteractionsDelta())
                    : 0;
            row.setPeerInteractionsCount(
                    (row.getPeerInteractionsCount() != null ? row.getPeerInteractionsCount() : 0) + peerDelta
            );

            if (request.getMealCompany() != null && !request.getMealCompany().isBlank()) {
                row.setMealCompany(request.getMealCompany().trim().toLowerCase());
            }
            if (request.getDetails() != null && !request.getDetails().isBlank()) {
                row.setDetails(request.getDetails().trim());
            }

            boolean isDiscreteDone = Boolean.TRUE.equals(request.getCompleted())
                    || "emotional".equals(activityType)
                    || "cognitive".equals(activityType)
                    || "rest".equals(activityType)
                    || "hydration".equals(activityType)
                    || "calls".equals(activityType);
            if (Boolean.TRUE.equals(row.getCompleted()) || isDiscreteDone || nextSeconds > 10) {
                row.setCompleted(true);
            }

            elderDailyActivityRepository.save(row);
        }

        ResidentDailyActivitiesResponse summary = buildResidentDailyActivities(resident, date, null);
        return ApiResponse.ok(summary, "Elder daily activity recorded");
    }

    @Transactional(readOnly = true)
    public ApiResponse<List<ResidentDailyActivitiesResponse>> getDailyElderActivitiesForDashboard(
            LocalDate date,
            String authenticatedEmail
    ) {
        LocalDate targetDate = date != null ? date : LocalDate.now();
        Long elderHomeId = resolveScopedElderHomeId(authenticatedEmail);

        List<Resident> residents;
        if (elderHomeId != null) {
            residents = residentRepository.findByElderHomeId(elderHomeId);
        } else {
            residents = residentRepository.findAll();
        }

        Map<Long, List<ElderDailyActivity>> byResident = new LinkedHashMap<>();
        if (elderDailyActivityRepository != null && !residents.isEmpty()) {
            List<Long> ids = residents.stream().map(Resident::getId).collect(Collectors.toList());
            for (ElderDailyActivity act : elderDailyActivityRepository.findByResidentIdInAndActivityDate(ids, targetDate)) {
                if (act.getResident() != null) {
                    byResident.computeIfAbsent(act.getResident().getId(), k -> new ArrayList<>()).add(act);
                }
            }
        }

        List<ResidentDailyActivitiesResponse> result = residents.stream()
                .map(r -> buildResidentDailyActivities(r, targetDate, byResident.getOrDefault(r.getId(), List.of())))
                .collect(Collectors.toList());

        return ApiResponse.ok(result, "Retrieved today's Elder activities across Morning, Afternoon, and Night");
    }

    @Transactional(readOnly = true)
    public ApiResponse<ResidentDailyActivitiesResponse> getDailyElderActivitiesForResident(
            Long residentId,
            LocalDate date,
            String authenticatedEmail
    ) {
        Resident resident = residentRepository.findById(residentId)
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found with id: " + residentId));
        enforceElderScoping(residentId, authenticatedEmail);
        LocalDate targetDate = date != null ? date : LocalDate.now();
        ResidentDailyActivitiesResponse response = buildResidentDailyActivities(resident, targetDate, null);
        return ApiResponse.ok(response, "Retrieved Elder daily activities");
    }

    @Transactional(readOnly = true)
    public ApiResponse<List<ResidentDailyActivitiesResponse>> getElderActivitiesHistoryForResident(
            Long residentId,
            LocalDate startDate,
            LocalDate endDate,
            String authenticatedEmail
    ) {
        Resident resident = residentRepository.findById(residentId)
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found with id: " + residentId));
        enforceElderScoping(residentId, authenticatedEmail);

        LocalDate resolvedEnd = endDate != null ? endDate : LocalDate.now();
        LocalDate resolvedStart = startDate != null ? startDate : resolvedEnd.minusDays(29);
        if (resolvedStart.isAfter(resolvedEnd)) {
            resolvedStart = resolvedEnd;
        }

        List<ElderDailyActivity> allRows = elderDailyActivityRepository != null
                ? elderDailyActivityRepository.findByResidentIdAndActivityDateBetweenOrderByActivityDateDesc(
                        residentId, resolvedStart, resolvedEnd
                )
                : List.of();
        Map<LocalDate, List<ElderDailyActivity>> rowsByDate = new LinkedHashMap<>();
        for (ElderDailyActivity row : allRows) {
            if (row.getActivityDate() != null) {
                rowsByDate.computeIfAbsent(row.getActivityDate(), k -> new ArrayList<>()).add(row);
            }
        }

        List<Assessment> assessments = assessmentRepository != null
                ? assessmentRepository.findByResidentIdOrderByCreatedAtDesc(residentId)
                : List.of();
        List<CognitiveAssessment> cogList = cognitiveAssessmentRepository != null
                ? cognitiveAssessmentRepository.findByResidentIdOrderByCreatedAtDesc(residentId)
                : List.of();
        List<CognitiveAssessmentSession> cogSessions = cognitiveAssessmentSessionRepository != null
                ? cognitiveAssessmentSessionRepository.findByResidentIdOrderByCreatedAtDesc(residentId)
                : List.of();
        List<MemoryGameSession> games = memoryGameSessionRepository != null
                ? memoryGameSessionRepository.findByResidentIdOrderByCompletedAtDesc(residentId)
                : List.of();

        java.util.TreeSet<LocalDate> activeDates = new java.util.TreeSet<>(java.util.Comparator.reverseOrder());
        activeDates.addAll(rowsByDate.keySet());
        for (Assessment a : assessments) {
            if (a.getCreatedAt() != null) {
                LocalDate d = a.getCreatedAt().toLocalDate();
                if (!d.isBefore(resolvedStart) && !d.isAfter(resolvedEnd)) activeDates.add(d);
            }
        }
        for (CognitiveAssessment c : cogList) {
            if (c.getCreatedAt() != null) {
                LocalDate d = c.getCreatedAt().toLocalDate();
                if (!d.isBefore(resolvedStart) && !d.isAfter(resolvedEnd)) activeDates.add(d);
            }
        }
        for (CognitiveAssessmentSession s : cogSessions) {
            LocalDateTime ts = s.getUpdatedAt() != null ? s.getUpdatedAt() : s.getCreatedAt();
            if (ts != null && !"IN_PROGRESS".equalsIgnoreCase(s.getStatus())) {
                LocalDate d = ts.toLocalDate();
                if (!d.isBefore(resolvedStart) && !d.isAfter(resolvedEnd)) activeDates.add(d);
            }
        }
        for (MemoryGameSession g : games) {
            if (g.getCompletedAt() != null) {
                LocalDate d = g.getCompletedAt().toLocalDate();
                if (!d.isBefore(resolvedStart) && !d.isAfter(resolvedEnd)) activeDates.add(d);
            }
        }

        List<ResidentDailyActivitiesResponse> history = new ArrayList<>();
        for (LocalDate d : activeDates) {
            ResidentDailyActivitiesResponse dayResp = buildResidentDailyActivitiesWithPreloaded(
                    resident,
                    d,
                    rowsByDate.getOrDefault(d, List.of()),
                    assessments,
                    cogList,
                    cogSessions,
                    games
            );
            boolean hasAny = !dayResp.getMorningActivities().isEmpty()
                    || !dayResp.getAfternoonActivities().isEmpty()
                    || !dayResp.getNightActivities().isEmpty()
                    || dayResp.getCallsCount() > 0
                    || dayResp.getPeerInteractionsCount() > 0
                    || dayResp.getMealCompany() != null;
            if (hasAny) {
                history.add(dayResp);
            }
        }

        return ApiResponse.ok(history, "Retrieved Elder activities history up to " + resolvedEnd);
    }

    private Resident resolveTargetResidentForActivity(Long requestedResidentId, User currentUser) {
        if (currentUser != null &&
                (currentUser.getRole() == UserRole.ELDER || currentUser.getRole() == UserRole.RESIDENT)) {
            Resident ownResident = residentRepository.findByUserId(currentUser.getId())
                    .orElse(null);
            if (ownResident != null) {
                if (requestedResidentId != null && !requestedResidentId.equals(ownResident.getId())) {
                    throw new AccessDeniedException("Residents may only record their own daily activities");
                }
                return ownResident;
            }
        }
        if (requestedResidentId == null) {
            throw new BadRequestException("Resident ID is required");
        }
        Resident resident = residentRepository.findById(requestedResidentId)
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found with id: " + requestedResidentId));
        if (currentUser != null && accessControlService != null) {
            accessControlService.assertUserCanAccessResident(currentUser, resident);
        }
        return resident;
    }

    private String normalizePeriod(String rawPeriod) {
        if (rawPeriod != null) {
            String p = rawPeriod.trim().toLowerCase();
            if ("morning".equals(p) || "afternoon".equals(p) || "night".equals(p)) {
                return p;
            }
            if ("evening".equals(p)) {
                return "night";
            }
        }
        return periodForHour(LocalDateTime.now().getHour());
    }

    private String periodForHour(int hour) {
        if (hour < 12) return "morning";
        if (hour < 17) return "afternoon";
        return "night";
    }

    private ResidentDailyActivitiesResponse buildResidentDailyActivities(
            Resident resident,
            LocalDate targetDate,
            List<ElderDailyActivity> preloadedRows
    ) {
        List<ElderDailyActivity> rows = preloadedRows;
        if (rows == null) {
            rows = elderDailyActivityRepository != null
                    ? elderDailyActivityRepository.findByResidentIdAndActivityDate(resident.getId(), targetDate)
                    : List.of();
        }
        List<Assessment> assessments = assessmentRepository != null
                ? assessmentRepository.findByResidentIdOrderByCreatedAtDesc(resident.getId())
                : List.of();
        List<CognitiveAssessment> cogList = cognitiveAssessmentRepository != null
                ? cognitiveAssessmentRepository.findByResidentIdOrderByCreatedAtDesc(resident.getId())
                : List.of();
        List<CognitiveAssessmentSession> sessList = cognitiveAssessmentSessionRepository != null
                ? cognitiveAssessmentSessionRepository.findByResidentIdOrderByCreatedAtDesc(resident.getId())
                : List.of();
        List<MemoryGameSession> games = memoryGameSessionRepository != null
                ? memoryGameSessionRepository.findByResidentIdOrderByCompletedAtDesc(resident.getId())
                : List.of();

        return buildResidentDailyActivitiesWithPreloaded(
                resident, targetDate, rows, assessments, cogList, sessList, games
        );
    }

    private ResidentDailyActivitiesResponse buildResidentDailyActivitiesWithPreloaded(
            Resident resident,
            LocalDate targetDate,
            List<ElderDailyActivity> rows,
            List<Assessment> assessments,
            List<CognitiveAssessment> cogList,
            List<CognitiveAssessmentSession> sessList,
            List<MemoryGameSession> games
    ) {
        Map<String, Map<String, ResidentDailyActivitiesResponse.ActivitySlotItem>> periodMap = new LinkedHashMap<>();
        periodMap.put("morning", new LinkedHashMap<>());
        periodMap.put("afternoon", new LinkedHashMap<>());
        periodMap.put("night", new LinkedHashMap<>());

        int callsCount = 0;
        int peerCount = 0;
        String mealCompany = null;

        for (ElderDailyActivity row : (rows != null ? rows : List.<ElderDailyActivity>of())) {
            callsCount += row.getCallsCount() != null ? row.getCallsCount() : 0;
            peerCount += row.getPeerInteractionsCount() != null ? row.getPeerInteractionsCount() : 0;
            if (row.getMealCompany() != null && !row.getMealCompany().isBlank()) {
                mealCompany = row.getMealCompany();
            }
            String type = row.getActivityType() != null ? row.getActivityType().trim().toLowerCase() : "";
            if (type.isEmpty() || "social_signal".equals(type)) {
                continue;
            }
            String period = normalizePeriod(row.getPeriod());
            int secs = row.getDurationSeconds() != null ? row.getDurationSeconds() : 0;
            boolean done = Boolean.TRUE.equals(row.getCompleted()) || secs > 10;
            if (secs <= 0 && !done) {
                continue;
            }
            periodMap.get(period).put(type, ResidentDailyActivitiesResponse.ActivitySlotItem.builder()
                    .activityType(type)
                    .durationSeconds(secs)
                    .completed(done)
                    .details(row.getDetails())
                    .updatedAt(row.getUpdatedAt() != null ? row.getUpdatedAt().toString() : null)
                    .build());
        }

        // Merge Emotional Assessments completed on targetDate
        if (assessments != null) {
            for (Assessment a : assessments) {
                if (a.getCreatedAt() != null && targetDate.equals(a.getCreatedAt().toLocalDate())) {
                    String p = periodForHour(a.getCreatedAt().getHour());
                    periodMap.get(p).putIfAbsent("emotional", ResidentDailyActivitiesResponse.ActivitySlotItem.builder()
                            .activityType("emotional")
                            .durationSeconds(0)
                            .completed(true)
                            .details("Emotional Wellness Check-in")
                            .updatedAt(a.getCreatedAt().toString())
                            .build());
                }
            }
        }

        // Merge Cognitive Assessments / Sessions completed on targetDate
        if (cogList != null) {
            for (CognitiveAssessment c : cogList) {
                if (c.getCreatedAt() != null && targetDate.equals(c.getCreatedAt().toLocalDate())) {
                    String p = periodForHour(c.getCreatedAt().getHour());
                    periodMap.get(p).putIfAbsent("cognitive", ResidentDailyActivitiesResponse.ActivitySlotItem.builder()
                            .activityType("cognitive")
                            .durationSeconds(0)
                            .completed(true)
                            .details("Memory & Cognitive Check")
                            .updatedAt(c.getCreatedAt().toString())
                            .build());
                }
            }
        }
        if (sessList != null) {
            for (CognitiveAssessmentSession s : sessList) {
                LocalDateTime ts = s.getUpdatedAt() != null ? s.getUpdatedAt() : s.getCreatedAt();
                if (ts != null && targetDate.equals(ts.toLocalDate()) && !"IN_PROGRESS".equalsIgnoreCase(s.getStatus())) {
                    String p = periodForHour(ts.getHour());
                    periodMap.get(p).putIfAbsent("cognitive", ResidentDailyActivitiesResponse.ActivitySlotItem.builder()
                            .activityType("cognitive")
                            .durationSeconds(0)
                            .completed(true)
                            .details("Memory & Cognitive Session")
                            .updatedAt(ts.toString())
                            .build());
                }
            }
        }

        // Merge completed Memory Game Sessions on targetDate
        if (games != null) {
            for (MemoryGameSession g : games) {
                if (g.getCompletedAt() != null && targetDate.equals(g.getCompletedAt().toLocalDate())) {
                    String p = periodForHour(g.getCompletedAt().getHour());
                    if ("COLLABORATIVE_CHAIN".equalsIgnoreCase(g.getGameType())) {
                        peerCount = Math.max(peerCount, 1);
                    }
                    periodMap.get(p).putIfAbsent("games", ResidentDailyActivitiesResponse.ActivitySlotItem.builder()
                            .activityType("games")
                            .durationSeconds(15)
                            .completed(true)
                            .details("Memory Game (" + g.getGameType() + ")")
                            .updatedAt(g.getCompletedAt().toString())
                            .build());
                }
            }
        }

        List<ResidentDailyActivitiesResponse.ActivitySlotItem> morning = new ArrayList<>(periodMap.get("morning").values());
        List<ResidentDailyActivitiesResponse.ActivitySlotItem> afternoon = new ArrayList<>(periodMap.get("afternoon").values());
        List<ResidentDailyActivitiesResponse.ActivitySlotItem> night = new ArrayList<>(periodMap.get("night").values());

        java.util.Set<String> completedTypes = new java.util.LinkedHashSet<>();
        int inProgressCount = 0;
        for (List<ResidentDailyActivitiesResponse.ActivitySlotItem> list : List.of(morning, afternoon, night)) {
            for (ResidentDailyActivitiesResponse.ActivitySlotItem item : list) {
                if (item.isCompleted()) {
                    completedTypes.add(item.getActivityType());
                } else if (item.getDurationSeconds() > 0) {
                    inProgressCount++;
                }
            }
        }

        int completedCount = completedTypes.size();
        boolean diningFriends = "friends".equalsIgnoreCase(mealCompany);
        boolean diningAlone = "alone".equalsIgnoreCase(mealCompany);
        int peerSignals = peerCount + (diningFriends ? 1 : 0);

        Double autoScore = null;
        String autoPeer = null;
        String autoSummary = null;

        if (completedCount > 0 || inProgressCount > 0 || callsCount > 0 || peerSignals > 0 || mealCompany != null) {
            double weightedSum = 0.0;
            double totalWeight = 0.0;

            if (callsCount > 0) {
                double contactScore = Math.min(100.0, 25.0 + (callsCount * 18.75));
                weightedSum += contactScore * 0.30;
                totalWeight += 0.30;
            }

            double peerScore;
            if (completedCount >= 4 || (peerSignals >= 2 && completedCount >= 2)) {
                peerScore = 100.0;
                autoPeer = "Very Often";
            } else if (completedCount >= 2 || diningFriends || peerSignals >= 1) {
                peerScore = 80.0;
                autoPeer = "Often";
            } else if (completedCount == 1 || inProgressCount > 0) {
                peerScore = 55.0;
                autoPeer = "Sometimes";
            } else if (diningAlone) {
                peerScore = 20.0;
                autoPeer = "Rarely";
            } else {
                peerScore = 55.0;
                autoPeer = "Sometimes";
            }
            weightedSum += peerScore * 0.30;
            totalWeight += 0.30;

            double actScore = completedCount > 0
                    ? Math.min(100.0, (completedCount / Math.max(5.0, (double) completedCount)) * 100.0)
                    : (diningAlone ? 35.0 : 55.0);
            weightedSum += actScore * 0.25;
            totalWeight += 0.25;

            double aloneScore;
            if (completedCount >= 2) {
                aloneScore = 85.0;
            } else if (completedCount == 1 || inProgressCount > 0) {
                aloneScore = 55.0;
            } else {
                aloneScore = 20.0;
            }
            weightedSum += aloneScore * 0.15;
            totalWeight += 0.15;

            if (totalWeight > 0) {
                autoScore = Math.round((weightedSum / totalWeight) * 10.0) / 10.0;
            }
            autoSummary = String.format(
                    "Morning: %d • Afternoon: %d • Night: %d",
                    morning.size(), afternoon.size(), night.size()
            );
        }

        String resName = resident.getUser() != null
                ? (resident.getUser().getFirstName() + " " + resident.getUser().getLastName()).trim()
                : "Resident #" + resident.getId();

        return ResidentDailyActivitiesResponse.builder()
                .residentId(resident.getId())
                .residentName(resName)
                .date(targetDate.toString())
                .morningActivities(morning)
                .afternoonActivities(afternoon)
                .nightActivities(night)
                .callsCount(callsCount)
                .peerInteractionsCount(peerCount)
                .mealCompany(mealCompany)
                .autoSocialScore(autoScore)
                .autoPeerLevel(autoPeer)
                .autoSummary(autoSummary)
                .build();
    }
}
