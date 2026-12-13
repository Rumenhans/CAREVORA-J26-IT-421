package com.carevora.controller;

import com.carevora.dto.ApiResponse;
import com.carevora.service.MedicationService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/medications")
@Tag(name = "Medications", description = "Doctor prescriptions and live medicine board administration endpoints")
public class MedicationController {

    private final MedicationService medicationService;

    public MedicationController(MedicationService medicationService) {
        this.medicationService = medicationService;
    }

    @GetMapping("/board")
    @Operation(summary = "Get all prescriptions and scheduled dose events for the user's scope")
    public ResponseEntity<ApiResponse<Map<String, Object>>> getMedicationBoard() {
        return ResponseEntity.ok(medicationService.getMedicationBoard());
    }

    @PostMapping("/prescriptions")
    @PreAuthorize("hasAnyRole('CAREGIVER', 'DOCTOR', 'ADMIN')")
    @Operation(summary = "Create and persist a prescription and automatically schedule its daily doses")
    public ResponseEntity<ApiResponse<Map<String, Object>>> createPrescription(
            @RequestBody Map<String, Object> body
    ) {
        return ResponseEntity.ok(medicationService.createPrescription(body));
    }

    @PutMapping("/prescriptions/{id}/stop")
    @PreAuthorize("hasAnyRole('CAREGIVER', 'DOCTOR', 'ADMIN')")
    @Operation(summary = "Stop an active prescription and remove future pending doses")
    public ResponseEntity<ApiResponse<Map<String, Object>>> stopPrescription(
            @PathVariable Long id,
            @RequestBody(required = false) Map<String, Object> body
    ) {
        return ResponseEntity.ok(medicationService.stopPrescription(id, body));
    }

    @PutMapping("/doses/{id}/status")
    @PreAuthorize("hasAnyRole('CAREGIVER', 'DOCTOR', 'ADMIN')")
    @Operation(summary = "Update a single dose administration status (given, refused, held, missed, pending)")
    public ResponseEntity<ApiResponse<Map<String, Object>>> updateDoseStatus(
            @PathVariable Long id,
            @RequestBody Map<String, Object> body
    ) {
        return ResponseEntity.ok(medicationService.updateDoseStatus(id, body));
    }

    @PutMapping("/doses/mark-slot-given")
    @PreAuthorize("hasAnyRole('CAREGIVER', 'DOCTOR', 'ADMIN')")
    @Operation(summary = "Mark all pending doses for a resident in a specific slot and date as given")
    public ResponseEntity<ApiResponse<List<Map<String, Object>>>> markSlotGiven(
            @RequestBody Map<String, Object> body
    ) {
        return ResponseEntity.ok(medicationService.markSlotGiven(body));
    }
}
