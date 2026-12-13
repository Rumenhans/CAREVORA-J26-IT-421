package com.carevora.repository;

import com.carevora.entity.ElderDailyActivity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

@Repository
public interface ElderDailyActivityRepository extends JpaRepository<ElderDailyActivity, Long> {
    List<ElderDailyActivity> findByResidentIdAndActivityDate(Long residentId, LocalDate activityDate);

    List<ElderDailyActivity> findByResidentIdAndActivityDateBetweenOrderByActivityDateDesc(
            Long residentId,
            LocalDate startDate,
            LocalDate endDate
    );

    List<ElderDailyActivity> findByResidentIdInAndActivityDate(List<Long> residentIds, LocalDate activityDate);

    List<ElderDailyActivity> findByActivityDate(LocalDate activityDate);

    Optional<ElderDailyActivity> findByResidentIdAndActivityDateAndPeriodAndActivityType(
            Long residentId,
            LocalDate activityDate,
            String period,
            String activityType
    );
}
