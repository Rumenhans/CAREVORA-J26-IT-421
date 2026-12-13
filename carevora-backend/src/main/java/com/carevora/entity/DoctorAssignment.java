package com.carevora.entity;

import jakarta.persistence.*;
import lombok.*;
import org.hibernate.annotations.CreationTimestamp;

import java.time.Instant;

/**
 * Explicit Doctor-to-ElderHome and/or Doctor-to-Resident assignment record (Phase 4D).
 * Removes implicit global DOCTOR access across unrelated facilities and residents.
 */
@Entity
@Table(name = "doctor_assignments")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class DoctorAssignment {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "doctor_user_id", nullable = false)
    private User doctorUser;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "elder_home_id")
    private ElderHome elderHome;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "resident_id")
    private Resident resident;

    @Column(nullable = false)
    @Builder.Default
    private Boolean active = true;

    @Column(name = "assigned_by_user_id")
    private Long assignedByUserId;

    @CreationTimestamp
    @Column(name = "assigned_at_utc", updatable = false)
    private Instant assignedAt;
}
