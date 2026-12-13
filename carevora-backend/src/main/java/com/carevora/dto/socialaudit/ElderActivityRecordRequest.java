package com.carevora.dto.socialaudit;

import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ElderActivityRecordRequest {
    private Long residentId;

    private LocalDate activityDate;

    /**
     * morning, afternoon, or night (defaults from current server hour if omitted).
     */
    private String period;

    @NotBlank(message = "Activity type is required")
    private String activityType;

    @Min(value = 0, message = "Duration delta cannot be negative")
    private Integer durationSecondsDelta;

    private Boolean completed;

    private String details;

    @Min(value = 0, message = "Calls delta cannot be negative")
    private Integer callsDelta;

    @Min(value = 0, message = "Peer interactions delta cannot be negative")
    private Integer peerInteractionsDelta;

    private String mealCompany;
}
