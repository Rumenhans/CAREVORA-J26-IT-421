package com.carevora.controller;

import com.carevora.dto.ApiResponse;
import com.carevora.service.ConsentAndErasureService;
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
@Tag(name = "Consent & Data Governance", description = "Persistent resident/guardian consent lifecycle and ADMIN right-to-erasure workflows")
public class ConsentAndErasureController {

    private final ConsentAndErasureService consentAndErasureService;

    @PostMapping("/consents")
    @Operation(summary = "Record versioned resident or guardian consent for a modality scope")
    public ResponseEntity<ApiResponse<Map<String, Object>>> recordConsent(
            @PathVariable Long residentId,
            @RequestBody Map<String, String> body
    ) {
        return ResponseEntity.ok(consentAndErasureService.recordConsent(
                residentId,
                body.get("consentVersion"),
                body.get("modalityScope"),
                body.get("authorizedBy"),
                body.get("guardianName"),
                body.get("ercProtocolId"),
                body.get("expiresAtUtc")
        ));
    }

    @PostMapping("/consents/{consentId}/withdraw")
    @Operation(summary = "Withdraw an active resident consent while preserving immutable audit history")
    public ResponseEntity<ApiResponse<Map<String, Object>>> withdrawConsent(
            @PathVariable Long residentId,
            @PathVariable Long consentId,
            @RequestBody(required = false) Map<String, String> body
    ) {
        String reason = body != null ? body.get("reason") : null;
        return ResponseEntity.ok(consentAndErasureService.withdrawConsent(residentId, consentId, reason));
    }

    @GetMapping("/consents")
    @Operation(summary = "Retrieve chronological consent audit history for a resident")
    public ResponseEntity<ApiResponse<List<Map<String, Object>>>> getConsentHistory(
            @PathVariable Long residentId
    ) {
        return ResponseEntity.ok(consentAndErasureService.getConsentHistory(residentId));
    }

    @GetMapping("/consents/status")
    @Operation(summary = "Check whether a resident has active, non-expired, non-withdrawn consent for a scope")
    public ResponseEntity<ApiResponse<Map<String, Object>>> getConsentStatus(
            @PathVariable Long residentId,
            @RequestParam(defaultValue = "ALL") String scope
    ) {
        return ResponseEntity.ok(consentAndErasureService.getConsentStatus(residentId, scope));
    }

    @DeleteMapping("/erasure")
    @PreAuthorize("hasRole('ADMIN')")
    @Operation(summary = "Execute ADMIN-authorized right-to-erasure for resident emotional, social, and biometric data")
    public ResponseEntity<ApiResponse<Map<String, Object>>> eraseResidentData(
            @PathVariable Long residentId,
            @RequestParam(required = false) String reason
    ) {
        return ResponseEntity.ok(consentAndErasureService.eraseResidentData(residentId, reason));
    }
}
