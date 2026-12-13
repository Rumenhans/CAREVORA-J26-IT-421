package com.carevora.controller;

import com.carevora.dto.ApiResponse;
import com.carevora.dto.auth.LoginRequest;
import com.carevora.dto.auth.LoginResponse;
import com.carevora.entity.Resident;
import com.carevora.entity.ResidentConsent;
import com.carevora.repository.AssessmentRepository;
import com.carevora.repository.ResidentConsentRepository;
import com.carevora.repository.ResidentRepository;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.Map;

import static org.hamcrest.Matchers.*;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
class Phase5ClinicalValidationAndRecommenderIntegrationTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ObjectMapper objectMapper;

    @Autowired
    private ResidentRepository residentRepository;

    @Autowired
    private ResidentConsentRepository residentConsentRepository;

    @Autowired
    private AssessmentRepository assessmentRepository;

    private String obtainToken(String email, String password) throws Exception {
        LoginRequest req = new LoginRequest();
        req.setEmail(email);
        req.setPassword(password);

        MvcResult res = mockMvc.perform(post("/api/auth/login")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(req)))
                .andExpect(status().isOk())
                .andReturn();

        ApiResponse<?> apiResp = objectMapper.readValue(res.getResponse().getContentAsString(), ApiResponse.class);
        LoginResponse login = objectMapper.convertValue(apiResp.getData(), LoginResponse.class);
        return login.getToken();
    }

    private void grantScopeConsent(Long residentId, String scope) {
        Resident resident = residentRepository.findById(residentId).orElseThrow();
        residentConsentRepository.save(ResidentConsent.builder()
                .resident(resident)
                .consentVersion("v1.0")
                .modalityScope(scope)
                .authorizedBy("RESIDENT")
                .recordedByUserId(resident.getUser().getId())
                .status("GRANTED")
                .grantedAt(Instant.now())
                .build());
    }

    @Test
    @Transactional
    @DisplayName("Persists numeric facial/vocal metrics, generates adaptive recommendations (no dummy Garden Walk), and records closed-loop outcome")
    void persistsBiometricsAndClosedLoopAdaptiveRecommendations() throws Exception {
        grantScopeConsent(1L, "ALL");
        String doctorToken = obtainToken("dr.reed@carevora.com", "doctor123");

        // Q4=1 (lonely), Q5=1 (isolated), Q6=1 (low family contact), Q8=0 (wants buddy)
        String submitPayload = """
                {
                  "residentId": 1,
                  "answers": [0, 0, 0, 1, 1, 1, 0, 0, 0, 0],
                  "includeFacialCheck": true,
                  "includeVoiceCheck": true,
                  "facialScore": 58.5,
                  "facialConfidence": 0.87,
                  "dominantEmotion": "SAD",
                  "facialProbabilities": {"happy": 0.12, "calm": 0.28, "sad": 0.48, "angry": 0.05, "fear": 0.07},
                  "vocalScore": 54.0,
                  "speechRateWordsPerSec": 1.85,
                  "responseLatencySec": 2.4,
                  "languageCode": "si"
                }
                """;

        MvcResult submitRes = mockMvc.perform(post("/api/assessments/submit")
                        .header("Authorization", "Bearer " + doctorToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(submitPayload))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.facialScore", is(58.5)))
                .andExpect(jsonPath("$.data.facialConfidence", is(0.87)))
                .andExpect(jsonPath("$.data.vocalScore", is(54.0)))
                .andExpect(jsonPath("$.data.speechRateWordsPerSec", is(1.85)))
                .andExpect(jsonPath("$.data.responseLatencySec", is(2.4)))
                .andExpect(jsonPath("$.data.languageCode", is("si")))
                .andExpect(jsonPath("$.data.facialMissingReason", is("NONE")))
                .andExpect(jsonPath("$.data.vocalMissingReason", is("NONE")))
                .andExpect(jsonPath("$.data.recommendations", hasSize(3)))
                .andExpect(jsonPath("$.data.recommendations[*].algorithmVersion", everyItem(is("CAREVORA-ADAPT-REC-V1"))))
                .andExpect(jsonPath("$.data.recommendations[*].title", not(hasItem("Afternoon Garden Walk"))))
                .andReturn();

        ApiResponse<?> resp = objectMapper.readValue(submitRes.getResponse().getContentAsString(), ApiResponse.class);
        @SuppressWarnings("unchecked")
        Map<String, Object> dataMap = (Map<String, Object>) resp.getData();
        Long assessmentId = ((Number) dataMap.get("id")).longValue();
        var savedEntity = assessmentRepository.findById(assessmentId).orElseThrow();
        assertEquals(58.5, savedEntity.getFacialScore(), 0.001);
        assertEquals(54.0, savedEntity.getVocalScore(), 0.001);
        assertEquals(1.85, savedEntity.getSpeechRateWordsPerSec(), 0.001);
        assertNotNull(savedEntity.getFacialProbabilitiesJson());
        assertNotNull(savedEntity.getAssessedAtUtc());

        @SuppressWarnings("unchecked")
        var recs = (java.util.List<Map<String, Object>>) dataMap.get("recommendations");
        Long firstRecId = ((Number) recs.get(0).get("id")).longValue();

        // Mark recommendation COMPLETED with improved post-intervention wellness (+6.0 pts expected delta)
        double beforeScore = ((Number) recs.get(0).get("baselineWellnessBefore")).doubleValue();
        double postScore = beforeScore + 6.0;
        mockMvc.perform(post("/api/recommendations/" + firstRecId + "/outcome")
                        .header("Authorization", "Bearer " + doctorToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"status\":\"COMPLETED\",\"postWellnessScore\":" + postScore + "}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.status", is("COMPLETED")))
                .andExpect(jsonPath("$.data.outcomeDelta", is(6.0)));
    }

    @Test
    @Transactional
    @DisplayName("UCLA-3 / GDS-15 clinician scales & RESEARCH_EXPORT pseudonymized export enforce consent + RBAC + strip PII")
    void clinicalReferenceAndResearchExportEnforceConsentAndStripPii() throws Exception {
        grantScopeConsent(1L, "QUESTIONNAIRE");
        String doctorToken = obtainToken("dr.reed@carevora.com", "doctor123");

        // Record UCLA-3 & GDS-15 on assigned Home 1 resident 1
        mockMvc.perform(post("/api/residents/1/clinical-references")
                        .header("Authorization", "Bearer " + doctorToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"ucla3Score\":7,\"gds15Score\":6,\"clinicalNotes\":\"Private doctor note\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.scaleType", is("BOTH")))
                .andExpect(jsonPath("$.data.ucla3Score", is(7)))
                .andExpect(jsonPath("$.data.gds15Score", is(6)));

        // Unassigned resident 3 blocked (403)
        mockMvc.perform(post("/api/residents/3/clinical-references")
                        .header("Authorization", "Bearer " + doctorToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"ucla3Score\":6}"))
                .andExpect(status().isForbidden());

        // Research export denied without explicit RESEARCH_EXPORT consent (we only granted QUESTIONNAIRE)
        mockMvc.perform(get("/api/residents/1/research-export")
                        .header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());

        // Grant RESEARCH_EXPORT consent -> export succeeds with pseudonymized ID and zero PII
        grantScopeConsent(1L, "RESEARCH_EXPORT");
        MvcResult exportRes = mockMvc.perform(get("/api/residents/1/research-export")
                        .header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.schemaVersion", is("carevora_real_longitudinal_v1")))
                .andExpect(jsonPath("$.data.piiStripped", is(true)))
                .andExpect(jsonPath("$.data.researchSubjectId", startsWith("SUBJ-")))
                .andReturn();

        String bodyStr = exportRes.getResponse().getContentAsString();
        assertFalse(bodyStr.contains("Sarah Jenkins"), "Direct resident name must never appear in research export");
        assertFalse(bodyStr.contains("Private doctor note"), "Clinical free-text notes must never appear in research export");
    }
}
