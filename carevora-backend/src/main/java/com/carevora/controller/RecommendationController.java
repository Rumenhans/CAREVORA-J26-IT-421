package com.carevora.controller;

import com.carevora.dto.ApiResponse;
import com.carevora.dto.assessment.AssessmentResponse;
import com.carevora.entity.Assessment;
import com.carevora.entity.Recommendation;
import com.carevora.entity.Resident;
import com.carevora.exception.BadRequestException;
import com.carevora.exception.ResourceNotFoundException;
import com.carevora.repository.AssessmentRepository;
import com.carevora.repository.RecommendationRepository;
import com.carevora.repository.ResidentRepository;
import com.carevora.security.ResidentAccessControlService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.tags.Tag;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;

import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/recommendations")
@RequiredArgsConstructor
@Tag(name = "Adaptive Recommendations", description = "Domain-adaptive caregiver & elder recommendations with closed-loop pre/post outcome tracking")
public class RecommendationController {

    private final RecommendationRepository recommendationRepository;
    private final ResidentRepository residentRepository;
    private final AssessmentRepository assessmentRepository;
    private final ResidentAccessControlService accessControlService;

    @GetMapping("/resident/{residentId}")
    @Transactional(readOnly = true)
    @Operation(summary = "List active and historical adaptive recommendations with pre/post outcome deltas")
    public ResponseEntity<ApiResponse<List<AssessmentResponse.RecommendationDto>>> getResidentRecommendations(
            @PathVariable Long residentId
    ) {
        accessControlService.assertCanAccessResident(residentId);
        List<Recommendation> list = recommendationRepository.findByResidentIdOrderByCreatedAtDesc(residentId);
        List<AssessmentResponse.RecommendationDto> dtos = list.stream().map(this::toDto).toList();
        return ResponseEntity.ok(ApiResponse.ok(dtos, "Retrieved " + dtos.size() + " recommendation(s)"));
    }

    @PostMapping("/{recommendationId}/outcome")
    @Transactional
    @Operation(summary = "Update recommendation acceptance/completion status and closed-loop post-intervention wellness delta")
    public ResponseEntity<ApiResponse<Map<String, Object>>> recordRecommendationOutcome(
            @PathVariable Long recommendationId,
            @RequestBody Map<String, Object> body
    ) {
        Recommendation rec = recommendationRepository.findById(recommendationId)
                .orElseThrow(() -> new ResourceNotFoundException("Recommendation not found with id: " + recommendationId));
        Resident resident = rec.getResident();
        if (resident == null) {
            throw new BadRequestException("Recommendation is not linked to a resident.");
        }
        accessControlService.assertCanAccessResident(resident.getId());

        String statusRaw = body.get("status") != null ? body.get("status").toString().trim().toUpperCase() : "COMPLETED";
        if (!List.of("SUGGESTED", "ACCEPTED", "COMPLETED", "SKIPPED").contains(statusRaw)) {
            throw new BadRequestException("status must be one of SUGGESTED, ACCEPTED, COMPLETED, SKIPPED");
        }
        rec.setStatus(statusRaw);

        Double latestWellness = null;
        if (body.get("postWellnessScore") instanceof Number n) {
            latestWellness = n.doubleValue();
        } else {
            List<Assessment> assessments = assessmentRepository.findByResidentIdOrderByCreatedAtDesc(resident.getId());
            if (!assessments.isEmpty()) {
                latestWellness = assessments.get(0).getOverallScore();
            }
        }

        if ("COMPLETED".equals(statusRaw)) {
            rec.setCompletedAtUtc(Instant.now());
            if (latestWellness != null) {
                rec.setPostWellnessAfter(latestWellness);
                if (rec.getBaselineWellnessBefore() != null) {
                    double delta = Math.round((latestWellness - rec.getBaselineWellnessBefore()) * 10.0) / 10.0;
                    rec.setOutcomeDelta(delta);
                }
            }
        } else if ("SKIPPED".equals(statusRaw)) {
            rec.setActive(false);
        }

        Recommendation saved = recommendationRepository.save(rec);
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("recommendation", toDto(saved));
        result.put("residentId", resident.getId());
        result.put("status", saved.getStatus());
        result.put("outcomeDelta", saved.getOutcomeDelta());
        return ResponseEntity.ok(ApiResponse.ok(result, "Recommendation outcome updated"));
    }

    private AssessmentResponse.RecommendationDto toDto(Recommendation r) {
        return AssessmentResponse.RecommendationDto.builder()
                .id(r.getId())
                .title(r.getTitle())
                .reason(r.getReason())
                .priority(r.getPriority())
                .suggestedAction(r.getSuggestedAction())
                .iconKey(r.getIconKey())
                .category(r.getCategory())
                .rationale(r.getRationale())
                .targetDomains(r.getTargetDomains())
                .adaptiveScore(r.getAdaptiveScore())
                .linkedActivityType(r.getLinkedActivityType())
                .status(r.getStatus())
                .baselineWellnessBefore(r.getBaselineWellnessBefore())
                .postWellnessAfter(r.getPostWellnessAfter())
                .outcomeDelta(r.getOutcomeDelta())
                .algorithmVersion(r.getAlgorithmVersion())
                .build();
    }
}
