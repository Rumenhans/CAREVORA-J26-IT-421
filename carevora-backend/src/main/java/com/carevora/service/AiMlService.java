package com.carevora.service;

import com.carevora.dto.ApiResponse;
import com.carevora.dto.cognitive.CognitiveAiResult;
import com.carevora.dto.cognitive.CognitiveAssessmentResponse;
import com.carevora.entity.Assessment;
import com.carevora.entity.CognitiveAssessment;
import com.carevora.entity.ContributingFactor;
import com.carevora.entity.ElderDailyActivity;
import com.carevora.entity.Recommendation;
import com.carevora.entity.Resident;
import com.carevora.entity.SocialAudit;
import com.carevora.exception.AiServiceException;
import com.carevora.exception.BadRequestException;
import com.carevora.repository.AssessmentRepository;
import com.carevora.repository.CognitiveAssessmentRepository;
import com.carevora.repository.ContributingFactorRepository;
import com.carevora.repository.ElderDailyActivityRepository;
import com.carevora.repository.RecommendationRepository;
import com.carevora.repository.ResidentRepository;
import com.carevora.repository.SocialAuditRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.stereotype.Service;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;
import org.springframework.web.client.HttpClientErrorException;
import org.springframework.web.client.HttpServerErrorException;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestTemplate;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

/**
 * AI/ML Service Adapter connecting Spring Boot to Python FastAPI on Port 8000
 * Handles RALPA Trajectory Forecasting & ACRF Cognitive Wellness Scoring
 */
@Service
public class AiMlService {

    private static final Logger log = LoggerFactory.getLogger(AiMlService.class);

    private final RestTemplate restTemplate;
    private final AssessmentRepository assessmentRepository;
    private final ResidentRepository residentRepository;
    private final SocialAuditRepository socialAuditRepository;
    private final CognitiveAssessmentRepository cognitiveAssessmentRepository;
    private ContributingFactorRepository contributingFactorRepository;
    private final ObjectMapper objectMapper;
    private final String aiServiceBaseUrl;
    private RecommendationRepository recommendationRepository;
    private ElderDailyActivityRepository elderDailyActivityRepository;
    private boolean voicePilotEnabled = false;

    @Value("${application.ai-service.voice-pilot-enabled:false}")
    public void setVoicePilotEnabled(boolean voicePilotEnabled) {
        this.voicePilotEnabled = voicePilotEnabled;
    }

    @Autowired(required = false)
    public void setContributingFactorRepository(ContributingFactorRepository contributingFactorRepository) {
        this.contributingFactorRepository = contributingFactorRepository;
    }

    @Autowired(required = false)
    public void setRecommendationRepository(RecommendationRepository recommendationRepository) {
        this.recommendationRepository = recommendationRepository;
    }

    @Autowired(required = false)
    public void setElderDailyActivityRepository(ElderDailyActivityRepository elderDailyActivityRepository) {
        this.elderDailyActivityRepository = elderDailyActivityRepository;
    }

    @Autowired
    public AiMlService(
            RestTemplate restTemplate,
            AssessmentRepository assessmentRepository,
            ResidentRepository residentRepository,
            SocialAuditRepository socialAuditRepository,
            @Autowired(required = false) CognitiveAssessmentRepository cognitiveAssessmentRepository,
            @Autowired(required = false) ObjectMapper objectMapper,
            @Value("${application.ai-service.base-url:http://127.0.0.1:8000}") String aiServiceBaseUrl
    ) {
        this.restTemplate = restTemplate;
        this.assessmentRepository = assessmentRepository;
        this.residentRepository = residentRepository;
        this.socialAuditRepository = socialAuditRepository;
        this.cognitiveAssessmentRepository = cognitiveAssessmentRepository;
        this.objectMapper = objectMapper != null ? objectMapper : new ObjectMapper();
        this.aiServiceBaseUrl = (aiServiceBaseUrl != null && aiServiceBaseUrl.endsWith("/"))
                ? aiServiceBaseUrl.substring(0, aiServiceBaseUrl.length() - 1)
                : aiServiceBaseUrl;
    }

    public AiMlService(
            RestTemplate restTemplate,
            AssessmentRepository assessmentRepository,
            ResidentRepository residentRepository,
            SocialAuditRepository socialAuditRepository,
            CognitiveAssessmentRepository cognitiveAssessmentRepository,
            String aiServiceBaseUrl
    ) {
        this(restTemplate, assessmentRepository, residentRepository, socialAuditRepository, cognitiveAssessmentRepository, new ObjectMapper(), aiServiceBaseUrl);
    }

    public AiMlService(
            RestTemplate restTemplate,
            String aiServiceBaseUrl
    ) {
        this(restTemplate, null, null, null, null, new ObjectMapper(), aiServiceBaseUrl);
    }

