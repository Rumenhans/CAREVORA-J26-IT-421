package com.carevora.dto.assessment;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class AssessmentSubmissionRequest {
    @NotNull(message = "Resident ID is required")
    private Long residentId;

    @NotNull(message = "Answers cannot be empty")
    @Size(min = 10, max = 10, message = "Exactly 10 questionnaire answers are required")
    private List<
            @NotNull(message = "Questionnaire answer cannot be null")
            @Min(value = 0, message = "Questionnaire answer must be either 0 (favorable) or 1 (adverse)")
            @Max(value = 1, message = "Questionnaire answer must be either 0 (favorable) or 1 (adverse)")
            Integer> answers;

    @Builder.Default
    private Boolean includeFacialCheck = false;

    @Builder.Default
    private Boolean includeVoiceCheck = false;

    private Double facialScore;
    private Double vocalScore;
    private String dominantEmotion;
    private Double facialConfidence;
}
