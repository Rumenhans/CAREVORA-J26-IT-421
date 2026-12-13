package com.carevora.repository;

import com.carevora.entity.DoctorAssignment;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface DoctorAssignmentRepository extends JpaRepository<DoctorAssignment, Long> {

    List<DoctorAssignment> findByDoctorUserIdAndActiveTrue(Long doctorUserId);

    boolean existsByDoctorUserIdAndResidentIdAndActiveTrue(Long doctorUserId, Long residentId);

    boolean existsByDoctorUserIdAndElderHomeIdAndActiveTrue(Long doctorUserId, Long elderHomeId);

    long deleteByResidentId(Long residentId);
}
