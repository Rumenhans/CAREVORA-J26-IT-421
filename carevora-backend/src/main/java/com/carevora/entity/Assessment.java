package com.carevora.entity;

import com.carevora.enums.RiskLevel;
import com.carevora.enums.TrajectoryStatus;
import com.carevora.enums.WellnessStatus;
import jakarta.persistence.*;

import lombok.*;
import org.hibernate.annotations.CreationTimestamp;

import java.time.Instant;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;

@Entity
@Table(name = "assessments")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class Assessment {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "resident_id", nullable = false)
    private Resident resident;

    @Column(name = "overall_score", nullable = false)
    private Double overallScore;

    @Column(name = "emotional_score", nullable = false)
    private Double emotionalScore;

    @Column(name = "social_score")
    private Double socialScore;

    @Enumerated(EnumType.STRING)
    @Column(name = "status", nullable = false, length = 30)
    private WellnessStatus status;

    @Enumerated(EnumType.STRING)
    @Column(name = "risk_level", nullable = false, length = 30)
    private RiskLevel riskLevel;

    @Enumerated(EnumType.STRING)
    @Column(name = "trajectory", nullable = false, length = 30)
    private TrajectoryStatus trajectory;

    @Column(name = "encouraging_message", length = 500)
    private String encouragingMessage;

    @Column(name = "facial_check_included")
    @Builder.Default
    private Boolean facialCheckIncluded = false;

    @Column(name = "voice_check_included")
    @Builder.Default
    private Boolean voiceCheckIncluded = false;

    @Column(name = "facial_score")
    private Double facialScore;

    @Column(name = "facial_confidence")
    private Double facialConfidence;

    @Column(name = "dominant_emotion", length = 40)
    private String dominantEmotion;

    @Column(name = "facial_probabilities_json", length = 600)
    private String facialProbabilitiesJson;

    @Column(name = "facial_missing_reason", length = 40)
    private String facialMissingReason;

    @Column(name = "vocal_score")
    private Double vocalScore;

    @Column(name = "vocal_positive_score")
    private Double vocalPositiveScore;

    @Column(name = "vocal_stress_score")
    private Double vocalStressScore;

    @Column(name = "speech_rate_words_per_sec")
    private Double speechRateWordsPerSec;

    @Column(name = "response_latency_sec")
    private Double responseLatencySec;

    @Column(name = "vocal_missing_reason", length = 40)
    private String vocalMissingReason;

    @Column(name = "social_audit_lag_days")
    private Double socialAuditLagDays;

    @Column(name = "questionnaire_version", length = 60)
    @Builder.Default
    private String questionnaireVersion = "UCLA-CAREVORA-Q10-V1";

    @Column(name = "language_code", length = 12)
    @Builder.Default
    private String languageCode = "en";

    @Column(name = "assessed_at_utc")
    private Instant assessedAtUtc;

    @Column(name = "negative_reasons_json", columnDefinition = "TEXT")
    private String negativeReasonsJson;

    @OneToMany(mappedBy = "assessment", cascade = CascadeType.ALL, orphanRemoval = true)
    @Builder.Default
    private List<AssessmentAnswer> answers = new ArrayList<>();

    @CreationTimestamp
    @Column(name = "created_at", updatable = false)
    private LocalDateTime createdAt;

    @PrePersist
    protected void onCreateUtc() {
        if (this.assessedAtUtc == null) {
            this.assessedAtUtc = Instant.now();
        }
    }
}
