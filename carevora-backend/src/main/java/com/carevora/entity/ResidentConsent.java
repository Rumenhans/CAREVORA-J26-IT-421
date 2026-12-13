package com.carevora.entity;

import jakarta.persistence.*;
import lombok.*;
import org.hibernate.annotations.CreationTimestamp;
import org.hibernate.annotations.UpdateTimestamp;

import java.time.Instant;

/**
 * Persistent, auditable consent record per resident and modality scope (Phase 4B).
 * Supports resident self-authorization, legal-guardian authorization, versioning,
 * UTC timestamps, and immutable withdrawal audit history.
 */
@Entity
@Table(name = "resident_consents")
@Getter
@Setter
@NoArgsConstructor
@AllArgsConstructor
@Builder
public class ResidentConsent {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @ManyToOne(fetch = FetchType.LAZY)
    @JoinColumn(name = "resident_id", nullable = false)
    private Resident resident;

    @Column(name = "consent_version", nullable = false, length = 40)
    private String consentVersion;

    @Column(name = "modality_scope", nullable = false, length = 50)
    private String modalityScope; // ALL, QUESTIONNAIRE, FACIAL, VOCAL, SOCIAL_AUDIT, RESEARCH_EXPORT

    @Column(name = "authorized_by", nullable = false, length = 40)
    private String authorizedBy; // RESIDENT, LEGAL_GUARDIAN, POWER_OF_ATTORNEY

    @Column(name = "guardian_name", length = 120)
    private String guardianName;

    @Column(name = "recorded_by_user_id", nullable = false)
    private Long recordedByUserId;

    @Column(name = "status", nullable = false, length = 20)
    @Builder.Default
    private String status = "GRANTED"; // GRANTED or WITHDRAWN

    @Column(name = "granted_at_utc", nullable = false)
    private Instant grantedAt;

    @Column(name = "expires_at_utc")
    private Instant expiresAt;

    @Column(name = "withdrawn_at_utc")
    private Instant withdrawnAt;

    @Column(name = "withdrawal_reason", length = 300)
    private String withdrawalReason;

    @Column(name = "erc_protocol_id", length = 80)
    private String ercProtocolId;

    @CreationTimestamp
    @Column(name = "created_at", updatable = false)
    private Instant createdAt;

    @UpdateTimestamp
    @Column(name = "updated_at")
    private Instant updatedAt;
}
