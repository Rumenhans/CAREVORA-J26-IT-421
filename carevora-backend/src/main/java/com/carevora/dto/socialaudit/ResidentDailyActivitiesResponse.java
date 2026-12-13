package com.carevora.dto.socialaudit;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ResidentDailyActivitiesResponse {
    private Long residentId;
    private String residentName;
    private String date;
    private List<ActivitySlotItem> morningActivities;
    private List<ActivitySlotItem> afternoonActivities;
    private List<ActivitySlotItem> nightActivities;
    private int callsCount;
    private int peerInteractionsCount;
    private String mealCompany;
    private Double autoSocialScore;
    private String autoPeerLevel;
    private String autoSummary;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class ActivitySlotItem {
        private String activityType;
        private int durationSeconds;
        private boolean completed;
        private String details;
        private String updatedAt;
    }
}
