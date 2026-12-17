package com.carevora.controller;

import com.carevora.dto.ApiResponse;
import com.carevora.exception.BadRequestException;
import com.carevora.security.ResidentAccessControlService;
import com.carevora.service.AiMlService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import lombok.RequiredArgsConstructor;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RequestPart;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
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

    @PostMapping(value = "/analyze-audio", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    @Operation(summary = "Consent-verified trusted proxy for vocal emotion analysis from recorded WAV audio")
    public ResponseEntity<Map<String, Object>> analyzeAudio(
            @RequestParam("residentId") Long residentId,
            @RequestPart("file") MultipartFile file,
            @RequestParam(value = "speaker_profile", required = false) String speakerProfile,
            @RequestParam(value = "spoken_text", required = false) String spokenText,
            @RequestParam(value = "pilot_opt_in", required = false, defaultValue = "false") boolean pilotOptIn
    ) throws IOException {
        assertTrustedVocalAccess(residentId);
        if (file == null || file.isEmpty()) {
            throw new BadRequestException("Audio file must not be empty");
        }
        Map<String, Object> result = aiMlService.proxyAnalyzeAudio(
                residentId,
                file.getBytes(),
                file.getOriginalFilename(),
                speakerProfile,
                spokenText,
                pilotOptIn
        );
        return ResponseEntity.ok(result);
    }

    @PostMapping(value = "/analyze-audio-json", consumes = MediaType.APPLICATION_JSON_VALUE)
    @Operation(summary = "Consent-verified trusted proxy for vocal emotion analysis from JSON payload")
    public ResponseEntity<Map<String, Object>> analyzeAudioJson(
            @RequestParam(value = "residentId", required = false) Long residentIdParam,
            @RequestParam(value = "pilot_opt_in", required = false, defaultValue = "false") boolean pilotOptIn,
            @RequestBody Map<String, Object> body
    ) {
        Long residentId = residentIdParam;
        if (residentId == null && body != null && body.get("resident_id") instanceof Number num) {
            residentId = num.longValue();
        } else if (residentId == null && body != null && body.get("residentId") instanceof Number num) {
            residentId = num.longValue();
        }
        assertTrustedVocalAccess(residentId);
        Map<String, Object> result = aiMlService.proxyAnalyzeAudioJson(residentId, body, pilotOptIn);
        return ResponseEntity.ok(result);
    }

    @PostMapping(value = "/enroll-voice", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    @Operation(summary = "Consent-verified trusted proxy for elder speaker baseline voice enrollment (RAM-only)")
    public ResponseEntity<Map<String, Object>> enrollVoice(
            @RequestParam("residentId") Long residentId,
            @RequestPart("file") MultipartFile file,
            @RequestParam(value = "pilot_opt_in", required = false, defaultValue = "false") boolean pilotOptIn
    ) throws IOException {
        assertTrustedVocalAccess(residentId);
        if (file == null || file.isEmpty()) {
            throw new BadRequestException("Enrollment audio file must not be empty");
        }
        Map<String, Object> result = aiMlService.proxyEnrollVoice(
                residentId,
                file.getBytes(),
                file.getOriginalFilename(),
                pilotOptIn
        );
        return ResponseEntity.ok(result);
    }

    private void assertTrustedVocalAccess(Long residentId) {
        if (residentId == null) {
            throw new BadRequestException("residentId is required");
        }
        accessControlService.assertCanAccessResident(residentId);
        if (consentAndErasureService == null) {
            throw new AccessDeniedException("Server-side VOCAL consent verification service is unavailable");
        }
        consentAndErasureService.assertActiveConsent(residentId, "VOCAL");
    }
}