    private void populateSocialAuditFeatures(SocialAudit audit, Map<String, Object> target) {
        if (audit == null || target == null) {
            return;
        }
        if (!Boolean.TRUE.equals(audit.getExternalContactUnknown())) {
            int visits = audit.getFamilyInPersonVisits() != null ? audit.getFamilyInPersonVisits() : 0;
            int calls = audit.getFamilyPhoneVideoContacts() != null ? audit.getFamilyPhoneVideoContacts() : 0;
            if (audit.getFamilyInPersonVisits() != null || audit.getFamilyPhoneVideoContacts() != null) {
                target.put("family_contacts_per_week", (double) (visits + calls));
            }
        }
        if (audit.getPeerInteractionLevel() != null) {
            switch (audit.getPeerInteractionLevel()) {
                case RARELY: target.put("social_interactions_per_week", 1.0); break;
                case SOMETIMES: target.put("social_interactions_per_week", 3.0); break;
                case OFTEN: target.put("social_interactions_per_week", 6.0); break;
                case VERY_OFTEN: target.put("social_interactions_per_week", 10.0); break;
                default: break;
            }
        }
        if (audit.getActivitiesAvailable() != null && audit.getActivitiesAvailable() > 0 && audit.getActivitiesAttended() != null) {
            double actRatio = ((double) audit.getActivitiesAttended() / audit.getActivitiesAvailable()) * 10.0;
            target.put("activity_participation_score_0_10", Math.min(10.0, Math.max(0.0, actRatio)));
        }
        if (audit.getHealthMobilityBarriers() != null) {
            target.put("health_mobility_barriers", audit.getHealthMobilityBarriers());
        }
        if (audit.getAloneTimeContext() != null) {
            target.put("alone_time_context", audit.getAloneTimeContext().name());
        }
    }

    private SocialAudit findCausalHistoricalAudit(List<SocialAudit> chronologicalAudits, java.time.LocalDateTime assessmentTime) {
        if (chronologicalAudits == null || chronologicalAudits.isEmpty() || assessmentTime == null) {
            return null;
        }
        SocialAudit matched = null;
        for (SocialAudit audit : chronologicalAudits) {
            if (audit.getAuditDate() != null && !audit.getAuditDate().isAfter(assessmentTime)) {
                matched = audit;
            }
        }
        return matched;
    }

