package com.carevora.service;

import com.carevora.dto.ApiResponse;
import com.carevora.dto.assessment.AssessmentResponse;
import com.carevora.dto.assessment.AssessmentSubmissionRequest;
import com.carevora.entity.Assessment;
import com.carevora.entity.AssessmentAnswer;
import com.carevora.entity.ContributingFactor;
import com.carevora.entity.ElderDailyActivity;
import com.carevora.entity.Recommendation;
import com.carevora.entity.Resident;
import com.carevora.entity.SocialAudit;
import com.carevora.enums.AloneTimeContext;
import com.carevora.enums.PeerInteractionLevel;
import com.carevora.enums.RiskLevel;
import com.carevora.enums.TrajectoryStatus;
import com.carevora.enums.WellnessStatus;
import com.carevora.exception.BadRequestException;
import com.carevora.exception.ResourceNotFoundException;
import com.carevora.repository.AssessmentRepository;
import com.carevora.repository.ContributingFactorRepository;
import com.carevora.repository.ElderDailyActivityRepository;
import com.carevora.repository.RecommendationRepository;
import com.carevora.repository.ResidentRepository;
import com.carevora.repository.SocialAuditRepository;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class AssessmentService {

    private static final String ADAPTIVE_REC_ALGO = "CAREVORA-ADAPT-REC-V1";

    private final AssessmentRepository assessmentRepository;
    private final ResidentRepository residentRepository;
    private final ContributingFactorRepository contributingFactorRepository;
    private final RecommendationRepository recommendationRepository;

    private SocialAuditRepository socialAuditRepository;
    private ElderDailyActivityRepository elderDailyActivityRepository;
    private ObjectMapper objectMapper;

    @Autowired(required = false)
    public void setSocialAuditRepository(SocialAuditRepository socialAuditRepository) {
        this.socialAuditRepository = socialAuditRepository;
    }

    @Autowired(required = false)
    public void setElderDailyActivityRepository(ElderDailyActivityRepository elderDailyActivityRepository) {
        this.elderDailyActivityRepository = elderDailyActivityRepository;
    }

    @Autowired(required = false)
    public void setObjectMapper(ObjectMapper objectMapper) {
        this.objectMapper = objectMapper;
    }

    @Transactional
    public ApiResponse<AssessmentResponse> submitAssessment(AssessmentSubmissionRequest request) {
        if (request == null || request.getResidentId() == null) {
            throw new BadRequestException("Resident ID is required");
        }

        // Validate that exactly 10 questionnaire answers are present
        if (request.getAnswers() == null || request.getAnswers().size() != 10) {
            throw new BadRequestException("Exactly 10 questionnaire answers are required");
        }

        // Validate that every answer is either 0 (favorable) or 1 (adverse)
        for (int i = 0; i < request.getAnswers().size(); i++) {
            Integer ans = request.getAnswers().get(i);
            if (ans == null || (ans != 0 && ans != 1)) {
                throw new BadRequestException("Questionnaire answer at index " + i + " must be either 0 (favorable) or 1 (adverse)");
            }
        }

        Resident resident = residentRepository.findById(request.getResidentId())
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found with id: " + request.getResidentId()));

        // Calculate questionnaire wellness as clamp(100 - avgVal * 100, 0, 100)
        double sum = request.getAnswers().stream().mapToDouble(Integer::doubleValue).sum();
        double avgVal = sum / request.getAnswers().size();
        double questionnaireScore = Math.max(0.0, Math.min(100.0, 100.0 - (avgVal * 100.0)));
        questionnaireScore = Math.round(questionnaireScore * 10.0) / 10.0;

        // Questionnaire self-report emotional score (higher = better wellness)
        double emotionalScore = questionnaireScore;

        // Preserve independent social score; do not fabricate social measurements from questionnaire
        Double socialScore = resident.getSocialScore();

        // Only use genuinely provided facial/vocal scores; never fabricate default 80.0 values
        Double actualFacialScore = (Boolean.TRUE.equals(request.getIncludeFacialCheck()) && request.getFacialScore() != null)
                ? Math.round(Math.max(0.0, Math.min(100.0, request.getFacialScore())) * 10.0) / 10.0
                : null;
        Double actualVocalScore = (Boolean.TRUE.equals(request.getIncludeVoiceCheck()) && request.getVocalScore() != null)
                ? Math.round(Math.max(0.0, Math.min(100.0, request.getVocalScore())) * 10.0) / 10.0
                : null;

        // Unified 4-modality research fusion (Sec 3.2 weights: 0.40 Q, 0.25 S, 0.20 F, 0.15 V)
        // Missing modalities are excluded and remaining weights are mathematically renormalized
        double weightedSum = questionnaireScore * 0.40;
        double totalWeight = 0.40;
        if (socialScore != null && !socialScore.isNaN() && !socialScore.isInfinite()) {
            double clampedSocial = Math.max(0.0, Math.min(100.0, socialScore));
            weightedSum += clampedSocial * 0.25;
            totalWeight += 0.25;
        }
        if (actualFacialScore != null) {
            weightedSum += actualFacialScore * 0.20;
            totalWeight += 0.20;
        }
        if (actualVocalScore != null) {
            weightedSum += actualVocalScore * 0.15;
            totalWeight += 0.15;
        }
        double score = Math.round(Math.max(0.0, Math.min(100.0, weightedSum / totalWeight)) * 10.0) / 10.0;

        WellnessStatus status = score >= 75.0 ? WellnessStatus.LOOKING_GOOD : (score >= 60.0 ? WellnessStatus.STABLE : WellnessStatus.NEEDS_ATTENTION);
        RiskLevel risk = score >= 75.0 ? RiskLevel.LOW : (score >= 60.0 ? RiskLevel.MODERATE : RiskLevel.HIGH);

        // Derive longitudinal trajectory from resident's prior emotional score snapshot
        TrajectoryStatus trajectory;
        Double prevScore = resident.getEmotionalScore();
        if (prevScore != null) {
            if (emotionalScore - prevScore > 2.0) {
                trajectory = TrajectoryStatus.IMPROVING;
            } else if (prevScore - emotionalScore > 2.0) {
                trajectory = TrajectoryStatus.INCREASING_RISK;
            } else {
                trajectory = TrajectoryStatus.STABLE;
            }
        } else {
            trajectory = score >= 75.0 ? TrajectoryStatus.IMPROVING : (score >= 60.0 ? TrajectoryStatus.STABLE : TrajectoryStatus.INCREASING_RISK);
        }

        String encouragingMsg = score >= 75.0
                ? "You're doing wonderfully today! Your emotional wellness is shining."
                : "Thank you for sharing. We're here to support you with calm and comfort.";

        Instant assessedAtUtc = Instant.now();
        if (request.getAssessedAtUtc() != null && !request.getAssessedAtUtc().isBlank()) {
            try {
                assessedAtUtc = Instant.parse(request.getAssessedAtUtc().trim());
            } catch (Exception ignored) {
                assessedAtUtc = Instant.now();
            }
        }

        String facialProbJson = null;
        if (request.getFacialProbabilities() != null && !request.getFacialProbabilities().isEmpty()) {
            try {
                ObjectMapper mapper = this.objectMapper != null ? this.objectMapper : new ObjectMapper();
                facialProbJson = mapper.writeValueAsString(request.getFacialProbabilities());
            } catch (Exception ignored) {}
        }

        Map<String, String> cleanNegativeReasons = new LinkedHashMap<>();
        if (request.getNegativeReasons() != null && !request.getNegativeReasons().isEmpty()) {
            for (Map.Entry<String, String> entry : request.getNegativeReasons().entrySet()) {
                if (entry.getKey() == null || entry.getValue() == null) continue;
                String digits = entry.getKey().replaceAll("[^0-9]", "");
                String cleanKey = digits.isEmpty() ? entry.getKey().trim() : digits;
                String cleanVal = entry.getValue().trim();
                if (!cleanKey.isEmpty() && !cleanVal.isEmpty()) {
                    cleanNegativeReasons.put(cleanKey, cleanVal);
                }
            }
        }
        String negativeReasonsJson = null;
        if (!cleanNegativeReasons.isEmpty()) {
            try {
                ObjectMapper mapper = this.objectMapper != null ? this.objectMapper : new ObjectMapper();
                negativeReasonsJson = mapper.writeValueAsString(cleanNegativeReasons);
            } catch (Exception ignored) {}
        }

        String facialMissingReason = actualFacialScore != null
                ? "NONE"
                : (request.getFacialMissingReason() != null && !request.getFacialMissingReason().isBlank()
                    ? request.getFacialMissingReason().trim().toUpperCase()
                    : (Boolean.TRUE.equals(request.getIncludeFacialCheck()) ? "LOW_CONFIDENCE" : "NOT_INCLUDED"));

        String vocalMissingReason = actualVocalScore != null
                ? "NONE"
                : (request.getVocalMissingReason() != null && !request.getVocalMissingReason().isBlank()
                    ? request.getVocalMissingReason().trim().toUpperCase()
                    : (Boolean.TRUE.equals(request.getIncludeVoiceCheck()) ? "LOW_SNR" : "NOT_INCLUDED"));

        SocialAudit latestAudit = null;
        Double socialAuditLagDays = null;
        if (socialAuditRepository != null) {
            List<SocialAudit> audits = socialAuditRepository.findByResidentIdOrderByAuditDateDesc(resident.getId());
            if (audits != null && !audits.isEmpty()) {
                latestAudit = audits.get(0);
                if (latestAudit.getAuditDate() != null) {
                    long hours = Math.max(0L, Duration.between(latestAudit.getAuditDate().toInstant(ZoneOffset.UTC), assessedAtUtc).toHours());
                    socialAuditLagDays = Math.round((hours / 24.0) * 100.0) / 100.0;
                }
            }
        }

        Assessment assessment = Assessment.builder()
                .resident(resident)
                .overallScore(score)
                .emotionalScore(emotionalScore)
                .socialScore(socialScore)
                .status(status)
                .riskLevel(risk)
                .trajectory(trajectory)
                .encouragingMessage(encouragingMsg)
                .facialCheckIncluded(actualFacialScore != null)
                .voiceCheckIncluded(actualVocalScore != null)
                .facialScore(actualFacialScore)
                .facialConfidence(actualFacialScore != null ? request.getFacialConfidence() : null)
                .dominantEmotion(actualFacialScore != null ? request.getDominantEmotion() : null)
                .facialProbabilitiesJson(actualFacialScore != null ? facialProbJson : null)
                .facialMissingReason(facialMissingReason)
                .vocalScore(actualVocalScore)
                .vocalPositiveScore(actualVocalScore != null ? request.getVocalPositiveScore() : null)
                .vocalStressScore(actualVocalScore != null ? request.getVocalStressScore() : null)
                .speechRateWordsPerSec(actualVocalScore != null ? request.getSpeechRateWordsPerSec() : null)
                .responseLatencySec(actualVocalScore != null ? request.getResponseLatencySec() : null)
                .vocalMissingReason(vocalMissingReason)
                .socialAuditLagDays(socialAuditLagDays)
                .questionnaireVersion(request.getQuestionnaireVersion() != null && !request.getQuestionnaireVersion().isBlank()
                        ? request.getQuestionnaireVersion().trim()
                        : "UCLA-CAREVORA-Q10-V1")
                .languageCode(request.getLanguageCode() != null && !request.getLanguageCode().isBlank()
                        ? request.getLanguageCode().trim().toLowerCase()
                        : "en")
                .assessedAtUtc(assessedAtUtc)
                .negativeReasonsJson(negativeReasonsJson)
                .build();

        List<AssessmentAnswer> answers = new ArrayList<>();
        for (int i = 0; i < request.getAnswers().size(); i++) {
            String qNumKey = String.valueOf(i + 1);
            String reasonTxt = cleanNegativeReasons.get(qNumKey);
            if (reasonTxt != null && reasonTxt.length() > 255) {
                reasonTxt = reasonTxt.substring(0, 255);
            }
            answers.add(AssessmentAnswer.builder()
                    .assessment(assessment)
                    .questionId("q" + (i + 1))
                    .selectedIndex(request.getAnswers().get(i))
                    .answerText(reasonTxt)
                    .build());
        }
        assessment.setAnswers(answers);
        Assessment savedAssessment = assessmentRepository.save(assessment);

        // Update Resident current snapshot (preserving independent socialScore)
        resident.setCurrentStatus(status);
        resident.setRiskLevel(risk);
        resident.setTrajectory(trajectory);
        resident.setEmotionalScore(emotionalScore);
        resident.setLastAssessmentDate(LocalDateTime.now());
        residentRepository.save(resident);

        // Save AI-ready Contributing Factors (only for genuinely observed modalities)
        List<ContributingFactor> factors = new ArrayList<>();
        factors.add(ContributingFactor.builder()
                .assessment(savedAssessment)
                .resident(resident)
                .title("Daily Questionnaire")
                .score(questionnaireScore)
                .category("Questionnaire")
                .description("Self-reported answers to emotional wellness prompts")
                .build());

        if (actualFacialScore != null) {
            String emotionLabel = request.getDominantEmotion() != null && !request.getDominantEmotion().isBlank()
                    ? request.getDominantEmotion().toUpperCase()
                    : "OBSERVED";
            String facialDesc = request.getFacialConfidence() != null
                    ? String.format("PyTorch FER inference detected %s with %.1f%% confidence", emotionLabel, request.getFacialConfidence() * 100.0)
                    : String.format("Facial affect inference observed %s expression", emotionLabel);

            factors.add(ContributingFactor.builder()
                    .assessment(savedAssessment)
                    .resident(resident)
                    .title("Facial Affect Check")
                    .score(actualFacialScore)
                    .category("Facial")
                    .description(facialDesc)
                    .build());
        }

        if (actualVocalScore != null) {
            factors.add(ContributingFactor.builder()
                    .assessment(savedAssessment)
                    .resident(resident)
                    .title("Acoustic Tone Check")
                    .score(actualVocalScore)
                    .category("Voice")
                    .description("Acoustic prosody analysis from active voice recording session")
                    .build());
        }
        contributingFactorRepository.saveAll(factors);

        // Closed-loop post-intervention outcome update + Domain-adaptive personalized recommendation generation
        List<Recommendation> existingRecs = recommendationRepository.findByResidentIdOrderByCreatedAtDesc(resident.getId());
        if (existingRecs == null) {
            existingRecs = List.of();
        }
        updateClosedLoopOutcomes(existingRecs, score, assessedAtUtc);

        List<Recommendation> adaptiveRecs = generateAdaptiveRecommendations(
                resident,
                savedAssessment,
                request.getAnswers(),
                questionnaireScore,
                socialScore,
                actualFacialScore,
                actualVocalScore,
                score,
                latestAudit,
                existingRecs
        );
        List<Recommendation> savedRecs = new ArrayList<>();
        for (Recommendation rec : adaptiveRecs) {
            Recommendation saved = recommendationRepository.save(rec);
            savedRecs.add(saved != null ? saved : rec);
        }

        return ApiResponse.ok(mapToResponse(savedAssessment, factors, savedRecs), "Assessment submitted successfully");
    }

    private void updateClosedLoopOutcomes(List<Recommendation> priorRecs, double newOverallScore, Instant assessedAtUtc) {
        if (priorRecs == null || priorRecs.isEmpty()) return;
        List<Recommendation> dirty = new ArrayList<>();
        for (Recommendation r : priorRecs) {
            if (r.getBaselineWellnessBefore() != null && r.getPostWellnessAfter() == null) {
                boolean isCompleted = "COMPLETED".equalsIgnoreCase(r.getStatus());
                boolean isAgedEnough = r.getCreatedAt() != null
                        && Duration.between(r.getCreatedAt().toInstant(ZoneOffset.UTC), assessedAtUtc).toHours() >= 6;
                if (isCompleted || isAgedEnough) {
                    double delta = Math.round((newOverallScore - r.getBaselineWellnessBefore()) * 10.0) / 10.0;
                    r.setPostWellnessAfter(newOverallScore);
                    r.setOutcomeDelta(delta);
                    if (Boolean.TRUE.equals(r.getActive()) && "SUGGESTED".equalsIgnoreCase(r.getStatus())) {
                        r.setActive(false);
                    }
                    dirty.add(r);
                }
            } else if (Boolean.TRUE.equals(r.getActive()) && "SUGGESTED".equalsIgnoreCase(r.getStatus())) {
                r.setActive(false);
                dirty.add(r);
            }
        }
        if (!dirty.isEmpty()) {
            recommendationRepository.saveAll(dirty);
        }
    }

    private List<Recommendation> generateAdaptiveRecommendations(
            Resident resident,
            Assessment assessment,
            List<Integer> qAnswers,
            double qScore,
            Double socialScore,
            Double facialScore,
            Double vocalScore,
            double overallScore,
            SocialAudit latestAudit,
            List<Recommendation> priorRecs
    ) {
        boolean q4Lonely = qAnswers.size() >= 4 && Integer.valueOf(1).equals(qAnswers.get(3));
        boolean q5RoomIsolated = qAnswers.size() >= 5 && Integer.valueOf(1).equals(qAnswers.get(4));
        boolean q6FamilyLack = qAnswers.size() >= 6 && Integer.valueOf(1).equals(qAnswers.get(5));
        boolean q7EventsAdverse = qAnswers.size() >= 7 && Integer.valueOf(1).equals(qAnswers.get(6));
        boolean q8BuddyWanted = qAnswers.size() >= 8 && Integer.valueOf(0).equals(qAnswers.get(7));
        boolean q9CaregiverBarrier = qAnswers.size() >= 9 && Integer.valueOf(1).equals(qAnswers.get(8));

        boolean mobilityBarrier = latestAudit != null && Boolean.TRUE.equals(latestAudit.getHealthMobilityBarriers());
        boolean lowPeer = (latestAudit != null && (latestAudit.getPeerInteractionLevel() == PeerInteractionLevel.RARELY
                || latestAudit.getPeerInteractionLevel() == PeerInteractionLevel.SOMETIMES))
                || (socialScore != null && socialScore < 65.0)
                || q4Lonely;
        int famTotal = (latestAudit != null && !Boolean.TRUE.equals(latestAudit.getExternalContactUnknown()))
                ? ((latestAudit.getFamilyInPersonVisits() != null ? latestAudit.getFamilyInPersonVisits() : 0)
                + (latestAudit.getFamilyPhoneVideoContacts() != null ? latestAudit.getFamilyPhoneVideoContacts() : 0))
                : (q6FamilyLack ? 0 : 2);
        boolean lowFamily = q6FamilyLack || (latestAudit != null && !Boolean.TRUE.equals(latestAudit.getExternalContactUnknown()) && famTotal < 2);
        boolean involuntarySeclusion = q5RoomIsolated
                || (latestAudit != null && latestAudit.getAloneTimeContext() == AloneTimeContext.INVOLUNTARY_ISOLATION);
        boolean lowFacialAffect = facialScore != null && facialScore < 60.0;
        boolean highVocalStress = vocalScore != null && vocalScore < 60.0;

        // Closed-loop empirical activity telemetry + prior outcome feedback per activity type
        Map<String, Integer> activityCount = new HashMap<>();
        if (elderDailyActivityRepository != null && resident.getId() != null) {
            LocalDate today = LocalDate.now();
            List<ElderDailyActivity> recentActs = elderDailyActivityRepository
                    .findByResidentIdAndActivityDateBetweenOrderByActivityDateDesc(resident.getId(), today.minusDays(14), today);
            if (recentActs != null) {
                for (ElderDailyActivity act : recentActs) {
                    String typeKey = act.getActivityType() != null ? act.getActivityType().toLowerCase() : "";
                    activityCount.merge(typeKey, 1, Integer::sum);
                }
            }
        }

        Map<String, Double> historicalOutcomeByType = new HashMap<>();
        for (Recommendation pr : priorRecs) {
            if (pr.getLinkedActivityType() != null && pr.getOutcomeDelta() != null) {
                String k = pr.getLinkedActivityType().toLowerCase();
                historicalOutcomeByType.merge(k, pr.getOutcomeDelta(), (a, b) -> (a + b) / 2.0);
            }
        }

        record Candidate(
                String category, String title, String action, String reason,
                String domains, String activityType, String iconKey, double score
        ) {}

        List<Candidate> candidates = new ArrayList<>();

        // 1. Peer Buddy & Tea Time (social isolation + peer deficit + buddy readiness)
        double peerUtil = 0.35
                + (lowPeer ? 0.30 : 0.0)
                + (q8BuddyWanted ? 0.15 : 0.0)
                + (involuntarySeclusion ? 0.15 : 0.0)
                + outcomeBoost(historicalOutcomeByType.get("games"))
                - (q7EventsAdverse ? 0.12 : 0.0);
        candidates.add(new Candidate(
                "Social Connection",
                "Facilitated Buddy Tea & Carrom Session",
                "Pair resident with a compatible peer or caregiver companion for a relaxed 20-minute tea/carrom gathering.",
                buildDomainReason("Peer & Seclusion Deficit", lowPeer || involuntarySeclusion, historicalOutcomeByType.get("games")),
                "SOCIAL,PEER_INTERACTION,SOLITUDE",
                "games",
                "users",
                clamp01(peerUtil)
        ));

        // 2. Family Contact Facilitation
        double famUtil = 0.25
                + (lowFamily ? 0.45 : 0.0)
                + (q4Lonely ? 0.12 : 0.0)
                + outcomeBoost(historicalOutcomeByType.get("family"));
        candidates.add(new Candidate(
                "External Support",
                "Assisted Family Video / Phone Check-In",
                "Schedule a 15-minute caregiver-assisted phone or video call with close family members.",
                buildDomainReason("Low External Family Contact", lowFamily, historicalOutcomeByType.get("family")),
                "FAMILY_CONTACT,LONELINESS",
                "family",
                "phone",
                clamp01(famUtil)
        ));

        // 3. Music & Sinhala Soothing Chants (strong when vocal stress or low affect, safe for mobility barriers)
        double musicUtil = 0.32
                + (highVocalStress ? 0.28 : 0.0)
                + (lowFacialAffect ? 0.18 : 0.0)
                + (mobilityBarrier ? 0.15 : 0.0)
                + (qScore < 65.0 ? 0.10 : 0.0)
                + outcomeBoost(historicalOutcomeByType.get("music"));
        candidates.add(new Candidate(
                "Music & Affective Care",
                "Calming Classical & Traditional Chants",
                "Play preferred Sinhala classical melodies or soothing chants for 15 minutes in a quiet lounge or room.",
                buildDomainReason("Vocal Stress / Low Affect Support", highVocalStress || lowFacialAffect || mobilityBarrier, historicalOutcomeByType.get("music")),
                "VOCAL_PROSODY,FACIAL_AFFECT,CULTURAL",
                "music",
                "music",
                clamp01(musicUtil)
        ));

        // 4. Illustrated Reading & Storytelling (mobility-safe cognitive/emotional engagement)
        double readingUtil = 0.28
                + (mobilityBarrier ? 0.20 : 0.0)
                + (q5RoomIsolated ? 0.16 : 0.0)
                + (activityCount.getOrDefault("reading", 0) == 0 ? 0.08 : 0.0)
                + outcomeBoost(historicalOutcomeByType.get("reading"));
        candidates.add(new Candidate(
                "Reading & Reminiscence",
                "Guided Story & Reminiscence Reading Circle",
                "Invite resident to a small seated reading or visual storytelling session tailored to personal interests.",
                buildDomainReason("Safe Seated Cognitive-Social Engagement", mobilityBarrier || q5RoomIsolated, historicalOutcomeByType.get("reading")),
                "SOLITUDE,CULTURAL,ACTIVITY",
                "reading",
                "book",
                clamp01(readingUtil)
        ));

        // 5. Creative Studio / Group Craft or Courtyard Exercise (down-ranked when mobilityBarrier == true!)
        double outdoorGroupUtil = 0.30
                + (q5RoomIsolated && !mobilityBarrier ? 0.25 : 0.0)
                + (!q7EventsAdverse ? 0.12 : 0.0)
                - (mobilityBarrier ? 0.28 : 0.0)
                + outcomeBoost(historicalOutcomeByType.get("creative"));
        candidates.add(new Candidate(
                "Group Activity",
                mobilityBarrier ? "Seated Creative Arts & Memory Corner" : "Light Group Garden & Creative Circle",
                mobilityBarrier
                        ? "Provide a seated bedside/table creative craft session respecting physical mobility limits."
                        : "Accompany resident on a gentle 15-minute morning garden walk and group craft table.",
                buildDomainReason(mobilityBarrier ? "Mobility-Adapted Participation" : "Group Activity Reactivation", q5RoomIsolated || mobilityBarrier, historicalOutcomeByType.get("creative")),
                "GROUP_ACTIVITY,MOBILITY_SAFE",
                "creative",
                mobilityBarrier ? "palette" : "walk",
                clamp01(outdoorGroupUtil)
        ));

        // 6. Caregiver Trust & 1-on-1 Supportive Conversation (when caregiver communication barrier or high risk)
        double cgUtil = 0.25
                + (q9CaregiverBarrier ? 0.42 : 0.0)
                + (overallScore < 60.0 ? 0.20 : 0.0)
                + outcomeBoost(historicalOutcomeByType.get("caregiver_checkin"));
        candidates.add(new Candidate(
                "Caregiver Rapport",
                "Warm 1-on-1 Caregiver Listening Check-In",
                "Hold a calm, unhurried 10-minute one-on-one conversation focused on comfort and trust.",
                buildDomainReason("Emotional Rapport & Distress Buffer", q9CaregiverBarrier || overallScore < 60.0, historicalOutcomeByType.get("caregiver_checkin")),
                "CAREGIVER_RAPPORT,QUESTIONNAIRE",
                "caregiver_checkin",
                "heart",
                clamp01(cgUtil)
        ));

        candidates.sort(Comparator.comparingDouble(Candidate::score).reversed());

        List<Recommendation> selected = new ArrayList<>();
        for (int i = 0; i < Math.min(3, candidates.size()); i++) {
            Candidate c = candidates.get(i);
            String priority = (overallScore < 55.0 || c.score() >= 0.72)
                    ? "High"
                    : (c.score() >= 0.50 ? "Medium" : "Low");
            selected.add(Recommendation.builder()
                    .resident(resident)
                    .assessment(assessment)
                    .title(c.title())
                    .suggestedAction(c.action())
                    .reason(c.reason())
                    .rationale(c.reason())
                    .category(c.category())
                    .targetDomains(c.domains())
                    .adaptiveScore(Math.round(c.score() * 1000.0) / 1000.0)
                    .linkedActivityType(c.activityType())
                    .priority(priority)
                    .iconKey(c.iconKey())
                    .status("SUGGESTED")
                    .baselineWellnessBefore(overallScore)
                    .algorithmVersion(ADAPTIVE_REC_ALGO)
                    .active(true)
                    .build());
        }
        return selected;
    }

    private double outcomeBoost(Double historicalDelta) {
        if (historicalDelta == null) return 0.0;
        if (historicalDelta >= 5.0) return 0.16;
        if (historicalDelta > 0.0) return 0.08;
        if (historicalDelta <= -5.0) return -0.14;
        return 0.0;
    }

    private String buildDomainReason(String primaryDriver, boolean isDeficitActive, Double historicalDelta) {
        StringBuilder sb = new StringBuilder();
        sb.append(isDeficitActive ? "Prioritized for " + primaryDriver : "Maintenance support (" + primaryDriver + ")");
        if (historicalDelta != null) {
            sb.append(String.format(" • Prior post-intervention delta: %+.1f pts", historicalDelta));
        }
        return sb.toString();
    }

    private double clamp01(double v) {
        return Math.max(0.0, Math.min(1.0, v));
    }

    @Transactional(readOnly = true)
    public ApiResponse<List<AssessmentResponse>> getResidentAssessments(Long residentId) {
        List<Assessment> list = assessmentRepository.findByResidentIdOrderByCreatedAtDesc(residentId);
        List<AssessmentResponse> resList = list.stream().map(a -> {
            List<ContributingFactor> factors = contributingFactorRepository.findByAssessmentId(a.getId());
            List<Recommendation> recs = recommendationRepository.findByResidentIdAndActiveTrue(residentId);
            return mapToResponse(a, factors, recs);
        }).collect(Collectors.toList());

        return ApiResponse.ok(resList);
    }

    private Map<String, String> parseNegativeReasons(Assessment a) {
        Map<String, String> result = new LinkedHashMap<>();
        if (a.getNegativeReasonsJson() != null && !a.getNegativeReasonsJson().isBlank()) {
            try {
                ObjectMapper mapper = this.objectMapper != null ? this.objectMapper : new ObjectMapper();
                Map<String, String> parsed = mapper.readValue(
                        a.getNegativeReasonsJson(),
                        new TypeReference<Map<String, String>>() {}
                );
                if (parsed != null) {
                    for (Map.Entry<String, String> e : parsed.entrySet()) {
                        if (e.getKey() != null && e.getValue() != null && !e.getValue().trim().isEmpty()) {
                            result.put(e.getKey().trim(), e.getValue().trim());
                        }
                    }
                }
            } catch (Exception ignored) {}
        }
        if (result.isEmpty() && a.getAnswers() != null) {
            for (AssessmentAnswer ans : a.getAnswers()) {
                if (ans != null && ans.getAnswerText() != null && !ans.getAnswerText().trim().isEmpty()) {
                    String qKey = ans.getQuestionId() != null ? ans.getQuestionId().replaceAll("[^0-9]", "") : "";
                    if (!qKey.isEmpty()) {
                        result.put(qKey, ans.getAnswerText().trim());
                    }
                }
            }
        }
        return result;
    }

    private List<Integer> extractAdverseQuestionIds(Assessment a) {
        List<Integer> adverse = new ArrayList<>();
        if (a.getAnswers() != null) {
            for (AssessmentAnswer ans : a.getAnswers()) {
                if (ans != null && Integer.valueOf(1).equals(ans.getSelectedIndex()) && ans.getQuestionId() != null) {
                    String digits = ans.getQuestionId().replaceAll("[^0-9]", "");
                    if (!digits.isEmpty()) {
                        try {
                            adverse.add(Integer.parseInt(digits));
                        } catch (NumberFormatException ignored) {}
                    }
                }
            }
        }
        adverse.sort(Integer::compareTo);
        return adverse;
    }

    private AssessmentResponse mapToResponse(Assessment a, List<ContributingFactor> factors, List<Recommendation> recs) {
        Map<String, String> negativeReasons = parseNegativeReasons(a);
        List<Integer> adverseQuestionIds = extractAdverseQuestionIds(a);
        return AssessmentResponse.builder()
                .id(a.getId())
                .residentId(a.getResident().getId())
                .overallScore(a.getOverallScore())
                .emotionalScore(a.getEmotionalScore())
                .socialScore(a.getSocialScore())
                .status(a.getStatus())
                .riskLevel(a.getRiskLevel())
                .trajectory(a.getTrajectory())
                .encouragingMessage(a.getEncouragingMessage())
                .facialCheckIncluded(a.getFacialCheckIncluded())
                .voiceCheckIncluded(a.getVoiceCheckIncluded())
                .facialScore(a.getFacialScore())
                .facialConfidence(a.getFacialConfidence())
                .dominantEmotion(a.getDominantEmotion())
                .facialMissingReason(a.getFacialMissingReason())
                .vocalScore(a.getVocalScore())
                .speechRateWordsPerSec(a.getSpeechRateWordsPerSec())
                .responseLatencySec(a.getResponseLatencySec())
                .vocalMissingReason(a.getVocalMissingReason())
                .socialAuditLagDays(a.getSocialAuditLagDays())
                .questionnaireVersion(a.getQuestionnaireVersion())
                .languageCode(a.getLanguageCode())
                .assessedAtUtc(a.getAssessedAtUtc() != null ? a.getAssessedAtUtc().toString() : null)
                .timestamp(a.getCreatedAt())
                .negativeReasons(negativeReasons)
                .adverseQuestionIds(adverseQuestionIds)
                .contributingFactors(factors.stream().map(f -> AssessmentResponse.ContributingFactorDto.builder()
                        .title(f.getTitle())
                        .score(f.getScore())
                        .category(f.getCategory())
                        .description(f.getDescription())
                        .build()).collect(Collectors.toList()))
                .recommendations(recs.stream().map(r -> AssessmentResponse.RecommendationDto.builder()
                        .id(r.getId())
                        .title(r.getTitle())
                        .reason(r.getReason())
                        .priority(r.getPriority())
                        .suggestedAction(r.getSuggestedAction())
                        .iconKey(r.getIconKey())
                        .category(r.getCategory())
                        .rationale(r.getRationale())
                        .targetDomains(r.getTargetDomains())
                        .adaptiveScore(r.getAdaptiveScore())
                        .linkedActivityType(r.getLinkedActivityType())
                        .status(r.getStatus())
                        .baselineWellnessBefore(r.getBaselineWellnessBefore())
                        .postWellnessAfter(r.getPostWellnessAfter())
                        .outcomeDelta(r.getOutcomeDelta())
                        .algorithmVersion(r.getAlgorithmVersion())
                        .build()).collect(Collectors.toList()))
                .build();
    }
}
