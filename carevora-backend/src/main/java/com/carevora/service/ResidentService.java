package com.carevora.service;

import com.carevora.dto.ApiResponse;
import com.carevora.dto.resident.ResidentProfileUpdateRequest;
import com.carevora.dto.resident.ResidentResponse;
import com.carevora.entity.Caregiver;
import com.carevora.entity.PrescriptionEntity;
import com.carevora.entity.Resident;
import com.carevora.entity.User;
import com.carevora.enums.UserRole;
import com.carevora.exception.ResourceNotFoundException;
import com.carevora.repository.AlertRepository;
import com.carevora.repository.CaregiverRepository;
import com.carevora.repository.PrescriptionRepository;
import com.carevora.repository.ResidentRepository;
import com.carevora.repository.UserRepository;
import com.carevora.security.SecurityUtils;
import lombok.RequiredArgsConstructor;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.stream.Collectors;

@Service
public class ResidentService {

    private final ResidentRepository residentRepository;
    private final AlertRepository alertRepository;
    private final UserRepository userRepository;
    private final CaregiverRepository caregiverRepository;
    private final com.carevora.repository.CognitiveAssessmentRepository cognitiveAssessmentRepository;
    private com.carevora.security.ResidentAccessControlService accessControlService;
    private PrescriptionRepository prescriptionRepository;

