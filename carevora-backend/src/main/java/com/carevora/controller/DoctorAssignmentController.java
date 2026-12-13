package com.carevora.controller;

import com.carevora.dto.ApiResponse;
import com.carevora.entity.DoctorAssignment;
import com.carevora.entity.ElderHome;
import com.carevora.entity.Resident;
import com.carevora.entity.User;
import com.carevora.enums.UserRole;
import com.carevora.exception.BadRequestException;
import com.carevora.exception.ResourceNotFoundException;
import com.carevora.repository.DoctorAssignmentRepository;
import com.carevora.repository.ElderHomeRepository;
import com.carevora.repository.ResidentRepository;
import com.carevora.repository.UserRepository;
import com.carevora.security.SecurityUtils;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/admin/doctor-assignments")
@RequiredArgsConstructor
@PreAuthorize("hasRole('ADMIN')")
@Tag(name = "Doctor Assignments", description = "ADMIN-only management of Doctor-to-Facility and Doctor-to-Resident authorizations")
public class DoctorAssignmentController {

    private final DoctorAssignmentRepository doctorAssignmentRepository;
    private final UserRepository userRepository;
    private final ElderHomeRepository elderHomeRepository;
    private final ResidentRepository residentRepository;

    @PostMapping
    @Operation(summary = "Assign a DOCTOR user to an Elder Home and/or specific Resident (ADMIN only)")
    public ResponseEntity<ApiResponse<Map<String, Object>>> assignDoctor(@RequestBody Map<String, Long> body) {
        Long doctorUserId = body.get("doctorUserId");
        Long elderHomeId = body.get("elderHomeId");
        Long residentId = body.get("residentId");
        if (doctorUserId == null || (elderHomeId == null && residentId == null)) {
            throw new BadRequestException("doctorUserId and at least one of elderHomeId or residentId are required");
        }

        User doctor = userRepository.findById(doctorUserId)
                .orElseThrow(() -> new ResourceNotFoundException("Doctor user not found: " + doctorUserId));
        if (doctor.getRole() != UserRole.DOCTOR) {
            throw new BadRequestException("Target user does not have DOCTOR role");
        }

        ElderHome home = elderHomeId != null
                ? elderHomeRepository.findById(elderHomeId)
                        .orElseThrow(() -> new ResourceNotFoundException("ElderHome not found: " + elderHomeId))
                : null;
        Resident resident = residentId != null
                ? residentRepository.findById(residentId)
                        .orElseThrow(() -> new ResourceNotFoundException("Resident not found: " + residentId))
                : null;

        Long adminId = SecurityUtils.getCurrentUser(userRepository).map(User::getId).orElse(null);

        DoctorAssignment saved = doctorAssignmentRepository.save(DoctorAssignment.builder()
                .doctorUser(doctor)
                .elderHome(home)
                .resident(resident)
                .active(true)
                .assignedByUserId(adminId)
                .build());

        return ResponseEntity.ok(ApiResponse.ok(toDto(saved), "Doctor assignment recorded"));
    }

    @GetMapping("/doctor/{doctorUserId}")
    @Operation(summary = "List active assignments for a doctor (ADMIN only)")
    public ResponseEntity<ApiResponse<List<Map<String, Object>>>> listDoctorAssignments(@PathVariable Long doctorUserId) {
        List<Map<String, Object>> list = doctorAssignmentRepository.findByDoctorUserIdAndActiveTrue(doctorUserId)
                .stream()
                .map(this::toDto)
                .toList();
        return ResponseEntity.ok(ApiResponse.ok(list, "Doctor assignments retrieved"));
    }

    @DeleteMapping("/{assignmentId}")
    @Operation(summary = "Revoke a doctor assignment (ADMIN only)")
    public ResponseEntity<ApiResponse<Map<String, Object>>> revokeAssignment(@PathVariable Long assignmentId) {
        DoctorAssignment assignment = doctorAssignmentRepository.findById(assignmentId)
                .orElseThrow(() -> new ResourceNotFoundException("Doctor assignment not found: " + assignmentId));
        assignment.setActive(false);
        DoctorAssignment saved = doctorAssignmentRepository.save(assignment);
        return ResponseEntity.ok(ApiResponse.ok(toDto(saved), "Doctor assignment revoked"));
    }

    private Map<String, Object> toDto(DoctorAssignment a) {
        Map<String, Object> dto = new LinkedHashMap<>();
        dto.put("id", a.getId());
        dto.put("doctorUserId", a.getDoctorUser().getId());
        dto.put("elderHomeId", a.getElderHome() != null ? a.getElderHome().getId() : null);
        dto.put("residentId", a.getResident() != null ? a.getResident().getId() : null);
        dto.put("active", a.getActive());
        dto.put("assignedAtUtc", a.getAssignedAt() != null ? a.getAssignedAt().toString() : null);
        return dto;
    }
}
