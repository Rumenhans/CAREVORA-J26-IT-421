package com.carevora.controller;

import com.carevora.dto.ApiResponse;
import com.carevora.dto.auth.LoginRequest;
import com.carevora.dto.auth.LoginResponse;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.web.client.MockRestServiceServer;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.client.RestTemplate;

import static org.springframework.test.web.client.ExpectedCount.once;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.header;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.method;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.requestTo;
import static org.springframework.test.web.client.response.MockRestResponseCreators.withSuccess;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@AutoConfigureMockMvc
class VoiceConsentProxyIntegrationTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private ObjectMapper objectMapper;

    @Autowired
    private RestTemplate restTemplate;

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

    private MockMultipartFile sampleWavPart() {
        byte[] dummyWav = new byte[128];
        dummyWav[0] = 'R';
        dummyWav[1] = 'I';
        dummyWav[2] = 'F';
        dummyWav[3] = 'F';
        return new MockMultipartFile("file", "session.wav", "audio/wav", dummyWav);
    }

    @Test
    @DisplayName("Anonymous callers to Spring Boot trusted vocal proxy endpoints return 401")
    void anonymousCallsBlockedOnVocalProxy() throws Exception {
        mockMvc.perform(multipart("/api/ai/analyze-audio").file(sampleWavPart()).param("residentId", "1"))
                .andExpect(status().isUnauthorized());
        mockMvc.perform(multipart("/api/ai/enroll-voice").file(sampleWavPart()).param("residentId", "1"))
                .andExpect(status().isUnauthorized());
        mockMvc.perform(post("/api/ai/analyze-audio-json")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"residentId\":1,\"spoken_text\":\"hello\"}"))
                .andExpect(status().isUnauthorized());
    }

    @Test
    @Transactional
    @DisplayName("Trusted vocal proxy enforces resident IDOR and active DB VOCAL consent for analyze and enroll")
    void trustedProxyEnforcesDbConsentAndForwarding() throws Exception {
        String elder1Token = obtainToken("sarah.jenkins@carevora.com", "carevora123");

        // 1. Cross-resident IDOR blocked (403)
        mockMvc.perform(multipart("/api/ai/analyze-audio")
                        .file(sampleWavPart())
                        .param("residentId", "2")
                        .header("Authorization", "Bearer " + elder1Token))
                .andExpect(status().isForbidden());

        // 2. Spoofed client consent header CANNOT bypass missing DB VOCAL consent on analyze or enroll (403)
        mockMvc.perform(multipart("/api/ai/analyze-audio")
                        .file(sampleWavPart())
                        .param("residentId", "1")
                        .header("Authorization", "Bearer " + elder1Token)
                        .header("X-Carevora-Consent-Verified", "true"))
                .andExpect(status().isForbidden());

        mockMvc.perform(multipart("/api/ai/enroll-voice")
                        .file(sampleWavPart())
                        .param("residentId", "1")
                        .header("Authorization", "Bearer " + elder1Token)
                        .header("X-Carevora-Consent-Verified", "true"))
                .andExpect(status().isForbidden());

        // 3. Grant VOCAL consent in DB -> analyze-audio and enroll-voice both verify DB consent & forward securely
        MvcResult consentRes = mockMvc.perform(post("/api/residents/1/consents")
                        .header("Authorization", "Bearer " + elder1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"consentVersion\":\"V3.1-VOCAL-1\",\"modalityScope\":\"VOCAL\",\"authorizedBy\":\"RESIDENT\"}"))
                .andExpect(status().isOk())
                .andReturn();
        Number consentIdNum = (Number) ((java.util.Map<?, ?>) objectMapper.readValue(
                consentRes.getResponse().getContentAsString(), ApiResponse.class).getData()).get("id");
        Long consentId = consentIdNum.longValue();

        MockRestServiceServer mockServer = MockRestServiceServer.bindTo(restTemplate).build();
        mockServer.expect(once(), requestTo("http://127.0.0.1:8000/api/ml/analyze-audio"))
                .andExpect(method(HttpMethod.POST))
                .andExpect(header("X-Carevora-Consent-Verified", "true"))
                .andRespond(withSuccess(
                        "{\"success\":true,\"analysis\":{\"acoustic_profile\":\"NEU\",\"is_reliable\":true,\"model_evaluation\":{\"pipeline_version\":\"legacy\"}}}",
                        MediaType.APPLICATION_JSON
                ));

        mockMvc.perform(multipart("/api/ai/analyze-audio")
                        .file(sampleWavPart())
                        .param("residentId", "1")
                        .header("Authorization", "Bearer " + elder1Token))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.success").value(true))
                .andExpect(jsonPath("$.analysis.acoustic_profile").value("NEU"));
        mockServer.verify();

        MockRestServiceServer enrollServer = MockRestServiceServer.bindTo(restTemplate).build();
        enrollServer.expect(once(), requestTo("http://127.0.0.1:8000/api/ml/enroll-voice"))
                .andExpect(method(HttpMethod.POST))
                .andExpect(header("X-Carevora-Consent-Verified", "true"))
                .andRespond(withSuccess(
                        "{\"success\":true,\"enrolled\":true,\"status\":\"enrolled\"}",
                        MediaType.APPLICATION_JSON
                ));

        mockMvc.perform(multipart("/api/ai/enroll-voice")
                        .file(sampleWavPart())
                        .param("residentId", "1")
                        .header("Authorization", "Bearer " + elder1Token))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.enrolled").value(true));
        enrollServer.verify();

        // 4. Withdraw VOCAL consent -> subsequent calls blocked immediately (403)
        mockMvc.perform(post("/api/residents/1/consents/" + consentId + "/withdraw")
                        .header("Authorization", "Bearer " + elder1Token)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"reason\":\"Resident declined voice capture\"}"))
                .andExpect(status().isOk());

        mockMvc.perform(multipart("/api/ai/analyze-audio")
                        .file(sampleWavPart())
                        .param("residentId", "1")
                        .header("Authorization", "Bearer " + elder1Token))
                .andExpect(status().isForbidden());
        mockMvc.perform(multipart("/api/ai/enroll-voice")
                        .file(sampleWavPart())
                        .param("residentId", "1")
                        .header("Authorization", "Bearer " + elder1Token))
                .andExpect(status().isForbidden());
    }
}