    @org.springframework.beans.factory.annotation.Autowired
    public ResidentService(
            ResidentRepository residentRepository,
            AlertRepository alertRepository,
            UserRepository userRepository,
            CaregiverRepository caregiverRepository,
            com.carevora.repository.CognitiveAssessmentRepository cognitiveAssessmentRepository) {
        this.residentRepository = residentRepository;
        this.alertRepository = alertRepository;
        this.userRepository = userRepository;
        this.caregiverRepository = caregiverRepository;
        this.cognitiveAssessmentRepository = cognitiveAssessmentRepository;
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    public void setAccessControlService(com.carevora.security.ResidentAccessControlService accessControlService) {
        this.accessControlService = accessControlService;
    }

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    public void setPrescriptionRepository(PrescriptionRepository prescriptionRepository) {
        this.prescriptionRepository = prescriptionRepository;
    }

    @Transactional(readOnly = true)
    public ApiResponse<List<ResidentResponse>> getAllResidents(String search) {
        Optional<User> currentUserOpt = SecurityUtils.getCurrentUser(userRepository);
        List<Resident> list;

        if (currentUserOpt.isEmpty()) {
            // Fallback for unauthenticated/system calls
            list = (search != null && !search.trim().isEmpty())
                    ? residentRepository.searchResidents(search.trim())
                    : residentRepository.findAll();
            return ApiResponse.ok(list.stream().map(this::mapToResponse).collect(Collectors.toList()));
        }

        User currentUser = currentUserOpt.get();
        UserRole role = currentUser.getRole();

        // 1. ADMIN: Can see all residents; DOCTOR: Strictly scoped to assigned facilities/residents
        if (role == UserRole.ADMIN) {
            if (search != null && !search.trim().isEmpty()) {
                list = residentRepository.searchResidents(search.trim());
            } else {
                list = residentRepository.findAll();
            }
        }
        else if (role == UserRole.DOCTOR) {
            List<Resident> candidates = (search != null && !search.trim().isEmpty())
                    ? residentRepository.searchResidents(search.trim())
                    : residentRepository.findAll();
            list = accessControlService != null
                    ? accessControlService.filterAccessibleResidents(currentUser, candidates)
                    : Collections.emptyList();
        }
        // 2. CAREGIVER: Can ONLY see elders who belong to their assigned Elder Home
        else if (role == UserRole.CAREGIVER) {
            Optional<Caregiver> caregiverOpt = caregiverRepository.findByUserId(currentUser.getId());
            if (caregiverOpt.isPresent() && caregiverOpt.get().getElderHome() != null) {
                Long homeId = caregiverOpt.get().getElderHome().getId();
                if (search != null && !search.trim().isEmpty()) {
                    list = residentRepository.searchResidentsByElderHomeId(search.trim(), homeId);
                } else {
                    list = residentRepository.findByElderHomeId(homeId);
                }
            } else {
                list = Collections.emptyList();
            }
        }
        // 3. ELDER: Cannot see other elders! Can only see themselves
        else if (role == UserRole.ELDER || role == UserRole.RESIDENT) {
            Optional<Resident> residentOpt = residentRepository.findByUserId(currentUser.getId());
            list = residentOpt.map(Collections::singletonList).orElseGet(Collections::emptyList);
        } else {
            list = Collections.emptyList();
        }

        List<ResidentResponse> responses = list.stream().map(this::mapToResponse).collect(Collectors.toList());
        return ApiResponse.ok(responses);
    }

    @Transactional(readOnly = true)
    public ApiResponse<ResidentResponse> getResidentById(Long id) {
        Resident resident = residentRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found with id: " + id));

        Optional<User> currentUserOpt = SecurityUtils.getCurrentUser(userRepository);
        if (currentUserOpt.isPresent()) {
            User currentUser = currentUserOpt.get();
            UserRole role = currentUser.getRole();

            // Caregiver can only inspect elders in their elder home
            if (role == UserRole.CAREGIVER) {
                Optional<Caregiver> caregiverOpt = caregiverRepository.findByUserId(currentUser.getId());
                if (caregiverOpt.isEmpty() || caregiverOpt.get().getElderHome() == null ||
                        resident.getElderHome() == null ||
                        !resident.getElderHome().getId().equals(caregiverOpt.get().getElderHome().getId())) {
                    throw new AccessDeniedException("Access denied: You can only view residents belonging to your assigned Elder Home.");
                }
            }
            // Elder cannot inspect other elders' profiles
            else if (role == UserRole.ELDER || role == UserRole.RESIDENT) {
                if (!resident.getUser().getId().equals(currentUser.getId())) {
                    throw new AccessDeniedException("Access denied: Elders are not authorized to view other elders' confidential records.");
                }
            }
            // Doctor must be explicitly assigned to resident or their ElderHome
            else if (role == UserRole.DOCTOR) {
                if (accessControlService != null) {
                    accessControlService.assertUserCanAccessResident(currentUser, resident);
                }
            }
        }

        return ApiResponse.ok(mapToResponse(resident));
    }

    @Transactional
    public ApiResponse<ResidentResponse> updateResidentProfile(Long id, ResidentProfileUpdateRequest req) {
        Resident resident = residentRepository.findById(id)
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found with id: " + id));

        Optional<User> currentUserOpt = SecurityUtils.getCurrentUser(userRepository);
        if (currentUserOpt.isPresent()) {
            User currentUser = currentUserOpt.get();
            UserRole role = currentUser.getRole();

            if (role == UserRole.ELDER || role == UserRole.RESIDENT) {
                throw new AccessDeniedException("Access denied: Only authorized caregivers, doctors, or administrators may update resident profile records.");
            }
            if (role == UserRole.CAREGIVER) {
                Optional<Caregiver> caregiverOpt = caregiverRepository.findByUserId(currentUser.getId());
                if (caregiverOpt.isEmpty() || caregiverOpt.get().getElderHome() == null ||
                        resident.getElderHome() == null ||
                        !resident.getElderHome().getId().equals(caregiverOpt.get().getElderHome().getId())) {
                    throw new AccessDeniedException("Access denied: You can only update residents belonging to your assigned Elder Home.");
                }
            } else if (role == UserRole.DOCTOR) {
                if (accessControlService != null) {
                    accessControlService.assertUserCanAccessResident(currentUser, resident);
                }
            }
        }

        if (req != null) {
            if (req.getFullName() != null && !req.getFullName().trim().isEmpty()) {
                String cleanedName = req.getFullName().trim().replaceAll("\\s+", " ");
                User user = resident.getUser();
                if (user != null) {
                    int firstSpace = cleanedName.indexOf(' ');
                    if (firstSpace > 0) {
                        user.setFirstName(truncate(cleanedName.substring(0, firstSpace).trim(), 60));
                        user.setLastName(truncate(cleanedName.substring(firstSpace + 1).trim(), 60));
                    } else {
                        user.setFirstName(truncate(cleanedName, 60));
                        user.setLastName("");
                    }
                    userRepository.save(user);
                }
            }

            if (req.getAge() != null && req.getAge() > 0 && req.getAge() <= 130) {
                resident.setAge(req.getAge());
            }
            if (req.getRoomNumber() != null && !req.getRoomNumber().trim().isEmpty()) {
                resident.setRoomNumber(truncate(req.getRoomNumber().trim(), 50));
            }
            if (req.getEducationYears() != null && req.getEducationYears() >= 0 && req.getEducationYears() <= 40) {
                resident.setEducationYears(req.getEducationYears());
            }
            if (req.getGender() != null) {
                resident.setGender(normalizeOptional(req.getGender(), 30));
            }
            if (req.getBloodGroup() != null) {
                resident.setBloodGroup(normalizeOptional(req.getBloodGroup(), 16));
            }
            if (req.getHomeGuardianName() != null) {
                resident.setHomeGuardianName(normalizeOptional(req.getHomeGuardianName(), 120));
            }
            if (req.getHomeGuardianRelationship() != null) {
                resident.setHomeGuardianRelationship(normalizeOptional(req.getHomeGuardianRelationship(), 60));
            }
            if (req.getHomeGuardianPhone() != null) {
                resident.setHomeGuardianPhone(normalizeOptional(req.getHomeGuardianPhone(), 40));
            }
            if (req.getEmergencyContactName() != null) {
                resident.setEmergencyContactName(normalizeOptional(req.getEmergencyContactName(), 120));
            }
            if (req.getEmergencyContactPhone() != null) {
                String normalizedPhone = normalizeOptional(req.getEmergencyContactPhone(), 40);
                resident.setEmergencyContactPhone(normalizedPhone);
                resident.setEmergencyContact(normalizedPhone);
            }
            if (req.getMedicalConditions() != null) {
                resident.setMedicalConditions(normalizeOptional(req.getMedicalConditions(), 4000));
            }
            if (req.getAllergies() != null) {
                resident.setAllergies(normalizeOptional(req.getAllergies(), 300));
            }
            if (req.getAssignedCaregiverName() != null) {
                resident.setAssignedCaregiverName(normalizeOptional(req.getAssignedCaregiverName(), 120));
            }
            if (req.getPastOccupation() != null) {
                resident.setPastOccupation(normalizeOptional(req.getPastOccupation(), 500));
            }
            if (req.getAdditionalNotes() != null) {
                resident.setAdditionalNotes(normalizeOptional(req.getAdditionalNotes(), 4000));
            }
        }

        Resident saved = residentRepository.save(resident);
        return ApiResponse.ok(mapToResponse(saved), "Resident profile updated successfully");
    }

    private String normalizeOptional(String value, int maxLen) {
        if (value == null) {
            return null;
        }
        String trimmed = value.trim();
        if (trimmed.isEmpty()) {
            return null;
        }
        return truncate(trimmed, maxLen);
    }

    private String truncate(String value, int maxLen) {
        if (value == null || value.length() <= maxLen) {
            return value;
        }
        return value.substring(0, maxLen);
    }

    private String resolveAssignedCaregiverName(Resident r, Long homeId) {
        if (r.getAssignedCaregiverName() != null && !r.getAssignedCaregiverName().trim().isEmpty()) {
            return r.getAssignedCaregiverName().trim();
        }
        if (homeId != null && caregiverRepository != null) {
            try {
                List<Caregiver> caregivers = caregiverRepository.findByElderHomeIdWithUser(homeId);
                for (Caregiver cg : caregivers) {
                    if (cg.getUser() != null && cg.getUser().getFullName() != null) {
                        String fullName = cg.getUser().getFullName().trim();
                        if (!fullName.isEmpty()) {
                            return fullName;
                        }
                    }
                }
            } catch (Exception ignored) {
                // Keep fallback safe if caregiver lookup fails
            }
        }
        return null;
    }

    private String resolveEmergencyPhone(Resident r) {
        if (r.getEmergencyContactPhone() != null && !r.getEmergencyContactPhone().trim().isEmpty()) {
            return r.getEmergencyContactPhone().trim();
        }
        if (r.getEmergencyContact() != null && !r.getEmergencyContact().trim().isEmpty()) {
            return r.getEmergencyContact().trim();
        }
        return null;
    }

    private List<String> resolveActiveMedications(Long residentId) {
        if (prescriptionRepository == null || residentId == null) {
            return Collections.emptyList();
        }
        try {
            List<PrescriptionEntity> prescriptions = prescriptionRepository.findByResidentIdWithResident(residentId);
            Set<String> active = new LinkedHashSet<>();
            for (PrescriptionEntity p : prescriptions) {
                if (p == null || p.getMedicineName() == null || p.getMedicineName().trim().isEmpty()) {
                    continue;
                }
                String status = p.getStatus();
                if (status != null && !status.trim().isEmpty() && !"active".equalsIgnoreCase(status.trim())) {
                    continue;
                }
                String med = p.getMedicineName().trim();
                if (p.getStrength() != null && !p.getStrength().trim().isEmpty()) {
                    med = med + " " + p.getStrength().trim();
                }
                active.add(med);
            }
            return new ArrayList<>(active);
        } catch (Exception ignored) {
            return Collections.emptyList();
        }
    }

    public ResidentResponse mapToResponse(Resident r) {
        int unreadAlerts = (int) alertRepository.findByResidentIdOrderByCreatedAtDesc(r.getId())
                .stream().filter(a -> !a.getIsRead()).count();

        Long homeId = r.getElderHome() != null ? r.getElderHome().getId() : null;
        String homeName = r.getElderHome() != null ? r.getElderHome().getName() : null;

        Double realCognitiveScore = null;
        java.time.LocalDateTime latestAssessmentDateTime = r.getLastAssessmentDate();

        if (cognitiveAssessmentRepository != null) {
            List<com.carevora.entity.CognitiveAssessment> cogList =
                    cognitiveAssessmentRepository.findByResidentIdOrderByCreatedAtDesc(r.getId());
            if (!cogList.isEmpty()) {
                realCognitiveScore = cogList.get(0).getAcrfScore();
                if (cogList.get(0).getCreatedAt() != null) {
                    if (latestAssessmentDateTime == null || cogList.get(0).getCreatedAt().isAfter(latestAssessmentDateTime)) {
                        latestAssessmentDateTime = cogList.get(0).getCreatedAt();
                    }
                }
            }
        }

        String displayName = r.getUser() != null && r.getUser().getFullName() != null
                ? r.getUser().getFullName().trim()
                : "Resident";

        return ResidentResponse.builder()
                .id(r.getId())
                .userId(r.getUser().getId())
                .name(displayName)
                .age(r.getAge())
                .educationYears(r.getEducationYears())
                .roomNumber(r.getRoomNumber())
                .avatarUrl(r.getUser().getAvatarUrl())
                .currentStatus(r.getCurrentStatus())
                .riskLevel(r.getRiskLevel())
                .trajectory(r.getTrajectory())
                .emotionalScore(r.getEmotionalScore())
                .socialScore(r.getSocialScore())
                .cognitiveScore(realCognitiveScore)
                .lastAssessmentDate(latestAssessmentDateTime)
                .unreadAlertsCount(unreadAlerts)
                .elderHomeId(homeId)
                .elderHomeName(homeName)
                .gender(r.getGender())
                .bloodGroup(r.getBloodGroup())
                .homeGuardianName(r.getHomeGuardianName())
                .homeGuardianRelationship(r.getHomeGuardianRelationship())
                .homeGuardianPhone(r.getHomeGuardianPhone())
                .emergencyContact(r.getEmergencyContact())
                .emergencyContactName(r.getEmergencyContactName())
                .emergencyContactPhone(resolveEmergencyPhone(r))
                .medicalConditions(r.getMedicalConditions())
                .allergies(r.getAllergies())
                .assignedCaregiverName(resolveAssignedCaregiverName(r, homeId))
                .pastOccupation(r.getPastOccupation())
                .additionalNotes(r.getAdditionalNotes())
                .activeMedications(resolveActiveMedications(r.getId()))
                .build();
    }
}