    public ApiResponse<Map<String, Object>> predictTrajectory(Long residentId) {
        Double qScore = null;
        Double sScore = null;
        Double latestFacialScore = null;
        Double latestVocalScore = null;
        java.time.LocalDateTime latestAssessmentTime = null;
        List<Map<String, Object>> historySessions = new ArrayList<>();
        Map<String, Object> rawFeatures = new HashMap<>();

        if (residentRepository != null) {
            Resident resident = residentRepository.findById(residentId).orElse(null);
            if (resident != null) {
                qScore = resident.getEmotionalScore();
                sScore = resident.getSocialScore();
            }
        }

        // Retrieve ALL historical SocialAudit records in chronological (ASC) order
        List<SocialAudit> chronologicalAudits = new ArrayList<>();
        if (socialAuditRepository != null) {
            List<SocialAudit> auditsDesc = socialAuditRepository.findByResidentIdOrderByAuditDateDesc(residentId);
            if (auditsDesc != null && !auditsDesc.isEmpty()) {
                chronologicalAudits = new ArrayList<>(auditsDesc);
                Collections.reverse(chronologicalAudits);
            }
        }
        SocialAudit latestAudit = chronologicalAudits.isEmpty()
                ? null
                : chronologicalAudits.get(chronologicalAudits.size() - 1);
        if (latestAudit != null) {
            if (latestAudit.getSocialScore() != null) {
                sScore = latestAudit.getSocialScore();
            }
            populateSocialAuditFeatures(latestAudit, rawFeatures);
        }

        if (assessmentRepository != null) {
            List<Assessment> assessments = new ArrayList<>(assessmentRepository.findByResidentIdOrderByCreatedAtDesc(residentId));
            // Assessments query is ordered DESC for UI history listing; reverse to chronological order (ASC) for longitudinal temporal regression
            Collections.reverse(assessments);

            Map<Long, List<ContributingFactor>> factorsByAssessment = new HashMap<>();
            if (contributingFactorRepository != null && !assessments.isEmpty()) {
                List<ContributingFactor> allFactors = contributingFactorRepository.findByResidentId(residentId);
                if (allFactors != null) {
                    for (ContributingFactor cf : allFactors) {
                        if (cf.getAssessment() != null && cf.getAssessment().getId() != null) {
                            factorsByAssessment
                                    .computeIfAbsent(cf.getAssessment().getId(), k -> new ArrayList<>())
                                    .add(cf);
                        }
                    }
                }
            }

            for (int idx = 0; idx < assessments.size(); idx++) {
                Assessment a = assessments.get(idx);
                boolean isLatestAssessment = (idx == assessments.size() - 1);

                Double sessionQ = a.getEmotionalScore() != null ? a.getEmotionalScore() : a.getOverallScore();
                // Preserve historical integrity: never backfill missing historical social score with current resident socialScore.
                // Only match a causal historical SocialAudit recorded on or before this assessment's timestamp.
                SocialAudit causalAudit = findCausalHistoricalAudit(chronologicalAudits, a.getCreatedAt());
                Double sessionS = a.getSocialScore() != null
                        ? a.getSocialScore()
                        : (causalAudit != null ? causalAudit.getSocialScore() : null);
                Double sessionF = a.getFacialScore();
                Double sessionV = a.getVocalScore();

                List<ContributingFactor> sessionFactors = factorsByAssessment.getOrDefault(a.getId(), Collections.emptyList());
                for (ContributingFactor cf : sessionFactors) {
                    String cat = cf.getCategory() != null ? cf.getCategory().trim().toLowerCase() : "";
                    if ("questionnaire".equals(cat) && cf.getScore() != null) {
                        sessionQ = cf.getScore();
                    } else if ("facial".equals(cat) && sessionF == null && cf.getScore() != null) {
                        sessionF = cf.getScore();
                    } else if (("voice".equals(cat) || "vocal".equals(cat)) && sessionV == null && cf.getScore() != null) {
                        sessionV = cf.getScore();
                    } else if ("social".equals(cat) && sessionS == null && cf.getScore() != null) {
                        sessionS = cf.getScore();
                    }
                }

                // Only attach facial/vocal/raw telemetry to current request if observed in the latest assessment
                if (isLatestAssessment) {
                    latestFacialScore = sessionF;
                    latestVocalScore = sessionV;
                    if (a.getSpeechRateWordsPerSec() != null) {
                        rawFeatures.put("speech_rate_words_per_sec", a.getSpeechRateWordsPerSec());
                    }
                    if (a.getResponseLatencySec() != null) {
                        rawFeatures.put("response_latency_sec", a.getResponseLatencySec());
                    }
                    if (a.getVocalPositiveScore() != null) {
                        rawFeatures.put("vocal_positive_score", a.getVocalPositiveScore());
                    }
                    if (a.getVocalStressScore() != null) {
                        rawFeatures.put("vocal_stress_score", a.getVocalStressScore());
                    }
                    if (a.getFacialProbabilitiesJson() != null && !a.getFacialProbabilitiesJson().isBlank()) {
                        try {
                            Map<String, Double> probs = objectMapper.readValue(a.getFacialProbabilitiesJson(), new TypeReference<>() {});
                            if (probs.containsKey("happy")) rawFeatures.put("facial_happy_prob", probs.get("happy"));
                            if (probs.containsKey("sad")) rawFeatures.put("facial_sad_prob", probs.get("sad"));
                            if (probs.containsKey("neutral")) rawFeatures.put("facial_neutral_prob", probs.get("neutral"));
                        } catch (Exception ignored) {}
                    }
                    if (a.getAnswers() != null && a.getAnswers().size() >= 10) {
                        rawFeatures.put("q4_loneliness", Integer.valueOf(1).equals(a.getAnswers().get(3).getSelectedIndex()));
                        rawFeatures.put("q5_room_isolation", Integer.valueOf(1).equals(a.getAnswers().get(4).getSelectedIndex()));
                        rawFeatures.put("q6_family_lack", Integer.valueOf(1).equals(a.getAnswers().get(5).getSelectedIndex()));
                        rawFeatures.put("q8_wants_buddy", Integer.valueOf(0).equals(a.getAnswers().get(7).getSelectedIndex()));
                    }
                }

                // Compute fused multimodal score over recorded modalities using Sec 3.2 weights (0.40 Q, 0.25 S, 0.20 F, 0.15 V)
                double weightedSum = 0.0;
                double weightTotal = 0.0;
                if (sessionQ != null) {
                    weightedSum += sessionQ * 0.40;
                    weightTotal += 0.40;
                }
                if (sessionS != null) {
                    weightedSum += sessionS * 0.25;
                    weightTotal += 0.25;
                }
                if (sessionF != null) {
                    weightedSum += sessionF * 0.20;
                    weightTotal += 0.20;
                }
                if (sessionV != null) {
                    weightedSum += sessionV * 0.15;
                    weightTotal += 0.15;
                }

                Double fusedSessionScore = weightTotal > 0.0
                        ? Math.round((weightedSum / weightTotal) * 10.0) / 10.0
                        : a.getOverallScore();

                if (fusedSessionScore != null) {
                    Map<String, Object> sessionPoint = new HashMap<>();
                    sessionPoint.put("score", fusedSessionScore);
                    if (a.getCreatedAt() != null) sessionPoint.put("timestamp", a.getCreatedAt().toString());
                    if (sessionQ != null) sessionPoint.put("questionnaire", sessionQ);
                    if (sessionS != null) sessionPoint.put("social", sessionS);
                    if (sessionF != null) sessionPoint.put("facial", sessionF);
                    if (sessionV != null) sessionPoint.put("vocal", sessionV);
                    if (a.getSpeechRateWordsPerSec() != null) sessionPoint.put("speech_rate_words_per_sec", a.getSpeechRateWordsPerSec());
                    if (a.getResponseLatencySec() != null) sessionPoint.put("response_latency_sec", a.getResponseLatencySec());
                    if (causalAudit != null) {
                        populateSocialAuditFeatures(causalAudit, sessionPoint);
                    }
                    historySessions.add(sessionPoint);
                }

                if (isLatestAssessment) {
                    if (sessionQ != null) {
                        qScore = sessionQ;
                    }
                    latestAssessmentTime = a.getCreatedAt();
                }
            }
        }

        String ralpaUrl = aiServiceBaseUrl + "/api/ml/predict-ralpa";
        Map<String, Object> req = new HashMap<>();
        req.put("resident_id", residentId);
        if (qScore != null) {
            req.put("questionnaire_score", qScore);
        }
        if (sScore != null) {
            req.put("social_score", sScore);
        }
        req.put("history_scores", historySessions);
        req.put("score_domain", "wellness");
        if (latestAssessmentTime != null) {
            req.put("current_timestamp", latestAssessmentTime.toString());
        }
        if (latestFacialScore != null) {
            req.put("facial_cues", Map.of("affect_score", latestFacialScore));
            rawFeatures.put("facial_score", latestFacialScore);
        }
        if (latestVocalScore != null) {
            req.put("vocal_cues", Map.of("vocal_wellness_score", latestVocalScore));
            rawFeatures.put("vocal_score", latestVocalScore);
        }
        if (!rawFeatures.isEmpty()) {
            req.put("raw_features", rawFeatures);
        }
        List<Map<String, Object>> interventionHistory = new ArrayList<>();
        if (recommendationRepository != null) {
            List<Recommendation> priorRecs = recommendationRepository.findByResidentIdOrderByCreatedAtDesc(residentId);
            if (priorRecs != null) {
                for (Recommendation r : priorRecs) {
                    Map<String, Object> item = new HashMap<>();
                    if (r.getLinkedActivityType() != null) item.put("activity_type", r.getLinkedActivityType());
                    if (r.getCategory() != null) item.put("category", r.getCategory());
                    if (r.getStatus() != null) item.put("status", r.getStatus());
                    if (r.getOutcomeDelta() != null) item.put("outcome_delta", r.getOutcomeDelta());
                    if (!item.isEmpty()) interventionHistory.add(item);
                }
            }
        }
        if (elderDailyActivityRepository != null) {
            java.time.LocalDate today = java.time.LocalDate.now();
            List<ElderDailyActivity> recentActs = elderDailyActivityRepository
                    .findByResidentIdAndActivityDateBetweenOrderByActivityDateDesc(residentId, today.minusDays(14), today);
            if (recentActs != null) {
                for (ElderDailyActivity act : recentActs) {
                    Map<String, Object> item = new HashMap<>();
                    item.put("activity_type", act.getActivityType());
                    item.put("status", "COMPLETED");
                    item.put("duration_seconds", act.getDurationSeconds());
                    interventionHistory.add(item);
                }
            }
        }
        if (!interventionHistory.isEmpty()) {
            req.put("intervention_history", interventionHistory);
        }
        req.put("consent_verified", true);

        try {
            ResponseEntity<Map> response = restTemplate.postForEntity(ralpaUrl, req, Map.class);
            Map body = response.getBody();
            if (!response.getStatusCode().is2xxSuccessful()
                    || body == null
                    || !Boolean.TRUE.equals(body.get("success"))
                    || !(body.get("data") instanceof Map)) {
                throw new AiServiceException("RALPA AI microservice returned an invalid trajectory payload");
            }
            @SuppressWarnings("unchecked")
            Map<String, Object> data = (Map<String, Object>) body.get("data");
            return ApiResponse.ok(data, "RALPA Trajectory forecasted from Python ML engine");
        } catch (HttpClientErrorException ex) {
            log.warn("RALPA AI microservice rejected request for resident {}: {}", residentId, ex.getMessage());
            throw new BadRequestException("RALPA trajectory inputs were rejected by the AI service: "
                    + ex.getResponseBodyAsString());
        } catch (RestClientException ex) {
            log.error("RALPA AI microservice unreachable at {}: {}", ralpaUrl, ex.getMessage());
            throw new AiServiceException("RALPA AI microservice is unavailable at " + ralpaUrl + ": " + ex.getMessage(), ex);
        }
    }

