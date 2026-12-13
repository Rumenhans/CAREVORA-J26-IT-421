package com.carevora.security;

import com.carevora.entity.Caregiver;
import com.carevora.entity.DoctorAssignment;
import com.carevora.entity.Resident;
import com.carevora.entity.User;
import com.carevora.enums.UserRole;
import com.carevora.exception.ResourceNotFoundException;
import com.carevora.repository.CaregiverRepository;
import com.carevora.repository.DoctorAssignmentRepository;
import com.carevora.repository.ResidentRepository;
import com.carevora.repository.UserRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.stereotype.Service;

import java.util.HashSet;
import java.util.List;
import java.util.Optional;
import java.util.Set;

/**
 * Centralized least-privilege resident & facility authorization guard (Phase 4B/4D).
 *
 * Role Boundaries:
 *  - ADMIN: Administrative privileges across facilities (including data erasure & doctor assignments).
 *  - DOCTOR: Scoped strictly to explicitly assigned ElderHomes or Residents via DoctorAssignment.
 *  - CAREGIVER: Scoped strictly to their assigned ElderHome.
 *  - ELDER / RESIDENT: Scoped strictly to self (resident.user.id == currentUser.id).
 *
 * Logging rule: Never log resident PII (names, emails, notes, biometrics); log numeric IDs only.
 */
@Service
@RequiredArgsConstructor
@Slf4j
public class ResidentAccessControlService {

    private final UserRepository userRepository;
    private final ResidentRepository residentRepository;
    private final CaregiverRepository caregiverRepository;
    private final DoctorAssignmentRepository doctorAssignmentRepository;

    /**
     * Verifies the currently authenticated user is authorized to read or submit data
     * for the specified residentId.
     */
    public User assertCanAccessResident(Long residentId) {
        User currentUser = requireAuthenticatedUser();
        Resident resident = residentRepository.findById(residentId)
                .orElseThrow(() -> new ResourceNotFoundException("Resident not found with id: " + residentId));

        assertUserCanAccessResident(currentUser, resident);
        return currentUser;
    }

    /**
     * Verifies an already-loaded User against an already-loaded Resident.
     */
    public void assertUserCanAccessResident(User currentUser, Resident resident) {
        if (currentUser == null) {
            throw new AccessDeniedException("Authentication is required to access resident data");
        }
        if (resident == null) {
            throw new ResourceNotFoundException("Resident not found");
        }

        UserRole role = currentUser.getRole();
        if (role == UserRole.ADMIN) {
            return;
        }

        if (role == UserRole.DOCTOR) {
            if (!doctorCanAccessResident(currentUser.getId(), resident)) {
                log.warn("Denied unassigned DOCTOR access: userId={} -> residentId={}",
                        currentUser.getId(), resident.getId());
                throw new AccessDeniedException("Doctor is not assigned to this resident or their elder home");
            }
            return;
        }

        if (role == UserRole.CAREGIVER) {
            Optional<Caregiver> cgOpt = caregiverRepository.findByUserId(currentUser.getId());
            if (cgOpt.isEmpty() || cgOpt.get().getElderHome() == null || resident.getElderHome() == null) {
                log.warn("Denied caregiver userId={} access to residentId={} due to missing elder home assignment",
                        currentUser.getId(), resident.getId());
                throw new AccessDeniedException("Caregiver is not assigned to this resident's elder home");
            }
            Long cgHomeId = cgOpt.get().getElderHome().getId();
            Long resHomeId = resident.getElderHome().getId();
            if (!cgHomeId.equals(resHomeId)) {
                log.warn("Denied cross-facility access: caregiver userId={} (home={}) -> residentId={} (home={})",
                        currentUser.getId(), cgHomeId, resident.getId(), resHomeId);
                throw new AccessDeniedException("Caregiver is not authorized to access residents of another elder home");
            }
            return;
        }

        if (role == UserRole.ELDER || role == UserRole.RESIDENT) {
            if (resident.getUser() == null || !resident.getUser().getId().equals(currentUser.getId())) {
                log.warn("Denied cross-resident IDOR attempt: userId={} -> residentId={}",
                        currentUser.getId(), resident.getId());
                throw new AccessDeniedException("Residents may only access their own records");
            }
            return;
        }

        throw new AccessDeniedException("Unauthorized role for resident access");
    }

