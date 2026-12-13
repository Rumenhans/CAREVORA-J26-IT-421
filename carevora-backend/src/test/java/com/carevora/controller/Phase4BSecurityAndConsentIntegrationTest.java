package com.carevora.controller;

import com.carevora.dto.ApiResponse;
import com.carevora.dto.auth.LoginRequest;
import com.carevora.dto.auth.LoginResponse;
import com.carevora.entity.Resident;
import com.carevora.entity.User;
import com.carevora.enums.UserRole;
import com.carevora.repository.ResidentRepository;
import com.carevora.repository.UserRepository;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.security.test.context.support.WithMockUser;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.transaction.annotation.Transactional;

import static org.hamcrest.Matchers.*;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
class Phase4BSecurityAndConsentIntegrationTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ObjectMapper objectMapper;

    @Autowired
    private ResidentRepository residentRepository;

    @Autowired
    private UserRepository userRepository;

    private String obtainToken(String email, String password) throws Exception {
        LoginRequest req = new LoginRequest();
        req.setEmail(email);
        req.setPassword(password);

        MvcResult result = mockMvc.perform(post("/api/auth/login")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(req)))
                .andExpect(status().isOk())
                .andReturn();

        ApiResponse<?> apiResponse = objectMapper.readValue(result.getResponse().getContentAsString(), ApiResponse.class);
        LoginResponse loginResp = objectMapper.convertValue(apiResponse.getData(), LoginResponse.class);
        return loginResp.getToken();
    }

    @Test
    @DisplayName("Anonymous requests to all protected endpoints and restricted admin consoles return 401")
    void anonymousAccessBlockedAcrossProtectedEndpoints() throws Exception {
        mockMvc.perform(get("/api/ai/trajectory/1")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/ai/ralpa-evaluation")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/assessments/resident/1")).andExpect(status().isUnauthorized());
        mockMvc.perform(post("/api/assessments/submit")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"residentId\":1,\"answers\":[0,0,0,0,0,0,0,0,0,0]}"))
                .andExpect(status().isUnauthorized());
        mockMvc.perform(get("/api/residents/1/consents")).andExpect(status().isUnauthorized());
        mockMvc.perform(delete("/api/residents/1/erasure")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/actuator/env")).andExpect(status().isUnauthorized());
        mockMvc.perform(get("/h2-console/")).andExpect(status().isUnauthorized());
    }

    @Test
    @DisplayName("Cross-resident IDOR blocked (403): Elder 1 cannot read or submit data for Resident 2")
    void crossResidentIdorBlockedForElder() throws Exception {
        String elder1Token = obtainToken("sarah.jenkins@carevora.com", "carevora123");

        // Elder 1 accessing own assessments is allowed
        mockMvc.perform(get("/api/assessments/resident/1")
                        .header("Authorization", "Bearer " + elder1Token))
                .andExpect(status().isOk());

        // Cross-resident IDOR attempts on Resident 2 must all return 403 FORBIDDEN
        mockMvc.perform(get("/api/ai/trajectory/2")
                        .header("Authorization", "Bearer " + elder1Token))
                .andExpect(status().isForbidden());

        mockMvc.perform(get("/api/assessments/resident/2")
                        .header("Authorization", "Bearer " + elder1Token))
                .andExpect(status().isForbidden());

        mockMvc.perform(post("/api/assessments/submit")
                        .header("Authorization", "Bearer " + elder1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"residentId\":2,\"answers\":[0,0,0,0,0,0,0,0,0,0]}"))
                .andExpect(status().isForbidden());

        mockMvc.perform(get("/api/residents/2/consents")
                        .header("Authorization", "Bearer " + elder1Token))
                .andExpect(status().isForbidden());

        mockMvc.perform(post("/api/residents/2/consents")
                        .header("Authorization", "Bearer " + elder1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"consentVersion\":\"v1.0\",\"modalityScope\":\"FACIAL\",\"authorizedBy\":\"RESIDENT\"}"))
                .andExpect(status().isForbidden());
    }

    @Test
    @DisplayName("Cross-facility IDOR blocked (403): Caregiver from Home 1 cannot access Resident 3 in Home 2")
    void crossFacilityIdorBlockedForCaregiver() throws Exception {
        String caregiver1Token = obtainToken("eleanor.vance@carevora.com", "carevora_admin");

        mockMvc.perform(get("/api/ai/trajectory/3")
                        .header("Authorization", "Bearer " + caregiver1Token))
                .andExpect(status().isForbidden());

        mockMvc.perform(get("/api/assessments/resident/3")
                        .header("Authorization", "Bearer " + caregiver1Token))
                .andExpect(status().isForbidden());

        mockMvc.perform(post("/api/assessments/submit")
                        .header("Authorization", "Bearer " + caregiver1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"residentId\":3,\"answers\":[0,0,0,0,0,0,0,0,0,0]}"))
                .andExpect(status().isForbidden());

        mockMvc.perform(get("/api/residents/3/consents")
                        .header("Authorization", "Bearer " + caregiver1Token))
                .andExpect(status().isForbidden());
    }

    @Test
    @DisplayName("Role-based least privilege: Elder denied /api/ai/ralpa-evaluation; non-ADMIN denied erasure & admin consoles")
    void roleBasedEndpointEnforcement() throws Exception {
        String elderToken = obtainToken("sarah.jenkins@carevora.com", "carevora123");
        String caregiverToken = obtainToken("eleanor.vance@carevora.com", "carevora_admin");
        String doctorToken = obtainToken("dr.reed@carevora.com", "doctor123");

        // Elder cannot view research benchmark endpoint or admin consoles
        mockMvc.perform(get("/api/ai/ralpa-evaluation")
                        .header("Authorization", "Bearer " + elderToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/actuator/env")
                        .header("Authorization", "Bearer " + elderToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/h2-console/")
                        .header("Authorization", "Bearer " + caregiverToken))
                .andExpect(status().isForbidden());

        // Elder, Caregiver, and Doctor cannot execute irreversible data erasure (ADMIN only)
        mockMvc.perform(delete("/api/residents/1/erasure")
                        .header("Authorization", "Bearer " + elderToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(delete("/api/residents/1/erasure")
                        .header("Authorization", "Bearer " + caregiverToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(delete("/api/residents/1/erasure")
                        .header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());
    }

    @Test
    @Transactional
    @DisplayName("Consent lifecycle: creation, guardian validation, withdrawal, and immutable audit history")
    void consentCreationWithdrawalAndAuditHistory() throws Exception {
        String elder1Token = obtainToken("sarah.jenkins@carevora.com", "carevora123");
        String caregiver1Token = obtainToken("eleanor.vance@carevora.com", "carevora_admin");

        // 1. Guardian authorization without guardianName must be rejected (400)
        mockMvc.perform(post("/api/residents/1/consents")
                        .header("Authorization", "Bearer " + caregiver1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"consentVersion\":\"v1.0\",\"modalityScope\":\"ALL\",\"authorizedBy\":\"LEGAL_GUARDIAN\"}"))
                .andExpect(status().isBadRequest());

        // 2. Elder 1 grants FACIAL consent
        MvcResult createRes = mockMvc.perform(post("/api/residents/1/consents")
                        .header("Authorization", "Bearer " + elder1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"consentVersion\":\"v1.0\",\"modalityScope\":\"FACIAL\",\"authorizedBy\":\"RESIDENT\",\"ercProtocolId\":\"ERC-2026-001\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.status", is("GRANTED")))
                .andExpect(jsonPath("$.data.consentVersion", is("v1.0")))
                .andExpect(jsonPath("$.data.grantedAtUtc", notNullValue()))
                .andReturn();

        ApiResponse<?> createApi = objectMapper.readValue(createRes.getResponse().getContentAsString(), ApiResponse.class);
        Long consentId = ((Number) ((java.util.Map<?, ?>) createApi.getData()).get("id")).longValue();

        // 3. Elder 1 withdraws consent -> status becomes WITHDRAWN with withdrawnAtUtc
        mockMvc.perform(post("/api/residents/1/consents/" + consentId + "/withdraw")
                        .header("Authorization", "Bearer " + elder1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"reason\":\"No longer wishes camera capture\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.status", is("WITHDRAWN")))
                .andExpect(jsonPath("$.data.withdrawnAtUtc", notNullValue()))
                .andExpect(jsonPath("$.data.withdrawalReason", is("No longer wishes camera capture")));

        // 4. Audit history retains the withdrawn record
        mockMvc.perform(get("/api/residents/1/consents")
                        .header("Authorization", "Bearer " + caregiver1Token))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data[0].id", is(consentId.intValue())))
                .andExpect(jsonPath("$.data[0].status", is("WITHDRAWN")));
    }

    @Test
    @Transactional
    @DisplayName("ADMIN right-to-erasure clears resident scores, biometrics, and withdraws active consents")
    @WithMockUser(username = "phase4b.admin@carevora.com", roles = {"ADMIN"})
    void adminDataErasureWorkflowClearsSensitiveData() throws Exception {
        // Seed an ephemeral ADMIN user inside this rolled-back transaction
        userRepository.save(User.builder()
                .email("phase4b.admin@carevora.com")
                .passwordHash("hashed")
                .role(UserRole.ADMIN)
                .firstName("Phase4B")
                .lastName("Admin")
                .active(true)
                .build());

        // Set a synthetic biometric embedding on Resident 1's user to verify erasure clears it
        Resident res1 = residentRepository.findById(1L).orElseThrow();
        User res1User = res1.getUser();
        res1User.setFaceEmbedding("[0.12, 0.34, 0.56]");
        userRepository.save(res1User);

        // Grant an active consent first
        mockMvc.perform(post("/api/residents/1/consents")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"consentVersion\":\"v1.0\",\"modalityScope\":\"ALL\",\"authorizedBy\":\"LEGAL_GUARDIAN\",\"guardianName\":\"Jane Doe\"}"))
                .andExpect(status().isOk());

        // Execute ADMIN erasure
        mockMvc.perform(delete("/api/residents/1/erasure")
                        .param("reason", "Resident withdrawal from pilot"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.residentId", is(1)))
                .andExpect(jsonPath("$.data.biometricTemplatesCleared", is(true)))
                .andExpect(jsonPath("$.data.activeConsentsWithdrawn", greaterThanOrEqualTo(1)));

        Resident after = residentRepository.findById(1L).orElseThrow();
        assertNull(after.getEmotionalScore());
        assertNull(after.getSocialScore());
        assertNull(after.getUser().getFaceEmbedding());
    }

    @Test
    @Transactional
    @DisplayName("Phase 4C: Withdrawn FACIAL or ALL consent blocks subsequent assessment submission (403)")
    void consentWithdrawalBlocksSubsequentAssessmentSubmission() throws Exception {
        String elder1Token = obtainToken("sarah.jenkins@carevora.com", "carevora123");

        // 1. Grant then withdraw FACIAL consent for Resident 1
        MvcResult grantFacial = mockMvc.perform(post("/api/residents/1/consents")
                        .header("Authorization", "Bearer " + elder1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"consentVersion\":\"v1.0\",\"modalityScope\":\"FACIAL\",\"authorizedBy\":\"RESIDENT\"}"))
                .andExpect(status().isOk())
                .andReturn();
        ApiResponse<?> api = objectMapper.readValue(grantFacial.getResponse().getContentAsString(), ApiResponse.class);
        Long facialConsentId = ((Number) ((java.util.Map<?, ?>) api.getData()).get("id")).longValue();

        mockMvc.perform(post("/api/residents/1/consents/" + facialConsentId + "/withdraw")
                        .header("Authorization", "Bearer " + elder1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"reason\":\"Withdraw facial analysis\"}"))
                .andExpect(status().isOk());

        // 2. Submitting an assessment with includeFacialCheck=true MUST be blocked (403)
        mockMvc.perform(post("/api/assessments/submit")
                        .header("Authorization", "Bearer " + elder1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"residentId\":1,\"answers\":[0,0,0,0,0,0,0,0,0,0],\"includeFacialCheck\":true,\"facialScore\":80.0}"))
                .andExpect(status().isForbidden());
    }

    @Test
    @DisplayName("Phase 4C: Vertical privilege escalation blocked on /api/users, /api/doctor/all-users, and /api/elder-homes assign endpoints")
    void verticalPrivilegeEscalationBlockedAcrossHardenedControllers() throws Exception {
        String elderToken = obtainToken("sarah.jenkins@carevora.com", "carevora123");
        String caregiverToken = obtainToken("eleanor.vance@carevora.com", "carevora_admin");

        // Anonymous blocked from facility assignment (previously permitAll!)
        mockMvc.perform(post("/api/elder-homes/1/assign-resident/1"))
                .andExpect(status().isUnauthorized());

        // Elder & Caregiver blocked from user directory and admin facility assignment
        mockMvc.perform(get("/api/users").header("Authorization", "Bearer " + elderToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/doctor/all-users").header("Authorization", "Bearer " + caregiverToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(post("/api/elder-homes/1/assign-resident/1").header("Authorization", "Bearer " + caregiverToken))
                .andExpect(status().isForbidden());
    }
}
