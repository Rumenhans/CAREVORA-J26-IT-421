package com.carevora.service;

import com.carevora.dto.ApiResponse;
import com.carevora.dto.assessment.AssessmentResponse;
import com.carevora.dto.assessment.AssessmentSubmissionRequest;
import com.carevora.entity.Assessment;
import com.carevora.entity.AssessmentAnswer;
import com.carevora.entity.ContributingFactor;
import com.carevora.entity.Recommendation;
import com.carevora.entity.Resident;
import com.carevora.enums.RiskLevel;
import com.carevora.enums.TrajectoryStatus;
import com.carevora.enums.WellnessStatus;
import com.carevora.exception.BadRequestException;
import com.carevora.exception.ResourceNotFoundException;
import com.carevora.repository.AssessmentRepository;
import com.carevora.repository.ContributingFactorRepository;
import com.carevora.repository.RecommendationRepository;
import com.carevora.repository.ResidentRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class AssessmentService {

    private final AssessmentRepository assessmentRepository;
    private final ResidentRepository residentRepository;
    private final ContributingFactorRepository contributingFactorRepository;
    private final RecommendationRepository recommendationRepository;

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
                .build();

        List<AssessmentAnswer> answers = new ArrayList<>();
        for (int i = 0; i < request.getAnswers().size(); i++) {
            answers.add(AssessmentAnswer.builder()
                    .assessment(assessment)
                    .questionId("q" + (i + 1))
                    .selectedIndex(request.getAnswers().get(i))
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

        // Create Recommendations
        Recommendation rec1 = Recommendation.builder()
                .resident(resident)
                .assessment(savedAssessment)
                .title("Afternoon Garden Walk")
                .reason("Fresh air and light walking help sustain your calm mood.")
                .priority("Low")
                .suggestedAction("Take a gentle 15-minute courtyard stroll")
                .iconKey("walk")
                .build();
        recommendationRepository.save(rec1);

        return ApiResponse.ok(mapToResponse(savedAssessment, factors, List.of(rec1)), "Assessment submitted successfully");
    }

    public ApiResponse<List<AssessmentResponse>> getResidentAssessments(Long residentId) {
        List<Assessment> list = assessmentRepository.findByResidentIdOrderByCreatedAtDesc(residentId);
        List<AssessmentResponse> resList = list.stream().map(a -> {
            List<ContributingFactor> factors = contributingFactorRepository.findByAssessmentId(a.getId());
            List<Recommendation> recs = recommendationRepository.findByResidentIdAndActiveTrue(residentId);
            return mapToResponse(a, factors, recs);
        }).collect(Collectors.toList());

        return ApiResponse.ok(resList);
    }

    private AssessmentResponse mapToResponse(Assessment a, List<ContributingFactor> factors, List<Recommendation> recs) {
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
                .timestamp(a.getCreatedAt())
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
                        .build()).collect(Collectors.toList()))
                .build();
    }
}
