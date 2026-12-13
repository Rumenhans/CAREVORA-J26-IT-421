package com.carevora.controller;

import com.carevora.dto.ApiResponse;
import com.carevora.service.ClinicalValidationAndResearchService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/residents/{residentId}")
@RequiredArgsConstructor
@Tag(name = "Clinical Validation & Research Export", description = "UCLA-3/GDS-15 ground-truth scale capture and pseudonymized longitudinal research export")
public class ClinicalValidationAndResearchController {

    private final ClinicalValidationAndResearchService clinicalValidationAndResearchService;

    @PostMapping("/clinical-references")
    @PreAuthorize("hasAnyRole('DOCTOR', 'CAREGIVER', 'ADMIN')")
    @Operation(summary = "Record validated external UCLA-3 (3-9) or GDS-15 (0-15) clinical reference scale")
    public ResponseEntity<ApiResponse<Map<String, Object>>> recordClinicalReference(
            @PathVariable Long residentId,
            @RequestBody Map<String, Object> body
    ) {
        Integer ucla3 = body.get("ucla3Score") instanceof Number n ? n.intValue() : null;
        Integer gds15 = body.get("gds15Score") instanceof Number n ? n.intValue() : null;
        Long linkedAssessmentId = body.get("linkedAssessmentId") instanceof Number n ? n.longValue() : null;
        String notes = body.get("clinicalNotes") != null ? body.get("clinicalNotes").toString() : null;
        String assessedAtUtc = body.get("assessedAtUtc") != null ? body.get("assessedAtUtc").toString() : null;
        return ResponseEntity.ok(clinicalValidationAndResearchService.recordClinicalReference(
                residentId, ucla3, gds15, linkedAssessmentId, notes, assessedAtUtc
        ));
    }

    @GetMapping("/clinical-references")
    @PreAuthorize("hasAnyRole('DOCTOR', 'CAREGIVER', 'ADMIN')")
    @Operation(summary = "List recorded external UCLA-3 / GDS-15 reference scores for a resident")
    public ResponseEntity<ApiResponse<List<Map<String, Object>>>> getClinicalReferences(
            @PathVariable Long residentId
    ) {
        return ResponseEntity.ok(clinicalValidationAndResearchService.getClinicalReferences(residentId));
    }

    @GetMapping("/research-export")
    @PreAuthorize("hasAnyRole('DOCTOR', 'CAREGIVER', 'ADMIN')")
    @Operation(summary = "Export pseudonymized longitudinal dataset (carevora_real_longitudinal_v1) requiring active RESEARCH_EXPORT consent")
    public ResponseEntity<ApiResponse<Map<String, Object>>> exportDeidentifiedDataset(
            @PathVariable Long residentId
    ) {
        return ResponseEntity.ok(clinicalValidationAndResearchService.exportDeidentifiedDataset(residentId));
    }
}