    /**
     * Calls FastAPI AI Microservice endpoint POST /api/ml/predict-cognitive
     * Passes the five cognitive categories and returns calculated ACRF result + transparent ML model status.
     * Legacy backward-compatible signature.
     */
    public CognitiveAiResult predictCognitive(
            Long residentId,
            Double memory,
            Double attention,
            Double orientation,
            Double recall,
            Double reasoning
    ) {
        return predictCognitive(residentId, memory, attention, orientation, recall, reasoning, null, null, null, null);
    }

    /**
     * Calls FastAPI AI Microservice endpoint POST /api/ml/predict-cognitive
     * Passes the five cognitive categories plus optional demographics (age, education_years)
     * and task metrics (accuracies, response_times) for Random Forest inference.
     */
    public CognitiveAiResult predictCognitive(
            Long residentId,
            Double memory,
            Double attention,
            Double orientation,
            Double recall,
            Double reasoning,
            Integer age,
            Integer educationYears,
            Map<String, Double> accuracies,
            Map<String, Double> responseTimes
    ) {
        String cognitiveUrl = aiServiceBaseUrl + "/api/ml/predict-cognitive";

        Map<String, Object> requestPayload = new HashMap<>();
        requestPayload.put("resident_id", residentId);

        Map<String, Double> categoryScores = new HashMap<>();
        categoryScores.put("memory", memory);
        categoryScores.put("attention", attention);
        categoryScores.put("orientation", orientation);
        categoryScores.put("recall", recall);
        categoryScores.put("reasoning", reasoning);
        requestPayload.put("scores", categoryScores);

        if (age != null) {
            requestPayload.put("age", age);
        }
        if (educationYears != null) {
            requestPayload.put("education_years", educationYears);
        }
        if (accuracies != null && !accuracies.isEmpty()) {
            requestPayload.put("accuracies", accuracies);
        }
        if (responseTimes != null && !responseTimes.isEmpty()) {
            requestPayload.put("response_times", responseTimes);
        }

        // Obtain historical assessments strictly for this resident in chronological order
        // This guarantees resident isolation without cross-resident contamination
        int assessmentNumber = 1;
        List<Map<String, Object>> pastHistoryList = Collections.emptyList();

        if (cognitiveAssessmentRepository != null && residentId != null) {
            List<CognitiveAssessment> historyList = cognitiveAssessmentRepository.findByResidentIdOrderByCreatedAtDesc(residentId);
            assessmentNumber = historyList.size() + 1;
            if (!historyList.isEmpty()) {
                pastHistoryList = new ArrayList<>();
                // History query is ordered DESC for UI history listing; reverse to chronological order (ASC)
                List<CognitiveAssessment> chronological = new ArrayList<>(historyList);
                Collections.reverse(chronological);
                for (int i = 0; i < chronological.size(); i++) {
                    CognitiveAssessment past = chronological.get(i);
                    Map<String, Object> h = new HashMap<>();
                    h.put("resident_id", residentId);
                    h.put("assessment_number", i + 1);
                    h.put("memory_score", past.getMemoryScore());
                    h.put("attention_score", past.getAttentionScore());
                    h.put("orientation_score", past.getOrientationScore());
                    h.put("recall_score", past.getRecallScore());
                    h.put("reasoning_score", past.getReasoningScore());

                    // Safely forward actual stored historical response times if available
                    if (past.getResponseTimesJson() != null && !past.getResponseTimesJson().isBlank()) {
                        try {
                            Map<String, Object> pastRtMap = objectMapper.readValue(
                                    past.getResponseTimesJson(),
                                    new TypeReference<Map<String, Object>>() {}
                            );
                            if (pastRtMap != null) {
                                for (String domain : List.of("memory", "attention", "orientation", "recall", "reasoning")) {
                                    Object val = pastRtMap.get(domain);
                                    if (val == null) {
                                        val = pastRtMap.get(domain + "_response_time");
                                    }
                                    if (val instanceof Number num) {
                                        double dVal = num.doubleValue();
                                        if (!Double.isNaN(dVal) && !Double.isInfinite(dVal) && dVal > 0.0) {
                                            h.put(domain + "_response_time", dVal);
                                        }
                                    }
                                }
                            }
                        } catch (Exception ex) {
                            log.debug("Safely ignored unparseable historical response_times_json for assessment id={}: {}",
                                    past.getId(), ex.getMessage());
                        }
                    }

                    pastHistoryList.add(h);
                }
            }
        }

        requestPayload.put("assessment_number", assessmentNumber);
        if (!pastHistoryList.isEmpty()) {
            requestPayload.put("history", pastHistoryList);
        }

        try {
            ResponseEntity<Map> response = restTemplate.postForEntity(cognitiveUrl, requestPayload, Map.class);
            if (!response.getStatusCode().is2xxSuccessful() || response.getBody() == null) {
                throw new AiServiceException("AI microservice returned unsuccessful response: " + response.getStatusCode());
            }

            Map body = response.getBody();
            if (!Boolean.TRUE.equals(body.get("success")) || !(body.get("data") instanceof Map)) {
                throw new AiServiceException("AI microservice returned invalid payload structure");
            }

            @SuppressWarnings("unchecked")
            Map<String, Object> data = (Map<String, Object>) body.get("data");
            return parseCognitiveAiResponse(data);
        } catch (RestClientException ex) {
            throw new AiServiceException("Failed to reach AI microservice at " + cognitiveUrl + ": " + ex.getMessage(), ex);
        }
    }

