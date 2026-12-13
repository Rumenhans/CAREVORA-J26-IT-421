package com.carevora.service;

import com.carevora.dto.ApiResponse;
import com.carevora.entity.Caregiver;
import com.carevora.entity.DoseEventEntity;
import com.carevora.entity.PrescriptionEntity;
import com.carevora.entity.Resident;
import com.carevora.entity.User;
import com.carevora.enums.UserRole;
import com.carevora.exception.ResourceNotFoundException;
import com.carevora.repository.CaregiverRepository;
import com.carevora.repository.DoseEventRepository;
import com.carevora.repository.PrescriptionRepository;
import com.carevora.repository.ResidentRepository;
import com.carevora.repository.UserRepository;
import com.carevora.security.SecurityUtils;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.*;
import java.util.stream.Collectors;

@Service
public class MedicationService {

    private final PrescriptionRepository prescriptionRepository;
    private final DoseEventRepository doseEventRepository;
    private final ResidentRepository residentRepository;
    private final UserRepository userRepository;
    private final CaregiverRepository caregiverRepository;
    private com.carevora.security.ResidentAccessControlService accessControlService;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    public void setAccessControlService(com.carevora.security.ResidentAccessControlService accessControlService) {
        this.accessControlService = accessControlService;
    }

    public MedicationService(
            PrescriptionRepository prescriptionRepository,
            DoseEventRepository doseEventRepository,
            ResidentRepository residentRepository,
            UserRepository userRepository,
            CaregiverRepository caregiverRepository
    ) {
        this.prescriptionRepository = prescriptionRepository;
        this.doseEventRepository = doseEventRepository;
        this.residentRepository = residentRepository;
        this.userRepository = userRepository;
        this.caregiverRepository = caregiverRepository;
    }

    @Transactional(readOnly = true)
    public ApiResponse<Map<String, Object>> getMedicationBoard() {
        Optional<User> currentUserOpt = SecurityUtils.getCurrentUser(userRepository);
        List<PrescriptionEntity> prescriptions;
        List<DoseEventEntity> doseEvents;

        if (currentUserOpt.isEmpty()) {
            prescriptions = prescriptionRepository.findAllWithResident();
            doseEvents = doseEventRepository.findAllWithRefs();
        } else {
            User user = currentUserOpt.get();
            UserRole role = user.getRole();
            if (role == UserRole.ADMIN) {
                prescriptions = prescriptionRepository.findAllWithResident();
                doseEvents = doseEventRepository.findAllWithRefs();
            } else if (role == UserRole.DOCTOR) {
                if (accessControlService != null) {
                    prescriptions = prescriptionRepository.findAllWithResident().stream()
                            .filter(p -> {
                                if (p.getResident() == null) return false;
                                try {
                                    accessControlService.assertUserCanAccessResident(user, p.getResident());
                                    return true;
                                } catch (org.springframework.security.access.AccessDeniedException ex) {
                                    return false;
                                }
                            }).collect(Collectors.toList());
                    doseEvents = doseEventRepository.findAllWithRefs().stream()
                            .filter(d -> {
                                if (d.getResident() == null) return false;
                                try {
                                    accessControlService.assertUserCanAccessResident(user, d.getResident());
                                    return true;
                                } catch (org.springframework.security.access.AccessDeniedException ex) {
                                    return false;
                                }
                            }).collect(Collectors.toList());
                } else {
                    prescriptions = Collections.emptyList();
                    doseEvents = Collections.emptyList();
                }
            } else if (role == UserRole.CAREGIVER) {
                Optional<Caregiver> cg = caregiverRepository.findByUserId(user.getId());
                if (cg.isPresent() && cg.get().getElderHome() != null) {
                    Long homeId = cg.get().getElderHome().getId();
                    prescriptions = prescriptionRepository.findByElderHomeIdWithResident(homeId);
                    doseEvents = doseEventRepository.findByElderHomeIdWithRefs(homeId);
                } else {
                    prescriptions = Collections.emptyList();
                    doseEvents = Collections.emptyList();
                }
            } else {
                Optional<Resident> resOpt = residentRepository.findByUserId(user.getId());
                if (resOpt.isPresent()) {
                    Long rId = resOpt.get().getId();
                    prescriptions = prescriptionRepository.findByResidentIdWithResident(rId);
                    doseEvents = doseEventRepository.findByResidentIdWithRefs(rId);
                } else {
                    prescriptions = Collections.emptyList();
                    doseEvents = Collections.emptyList();
                }
            }
        }

        Map<String, Object> payload = new LinkedHashMap<>();
        payload.put("prescriptions", prescriptions.stream().map(this::mapPrescription).collect(Collectors.toList()));
        payload.put("doseEvents", doseEvents.stream().map(this::mapDoseEvent).collect(Collectors.toList()));
        return ApiResponse.ok(payload);
    }

