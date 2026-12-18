package com.carevora.dto.assessment;

import com.carevora.enums.RiskLevel;
import com.carevora.enums.TrajectoryStatus;
import com.carevora.enums.WellnessStatus;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Map;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class AssessmentResponse {
    private Long id;
    private Long residentId;
    private Double overallScore;
    private Double emotionalScore;
    private Double socialScore;
    private WellnessStatus status;
    private RiskLevel riskLevel;
    private TrajectoryStatus trajectory;
    private String encouragingMessage;
    private Boolean facialCheckIncluded;
    private Boolean voiceCheckIncluded;
    private Double facialScore;
    private Double facialConfidence;
    private String dominantEmotion;
    private String facialMissingReason;
    private Double vocalScore;
    private Double speechRateWordsPerSec;
    private Double responseLatencySec;
    private String vocalMissingReason;
    private Double socialAuditLagDays;
    private String questionnaireVersion;
    private String languageCode;
    private String assessedAtUtc;
    private LocalDateTime timestamp;
    private Map<String, String> negativeReasons;
    private List<Integer> adverseQuestionIds;
    private List<ContributingFactorDto> contributingFactors;
    private List<RecommendationDto> recommendations;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class ContributingFactorDto {
        private String title;
        private Double score;
        private String description;
        private String category;
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class RecommendationDto {
        private Long id;
        private String title;
        private String reason;
        private String priority;
        private String suggestedAction;
        private String iconKey;
        private String category;
        private String rationale;
        private String targetDomains;
        private Double adaptiveScore;
        private String linkedActivityType;
        private String status;
        private Double baselineWellnessBefore;
        private Double postWellnessAfter;
        private Double outcomeDelta;
        private String algorithmVersion;
    }
}
