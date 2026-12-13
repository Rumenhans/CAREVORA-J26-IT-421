package com.carevora.controller;

import com.carevora.dto.ApiResponse;
import com.carevora.dto.auth.LoginRequest;
import com.carevora.dto.auth.LoginResponse;
import com.carevora.entity.Alert;
import com.carevora.repository.AlertRepository;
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

import java.util.List;

import static org.hamcrest.Matchers.*;
import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
class Phase4DFinalSecurityIntegrationTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ObjectMapper objectMapper;

    @Autowired
    private AlertRepository alertRepository;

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
    @DisplayName("Doctor facility scoping: Dr. Reed accesses Home 1 (Res 1/2) but is denied Home 2 (Res 3/4) across all modules")
    void doctorScopedToAssignedFacilityAcrossAllControllers() throws Exception {
        String doctorToken = obtainToken("dr.reed@carevora.com", "doctor123");

        // Assigned Home 1 (Resident 1) -> allowed for read endpoints
        mockMvc.perform(get("/api/residents/1").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/assessments/resident/1").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/cognitive/assessments/resident/1").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/residents/1/metabolic-assessments").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/memory-games/resident/1").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isOk());

        // Unassigned Home 2 (Resident 3 / ElderHome 2) -> all MUST return 403 FORBIDDEN
        mockMvc.perform(get("/api/residents/3").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/ai/trajectory/3").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/assessments/resident/3").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/residents/3/social-audits").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/cognitive/assessments/resident/3").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/residents/3/metabolic-assessments").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/memory-games/resident/3").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/memory-games/elder-home/2/elders").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());
    }

    @Test
    @Transactional
    @DisplayName("ADMIN retains cross-facility management and can grant/revoke Doctor assignments dynamically")
    void adminDoctorAssignmentLifecyclePreserved() throws Exception {
        String adminToken = obtainToken("admin@carevora.com", "carevora_admin123");
        String doctorToken = obtainToken("dr.reed@carevora.com", "doctor123");

        // Resident 3 initially denied to Dr. Reed
        mockMvc.perform(get("/api/residents/3").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());

        // Find Dr. Reed's user ID from seeded directory via ADMIN
        MvcResult usersRes = mockMvc.perform(get("/api/users?search=dr.reed")
                        .header("Authorization", "Bearer " + adminToken))
                .andExpect(status().isOk())
                .andReturn();
        ApiResponse<?> usersApi = objectMapper.readValue(usersRes.getResponse().getContentAsString(), ApiResponse.class);
        @SuppressWarnings("unchecked")
        List<java.util.Map<String, Object>> userList = (List<java.util.Map<String, Object>>) usersApi.getData();
        Long doctorUserId = ((Number) userList.get(0).get("id")).longValue();

        // Non-ADMIN (Doctor/Caregiver) cannot create doctor assignments -> 403
        mockMvc.perform(post("/api/admin/doctor-assignments")
                        .header("Authorization", "Bearer " + doctorToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"doctorUserId\":" + doctorUserId + ",\"residentId\":3}"))
                .andExpect(status().isForbidden());

        // ADMIN assigns Dr. Reed specifically to Resident 3 -> 200
        MvcResult assignRes = mockMvc.perform(post("/api/admin/doctor-assignments")
                        .header("Authorization", "Bearer " + adminToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"doctorUserId\":" + doctorUserId + ",\"residentId\":3}"))
                .andExpect(status().isOk())
                .andReturn();
        ApiResponse<?> assignApi = objectMapper.readValue(assignRes.getResponse().getContentAsString(), ApiResponse.class);
        Long assignmentId = ((Number) ((java.util.Map<?, ?>) assignApi.getData()).get("id")).longValue();

        // Now Dr. Reed CAN access Resident 3, while Resident 4 in the same Home 2 remains denied
        mockMvc.perform(get("/api/residents/3").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/residents/4").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());

        // ADMIN revokes assignment -> Resident 3 access denied again
        mockMvc.perform(delete("/api/admin/doctor-assignments/" + assignmentId)
                        .header("Authorization", "Bearer " + adminToken))
                .andExpect(status().isOk());
        mockMvc.perform(get("/api/residents/3").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());
    }

    @Test
    @Transactional
    @DisplayName("Strict Opt-In Consent: Missing, Expired, Active, and Withdrawn states enforced across submission and RALPA")
    void strictOptInConsentMissingExpiredActiveWithdrawnStates() throws Exception {
        String caregiver1Token = obtainToken("eleanor.vance@carevora.com", "carevora_admin");

        // 1. MISSING: Resident 2 has zero consents -> blocked (403) on questionnaire, social audit, and RALPA
        mockMvc.perform(get("/api/residents/2/consents/status?scope=QUESTIONNAIRE")
                        .header("Authorization", "Bearer " + caregiver1Token))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.active", is(false)))
                .andExpect(jsonPath("$.data.state", is("MISSING")));

        mockMvc.perform(post("/api/assessments/submit")
                        .header("Authorization", "Bearer " + caregiver1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"residentId\":2,\"answers\":[0,0,0,0,0,0,0,0,0,0]}"))
                .andExpect(status().isForbidden());

        mockMvc.perform(post("/api/residents/2/social-audits")
                        .header("Authorization", "Bearer " + caregiver1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"reportingPeriodDays\":7,\"peerInteractionLevel\":\"OFTEN\"}"))
                .andExpect(status().isForbidden());

        mockMvc.perform(get("/api/ai/trajectory/2")
                        .header("Authorization", "Bearer " + caregiver1Token))
                .andExpect(status().isForbidden());

        // 2. EXPIRED: Consent expired in the past -> status EXPIRED, submission blocked (403)
        mockMvc.perform(post("/api/residents/2/consents")
                        .header("Authorization", "Bearer " + caregiver1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"consentVersion\":\"v1.0\",\"modalityScope\":\"QUESTIONNAIRE\",\"authorizedBy\":\"LEGAL_GUARDIAN\",\"guardianName\":\"Arthur Guardian\",\"expiresAtUtc\":\"2020-01-01T00:00:00Z\"}"))
                .andExpect(status().isOk());

        mockMvc.perform(get("/api/residents/2/consents/status?scope=QUESTIONNAIRE")
                        .header("Authorization", "Bearer " + caregiver1Token))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.active", is(false)))
                .andExpect(jsonPath("$.data.state", is("EXPIRED")));

        mockMvc.perform(post("/api/assessments/submit")
                        .header("Authorization", "Bearer " + caregiver1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"residentId\":2,\"answers\":[0,0,0,0,0,0,0,0,0,0]}"))
                .andExpect(status().isForbidden());

        // 3. ACTIVE: Valid future/unexpired consent -> submission succeeds (200); unconsented FACIAL modality still blocked (403)!
        MvcResult activeRes = mockMvc.perform(post("/api/residents/2/consents")
                        .header("Authorization", "Bearer " + caregiver1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"consentVersion\":\"v1.1\",\"modalityScope\":\"QUESTIONNAIRE\",\"authorizedBy\":\"LEGAL_GUARDIAN\",\"guardianName\":\"Arthur Guardian\",\"expiresAtUtc\":\"2099-01-01T00:00:00Z\"}"))
                .andExpect(status().isOk())
                .andReturn();
        ApiResponse<?> activeApi = objectMapper.readValue(activeRes.getResponse().getContentAsString(), ApiResponse.class);
        Long qConsentId = ((Number) ((java.util.Map<?, ?>) activeApi.getData()).get("id")).longValue();

        // Assessment with questionnaire ONLY succeeds (200)
        mockMvc.perform(post("/api/assessments/submit")
                        .header("Authorization", "Bearer " + caregiver1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"residentId\":2,\"answers\":[0,0,0,0,0,0,0,0,0,0],\"includeFacialCheck\":false,\"includeVoiceCheck\":false}"))
                .andExpect(status().isOk());

        // Assessment requesting FACIAL modality WITHOUT FACIAL/ALL consent is blocked (403)
        mockMvc.perform(post("/api/assessments/submit")
                        .header("Authorization", "Bearer " + caregiver1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"residentId\":2,\"answers\":[0,0,0,0,0,0,0,0,0,0],\"includeFacialCheck\":true,\"facialScore\":80.0}"))
                .andExpect(status().isForbidden());

        // 4. WITHDRAWN: Withdrawing consent blocks subsequent questionnaire submission (403)
        mockMvc.perform(post("/api/residents/2/consents/" + qConsentId + "/withdraw")
                        .header("Authorization", "Bearer " + caregiver1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"reason\":\"Guardian revoked\"}"))
                .andExpect(status().isOk());

        mockMvc.perform(get("/api/residents/2/consents/status?scope=QUESTIONNAIRE")
                        .header("Authorization", "Bearer " + caregiver1Token))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data.active", is(false)))
                .andExpect(jsonPath("$.data.state", is("WITHDRAWN")));

        mockMvc.perform(post("/api/assessments/submit")
                        .header("Authorization", "Bearer " + caregiver1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"residentId\":2,\"answers\":[0,0,0,0,0,0,0,0,0,0]}"))
                .andExpect(status().isForbidden());
    }

    @Test
    @Transactional
    @DisplayName("Complete Resident Access Control across Alert, Medication, and MemoryGame controllers")
    void completeAccessControlAcrossRemainingControllers() throws Exception {
        String elder1Token = obtainToken("sarah.jenkins@carevora.com", "carevora123");
        String caregiver1Token = obtainToken("eleanor.vance@carevora.com", "carevora_admin");
        String doctorToken = obtainToken("dr.reed@carevora.com", "doctor123");

        // 1. AlertController: Caregiver 1 and Elder 1 cannot mark Resident 4 (Home 2) alert as read (403)
        List<Alert> res4Alerts = alertRepository.findByResidentIdOrderByCreatedAtDesc(4L);
        assertFalse(res4Alerts.isEmpty());
        Long res4AlertId = res4Alerts.get(0).getId();

        mockMvc.perform(put("/api/alerts/" + res4AlertId + "/read").header("Authorization", "Bearer " + elder1Token))
                .andExpect(status().isForbidden());
        mockMvc.perform(put("/api/alerts/" + res4AlertId + "/read").header("Authorization", "Bearer " + caregiver1Token))
                .andExpect(status().isForbidden());
        mockMvc.perform(put("/api/alerts/" + res4AlertId + "/read").header("Authorization", "Bearer " + doctorToken))
                .andExpect(status().isForbidden());

        // Scoped GET /api/alerts for Elder 1 contains ONLY Resident 1 alerts
        mockMvc.perform(get("/api/alerts").header("Authorization", "Bearer " + elder1Token))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.data[*].resident.id", everyItem(is(1))));

        // 2. MedicationController: Elder denied prescription creation; Caregiver 1 & Dr. Reed denied Res 3 (Home 2)
        String rxBodyRes3 = "{\"residentId\":3,\"medicineName\":\"Donepezil\",\"morningDose\":1.0,\"durationDays\":7}";
        mockMvc.perform(post("/api/medications/prescriptions")
                        .header("Authorization", "Bearer " + elder1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"residentId\":1,\"medicineName\":\"Vitamin D\"}"))
                .andExpect(status().isForbidden());
        mockMvc.perform(post("/api/medications/prescriptions")
                        .header("Authorization", "Bearer " + caregiver1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(rxBodyRes3))
                .andExpect(status().isForbidden());
        mockMvc.perform(post("/api/medications/prescriptions")
                        .header("Authorization", "Bearer " + doctorToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(rxBodyRes3))
                .andExpect(status().isForbidden());

        // 3. MemoryGameController: Elder 1 & Caregiver 1 denied Home 2 elders lobby & invites
        mockMvc.perform(get("/api/memory-games/elder-home/2/elders").header("Authorization", "Bearer " + elder1Token))
                .andExpect(status().isForbidden());
        mockMvc.perform(get("/api/memory-games/invites?elderHomeId=2").header("Authorization", "Bearer " + caregiver1Token))
                .andExpect(status().isForbidden());
    }
}