    @Transactional
    public ApiResponse<Map<String, Object>> createPrescription(Map<String, Object> body) {
        Long residentId = parseLong(body.get("residentId"));
        if (residentId == null) {
            return ApiResponse.error("Resident ID is required", "VALIDATION_ERROR");
        }
        Resident resident = residentRepository.findById(residentId)
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found: " + residentId));
        if (accessControlService != null) {
            accessControlService.assertCanAccessResident(resident.getId());
        }

        String medicineName = str(body.get("medicineName"), "").trim();
        if (medicineName.isEmpty()) {
            return ApiResponse.error("Medicine name is required", "VALIDATION_ERROR");
        }

        Optional<User> currentUserOpt = SecurityUtils.getCurrentUser(userRepository);
        String defaultActor = currentUserOpt.map(User::getFullName).orElse("Care Specialist");

        String doctorName = str(body.get("doctorName"), defaultActor).trim();
        if (doctorName.isEmpty()) doctorName = defaultActor;
        String enteredBy = str(body.get("enteredBy"), defaultActor).trim();

        LocalDate startDate = parseDate(body.get("startDate"), LocalDate.now());
        int durationDays = Math.max(1, Math.min(365, parseInt(body.get("durationDays"), 7)));
        LocalDate endDate = startDate.plusDays(durationDays - 1L);

        double morning = parseDouble(body.get("morningDose"), 0.0);
        double afternoon = parseDouble(body.get("afternoonDose"), 0.0);
        double evening = parseDouble(body.get("eveningDose"), 0.0);
        double night = parseDouble(body.get("nightDose"), 0.0);

        PrescriptionEntity rx = PrescriptionEntity.builder()
                .resident(resident)
                .doctorName(doctorName)
                .enteredBy(enteredBy)
                .medicineName(medicineName)
                .strength(str(body.get("strength"), "500mg"))
                .form(str(body.get("form"), "tablet"))
                .doseAmount(str(body.get("doseAmount"), "1 tablet"))
                .morningDose(morning)
                .afternoonDose(afternoon)
                .eveningDose(evening)
                .nightDose(night)
                .mealTiming(str(body.get("mealTiming"), "afterMeal"))
                .startDate(startDate)
                .durationDays(durationDays)
                .endDate(endDate)
                .instructions(str(body.get("instructions"), ""))
                .prescriptionType(str(body.get("prescriptionType"), "regular"))
                .status("active")
                .build();

        PrescriptionEntity savedRx = prescriptionRepository.save(rx);

        // Generate persisted dose schedule events across the prescription duration
        int generateDays = Math.min(durationDays, 30);
        List<DoseEventEntity> toCreate = new ArrayList<>();
        for (int i = 0; i < generateDays; i++) {
            LocalDate day = startDate.plusDays(i);
            if (morning > 0) toCreate.add(buildDose(savedRx, resident, day, "morning"));
            if (afternoon > 0) toCreate.add(buildDose(savedRx, resident, day, "afternoon"));
            if (evening > 0) toCreate.add(buildDose(savedRx, resident, day, "evening"));
            if (night > 0) toCreate.add(buildDose(savedRx, resident, day, "night"));
        }
        List<DoseEventEntity> savedDoses = doseEventRepository.saveAll(toCreate);

        Map<String, Object> result = new LinkedHashMap<>();
        result.put("prescription", mapPrescription(savedRx));
        result.put("doseEvents", savedDoses.stream().map(this::mapDoseEvent).collect(Collectors.toList()));
        return ApiResponse.ok(result, "Prescription saved and scheduled successfully");
    }

