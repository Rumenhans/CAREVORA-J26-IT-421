package com.carevora.entity;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import jakarta.persistence.*;
import lombok.*;
import org.hibernate.annotations.UpdateTimestamp;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Entity
@Table(
        name = "elder_daily_activities",
        uniqueConstraints = @UniqueConstraint(
                name = "uk_elder_daily_activity_slot",
                columnNames = {"resident_id", "activity_date", "period", "activity_type"}
        )
)
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
@JsonIgnoreProperties({"hibernateLazyInitializer", "handler"})
public class ElderDailyActivity {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "resident_id", nullable = false)
    @JsonIgnoreProperties({"hibernateLazyInitializer", "handler"})
    private Resident resident;

    @Column(name = "activity_date", nullable = false)
    private LocalDate activityDate;

    @Column(name = "period", nullable = false, length = 20)
    private String period; // morning, afternoon, night

    @Column(name = "activity_type", nullable = false, length = 40)
    private String activityType; // music, reading, creative, meal, games, emotional, cognitive, rest, hydration, calls

    @Column(name = "duration_seconds", nullable = false)
    @Builder.Default
    private Integer durationSeconds = 0;

    @Column(name = "completed", nullable = false)
    @Builder.Default
    private Boolean completed = false;

    @Column(name = "details", length = 500)
    private String details;

    @Column(name = "calls_count", nullable = false)
    @Builder.Default
    private Integer callsCount = 0;

    @Column(name = "peer_interactions_count", nullable = false)
    @Builder.Default
    private Integer peerInteractionsCount = 0;

    @Column(name = "meal_company", length = 50)
    private String mealCompany;

    @UpdateTimestamp
    @Column(name = "updated_at")
    private LocalDateTime updatedAt;
}
