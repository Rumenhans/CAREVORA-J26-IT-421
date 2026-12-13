import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:carevora/features/assessment/application/emotional_assessment_service.dart';
import 'package:carevora/features/assessment/application/facial_emotion_ai_service.dart';

void main() {
  group('EmotionalAssessmentService - Question Polarity & Index Mapping', () {
    test('Identifies Q4 and Q5 as negative polarity questions', () {
      expect(EmotionalAssessmentService.negativeQuestionIds, contains(4));
      expect(EmotionalAssessmentService.negativeQuestionIds, contains(5));
      expect(EmotionalAssessmentService.negativeQuestionIds.length, 2);
    });

    test('Identifies Q1, Q2, Q3, Q6, Q7, Q8, Q9, Q10 as positive polarity questions', () {
      for (final id in [1, 2, 3, 6, 7, 8, 9, 10]) {
        expect(EmotionalAssessmentService.positiveQuestionIds, contains(id));
      }
      expect(EmotionalAssessmentService.positiveQuestionIds.length, 8);
    });

    test('Maps positive question answers correctly: Yes = 0 (favorable), No = 1 (adverse)', () {
      // Q1: "Are you feeling peaceful and content today?"
      expect(EmotionalAssessmentService.mapAnswerToBackendIndex(1, true), 0);
      expect(EmotionalAssessmentService.mapAnswerToBackendIndex(1, false), 1);

      // Q7: "Do you have hobbies or activities you still look forward to doing?"
      expect(EmotionalAssessmentService.mapAnswerToBackendIndex(7, true), 0);
      expect(EmotionalAssessmentService.mapAnswerToBackendIndex(7, false), 1);
    });

    test('Maps negative question answers correctly: No = 0 (favorable), Yes = 1 (adverse)', () {
      // Q4: "Do you often feel left out or lonely when people gather around?"
      expect(EmotionalAssessmentService.mapAnswerToBackendIndex(4, false), 0);
      expect(EmotionalAssessmentService.mapAnswerToBackendIndex(4, true), 1);

      // Q5: "Do you find yourself spending most of your day alone in your room?"
      expect(EmotionalAssessmentService.mapAnswerToBackendIndex(5, false), 0);
      expect(EmotionalAssessmentService.mapAnswerToBackendIndex(5, true), 1);
    });
  });

  group('EmotionalAssessmentService - Scoring & Risk Disambiguation', () {
    test('Calculates 100.0% wellness and 0.0% loneliness risk when all 10 answers are favorable', () {
      final answers = {
        1: true,  // Yes (favorable)
        2: true,  // Yes (favorable)
        3: true,  // Yes (favorable)
        4: false, // No (favorable, reverse-scored)
        5: false, // No (favorable, reverse-scored)
        6: true,  // Yes (favorable)
        7: true,  // Yes (favorable)
        8: true,  // Yes (favorable)
        9: true,  // Yes (favorable)
        10: true, // Yes (favorable)
      };

      final wellness = EmotionalAssessmentService.calculateWellnessScore(answers);
      final risk = EmotionalAssessmentService.calculateLonelinessRiskScore(wellness);

      expect(wellness, 100.0);
      expect(risk, 0.0);
    });

    test('Calculates 0.0% wellness and 100.0% loneliness risk when all 10 answers are adverse', () {
      final answers = {
        1: false, // No (adverse)
        2: false, // No (adverse)
        3: false, // No (adverse)
        4: true,  // Yes (adverse, reverse-scored)
        5: true,  // Yes (adverse, reverse-scored)
        6: false, // No (adverse)
        7: false, // No (adverse)
        8: false, // No (adverse)
        9: false, // No (adverse)
        10: false, // No (adverse)
      };

      final wellness = EmotionalAssessmentService.calculateWellnessScore(answers);
      final risk = EmotionalAssessmentService.calculateLonelinessRiskScore(wellness);

      expect(wellness, 0.0);
      expect(risk, 100.0);
    });

    test('Calculates 80.0% wellness and 20.0% loneliness risk for 8 favorable / 2 adverse', () {
      // 8 favorable answers, 2 adverse (e.g. Q1 adverse No, Q4 adverse Yes)
      final answers = {
        1: false, // adverse (0 pts)
        2: true,  // favorable
        3: true,  // favorable
        4: true,  // adverse (0 pts)
        5: false, // favorable
        6: true,  // favorable
        7: true,  // favorable
        8: true,  // favorable
        9: true,  // favorable
        10: true, // favorable
      };

      final wellness = EmotionalAssessmentService.calculateWellnessScore(answers);
      final risk = EmotionalAssessmentService.calculateLonelinessRiskScore(wellness);

      expect(wellness, 80.0);
      expect(risk, 20.0);
      // Disambiguation verification: wellness + risk = 100
      expect(wellness + risk, 100.0);
    });

    test('Loneliness risk is not confused with wellness score', () {
      // High loneliness risk (70.0%) means low wellness score (30.0%)
      const double wellnessScore = 30.0;
      final riskScore = EmotionalAssessmentService.calculateLonelinessRiskScore(wellnessScore);

      expect(riskScore, 70.0);
      expect(riskScore, isNot(equals(wellnessScore)));
      expect(riskScore, greaterThan(wellnessScore));
    });
  });

  group('EmotionalAssessmentService - Validation & Payload Construction', () {
    test('Validates completion correctly', () {
      final incompleteAnswers = <int, bool?>{
        1: true,
        2: false,
        3: true,
      };

      expect(EmotionalAssessmentService.areAllQuestionsAnswered(incompleteAnswers), isFalse);
      final missing = EmotionalAssessmentService.getUnansweredQuestions(incompleteAnswers);
      expect(missing, [4, 5, 6, 7, 8, 9, 10]);

      final completeAnswers = <int, bool?>{
        for (int i = 1; i <= 10; i++) i: true,
      };
      expect(EmotionalAssessmentService.areAllQuestionsAnswered(completeAnswers), isTrue);
      expect(EmotionalAssessmentService.getUnansweredQuestions(completeAnswers), isEmpty);
    });

    test('Builds 10-item integer payload matching Spring Boot AssessmentSubmissionRequest', () {
      final answers = {
        1: true,  // pos -> 0
        2: false, // pos -> 1
        3: true,  // pos -> 0
        4: false, // neg -> 0
        5: true,  // neg -> 1
        6: true,  // pos -> 0
        7: true,  // pos -> 0
        8: false, // pos -> 1
        9: true,  // pos -> 0
        10: true, // pos -> 0
      };

      final payload = EmotionalAssessmentService.buildAnswersPayload(answers);

      expect(payload.length, 10);
      expect(payload, equals([0, 1, 0, 0, 1, 0, 0, 1, 0, 0]));
      expect(payload.every((v) => v == 0 || v == 1), isTrue);
    });

    test('Correctly identifies exact missing question indices when partially answered', () {
      // User answered 1, 4, 6, 7, 8, 9 (6 answered, missing 2, 3, 5, 10)
      final partialAnswers = <int, bool?>{
        1: true,
        2: null,
        3: null,
        4: false,
        5: null,
        6: true,
        7: true,
        8: true,
        9: true,
        10: null,
      };

      expect(EmotionalAssessmentService.areAllQuestionsAnswered(partialAnswers), isFalse);
      final missing = EmotionalAssessmentService.getUnansweredQuestions(partialAnswers);
      expect(missing, equals([2, 3, 5, 10]));
    });

    test('Submission result parses complete multimodal payload including facial and voice', () {
      final json = {
        'id': 42,
        'residentId': 1,
        'overallScore': 80.0,
        'emotionalScore': 80.0,
        'socialScore': 75.0,
        'status': 'STABLE',
        'riskLevel': 'LOW',
        'trajectory': 'STABLE',
        'encouragingMessage': 'Mood and affect are stable.',
        'facialCheckIncluded': true,
        'voiceCheckIncluded': true,
      };

      final result = EmotionalAssessmentSubmissionResult.fromJson(json);
      expect(result.id, 42);
      expect(result.residentId, 1);
      expect(result.overallScore, 80.0);
      expect(result.facialCheckIncluded, isTrue);
      expect(result.voiceCheckIncluded, isTrue);
    });

    test('buildAnswersPayload rejects incomplete/null answers instead of converting null to 1', () {
      final incompleteAnswers = <int, bool?>{
        1: true,
        2: false,
        3: null,
        4: false,
        5: false,
        6: true,
        7: true,
        8: true,
        9: true,
        10: true,
      };

      expect(
        () => EmotionalAssessmentService.buildAnswersPayload(incompleteAnswers),
        throwsA(isA<EmotionalAssessmentException>()),
      );
    });
  });

  group('EmotionalAssessmentService - Unified 4-Modality Fusion & RALPA Error Handling', () {
    test('Applies exact 0.40 Q, 0.25 S, 0.20 F, 0.15 V weights when all 4 modalities are observed', () {
      final res = EmotionalAssessmentService.computeMultimodalFusion(
        questionnaireScore: 100.0,
        socialScore: 80.0,
        facialScore: 60.0,
        vocalScore: 40.0,
      );
      // 100*0.40 + 80*0.25 + 60*0.20 + 40*0.15 = 40 + 20 + 12 + 6 = 78.0
      expect(res.wellnessScore, 78.0);
      expect(res.lonelinessRisk, 22.0);
      expect(res.effWeightQ, 0.40);
      expect(res.effWeightS, 0.25);
      expect(res.effWeightF, 0.20);
      expect(res.effWeightV, 0.15);
      expect(res.activeModalityCount, 4);
    });

    test('Renormalizes weights across observed modalities without fabricating or penalizing missing ones', () {
      // Only Questionnaire (80.0) and Facial (60.0) observed: total_w = 0.40 + 0.20 = 0.60
      // wellness = (80*0.40 + 60*0.20) / 0.60 = 44 / 0.60 = 73.3
      final res = EmotionalAssessmentService.computeMultimodalFusion(
        questionnaireScore: 80.0,
        socialScore: null,
        facialScore: 60.0,
        vocalScore: null,
      );
      expect(res.wellnessScore, 73.3);
      expect(res.lonelinessRisk, 26.7);
      expect(res.effWeightS, 0.0);
      expect(res.effWeightV, 0.0);
      expect(res.effWeightQ + res.effWeightF, closeTo(1.0, 0.001));
      expect(res.activeModalityCount, 2);

      // Questionnaire-only (100.0) must stay 100.0 (previously penalized to 50.0!)
      final qOnly = EmotionalAssessmentService.computeMultimodalFusion(
        questionnaireScore: 100.0,
      );
      expect(qOnly.wellnessScore, 100.0);
      expect(qOnly.lonelinessRisk, 0.0);
      expect(qOnly.effWeightQ, 1.0);
    });

    test('fetchRalpaTrajectoryResult returns explicit unavailable state on HTTP 503', () async {
      final mockClient = MockClient((_) async => http.Response(
            '{"success":false,"message":"RALPA AI microservice is unavailable","data":null,"errorCode":"AI_SERVICE_UNAVAILABLE"}',
            503,
          ));

      final result = await EmotionalAssessmentService.fetchRalpaTrajectoryResult(
        residentId: 1,
        client: mockClient,
      );

      expect(result.isAvailable, isFalse);
      expect(result.data, isNull);
      expect(result.statusCode, 503);
      expect(result.errorMessage, contains('unavailable'));
    });
  });

  group('FacialEmotionAiService - Phase 2 Probability-Weighted Scoring & Low-Confidence Handling', () {
    test('Computes continuous probability-weighted and confidence-attenuated score (no hardcoded label lookup)', () {
      // Pure happy at 90% confidence -> 50 + 0.90 * (95 - 50) = 90.5
      final pureHappy = FacialEmotionAiService.computeFacialWellnessScore(
        fiveClassPercentages: const {
          'happy': 100.0,
          'calm': 0.0,
          'sad': 0.0,
          'angry': 0.0,
          'fear': 0.0,
        },
        confidence: 0.90,
        isSuccess: true,
      );
      expect(pureHappy, 90.5);

      // Mixed distribution where "happy" is still dominant (55%) but 45% is sad -> much lower score
      final mixedHappy = FacialEmotionAiService.computeFacialWellnessScore(
        fiveClassPercentages: const {
          'happy': 55.0,
          'calm': 0.0,
          'sad': 45.0,
          'angry': 0.0,
          'fear': 0.0,
        },
        confidence: 0.55,
        isSuccess: true,
      );
      expect(mixedHappy, isNotNull);
      expect(mixedHappy!, lessThan(pureHappy!));
      expect(mixedHappy, greaterThan(50.0));
    });

    test('Returns null for missing facial observation (isSuccess == false or empty probabilities)', () {
      final noFace = FacialEmotionAiService.computeFacialWellnessScore(
        fiveClassPercentages: const {},
        confidence: 0.0,
        isSuccess: false,
      );
      expect(noFace, isNull);

      final emptyProbs = FacialEmotionAiService.computeFacialWellnessScore(
        fiveClassPercentages: const {},
        confidence: 0.80,
        isSuccess: true,
      );
      expect(emptyProbs, isNull);
    });

    test('Returns null for low-confidence facial prediction (< 0.35) and excludes facial from fusion', () {
      final lowConfScore = FacialEmotionAiService.computeFacialWellnessScore(
        fiveClassPercentages: const {
          'happy': 30.0,
          'calm': 25.0,
          'sad': 20.0,
          'angry': 15.0,
          'fear': 10.0,
        },
        confidence: 0.30,
        isSuccess: true,
      );
      expect(lowConfScore, isNull);

      // When lowConfScore is null, multimodal fusion renormalizes without facial
      final fused = EmotionalAssessmentService.computeMultimodalFusion(
        questionnaireScore: 80.0,
        socialScore: 80.0,
        facialScore: lowConfScore,
        vocalScore: null,
      );
      expect(fused.effWeightF, 0.0);
      expect(fused.wellnessScore, 80.0);
      expect(fused.activeModalityCount, 2);
    });
  });

  group('EmotionalAssessmentService - Phase 3 Evaluation Result Loading', () {
    test('fetchRalpaEvaluationResult parses verified evaluation JSON payload', () async {
      final mockClient = MockClient((_) async => http.Response(
            '{"success":true,"message":"ok","data":{"schema_version":"phase3_v1","dataset_transparency":{"is_synthetic":true,"real_data_samples":0},"comparative_benchmark":{"primary_family":"lightgbm"}}}',
            200,
          ));

      final result = await EmotionalAssessmentService.fetchRalpaEvaluationResult(client: mockClient);
      expect(result.isAvailable, isTrue);
      expect(result.statusCode, 200);
      expect(result.data, isNotNull);
      expect(result.data!['schema_version'], 'phase3_v1');
      expect((result.data!['dataset_transparency'] as Map)['is_synthetic'], isTrue);
    });

    test('fetchRalpaEvaluationResult returns explicit unavailable state on HTTP 503 without fabricating metrics', () async {
      final mockClient = MockClient((_) async => http.Response(
            '{"success":false,"message":"RALPA comparative evaluation service is unavailable"}',
            503,
          ));

      final result = await EmotionalAssessmentService.fetchRalpaEvaluationResult(client: mockClient);
      expect(result.isAvailable, isFalse);
      expect(result.data, isNull);
      expect(result.statusCode, 503);
      expect(result.errorMessage, contains('unavailable'));
    });
  });

  group('EmotionalAssessmentService - Phase 4D Cache Erasure & Strict Consent Helpers', () {
    test('clearLocalCachedSummaries wipes full cache or specific resident summaries on withdrawal/erasure', () async {
      SharedPreferences.setMockInitialValues({});
      await EmotionalAssessmentService.clearLocalCachedSummaries();

      await EmotionalAssessmentService.recordLiveElderAssessmentSummary({
        'summaryKey': 'k_res_1',
        'residentId': 1,
        'residentName': 'Resident 1',
        'questionnaireWellness': 80.0,
        'timestamp': DateTime.now().toIso8601String(),
      });
      await EmotionalAssessmentService.recordLiveElderAssessmentSummary({
        'summaryKey': 'k_res_2',
        'residentId': 2,
        'residentName': 'Resident 2',
        'questionnaireWellness': 70.0,
        'timestamp': DateTime.now().toIso8601String(),
      });
      expect(EmotionalAssessmentService.liveElderSummariesNotifier.value.length, 2);

      // Selective purge for Resident 1 preserves Resident 2
      await EmotionalAssessmentService.clearLocalCachedSummaries(residentId: 1);
      expect(EmotionalAssessmentService.liveElderSummariesNotifier.value.length, 1);
      expect(EmotionalAssessmentService.liveElderSummariesNotifier.value.first['residentId'], 2);

      // Full purge (logout) empties both notifier and SharedPreferences
      await EmotionalAssessmentService.clearLocalCachedSummaries();
      expect(EmotionalAssessmentService.liveElderSummariesNotifier.value, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('carevora_elder_assessment_summaries_v1'), isNull);
    });

    test('bindCacheToSession wipes previous user cache on account switch', () async {
      SharedPreferences.setMockInitialValues({
        'carevora_elder_assessment_summaries_owner_v1': 'resident1@carevora.com',
      });
      await EmotionalAssessmentService.recordLiveElderAssessmentSummary({
        'summaryKey': 'k_old',
        'residentId': 1,
        'questionnaireWellness': 85.0,
        'timestamp': DateTime.now().toIso8601String(),
      });
      expect(EmotionalAssessmentService.liveElderSummariesNotifier.value.length, 1);

      await EmotionalAssessmentService.bindCacheToSession(ownerEmail: 'resident2@carevora.com');
      expect(EmotionalAssessmentService.liveElderSummariesNotifier.value, isEmpty);
    });

    test('withdrawResidentConsent & fetchConsentStatus enforce consent lifecycle and purge cache', () async {
      SharedPreferences.setMockInitialValues({});
      await EmotionalAssessmentService.recordLiveElderAssessmentSummary({
        'summaryKey': 'k_withdraw',
        'residentId': 9,
        'questionnaireWellness': 75.0,
        'timestamp': DateTime.now().toIso8601String(),
      });

      final statusClient = MockClient((_) async => http.Response(
            '{"success":true,"data":{"residentId":9,"scope":"FACIAL","active":true,"state":"ACTIVE"}}',
            200,
          ));
      final status = await EmotionalAssessmentService.fetchConsentStatus(
        residentId: 9,
        scope: 'FACIAL',
        client: statusClient,
      );
      expect(status['active'], isTrue);
      expect(status['state'], 'ACTIVE');

      final withdrawClient = MockClient((_) async => http.Response(
            '{"success":true,"data":{"id":44,"status":"WITHDRAWN"}}',
            200,
          ));
      final withdrawn = await EmotionalAssessmentService.withdrawResidentConsent(
        residentId: 9,
        consentId: 44,
        client: withdrawClient,
      );
      expect(withdrawn, isTrue);
      expect(
        EmotionalAssessmentService.liveElderSummariesNotifier.value
            .where((item) => item['residentId'] == 9),
        isEmpty,
      );
    });
  });
}