    @Transactional
    public ApiResponse<Map<String, Object>> stopPrescription(Long id, Map<String, Object> body) {
        PrescriptionEntity rx = prescriptionRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Prescription not found: " + id));
        if (accessControlService != null && rx.getResident() != null) {
            accessControlService.assertCanAccessResident(rx.getResident().getId());
        }
        rx.setStatus("stopped");
        rx.setStopReason(str(body != null ? body.get("reason") : null, "Stopped by care team"));
        prescriptionRepository.save(rx);

        // Remove future pending doses so stopped medicines disappear from upcoming board slots
        LocalDate today = LocalDate.now();
        List<DoseEventEntity> pending = doseEventRepository.findByPrescriptionIdAndStatus(id, "pending");
        List<DoseEventEntity> futurePending = pending.stream()
                .filter(d -> !d.getDoseDate().isBefore(today))
                .collect(Collectors.toList());
        if (!futurePending.isEmpty()) {
            doseEventRepository.deleteAll(futurePending);
        }

        return ApiResponse.ok(mapPrescription(rx), "Prescription stopped successfully");
    }

    @Transactional
    public ApiResponse<Map<String, Object>> updateDoseStatus(Long doseId, Map<String, Object> body) {
        DoseEventEntity dose = doseEventRepository.findById(doseId)
                .orElseThrow(() -> new ResourceNotFoundException("Dose event not found: " + doseId));
        if (accessControlService != null && dose.getResident() != null) {
            accessControlService.assertCanAccessResident(dose.getResident().getId());
        }

        Optional<User> currentUserOpt = SecurityUtils.getCurrentUser(userRepository);
        String defaultActor = currentUserOpt.map(User::getFullName).orElse("Caregiver");

        String newStatus = str(body.get("status"), "given");
        String givenBy = str(body.get("givenBy"), defaultActor);
        String note = body.get("note") != null ? body.get("note").toString() : null;

        dose.setStatus(newStatus);
        dose.setGivenBy(givenBy);
        dose.setGivenAt(LocalDateTime.now());
        dose.setNote(note);

        DoseEventEntity saved = doseEventRepository.save(dose);
        return ApiResponse.ok(mapDoseEvent(saved), "Dose status updated");
    }

    @Transactional
    public ApiResponse<List<Map<String, Object>>> markSlotGiven(Map<String, Object> body) {
        Long residentId = parseLong(body.get("residentId"));
        String slot = str(body.get("slot"), "").trim().toLowerCase();
        LocalDate date = parseDate(body.get("date"), LocalDate.now());
        if (residentId == null || slot.isEmpty()) {
            return ApiResponse.error("residentId and slot are required", "VALIDATION_ERROR");
        }
        if (accessControlService != null) {
            accessControlService.assertCanAccessResident(residentId);
        }

        Optional<User> currentUserOpt = SecurityUtils.getCurrentUser(userRepository);
        String defaultActor = currentUserOpt.map(User::getFullName).orElse("Caregiver");
        String givenBy = str(body.get("givenBy"), defaultActor);

        List<DoseEventEntity> events = doseEventRepository.findByResidentIdAndDoseDateAndSlot(residentId, date, slot);
        LocalDateTime now = LocalDateTime.now();
        for (DoseEventEntity d : events) {
            if ("pending".equalsIgnoreCase(d.getStatus())) {
                d.setStatus("given");
                d.setGivenBy(givenBy);
                d.setGivenAt(now);
            }
        }
        List<DoseEventEntity> saved = doseEventRepository.saveAll(events);
        return ApiResponse.ok(
                saved.stream().map(this::mapDoseEvent).collect(Collectors.toList()),
                "All doses in slot marked as given"
        );
    }