    /**
     * Verifies elder-home scoped access (e.g., collaborative game lobby/invites per ElderHome).
     */
    public User assertCanAccessElderHome(Long elderHomeId) {
        User currentUser = requireAuthenticatedUser();
        UserRole role = currentUser.getRole();

        if (role == UserRole.ADMIN) {
            return currentUser;
        }
        if (role == UserRole.DOCTOR) {
            if (elderHomeId == null || !doctorAssignmentRepository.existsByDoctorUserIdAndElderHomeIdAndActiveTrue(currentUser.getId(), elderHomeId)) {
                throw new AccessDeniedException("Doctor is not assigned to elderHomeId=" + elderHomeId);
            }
            return currentUser;
        }
        if (role == UserRole.CAREGIVER) {
            Optional<Caregiver> cgOpt = caregiverRepository.findByUserId(currentUser.getId());
            if (cgOpt.isEmpty() || cgOpt.get().getElderHome() == null || !cgOpt.get().getElderHome().getId().equals(elderHomeId)) {
                throw new AccessDeniedException("Caregiver is not authorized for elderHomeId=" + elderHomeId);
            }
            return currentUser;
        }
        if (role == UserRole.ELDER || role == UserRole.RESIDENT) {
            Optional<Resident> resOpt = residentRepository.findByUserId(currentUser.getId());
            if (resOpt.isEmpty() || resOpt.get().getElderHome() == null || !resOpt.get().getElderHome().getId().equals(elderHomeId)) {
                throw new AccessDeniedException("Elder is not authorized for elderHomeId=" + elderHomeId);
            }
            return currentUser;
        }
        throw new AccessDeniedException("Unauthorized role for elder home access");
    }

    public boolean doctorCanAccessResident(Long doctorUserId, Resident resident) {
        if (doctorUserId == null || resident == null) {
            return false;
        }
        if (doctorAssignmentRepository.existsByDoctorUserIdAndResidentIdAndActiveTrue(doctorUserId, resident.getId())) {
            return true;
        }
        return resident.getElderHome() != null
                && doctorAssignmentRepository.existsByDoctorUserIdAndElderHomeIdAndActiveTrue(
                        doctorUserId, resident.getElderHome().getId());
    }

    public Set<Long> getDoctorAssignedHomeIds(Long doctorUserId) {
        Set<Long> homeIds = new HashSet<>();
        for (DoctorAssignment da : doctorAssignmentRepository.findByDoctorUserIdAndActiveTrue(doctorUserId)) {
            if (da.getElderHome() != null) {
                homeIds.add(da.getElderHome().getId());
            }
        }
        return homeIds;
    }

    public Set<Long> getDoctorAssignedResidentIds(Long doctorUserId) {
        Set<Long> residentIds = new HashSet<>();
        for (DoctorAssignment da : doctorAssignmentRepository.findByDoctorUserIdAndActiveTrue(doctorUserId)) {
            if (da.getResident() != null) {
                residentIds.add(da.getResident().getId());
            }
        }
        return residentIds;
    }

    public List<Resident> filterAccessibleResidents(User currentUser, List<Resident> candidates) {
        if (currentUser == null || candidates == null) {
            return List.of();
        }
        if (currentUser.getRole() == UserRole.ADMIN) {
            return candidates;
        }
        return candidates.stream()
                .filter(r -> {
                    try {
                        assertUserCanAccessResident(currentUser, r);
                        return true;
                    } catch (AccessDeniedException ex) {
                        return false;
                    }
                })
                .toList();
    }

    /**
     * Strictly restricts irreversible resident data erasure to ADMIN role.
     */
    public User assertCanEraseResidentData(Long residentId) {
        User currentUser = requireAuthenticatedUser();
        if (!residentRepository.existsById(residentId)) {
            throw new ResourceNotFoundException("Resident not found with id: " + residentId);
        }
        if (currentUser.getRole() != UserRole.ADMIN) {
            log.warn("Denied data erasure attempt by non-admin userId={} (role={}) on residentId={}",
                    currentUser.getId(), currentUser.getRole(), residentId);
            throw new AccessDeniedException("Only ADMIN role is authorized to execute resident data erasure");
        }
        return currentUser;
    }

    private User requireAuthenticatedUser() {
        return SecurityUtils.getCurrentUser(userRepository)
                .orElseThrow(() -> new AccessDeniedException("Authentication is required to access resident data"));
    }
}
