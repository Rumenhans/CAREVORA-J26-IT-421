package com.carevora.repository;

import com.carevora.entity.ClinicianReferenceAssessment;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface ClinicianReferenceAssessmentRepository extends JpaRepository<ClinicianReferenceAssessment, Long> {
    List<ClinicianReferenceAssessment> findByResidentIdOrderByAssessedAtUtcDesc(Long residentId);
}