    private DoseEventEntity buildDose(PrescriptionEntity rx, Resident resident, LocalDate date, String slot) {
        return DoseEventEntity.builder()
                .prescription(rx)
                .resident(resident)
                .doseDate(date)
                .slot(slot)
                .status("pending")
                .build();
    }

    private Map<String, Object> mapPrescription(PrescriptionEntity p) {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("id", p.getId());
        m.put("residentId", p.getResident() != null ? p.getResident().getId() : null);
        m.put("doctorName", p.getDoctorName());
        m.put("enteredBy", p.getEnteredBy());
        m.put("medicineName", p.getMedicineName());
        m.put("strength", p.getStrength());
        m.put("form", p.getForm());
        m.put("doseAmount", p.getDoseAmount());
        m.put("morningDose", p.getMorningDose());
        m.put("afternoonDose", p.getAfternoonDose());
        m.put("eveningDose", p.getEveningDose());
        m.put("nightDose", p.getNightDose());
        m.put("mealTiming", p.getMealTiming());
        m.put("startDate", p.getStartDate() != null ? p.getStartDate().toString() : null);
        m.put("durationDays", p.getDurationDays());
        m.put("endDate", p.getEndDate() != null ? p.getEndDate().toString() : null);
        m.put("instructions", p.getInstructions());
        m.put("prescriptionType", p.getPrescriptionType());
        m.put("status", p.getStatus());
        m.put("stopReason", p.getStopReason());
        m.put("createdAt", p.getCreatedAt() != null ? p.getCreatedAt().toString() : null);
        return m;
    }

    private Map<String, Object> mapDoseEvent(DoseEventEntity d) {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("id", d.getId());
        m.put("prescriptionId", d.getPrescription() != null ? d.getPrescription().getId() : null);
        m.put("residentId", d.getResident() != null ? d.getResident().getId() : null);
        m.put("doseDate", d.getDoseDate() != null ? d.getDoseDate().toString() : null);
        m.put("slot", d.getSlot());
        m.put("status", d.getStatus());
        m.put("givenBy", d.getGivenBy());
        m.put("givenAt", d.getGivenAt() != null ? d.getGivenAt().toString() : null);
        m.put("note", d.getNote());
        return m;
    }

    private String str(Object v, String def) {
        if (v == null) return def;
        String s = v.toString();
        return s.isEmpty() ? def : s;
    }

    private Long parseLong(Object v) {
        if (v == null) return null;
        if (v instanceof Number n) return n.longValue();
        try {
            return Long.parseLong(v.toString().trim());
        } catch (Exception e) {
            return null;
        }
    }

    private int parseInt(Object v, int def) {
        if (v == null) return def;
        if (v instanceof Number n) return n.intValue();
        try {
            return Integer.parseInt(v.toString().trim());
        } catch (Exception e) {
            return def;
        }
    }

    private double parseDouble(Object v, double def) {
        if (v == null) return def;
        if (v instanceof Number n) return n.doubleValue();
        try {
            return Double.parseDouble(v.toString().trim());
        } catch (Exception e) {
            return def;
        }
    }

    private LocalDate parseDate(Object v, LocalDate def) {
        if (v == null) return def;
        try {
            String raw = v.toString().trim();
            if (raw.length() >= 10) raw = raw.substring(0, 10);
            return LocalDate.parse(raw);
        } catch (Exception e) {
            return def;
        }
    }
}
