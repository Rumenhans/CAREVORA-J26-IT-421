package com.carevora.controller;

import com.carevora.dto.ApiResponse;
import com.carevora.security.ResidentAccessControlService;
import com.carevora.service.AiMlService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.Map;

@RestController
@RequestMapping("/api/ai")
@RequiredArgsConstructor
@Tag(name = "AI/ML Integration", description = "Endpoints connecting future ML models and RALPA algorithms")
public class AiMlController {

    private final AiMlService aiMlService;
    private final ResidentAccessControlService accessControlService;
    private com.carevora.service.ConsentAndErasureService consentAndErasureService;

    @org.springframework.beans.factory.annotation.Autowired(required = false)
    public void setConsentAndErasureService(com.carevora.service.ConsentAndErasureService consentAndErasureService) {
        this.consentAndErasureService = consentAndErasureService;
    }

    @GetMapping("/trajectory/{residentId}")
    @Operation(summary = "Get RALPA predicted trajectory for resident")
    public ResponseEntity<ApiResponse<Map<String, Object>>> getTrajectory(@PathVariable Long residentId) {
        accessControlService.assertCanAccessResident(residentId);
        if (consentAndErasureService != null) {
            consentAndErasureService.assertActiveConsent(residentId, "QUESTIONNAIRE");
        }
        return ResponseEntity.ok(aiMlService.predictTrajectory(residentId));
    }

    @GetMapping("/ralpa-evaluation")
    @PreAuthorize("hasAnyRole('CAREGIVER', 'DOCTOR', 'ADMIN')")
    @Operation(summary = "Get verified RALPA comparative benchmark, ablation study, and dataset transparency results")
    public ResponseEntity<ApiResponse<Map<String, Object>>> getRalpaEvaluation() {
        return ResponseEntity.ok(aiMlService.getRalpaEvaluationResults());
    }
}