    /**
     * Calls FastAPI AI Microservice endpoint POST /api/ml/predict-metabolic.
     * The payload uses the service's snake_case input names (e.g. waist_cm, systolic_bp).
     * Returns the "data" object: disclaimer, input warnings and per-outcome risk tiers.
     */
    @SuppressWarnings("unchecked")
    public Map<String, Object> predictMetabolic(Map<String, Object> payload) {
        String metabolicUrl = aiServiceBaseUrl + "/api/ml/predict-metabolic";
        try {
            ResponseEntity<Map> response = restTemplate.postForEntity(metabolicUrl, payload, Map.class);
            Map body = response.getBody();
            if (!response.getStatusCode().is2xxSuccessful() || body == null
                    || !Boolean.TRUE.equals(body.get("success")) || !(body.get("data") instanceof Map)) {
                throw new AiServiceException("AI microservice returned an invalid metabolic risk response");
            }
            return (Map<String, Object>) body.get("data");
        } catch (HttpClientErrorException ex) {
            throw new BadRequestException("Metabolic risk inputs were rejected by the AI service: "
                    + ex.getResponseBodyAsString());
        } catch (RestClientException ex) {
            throw new AiServiceException("Failed to reach AI microservice at " + metabolicUrl + ": " + ex.getMessage(), ex);
        }
    }

    /**
     * Calls FastAPI AI Microservice endpoint POST /api/ml/metabolic/extract-report with a medical
     * report (PDF, PNG or JPG). Returns the "data" object: recognised form values keyed by the
     * metabolic form's camelCase input names, per-field provenance and warnings.
     * The bytes are only forwarded in memory, never stored.
     */
    @SuppressWarnings("unchecked")
    public Map<String, Object> extractMetabolicReport(byte[] reportBytes, String originalFilename, String contentType) {
        if (reportBytes == null || reportBytes.length == 0) {
            throw new BadRequestException("Report file is required");
        }
        String url = aiServiceBaseUrl + "/api/ml/metabolic/extract-report";
        String safeFilename = (originalFilename != null && !originalFilename.isBlank())
                ? originalFilename.replaceAll("[\\r\\n\"]", "").trim()
                : "medical_report";

        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.MULTIPART_FORM_DATA);
        HttpHeaders filePartHeaders = new HttpHeaders();
        MediaType partType;
        try {
            partType = contentType != null ? MediaType.parseMediaType(contentType) : MediaType.APPLICATION_OCTET_STREAM;
        } catch (Exception ex) {
            partType = MediaType.APPLICATION_OCTET_STREAM;
        }
        filePartHeaders.setContentType(partType);
        ByteArrayResource fileResource = new ByteArrayResource(reportBytes) {
            @Override
            public String getFilename() {
                return safeFilename;
            }
        };
        MultiValueMap<String, Object> multipart = new LinkedMultiValueMap<>();
        multipart.add("file", new HttpEntity<>(fileResource, filePartHeaders));

