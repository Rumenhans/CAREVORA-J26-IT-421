package com.carevora.repository;

import com.carevora.entity.ResidentConsent;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface ResidentConsentRepository extends JpaRepository<ResidentConsent, Long> {

    List<ResidentConsent> findByResidentIdOrderByGrantedAtDesc(Long residentId);

    long deleteByResidentId(Long residentId);
}
