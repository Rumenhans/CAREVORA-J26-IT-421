package com.carevora.entity;

import com.carevora.enums.RiskLevel;
import com.carevora.enums.TrajectoryStatus;
import com.carevora.enums.WellnessStatus;
import jakarta.persistence.*;
import lombok.*;
import org.hibernate.annotations.CreationTimestamp;
import org.hibernate.annotations.UpdateTimestamp;

import java.time.LocalDate;
import java.time.LocalDateTime;

@Entity
@Table(name = "residents")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
@com.fasterxml.jackson.annotation.JsonIgnoreProperties({"hibernateLazyInitializer", "handler"})
public class Resident {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @OneToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "user_id", nullable = false, unique = true)
    @com.fasterxml.jackson.annotation.JsonIgnoreProperties({"hibernateLazyInitializer", "handler", "passwordHash"})
    private User user;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "elder_home_id")
    @com.fasterxml.jackson.annotation.JsonIgnoreProperties({"hibernateLazyInitializer", "handler"})
    private ElderHome elderHome;

    @Column(name = "room_number", nullable = false, length = 50)
    private String roomNumber;

    @Column(name = "date_of_birth")
    private LocalDate dateOfBirth;

    @Column(name = "age")
    private Integer age;

    @Column(name = "education_years")
    private Integer educationYears;

    @Column(name = "emergency_contact", length = 100)
    private String emergencyContact;

    @Column(name = "gender", length = 30)
    private String gender;

    @Column(name = "blood_group", length = 16)
    private String bloodGroup;

    @Column(name = "home_guardian_name", length = 120)
    private String homeGuardianName;

    @Column(name = "home_guardian_relationship", length = 60)
    private String homeGuardianRelationship;

    @Column(name = "home_guardian_phone", length = 40)
    private String homeGuardianPhone;

    @Column(name = "emergency_contact_name", length = 120)
    private String emergencyContactName;

    @Column(name = "emergency_contact_phone", length = 40)
    private String emergencyContactPhone;

    @Column(name = "medical_conditions", columnDefinition = "TEXT")
    private String medicalConditions;

    @Column(name = "allergies", length = 300)
    private String allergies;

    @Column(name = "assigned_caregiver_name", length = 120)
    private String assignedCaregiverName;

    @Column(name = "past_occupation", length = 500)
    private String pastOccupation;

    @Column(name = "additional_notes", columnDefinition = "TEXT")
    private String additionalNotes;

    @Enumerated(EnumType.STRING)
    @Column(name = "current_status", length = 30)
    @Builder.Default
    private WellnessStatus currentStatus = WellnessStatus.LOOKING_GOOD;

    @Enumerated(EnumType.STRING)
    @Column(name = "risk_level", length = 30)
    @Builder.Default
    private RiskLevel riskLevel = RiskLevel.LOW;

    @Enumerated(EnumType.STRING)
    @Column(name = "trajectory", length = 30)
    @Builder.Default
    private TrajectoryStatus trajectory = TrajectoryStatus.IMPROVING;

    @Column(name = "emotional_score")
    private Double emotionalScore;

    @Column(name = "social_score")
    private Double socialScore;

    @Column(name = "cognitive_score")
    private Double cognitiveScore;

    @Column(name = "research_subject_id", length = 64)
    private String researchSubjectId;

    @Column(name = "last_assessment_date")
    private LocalDateTime lastAssessmentDate;

    @CreationTimestamp
    @Column(name = "created_at", updatable = false)
    private LocalDateTime createdAt;

    @UpdateTimestamp
    @Column(name = "updated_at")
    private LocalDateTime updatedAt;
}
