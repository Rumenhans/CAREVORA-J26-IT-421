package com.carevora.entity;

import jakarta.persistence.*;
import lombok.*;
import org.hibernate.annotations.CreationTimestamp;

import java.time.Instant;

/**
 * External validated clinical reference scale assessments (e.g., UCLA-3, GDS-15)
 * recorded by authorized clinicians for future ground-truth empirical validation.
 * CAREVORA remains non-diagnostic; these clinician-recorded reference scores provide
 * non-circular ground truth benchmarking aligned with carevora_real_longitudinal_v1.
 */
@Entity
@Table(name = "clinician_reference_assessments")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class ClinicianReferenceAssessment {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "resident_id", nullable = false)
    private Resident resident;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "linked_assessment_id")
    private Assessment linkedAssessment;

    @Column(name = "recorded_by_user_id", nullable = false)
    private Long recordedByUserId;

    @Column(name = "recorded_by_name", length = 120)
    private String recordedByName;

    @Column(name = "recorded_by_role", length = 40)
    private String recordedByRole;

    @Column(name = "scale_type", nullable = false, length = 30)
    private String scaleType; // UCLA_3, GDS_15, BOTH

    @Column(name = "ucla3_score")
    private Integer ucla3Score; // 3 (low loneliness) to 9 (severe loneliness)

    @Column(name = "gds15_score")
    private Integer gds15Score; // 0 (normal) to 15 (severe depressive symptoms)

    @Column(name = "clinical_severity_label", length = 60)
    private String clinicalSeverityLabel;

    @Column(name = "clinical_notes", length = 500)
    private String clinicalNotes;

    @Column(name = "assessed_at_utc", nullable = false)
    private Instant assessedAtUtc;

    @CreationTimestamp
    @Column(name = "created_at", updatable = false)
    private Instant createdAt;

    @PrePersist
    protected void ensureUtc() {
        if (this.assessedAtUtc == null) {
            this.assessedAtUtc = Instant.now();
        }
    }
}