        try {
            ResponseEntity<Map> response = restTemplate.postForEntity(url, new HttpEntity<>(multipart, headers), Map.class);
            Map body = response.getBody();
            if (!response.getStatusCode().is2xxSuccessful() || body == null
                    || !Boolean.TRUE.equals(body.get("success")) || !(body.get("data") instanceof Map)) {
                throw new AiServiceException("AI microservice returned an invalid report extraction response");
            }
            return (Map<String, Object>) body.get("data");
        } catch (HttpClientErrorException ex) {
            throw new BadRequestException(aiErrorDetail(ex.getResponseBodyAsString(), "The report could not be read."));
        } catch (HttpServerErrorException ex) {
            throw new AiServiceException(aiErrorDetail(ex.getResponseBodyAsString(), "Report reading is unavailable."), ex);
        } catch (RestClientException ex) {
            throw new AiServiceException("Failed to reach AI microservice at " + url + ": " + ex.getMessage(), ex);
        }
    }

    /** The FastAPI {"detail": "..."} message from an error body, or a fallback. */
    @SuppressWarnings("unchecked")
    private String aiErrorDetail(String body, String fallback) {
        if (body == null || body.isBlank()) {
            return fallback;
        }
        try {
            Object detail = new com.fasterxml.jackson.databind.ObjectMapper().readValue(body, Map.class).get("detail");
            if (detail instanceof String text && !text.isBlank()) {
                return text;
            }
        } catch (Exception ignored) {
            // not JSON: fall through
        }
        return fallback;
    }

    /**
     * Calls FastAPI AI Microservice endpoint GET /api/ml/metabolic/model-info
     * (model version, required inputs, tier thresholds and test-set performance).
     */
    @SuppressWarnings("unchecked")
    public Map<String, Object> getMetabolicModelInfo() {
        String infoUrl = aiServiceBaseUrl + "/api/ml/metabolic/model-info";
        try {
            Map<String, Object> body = restTemplate.getForObject(infoUrl, Map.class);
            if (body == null || !(body.get("data") instanceof Map)) {
                throw new AiServiceException("AI microservice returned an invalid metabolic model-info response");
            }
            return (Map<String, Object>) body.get("data");
        } catch (RestClientException ex) {
            throw new AiServiceException("Failed to reach AI microservice at " + infoUrl + ": " + ex.getMessage(), ex);
        }
    }

    @SuppressWarnings("unchecked")
    private CognitiveAiResult parseCognitiveAiResponse(Map<String, Object> data) {
        Map<String, Object> acrf = (Map<String, Object>) data.get("acrf_assessment");
        if (acrf == null) {
            throw new AiServiceException("Missing 'acrf_assessment' in AI microservice response");
        }

        Double acrfScore = ((Number) acrf.get("acrf_score")).doubleValue();
        Double rawWeightedScore = acrf.containsKey("raw_weighted_score")
                ? ((Number) acrf.get("raw_weighted_score")).doubleValue()
                : acrfScore;
        String scale = (String) acrf.getOrDefault("scale", "0-100");
        String scoringDirection = (String) acrf.getOrDefault("scoring_direction", "Higher is better");
        String methodology = (String) acrf.getOrDefault("methodology", "ACRF Fixed Base Weights");
        String clinicalDisclaimer = (String) acrf.getOrDefault("clinical_disclaimer", "Non-diagnostic wellness metric.");

        Map<String, Object> rawWeights = (Map<String, Object>) acrf.get("weights_applied");
        Map<String, Double> weightsApplied = new HashMap<>();
        if (rawWeights != null) {
            rawWeights.forEach((k, v) -> weightsApplied.put(k, ((Number) v).doubleValue()));
        }

        Map<String, Object> rawScores = (Map<String, Object>) acrf.get("category_scores");
        Map<String, Double> parsedScores = new HashMap<>();
        if (rawScores != null) {
            rawScores.forEach((k, v) -> parsedScores.put(k, ((Number) v).doubleValue()));
        }

        List<CognitiveAssessmentResponse.CategoryContributionDto> contributions = new ArrayList<>();
        List<Map<String, Object>> rawContribs = (List<Map<String, Object>>) acrf.get("category_contributions");
        if (rawContribs != null) {
            for (Map<String, Object> c : rawContribs) {
                contributions.add(CognitiveAssessmentResponse.CategoryContributionDto.builder()
                        .category((String) c.get("category"))
                        .score(((Number) c.get("score")).doubleValue())
                        .weight(((Number) c.get("weight")).doubleValue())
                        .contribution(((Number) c.get("contribution")).doubleValue())
                        .weightPercentage((String) c.getOrDefault("weight_percentage", ""))
                        .build());
            }
        }

        Map<String, Object> rawMl = (Map<String, Object>) data.get("ml_model_evaluation");
        CognitiveAssessmentResponse.MlModelStatusDto mlStatus;
        if (rawMl != null) {
            boolean available = Boolean.TRUE.equals(rawMl.get("available"));
            Object prediction = rawMl.get("prediction");

            Map<String, Object> rawProbs = (Map<String, Object>) rawMl.get("probabilities");
            Map<String, Double> probabilities = null;
            if (rawProbs != null) {
                probabilities = new HashMap<>();
                for (Map.Entry<String, Object> entry : rawProbs.entrySet()) {
                    if (entry.getValue() instanceof Number) {
                        probabilities.put(entry.getKey(), ((Number) entry.getValue()).doubleValue());
                    }
                }
            }

            Boolean alertTriggered = rawMl.get("alert_triggered") != null
                    ? Boolean.TRUE.equals(rawMl.get("alert_triggered"))
                    : null;
            Double alertThreshold = rawMl.get("alert_threshold") instanceof Number
                    ? ((Number) rawMl.get("alert_threshold")).doubleValue()
                    : null;
            List<String> missingFeatures = rawMl.get("missing_features") instanceof List
                    ? (List<String>) rawMl.get("missing_features")
                    : null;
            String experimentalLabel = (String) rawMl.get("experimental_label");

            mlStatus = CognitiveAssessmentResponse.MlModelStatusDto.builder()
                    .available(available)
                    .modelType((String) rawMl.getOrDefault("model_type", "RandomForestClassifier"))
                    .statusMessage((String) rawMl.getOrDefault("status_message", "Model unavailable"))
                    .prediction(prediction)
                    .probabilities(probabilities)
                    .alertTriggered(alertTriggered)
                    .alertThreshold(alertThreshold)
                    .missingFeatures(missingFeatures)
                    .experimentalLabel(experimentalLabel)
                    .build();
        } else {
            mlStatus = CognitiveAssessmentResponse.MlModelStatusDto.builder()
                    .available(false)
                    .modelType("RandomForestClassifier")
                    .statusMessage("ML model evaluation was not returned by AI microservice")
                    .build();
        }

        return CognitiveAiResult.builder()
                .acrfScore(acrfScore)
                .rawWeightedScore(rawWeightedScore)
                .scale(scale)
                .scoringDirection(scoringDirection)
                .weightsApplied(weightsApplied)
                .categoryScores(parsedScores)
                .categoryContributions(contributions)
                .mlModelEvaluation(mlStatus)
                .methodology(methodology)
                .clinicalDisclaimer(clinicalDisclaimer)
                .build();
    }

    /**
     * Fetches verified Phase 3 RALPA comparative evaluation results (benchmark, ablation,
     * confusion matrices, and dataset transparency) from FastAPI without fabricating fallback data.
     */
    @SuppressWarnings({"rawtypes", "unchecked"})
    public ApiResponse<Map<String, Object>> getRalpaEvaluationResults() {
        String url = aiServiceBaseUrl + "/api/ml/ralpa-evaluation";
        try {
            ResponseEntity<Map> response = restTemplate.getForEntity(url, Map.class);
            Map body = response.getBody();
            if (!response.getStatusCode().is2xxSuccessful()
                    || body == null
                    || !Boolean.TRUE.equals(body.get("success"))
                    || !(body.get("data") instanceof Map)) {
                throw new AiServiceException("RALPA evaluation endpoint returned an invalid payload");
            }
            Map<String, Object> data = (Map<String, Object>) body.get("data");
            return ApiResponse.ok(data, "RALPA comparative evaluation results retrieved");
        } catch (AiServiceException ex) {
            throw ex;
        } catch (Exception ex) {
            log.error("RALPA evaluation service unreachable: {}", ex.getMessage());
            throw new AiServiceException(
                    "RALPA comparative evaluation service is unavailable. Please ensure the AI microservice is running.",
                    ex
            );
        }
    }

    /**
     * Trusted server-side proxy for POST /api/ml/analyze-audio after DB VOCAL consent verification.
     * Raw bytes stay strictly in volatile memory (never written to disk).
     */
    @SuppressWarnings("unchecked")
    public Map<String, Object> proxyAnalyzeAudio(
            Long residentId,
            byte[] audioBytes,
            String originalFilename,
            String speakerProfileJson,
            String spokenText,
            boolean pilotOptIn
    ) {
        if (residentId == null) {
            throw new BadRequestException("residentId is required for consent-verified vocal analysis");
        }
        if (audioBytes == null || audioBytes.length == 0) {
            throw new BadRequestException("Recorded audio file is required");
        }
        String url = aiServiceBaseUrl + "/api/ml/analyze-audio";
        HttpHeaders headers = buildTrustedVoiceHeaders(pilotOptIn);
        headers.setContentType(MediaType.MULTIPART_FORM_DATA);

        String safeFilename = (originalFilename != null && !originalFilename.isBlank())
                ? originalFilename.trim()
                : "elder_voice_session.wav";

        MultiValueMap<String, Object> multipart = new LinkedMultiValueMap<>();
        ByteArrayResource fileResource = new ByteArrayResource(audioBytes) {
            @Override
            public String getFilename() {
                return safeFilename;
            }
        };
        HttpHeaders filePartHeaders = new HttpHeaders();
        filePartHeaders.setContentType(MediaType.parseMediaType("audio/wav"));
        multipart.add("file", new HttpEntity<>(fileResource, filePartHeaders));
        multipart.add("resident_id", String.valueOf(residentId));
        if (speakerProfileJson != null && !speakerProfileJson.isBlank()) {
            multipart.add("speaker_profile", speakerProfileJson);
        }
        if (spokenText != null && !spokenText.isBlank()) {
            multipart.add("spoken_text", spokenText.trim());
        }

        try {
            ResponseEntity<Map> resp = restTemplate.postForEntity(
                    url,
                    new HttpEntity<>(multipart, headers),
                    Map.class
            );
            Map body = resp.getBody();
            if (!resp.getStatusCode().is2xxSuccessful() || body == null) {
                throw new AiServiceException("Voice AI microservice returned an empty payload");
            }
            return (Map<String, Object>) body;
        } catch (HttpClientErrorException ex) {
            throw new BadRequestException("Voice AI request rejected: " + ex.getResponseBodyAsString());
        } catch (RestClientException ex) {
            log.error("Voice AI proxy failure for residentId={}: {}", residentId, ex.getMessage());
            throw new AiServiceException("Voice AI microservice is unavailable at " + url, ex);
        }
    }

    /**
     * Trusted server-side proxy for POST /api/ml/analyze-audio-json after DB VOCAL consent verification.
     */
    @SuppressWarnings("unchecked")
    public Map<String, Object> proxyAnalyzeAudioJson(
            Long residentId,
            Map<String, Object> payload,
            boolean pilotOptIn
    ) {
        if (residentId == null) {
            throw new BadRequestException("residentId is required for consent-verified vocal JSON analysis");
        }
        String url = aiServiceBaseUrl + "/api/ml/analyze-audio-json";
        HttpHeaders headers = buildTrustedVoiceHeaders(pilotOptIn);
        headers.setContentType(MediaType.APPLICATION_JSON);

        Map<String, Object> sanitized = new HashMap<>(payload != null ? payload : Collections.emptyMap());
        sanitized.put("resident_id", residentId);

        try {
            ResponseEntity<Map> resp = restTemplate.postForEntity(
                    url,
                    new HttpEntity<>(sanitized, headers),
                    Map.class
            );
            Map body = resp.getBody();
            if (!resp.getStatusCode().is2xxSuccessful() || body == null) {
                throw new AiServiceException("Voice AI JSON endpoint returned an empty payload");
            }
            return (Map<String, Object>) body;
        } catch (HttpClientErrorException ex) {
            throw new BadRequestException("Voice AI JSON request rejected: " + ex.getResponseBodyAsString());
        } catch (RestClientException ex) {
            log.error("Voice AI JSON proxy failure for residentId={}: {}", residentId, ex.getMessage());
            throw new AiServiceException("Voice AI microservice is unavailable at " + url, ex);
        }
    }

    /**
     * Trusted server-side proxy for POST /api/ml/enroll-voice after DB VOCAL consent verification.
     * Raw enrollment bytes remain in RAM only.
     */
    @SuppressWarnings("unchecked")
    public Map<String, Object> proxyEnrollVoice(
            Long residentId,
            byte[] audioBytes,
            String originalFilename,
            boolean pilotOptIn
    ) {
        if (residentId == null) {
            throw new BadRequestException("residentId is required for consent-verified voice enrollment");
        }
        if (audioBytes == null || audioBytes.length == 0) {
            throw new BadRequestException("Recorded audio file is required for voice enrollment");
        }
        String url = aiServiceBaseUrl + "/api/ml/enroll-voice";
        HttpHeaders headers = buildTrustedVoiceHeaders(pilotOptIn);
        headers.setContentType(MediaType.MULTIPART_FORM_DATA);

        String safeFilename = (originalFilename != null && !originalFilename.isBlank())
                ? originalFilename.trim()
                : "elder_enrollment.wav";

        MultiValueMap<String, Object> multipart = new LinkedMultiValueMap<>();
        ByteArrayResource fileResource = new ByteArrayResource(audioBytes) {
            @Override
            public String getFilename() {
                return safeFilename;
            }
        };
        HttpHeaders filePartHeaders = new HttpHeaders();
        filePartHeaders.setContentType(MediaType.parseMediaType("audio/wav"));
        multipart.add("file", new HttpEntity<>(fileResource, filePartHeaders));
        multipart.add("resident_id", String.valueOf(residentId));

        try {
            ResponseEntity<Map> resp = restTemplate.postForEntity(
                    url,
                    new HttpEntity<>(multipart, headers),
                    Map.class
            );
            Map body = resp.getBody();
            if (!resp.getStatusCode().is2xxSuccessful() || body == null) {
                throw new AiServiceException("Voice enrollment endpoint returned an empty payload");
            }
            return (Map<String, Object>) body;
        } catch (HttpClientErrorException ex) {
            throw new BadRequestException("Voice enrollment rejected: " + ex.getResponseBodyAsString());
        } catch (RestClientException ex) {
            log.error("Voice enrollment proxy failure for residentId={}: {}", residentId, ex.getMessage());
            throw new AiServiceException("Voice enrollment microservice is unavailable at " + url, ex);
        }
    }

    private HttpHeaders buildTrustedVoiceHeaders(boolean pilotOptIn) {
        HttpHeaders headers = new HttpHeaders();
        // Set strictly by Spring Boot after ResidentAccessControlService + ConsentAndErasureService succeed
        headers.set("X-Carevora-Consent-Verified", "true");
        if (voicePilotEnabled && pilotOptIn) {
            headers.set("X-Carevora-Trusted-Voice-Pilot", "v3_1_p2");
        }
        return headers;
    }
}
