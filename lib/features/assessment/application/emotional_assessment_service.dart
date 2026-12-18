import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/config/app_config.dart';

/// Clinical domain result after submitting an emotional wellness assessment.
class EmotionalAssessmentSubmissionResult {
  final int id;
  final int residentId;
  final double overallScore;
  final double emotionalScore;
  final double socialScore;
  final String status;
  final String riskLevel;
  final String trajectory;
  final String encouragingMessage;
  final bool facialCheckIncluded;
  final bool voiceCheckIncluded;

  const EmotionalAssessmentSubmissionResult({
    required this.id,
    required this.residentId,
    required this.overallScore,
    required this.emotionalScore,
    required this.socialScore,
    required this.status,
    required this.riskLevel,
    required this.trajectory,
    required this.encouragingMessage,
    this.facialCheckIncluded = false,
    this.voiceCheckIncluded = false,
  });

  factory EmotionalAssessmentSubmissionResult.fromJson(Map<String, dynamic> json) {
    return EmotionalAssessmentSubmissionResult(
      id: (json['id'] as num?)?.toInt() ?? 0,
      residentId: (json['residentId'] as num?)?.toInt() ?? 0,
      overallScore: (json['overallScore'] as num?)?.toDouble() ?? 0.0,
      emotionalScore: (json['emotionalScore'] as num?)?.toDouble() ?? 0.0,
      socialScore: (json['socialScore'] as num?)?.toDouble() ?? 0.0,
      status: json['status'] as String? ?? 'STABLE',
      riskLevel: json['riskLevel'] as String? ?? 'LOW',
      trajectory: json['trajectory'] as String? ?? 'STABLE',
      encouragingMessage: json['encouragingMessage'] as String? ?? '',
      facialCheckIncluded: json['facialCheckIncluded'] as bool? ?? false,
      voiceCheckIncluded: json['voiceCheckIncluded'] as bool? ?? false,
    );
  }
}

/// Custom exception for assessment submission failures.
class EmotionalAssessmentException implements Exception {
  final String message;
  final int? statusCode;

  const EmotionalAssessmentException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Result of unified 4-modality research fusion (0.40 Q, 0.25 S, 0.20 F, 0.15 V)
/// with mathematically normalized reweighting across observed modalities only.
class MultimodalFusionResult {
  final double wellnessScore;
  final double lonelinessRisk;
  final double effWeightQ;
  final double effWeightS;
  final double effWeightF;
  final double effWeightV;
  final int activeModalityCount;
  final String riskTier;
  final String formulaSummary;

  const MultimodalFusionResult({
    required this.wellnessScore,
    required this.lonelinessRisk,
    required this.effWeightQ,
    required this.effWeightS,
    required this.effWeightF,
    required this.effWeightV,
    required this.activeModalityCount,
    required this.riskTier,
    required this.formulaSummary,
  });
}

/// Explicit result wrapper for RALPA trajectory fetches so UI displays
/// an honest error/unavailable state instead of fabricated predictions.
class RalpaTrajectoryFetchResult {
  final Map<String, dynamic>? data;
  final bool isAvailable;
  final String? errorMessage;
  final int? statusCode;

  const RalpaTrajectoryFetchResult({
    this.data,
    required this.isAvailable,
    this.errorMessage,
    this.statusCode,
  });
}

/// Service handling score calculation and authenticated submission for emotional assessments.
class EmotionalAssessmentService {
  /// Research Methodology Sec 3.2 canonical multimodal fusion weights.
  static const double weightQuestionnaire = 0.40;
  static const double weightSocial = 0.25;
  static const double weightFacial = 0.20;
  static const double weightVocal = 0.15;
  /// Question IDs with Negative Polarity (Reverse-Scored):
  /// Q4: "Do you often feel left out or lonely when people gather around?"
  /// Q5: "Do you find yourself spending most of your day alone in your room?"
  /// For these items, answering 'No' is favorable (wellness=1), and 'Yes' is adverse (wellness=0).
  static const Set<int> negativeQuestionIds = {4, 5};

  /// Question IDs with Positive Polarity:
  /// Q1, Q2, Q3, Q6, Q7, Q8, Q9, Q10.
  /// For these items, answering 'Yes' is favorable (wellness=1), and 'No' is adverse (wellness=0).
  static const Set<int> positiveQuestionIds = {1, 2, 3, 6, 7, 8, 9, 10};

  static String get baseUrl => AppConfig.backendBaseUrl;

  /// Validates that all questions from 1 to [totalQuestions] have been answered.
  static bool areAllQuestionsAnswered(
    Map<int, bool?> answers, {
    int totalQuestions = 10,
  }) {
    for (int i = 1; i <= totalQuestions; i++) {
      if (answers[i] == null) {
        return false;
      }
    }
    return true;
  }

  /// Returns a list of question IDs that have not yet been answered.
  static List<int> getUnansweredQuestions(
    Map<int, bool?> answers, {
    int totalQuestions = 10,
  }) {
    final List<int> missing = [];
    for (int i = 1; i <= totalQuestions; i++) {
      if (answers[i] == null) {
        missing.add(i);
      }
    }
    return missing;
  }

  /// Maps a question ID and boolean answer to the Spring Boot backend's selectedIndex contract.
  /// Backend expects `List<Integer>` answers where:
  ///   0 = Favorable/Wellness choice (0 deduction)
  ///   1 = Adverse/Risk choice (1 deduction)
  static int mapAnswerToBackendIndex(int questionId, bool answer) {
    if (negativeQuestionIds.contains(questionId)) {
      // Negative question (e.g. "Do you feel left out?"):
      // No is favorable (0), Yes is adverse (1).
      return answer ? 1 : 0;
    } else {
      // Positive question (e.g. "Are you feeling peaceful?"):
      // Yes is favorable (0), No is adverse (1).
      return answer ? 0 : 1;
    }
  }

  /// Calculates the standardized Questionnaire Emotional Wellness Score (0.0 to 100.0).
  /// Higher is better.
  /// Each favorable answer awards (100 / totalQuestions) points.
  static double calculateWellnessScore(
    Map<int, bool?> answers, {
    int totalQuestions = 10,
  }) {
    if (totalQuestions <= 0) return 0.0;
    double favorableCount = 0.0;

    for (int i = 1; i <= totalQuestions; i++) {
      final ans = answers[i];
      if (ans == null) continue;

      final backendIndex = mapAnswerToBackendIndex(i, ans);
      if (backendIndex == 0) {
        favorableCount += 1.0;
      }
    }

    final score = (favorableCount / totalQuestions) * 100.0;
    return double.parse(score.toStringAsFixed(1));
  }

  /// Calculates the Loneliness & Social Isolation Risk Score (0.0 to 100.0).
  /// Higher is worse.
  /// Risk Score = 100.0 - Wellness Score.
  static double calculateLonelinessRiskScore(double wellnessScore) {
    final risk = (100.0 - wellnessScore).clamp(0.0, 100.0);
    return double.parse(risk.toStringAsFixed(1));
  }

  /// Builds the `List<int>` answers payload matching Spring Boot AssessmentSubmissionRequest.
  /// Strictly requires all [totalQuestions] items to be answered; never converts null/skipped to 1.
  static List<int> buildAnswersPayload(
    Map<int, bool?> answers, {
    int totalQuestions = 10,
  }) {
    final missing = getUnansweredQuestions(answers, totalQuestions: totalQuestions);
    if (missing.isNotEmpty) {
      throw EmotionalAssessmentException(
        'All $totalQuestions questionnaire questions must be answered before submission. '
        'Unanswered questions: ${missing.map((q) => 'Q$q').join(', ')}.',
        statusCode: 400,
      );
    }

    final List<int> payload = [];
    for (int i = 1; i <= totalQuestions; i++) {
      final ans = answers[i]!;
      payload.add(mapAnswerToBackendIndex(i, ans));
    }
    return payload;
  }

  /// Computes unified 4-modality wellness and risk scores using Sec 3.2 weights
  /// (Questionnaire=0.40, Social=0.25, Facial=0.20, Vocal=0.15), reweighting strictly
  /// across observed (non-null, finite) modalities without fabricating missing scores.
  static MultimodalFusionResult computeMultimodalFusion({
    double? questionnaireScore,
    double? socialScore,
    double? facialScore,
    double? vocalScore,
  }) {
    double? sanitize(double? val) {
      if (val == null || val.isNaN || val.isInfinite) return null;
      return val.clamp(0.0, 100.0).toDouble();
    }

    final double? q = sanitize(questionnaireScore);
    final double? s = sanitize(socialScore);
    final double? f = sanitize(facialScore);
    final double? v = sanitize(vocalScore);

    double totalActiveWeight = 0.0;
    int activeCount = 0;
    if (q != null) {
      totalActiveWeight += weightQuestionnaire;
      activeCount++;
    }
    if (s != null) {
      totalActiveWeight += weightSocial;
      activeCount++;
    }
    if (f != null) {
      totalActiveWeight += weightFacial;
      activeCount++;
    }
    if (v != null) {
      totalActiveWeight += weightVocal;
      activeCount++;
    }

    if (totalActiveWeight <= 0.0) {
      return const MultimodalFusionResult(
        wellnessScore: 0.0,
        lonelinessRisk: 100.0,
        effWeightQ: 0.0,
        effWeightS: 0.0,
        effWeightF: 0.0,
        effWeightV: 0.0,
        activeModalityCount: 0,
        riskTier: 'High Risk',
        formulaSummary: 'No observed modalities recorded.',
      );
    }

    final double effQ = q != null ? (weightQuestionnaire / totalActiveWeight) : 0.0;
    final double effS = s != null ? (weightSocial / totalActiveWeight) : 0.0;
    final double effF = f != null ? (weightFacial / totalActiveWeight) : 0.0;
    final double effV = v != null ? (weightVocal / totalActiveWeight) : 0.0;

    final double weightedSum =
        (q != null ? q * effQ : 0.0) +
        (s != null ? s * effS : 0.0) +
        (f != null ? f * effF : 0.0) +
        (v != null ? v * effV : 0.0);

    final double wellness = double.parse(weightedSum.clamp(0.0, 100.0).toStringAsFixed(1));
    final double risk = double.parse((100.0 - wellness).clamp(0.0, 100.0).toStringAsFixed(1));
    final String riskTier = risk >= 65.0
        ? 'High Risk'
        : (risk >= 40.0 ? 'Moderate Risk' : 'Low Risk');

    final List<String> parts = [];
    if (q != null) parts.add('(${(effQ * 100).round()}% Q × ${q.round()}%)');
    if (s != null) parts.add('(${(effS * 100).round()}% S × ${s.round()}%)');
    if (f != null) parts.add('(${(effF * 100).round()}% F × ${f.round()}%)');
    if (v != null) parts.add('(${(effV * 100).round()}% V × ${v.round()}%)');

    return MultimodalFusionResult(
      wellnessScore: wellness,
      lonelinessRisk: risk,
      effWeightQ: double.parse(effQ.toStringAsFixed(4)),
      effWeightS: double.parse(effS.toStringAsFixed(4)),
      effWeightF: double.parse(effF.toStringAsFixed(4)),
      effWeightV: double.parse(effV.toStringAsFixed(4)),
      activeModalityCount: activeCount,
      riskTier: riskTier,
      formulaSummary: 'Formula: ${parts.join(' + ')} = $wellness%',
    );
  }

  /// Submits the completed assessment to Spring Boot endpoint POST /api/assessments/submit.
  static Future<EmotionalAssessmentSubmissionResult> submitAssessment({
    required int residentId,
    required List<int> answers,
    bool includeFacialCheck = false,
    bool includeVoiceCheck = false,
    double? facialScore,
    double? vocalScore,
    String? dominantEmotion,
    double? facialConfidence,
    Map<String, double>? facialProbabilities,
    String? facialMissingReason,
    double? vocalPositiveScore,
    double? vocalStressScore,
    double? speechRateWordsPerSec,
    double? responseLatencySec,
    String? vocalMissingReason,
    String questionnaireVersion = 'UCLA-CAREVORA-Q10-V1',
    String languageCode = 'en',
    String? assessedAtUtc,
    Map<int, String>? negativeReasons,
    String? token,
  }) async {
    final uri = Uri.parse('$baseUrl/api/assessments/submit');
    final Map<String, String> headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };

    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    final Map<String, dynamic> bodyMap = {
      'residentId': residentId,
      'answers': answers,
      'includeFacialCheck': includeFacialCheck,
      'includeVoiceCheck': includeVoiceCheck,
      'facialScore': ?facialScore,
      'vocalScore': ?vocalScore,
      'dominantEmotion': ?dominantEmotion,
      'facialConfidence': ?facialConfidence,
      'facialProbabilities': ?facialProbabilities,
      'facialMissingReason': ?facialMissingReason,
      'vocalPositiveScore': ?vocalPositiveScore,
      'vocalStressScore': ?vocalStressScore,
      'speechRateWordsPerSec': ?speechRateWordsPerSec,
      'responseLatencySec': ?responseLatencySec,
      'vocalMissingReason': ?vocalMissingReason,
      'questionnaireVersion': questionnaireVersion,
      'languageCode': languageCode,
      'assessedAtUtc': assessedAtUtc ?? DateTime.now().toUtc().toIso8601String(),
      if (negativeReasons != null && negativeReasons.isNotEmpty)
        'negativeReasons': {
          for (final e in negativeReasons.entries)
            if (e.value.trim().isNotEmpty) e.key.toString(): e.value.trim(),
        },
    };

    final http.Response res;
    try {
      res = await http
          .post(uri, headers: headers, body: jsonEncode(bodyMap))
          .timeout(const Duration(seconds: 8));
    } catch (e) {
      throw EmotionalAssessmentException(
        'Unable to connect to Carevora server at $baseUrl. Please verify your connection.',
      );
    }

    Map<String, dynamic>? decoded;
    try {
      decoded = jsonDecode(res.body) as Map<String, dynamic>?;
    } catch (_) {}

    if (res.statusCode == 200 && decoded != null && decoded['success'] == true) {
      final data = decoded['data'] as Map<String, dynamic>;
      final result = EmotionalAssessmentSubmissionResult.fromJson(data);
      cacheLocalAssessment(residentId, {
        'id': result.id,
        'residentId': result.residentId,
        'overallScore': result.overallScore,
        'emotionalScore': result.emotionalScore,
        'socialScore': result.socialScore,
        'status': result.status,
        'riskLevel': result.riskLevel,
        'trajectory': result.trajectory,
        'encouragingMessage': result.encouragingMessage,
        'facialCheckIncluded': result.facialCheckIncluded,
        'voiceCheckIncluded': result.voiceCheckIncluded,
        'dominantEmotion': dominantEmotion,
        if (negativeReasons != null && negativeReasons.isNotEmpty)
          'negativeReasons': negativeReasons.map((k, v) => MapEntry(k.toString(), v)),
        'timestamp': DateTime.now().toIso8601String(),
        'assessedBy': 'Care Specialist',
      });
      return result;
    }

    final String message = decoded?['message'] as String? ??
        (res.statusCode == 401
            ? 'Authentication required. Please log in to save the assessment.'
            : res.statusCode == 403
                ? 'Permission denied: You are not authorized to record assessments for this resident.'
                : res.statusCode == 404
                    ? 'Resident record (ID: $residentId) was not found in the database.'
                    : 'Failed to save assessment to server (HTTP ${res.statusCode}).');

    throw EmotionalAssessmentException(message, statusCode: res.statusCode);
  }

  static final Map<int, List<Map<String, dynamic>>> _localSubmittedAssessments = {};
  static const String _elderSummaryStorageKey = 'carevora_elder_assessment_summaries_v1';
  static const String _elderSummaryOwnerStorageKey = 'carevora_elder_assessment_summaries_owner_v1';

  /// Live reactive list of latest Elder Assessment Summaries shared with Caregivers.
  static final ValueNotifier<List<Map<String, dynamic>>> liveElderSummariesNotifier =
      ValueNotifier<List<Map<String, dynamic>>>(<Map<String, dynamic>>[]);

  static const Duration summaryRetentionPeriod = Duration(days: 30);

  static DateTime? _parseSummaryTimestamp(String? iso) {
    if (iso == null || iso.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(iso.trim());
    return parsed?.toLocal();
  }

  static bool isSummaryWithinLastWeek(String? iso, {DateTime? now}) {
    final dt = _parseSummaryTimestamp(iso);
    if (dt == null) return false;
    final refNow = now ?? DateTime.now();
    return refNow.difference(dt) <= summaryRetentionPeriod;
  }

  static Map<String, dynamic> applyFixedMultimodalFormula(Map<String, dynamic> raw) {
    final copy = Map<String, dynamic>.from(raw);
    final double? qScore = (copy['questionnaireWellness'] as num?)?.toDouble();
    final bool hasSocial = copy['hasSocialAudit'] == true || copy['socialScore'] != null;
    final double? socialScore = hasSocial ? (copy['socialScore'] as num?)?.toDouble() : null;
    final bool hasFacial = copy['hasFacialActivity'] == true;
    final double? facialScore = hasFacial ? (copy['facialScore'] as num?)?.toDouble() : null;
    final bool hasVoice = copy['hasVoiceSession'] == true;
    final double? voiceScore = hasVoice ? (copy['voiceScore'] as num?)?.toDouble() : null;

    final fusion = computeMultimodalFusion(
      questionnaireScore: qScore,
      socialScore: socialScore,
      facialScore: facialScore,
      vocalScore: voiceScore,
    );

    copy['effWeightQ'] = fusion.effWeightQ;
    copy['effWeightS'] = fusion.effWeightS;
    copy['effWeightF'] = fusion.effWeightF;
    copy['effWeightV'] = fusion.effWeightV;
    copy['hasSocialAudit'] = socialScore != null;
    if (socialScore != null) {
      copy['socialScore'] = socialScore;
    }
    copy['facialScore'] = facialScore ?? 0.0;
    copy['voiceScore'] = voiceScore ?? 0.0;
    copy['activeModalityCount'] = fusion.activeModalityCount;
    copy['wellnessScore'] = fusion.wellnessScore;
    copy['lonelinessRisk'] = fusion.lonelinessRisk;
    copy['riskTier'] = fusion.riskTier;
    copy['isHighRisk'] = fusion.lonelinessRisk >= 65.0;
    copy['formulaSummary'] = fusion.formulaSummary;
    return copy;
  }

  static List<Map<String, dynamic>> _pruneAndSortSevenDays(
    List<Map<String, dynamic>> items,
  ) {
    final now = DateTime.now();
    final filtered = items
        .where((item) => isSummaryWithinLastWeek(item['timestamp']?.toString(), now: now))
        .map((e) => applyFixedMultimodalFormula(e))
        .toList();
    filtered.sort((a, b) {
      final dtA = _parseSummaryTimestamp(a['timestamp']?.toString()) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final dtB = _parseSummaryTimestamp(b['timestamp']?.toString()) ?? DateTime.fromMillisecondsSinceEpoch(0);
      return dtB.compareTo(dtA);
    });
    if (filtered.length > 100) {
      filtered.removeRange(100, filtered.length);
    }
    return filtered;
  }

  /// Clears locally cached resident summaries (`carevora_elder_assessment_summaries_v1` +
  /// in-memory notifier). Pass `residentId` to purge only a specific resident (e.g. after
  /// consent withdrawal or data erasure), or omit `residentId` to wipe all cached summaries
  /// (e.g. on logout or account switch).
  static Future<void> clearLocalCachedSummaries({int? residentId}) async {
    if (residentId == null) {
      liveElderSummariesNotifier.value = <Map<String, dynamic>>[];
      _localSubmittedAssessments.clear();
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_elderSummaryStorageKey);
        await prefs.remove(_elderSummaryOwnerStorageKey);
      } catch (_) {}
      return;
    }

    _localSubmittedAssessments.remove(residentId);
    final filtered = liveElderSummariesNotifier.value
        .where((item) => (item['residentId'] as num?)?.toInt() != residentId)
        .toList();
    liveElderSummariesNotifier.value = filtered;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_elderSummaryStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final remaining = decoded
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .where((item) => (item['residentId'] as num?)?.toInt() != residentId)
              .toList();
          if (remaining.isEmpty) {
            await prefs.remove(_elderSummaryStorageKey);
          } else {
            await prefs.setString(_elderSummaryStorageKey, jsonEncode(remaining));
          }
        }
      }
    } catch (_) {}
  }

  /// Ensures cached SharedPreferences summaries belong to the active authenticated email;
  /// if another user signs in on the same device without clean logout, wipes stale cache.
  static Future<void> bindCacheToSession({required String? ownerEmail}) async {
    final normalized = ownerEmail?.trim().toLowerCase() ?? '';
    if (normalized.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final existingOwner = prefs.getString(_elderSummaryOwnerStorageKey)?.trim().toLowerCase();
      if (existingOwner != null && existingOwner.isNotEmpty && existingOwner != normalized) {
        await clearLocalCachedSummaries();
      }
      await prefs.setString(_elderSummaryOwnerStorageKey, normalized);
    } catch (_) {}
  }

  static Future<void> loadElderAssessmentSummaries() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final currentEmail = prefs.getString('carevora_email')?.trim().toLowerCase();
      final cacheOwner = prefs.getString(_elderSummaryOwnerStorageKey)?.trim().toLowerCase();
      if (currentEmail != null &&
          currentEmail.isNotEmpty &&
          cacheOwner != null &&
          cacheOwner.isNotEmpty &&
          currentEmail != cacheOwner) {
        await clearLocalCachedSummaries();
        return;
      }
      final raw = prefs.getString(_elderSummaryStorageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final parsed = _pruneAndSortSevenDays(
        decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
      );
      final currentEncoded = jsonEncode(liveElderSummariesNotifier.value);
      final nextEncoded = jsonEncode(parsed);
      if (currentEncoded != nextEncoded) {
        liveElderSummariesNotifier.value = parsed;
      }
      if (decoded.length != parsed.length) {
        await prefs.setString(_elderSummaryStorageKey, nextEncoded);
      }
    } catch (_) {}
  }

  static Future<void> recordLiveElderAssessmentSummary(
    Map<String, dynamic> summary,
  ) async {
    final copy = Map<String, dynamic>.from(summary);
    final key = copy['summaryKey']?.toString();
    final backendId = copy['backendAssessmentId']?.toString();
    final updated = List<Map<String, dynamic>>.from(liveElderSummariesNotifier.value);
    if (key != null && key.isNotEmpty) {
      updated.removeWhere((item) => item['summaryKey']?.toString() == key);
    }
    if (backendId != null && backendId.isNotEmpty) {
      updated.removeWhere((item) => item['backendAssessmentId']?.toString() == backendId);
    }
    updated.insert(0, copy);
    final pruned = _pruneAndSortSevenDays(updated);
    liveElderSummariesNotifier.value = pruned;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_elderSummaryStorageKey, jsonEncode(pruned));
    } catch (_) {}
  }

  static Map<String, dynamic> _buildSummaryFromBackendRecord({
    required int residentId,
    required String residentName,
    required Map<String, dynamic> record,
  }) {
    final int assessmentId = (record['id'] as num?)?.toInt() ?? 0;
    final double fallbackScore = (record['emotionalScore'] as num?)?.toDouble() ??
        (record['overallScore'] as num?)?.toDouble() ??
        0.0;

    final List<Map<String, dynamic>> factors = record['contributingFactors'] is List
        ? List<Map<String, dynamic>>.from(
            (record['contributingFactors'] as List).whereType<Map>(),
          )
        : const [];

    double qScore = fallbackScore;
    bool hasFacial = false;
    double facialScore = 0.0;
    String dominantFaceEmotion = 'Not Recorded';
    double facialConf = 0.0;
    bool hasVoice = false;
    double voiceScore = 0.0;
    String voiceEmotion = 'Not Recorded';
    double voiceConf = 0.0;

    for (final factor in factors) {
      final cat = factor['category']?.toString().toLowerCase() ?? '';
      final fScore = (factor['score'] as num?)?.toDouble() ?? 0.0;
      final desc = factor['description']?.toString() ?? '';
      if (cat == 'questionnaire') {
        qScore = fScore;
      } else if (cat == 'facial') {
        hasFacial = true;
        facialScore = fScore;
        final emotionMatch = RegExp(r'detected\s+([A-Za-z_]+)', caseSensitive: false).firstMatch(desc);
        final observedMatch = RegExp(r'observed\s+([A-Za-z_]+)', caseSensitive: false).firstMatch(desc);
        dominantFaceEmotion = emotionMatch?.group(1)?.toUpperCase() ??
            observedMatch?.group(1)?.toUpperCase() ??
            'OBSERVED';
        final confMatch = RegExp(r'([0-9]+(?:\.[0-9]+)?)%\s*confidence', caseSensitive: false).firstMatch(desc);
        if (confMatch != null) {
          final pct = double.tryParse(confMatch.group(1) ?? '');
          if (pct != null) facialConf = pct / 100.0;
        }
      } else if (cat == 'voice') {
        hasVoice = true;
        voiceScore = fScore;
        voiceEmotion = 'Acoustic Prosody';
      }
    }

    final double? socialScore = (record['socialScore'] as num?)?.toDouble();
    final fusion = computeMultimodalFusion(
      questionnaireScore: qScore,
      socialScore: socialScore,
      facialScore: hasFacial ? facialScore : null,
      vocalScore: hasVoice ? voiceScore : null,
    );

    final double wellness = fusion.wellnessScore;
    final double risk = fusion.lonelinessRisk;
    final String riskTier = fusion.riskTier;

    final int favorableCount = (qScore / 10.0).round().clamp(0, 10);
    final Map<String, dynamic> rawReasons = <String, dynamic>{};
    if (record['negativeReasons'] is Map) {
      (record['negativeReasons'] as Map).forEach((k, v) {
        final key = k.toString().trim();
        final val = v?.toString().trim() ?? '';
        if (key.isNotEmpty && val.isNotEmpty) {
          rawReasons[key] = val;
        }
      });
    }
    final List<int> adverseQuestionIds = record['adverseQuestionIds'] is List
        ? (record['adverseQuestionIds'] as List)
            .map((e) => (e as num?)?.toInt() ?? int.tryParse(e.toString()) ?? 0)
            .where((id) => id >= 1 && id <= 10)
            .toList()
        : <int>[];

    return {
      'summaryKey': 'backend_${residentId}_$assessmentId',
      'backendAssessmentId': assessmentId,
      'residentId': residentId,
      'residentName': residentName,
      'timestamp': record['timestamp']?.toString() ?? DateTime.now().toIso8601String(),
      'wellnessScore': wellness,
      'lonelinessRisk': risk,
      'riskTier': riskTier,
      'isHighRisk': risk >= 65.0,
      'questionnaireWellness': qScore,
      'hasSocialAudit': socialScore != null,
      if (socialScore != null) 'socialScore': socialScore,
      'favorableCount': favorableCount,
      'skippedCount': 0,
      'answeredCount': 10,
      'totalQuestions': 10,
      'hasFacialActivity': hasFacial,
      'facialScore': facialScore,
      'dominantFaceEmotion': dominantFaceEmotion,
      'facialConf': facialConf,
      'hasVoiceSession': hasVoice,
      'voiceScore': voiceScore,
      'voiceEmotion': voiceEmotion,
      'voiceConf': voiceConf,
      'effWeightQ': fusion.effWeightQ,
      'effWeightS': fusion.effWeightS,
      'effWeightF': fusion.effWeightF,
      'effWeightV': fusion.effWeightV,
      'activeModalityCount': fusion.activeModalityCount,
      'all4ModalitiesComplete': hasFacial && hasVoice && socialScore != null,
      'formulaSummary': fusion.formulaSummary,
      'submitted': true,
      'negativeReasons': rawReasons,
      if (adverseQuestionIds.isNotEmpty) 'adverseQuestionIds': adverseQuestionIds,
    };
  }

  /// Syncs submitted Elder Assessment Summaries from the last 7 days from the backend
  /// and merges them with local SharedPreferences summaries so assessments remain
  /// visible across browser sessions/ports for up to one week.
  static Future<void> syncRecentBackendElderSummaries({
    String? token,
    Map<int, String>? fallbackResidents,
  }) async {
    try {
      await loadElderAssessmentSummaries();

      final Map<int, String> residentNames = {
        ...?fallbackResidents,
      };
      for (final item in liveElderSummariesNotifier.value) {
        final rId = (item['residentId'] as num?)?.toInt();
        final rName = item['residentName']?.toString();
        if (rId != null && rName != null && rName.isNotEmpty) {
          residentNames.putIfAbsent(rId, () => rName);
        }
      }

      final uri = Uri.parse('$baseUrl/api/residents');
      final Map<String, String> headers = {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }

      try {
        final res = await http.get(uri, headers: headers).timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          final list = decoded is Map ? decoded['data'] as List? : null;
          if (list != null) {
            for (final raw in list.whereType<Map>()) {
              final rId = (raw['id'] as num?)?.toInt();
              final rName = raw['name']?.toString();
              if (rId != null && rName != null && rName.isNotEmpty) {
                residentNames[rId] = rName;
              }
            }
          }
        }
      } catch (_) {}

      if (residentNames.isEmpty) return;

      final List<Map<String, dynamic>> backendSummaries = [];
      final entries = residentNames.entries.toList();
      final results = await Future.wait(
        entries.map((e) => fetchResidentAssessments(residentId: e.key, token: token)),
      );

      final now = DateTime.now();
      for (int i = 0; i < entries.length; i++) {
        final resId = entries[i].key;
        final resName = entries[i].value;
        for (final record in results[i]) {
          if (isSummaryWithinLastWeek(record['timestamp']?.toString(), now: now)) {
            backendSummaries.add(
              _buildSummaryFromBackendRecord(
                residentId: resId,
                residentName: resName,
                record: record,
              ),
            );
          }
        }
      }

      if (backendSummaries.isEmpty) return;

      final List<Map<String, dynamic>> currentLocal = _pruneAndSortSevenDays(
        liveElderSummariesNotifier.value,
      );
      final Set<String> localBackendIds = currentLocal
          .map((e) => e['backendAssessmentId']?.toString())
          .whereType<String>()
          .where((id) => id.isNotEmpty)
          .toSet();

      final List<Map<String, dynamic>> merged = List<Map<String, dynamic>>.from(currentLocal);
      for (final bItem in backendSummaries) {
        final bId = bItem['backendAssessmentId']?.toString();
        if (bId != null && localBackendIds.contains(bId)) {
          final idx = merged.indexWhere(
            (item) => item['backendAssessmentId']?.toString() == bId,
          );
          if (idx != -1) {
            final existing = Map<String, dynamic>.from(merged[idx]);
            final Map<String, dynamic> existingReasons = existing['negativeReasons'] is Map
                ? Map<String, dynamic>.from(existing['negativeReasons'] as Map)
                : <String, dynamic>{};
            final Map<String, dynamic> backendReasons = bItem['negativeReasons'] is Map
                ? Map<String, dynamic>.from(bItem['negativeReasons'] as Map)
                : <String, dynamic>{};
            final Map<String, dynamic> preservedReasons =
                backendReasons.isNotEmpty ? backendReasons : existingReasons;

            final bool upgradeSocial =
                bItem['hasSocialAudit'] == true && existing['hasSocialAudit'] != true;
            final Map<String, dynamic> updated =
                upgradeSocial ? Map<String, dynamic>.from(bItem) : existing;
            updated['negativeReasons'] = preservedReasons;
            if (bItem['adverseQuestionIds'] is List &&
                (bItem['adverseQuestionIds'] as List).isNotEmpty) {
              updated['adverseQuestionIds'] = bItem['adverseQuestionIds'];
            }
            merged[idx] = updated;
          }
          continue;
        }
        // Avoid keeping an unsubmitted live preview duplicate for an already submitted record
        final bResId = bItem['residentId']?.toString();
        final bTime = _parseSummaryTimestamp(bItem['timestamp']?.toString());
        if (bTime != null) {
          merged.removeWhere((localItem) {
            if (localItem['submitted'] == true) return false;
            if (localItem['residentId']?.toString() != bResId) return false;
            final lTime = _parseSummaryTimestamp(localItem['timestamp']?.toString());
            if (lTime == null) return false;
            return (lTime.difference(bTime).abs()) <= const Duration(minutes: 2);
          });
        }
        merged.add(bItem);
      }

      final sortedMerged = _pruneAndSortSevenDays(merged);
      final currentEncoded = jsonEncode(liveElderSummariesNotifier.value);
      final nextEncoded = jsonEncode(sortedMerged);
      if (currentEncoded != nextEncoded) {
        liveElderSummariesNotifier.value = sortedMerged;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_elderSummaryStorageKey, nextEncoded);
      }
    } catch (_) {}
  }

  static void cacheLocalAssessment(int residentId, Map<String, dynamic> record) {
    _localSubmittedAssessments.putIfAbsent(residentId, () => []);
    _localSubmittedAssessments[residentId]!.removeWhere((x) => x['id'] == record['id']);
    _localSubmittedAssessments[residentId]!.insert(0, record);
  }

  static List<Map<String, dynamic>> getLocalAssessments(int residentId) {
    return List.unmodifiable(_localSubmittedAssessments[residentId] ?? []);
  }

  /// Fetches historical assessments for a resident from GET /api/assessments/resident/{residentId}.
  static Future<List<Map<String, dynamic>>> fetchResidentAssessments({
    required int residentId,
    String? token,
  }) async {
    final uri = Uri.parse('$baseUrl/api/assessments/resident/$residentId');
    final Map<String, String> headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    List<Map<String, dynamic>> serverList = [];
    try {
      final res = await http.get(uri, headers: headers).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>?;
        if (decoded != null && decoded['success'] == true && decoded['data'] is List) {
          serverList = List<Map<String, dynamic>>.from(decoded['data'] as List);
        }
      }
    } catch (_) {}

    final localList = _localSubmittedAssessments[residentId] ?? [];
    final Map<String, Map<String, dynamic>> merged = {};
    for (final item in serverList) {
      final idKey = item['id']?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString();
      merged[idKey] = item;
    }
    for (final item in localList) {
      final idKey = item['id']?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString();
      merged[idKey] = item;
    }
    return merged.values.toList();
  }

  /// Fetches real RALPA trajectory prediction from GET /api/ai/trajectory/{residentId}
  /// and returns an explicit status/error result without fabricating fallback forecasts.
  static Future<RalpaTrajectoryFetchResult> fetchRalpaTrajectoryResult({
    required int residentId,
    String? token,
    http.Client? client,
  }) async {
    final uri = Uri.parse('$baseUrl/api/ai/trajectory/$residentId');
    final Map<String, String> headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    final httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      final res = await httpClient.get(uri, headers: headers).timeout(const Duration(seconds: 10));
      Map<String, dynamic>? decoded;
      try {
        decoded = jsonDecode(res.body) as Map<String, dynamic>?;
      } catch (_) {}

      if (res.statusCode == 200 && decoded != null && decoded['success'] == true && decoded['data'] is Map) {
        return RalpaTrajectoryFetchResult(
          data: Map<String, dynamic>.from(decoded['data'] as Map),
          isAvailable: true,
          statusCode: res.statusCode,
        );
      }

      final String errMsg = decoded?['message']?.toString() ??
          (res.statusCode == 503
              ? 'RALPA AI prediction service is currently unavailable (HTTP 503).'
              : 'Unable to retrieve RALPA trajectory prediction (HTTP ${res.statusCode}).');
      return RalpaTrajectoryFetchResult(
        data: null,
        isAvailable: false,
        errorMessage: errMsg,
        statusCode: res.statusCode,
      );
    } catch (e) {
      return RalpaTrajectoryFetchResult(
        data: null,
        isAvailable: false,
        errorMessage: 'RALPA AI service unreachable: $e',
      );
    } finally {
      if (ownsClient) {
        httpClient.close();
      }
    }
  }

  /// Fetches real RALPA trajectory prediction from GET /api/ai/trajectory/{residentId}.
  static Future<Map<String, dynamic>?> fetchRalpaTrajectory({
    required int residentId,
    String? token,
  }) async {
    final result = await fetchRalpaTrajectoryResult(
      residentId: residentId,
      token: token,
    );
    return result.data;
  }

  /// Fetches verified Phase 3 RALPA comparative evaluation results from
  /// GET /api/ai/ralpa-evaluation without fabricating or zeroing unavailable metrics.
  static Future<RalpaTrajectoryFetchResult> fetchRalpaEvaluationResult({
    String? token,
    http.Client? client,
  }) async {
    final uri = Uri.parse('$baseUrl/api/ai/ralpa-evaluation');
    final Map<String, String> headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    final httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      final res = await httpClient.get(uri, headers: headers).timeout(const Duration(seconds: 10));
      Map<String, dynamic>? decoded;
      try {
        decoded = jsonDecode(res.body) as Map<String, dynamic>?;
      } catch (_) {}

      if (res.statusCode == 200 && decoded != null && decoded['success'] == true && decoded['data'] is Map) {
        final data = Map<String, dynamic>.from(decoded['data'] as Map);
        if (data['comparative_benchmark'] is Map) {
          return RalpaTrajectoryFetchResult(
            data: data,
            isAvailable: true,
            statusCode: res.statusCode,
          );
        }
      }

      final String errMsg = decoded?['message']?.toString() ??
          (res.statusCode == 503
              ? 'RALPA comparative evaluation results are currently unavailable (HTTP 503).'
              : 'Unable to load RALPA evaluation results (HTTP ${res.statusCode}).');
      return RalpaTrajectoryFetchResult(
        data: null,
        isAvailable: false,
        errorMessage: errMsg,
        statusCode: res.statusCode,
      );
    } catch (e) {
      return RalpaTrajectoryFetchResult(
        data: null,
        isAvailable: false,
        errorMessage: 'Evaluation endpoint unreachable: $e',
      );
    } finally {
      if (ownsClient) {
        httpClient.close();
      }
    }
  }

  /// Phase 4D Strict Opt-In Consent check against Spring Boot:
  /// GET /api/residents/{residentId}/consents/status?scope={scope}
  static Future<Map<String, dynamic>> fetchConsentStatus({
    required int residentId,
    String scope = 'ALL',
    String? token,
    http.Client? client,
  }) async {
    final uri = Uri.parse('$baseUrl/api/residents/$residentId/consents/status?scope=$scope');
    final headers = <String, String>{
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      final res = await httpClient.get(uri, headers: headers).timeout(const Duration(seconds: 8));
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 && decoded is Map && decoded['data'] is Map) {
        return Map<String, dynamic>.from(decoded['data'] as Map);
      }
      return {'active': false, 'state': 'UNAVAILABLE', 'statusCode': res.statusCode};
    } catch (_) {
      return {'active': false, 'state': 'UNREACHABLE'};
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// Records a versioned resident or guardian consent via POST /api/residents/{residentId}/consents.
  static Future<bool> recordResidentConsent({
    required int residentId,
    required String consentVersion,
    required String modalityScope,
    required String authorizedBy,
    String? guardianName,
    String? ercProtocolId,
    String? expiresAtUtc,
    String? token,
    http.Client? client,
  }) async {
    final uri = Uri.parse('$baseUrl/api/residents/$residentId/consents');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final body = <String, dynamic>{
      'consentVersion': consentVersion,
      'modalityScope': modalityScope,
      'authorizedBy': authorizedBy,
      if (guardianName != null && guardianName.isNotEmpty) 'guardianName': guardianName,
      if (ercProtocolId != null && ercProtocolId.isNotEmpty) 'ercProtocolId': ercProtocolId,
      if (expiresAtUtc != null && expiresAtUtc.isNotEmpty) 'expiresAtUtc': expiresAtUtc,
    };
    final httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      final res = await httpClient
          .post(uri, headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// Withdraws a resident consent and immediately purges locally cached summaries for that resident.
  static Future<bool> withdrawResidentConsent({
    required int residentId,
    required int consentId,
    String? reason,
    String? token,
    http.Client? client,
  }) async {
    final uri = Uri.parse('$baseUrl/api/residents/$residentId/consents/$consentId/withdraw');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      final res = await httpClient
          .post(uri, headers: headers, body: jsonEncode({'reason': reason ?? 'Withdrawn by resident/guardian'}))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        await clearLocalCachedSummaries(residentId: residentId);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// Executes ADMIN right-to-erasure and purges all locally cached summaries for that resident.
  static Future<bool> executeAdminResidentErasure({
    required int residentId,
    String? reason,
    String? token,
    http.Client? client,
  }) async {
    final query = reason != null && reason.isNotEmpty ? '?reason=${Uri.encodeQueryComponent(reason)}' : '';
    final uri = Uri.parse('$baseUrl/api/residents/$residentId/erasure$query');
    final headers = <String, String>{
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      final res = await httpClient.delete(uri, headers: headers).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        await clearLocalCachedSummaries(residentId: residentId);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// Fetches chronological consent audit history via GET /api/residents/{residentId}/consents.
  static Future<List<Map<String, dynamic>>> fetchConsentHistory({
    required int residentId,
    String? token,
    http.Client? client,
  }) async {
    final uri = Uri.parse('$baseUrl/api/residents/$residentId/consents');
    final headers = <String, String>{
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      final res = await httpClient.get(uri, headers: headers).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['data'] is List) {
          return (decoded['data'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
      }
      return [];
    } catch (_) {
      return [];
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// Records an external clinician scale score (UCLA-3 or GDS-15) for non-circular ground-truth validation.
  static Future<Map<String, dynamic>?> recordClinicianReference({
    required int residentId,
    int? ucla3Score,
    int? gds15Score,
    int? linkedAssessmentId,
    String? clinicalNotes,
    String? token,
    http.Client? client,
  }) async {
    final uri = Uri.parse('$baseUrl/api/residents/$residentId/clinical-references');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final body = <String, dynamic>{
      if (ucla3Score != null) 'ucla3Score': ucla3Score,
      if (gds15Score != null) 'gds15Score': gds15Score,
      if (linkedAssessmentId != null) 'linkedAssessmentId': linkedAssessmentId,
      if (clinicalNotes != null && clinicalNotes.trim().isNotEmpty) 'clinicalNotes': clinicalNotes.trim(),
      'assessedAtUtc': DateTime.now().toUtc().toIso8601String(),
    };
    final httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      final res = await httpClient
          .post(uri, headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 8));
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 && decoded is Map && decoded['data'] is Map) {
        return Map<String, dynamic>.from(decoded['data'] as Map);
      }
      if (decoded is Map && decoded['message'] != null) {
        throw EmotionalAssessmentException(decoded['message'].toString(), statusCode: res.statusCode);
      }
      return null;
    } catch (e) {
      if (e is EmotionalAssessmentException) rethrow;
      throw EmotionalAssessmentException('Failed to save clinical reference: $e');
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// Fetches clinician reference records (UCLA-3 / GDS-15) for a resident.
  static Future<List<Map<String, dynamic>>> fetchClinicianReferences({
    required int residentId,
    String? token,
    http.Client? client,
  }) async {
    final uri = Uri.parse('$baseUrl/api/residents/$residentId/clinical-references');
    final headers = <String, String>{
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      final res = await httpClient.get(uri, headers: headers).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['data'] is List) {
          return (decoded['data'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
      }
      return [];
    } catch (_) {
      return [];
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// Exports pseudonymized longitudinal dataset (carevora_real_longitudinal_v1) when RESEARCH_EXPORT consent is active.
  static Future<Map<String, dynamic>> exportDeidentifiedResearchDataset({
    required int residentId,
    String? token,
    http.Client? client,
  }) async {
    final uri = Uri.parse('$baseUrl/api/residents/$residentId/research-export');
    final headers = <String, String>{
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      final res = await httpClient.get(uri, headers: headers).timeout(const Duration(seconds: 8));
      final decoded = jsonDecode(res.body);
      if (res.statusCode == 200 && decoded is Map && decoded['data'] is Map) {
        return Map<String, dynamic>.from(decoded['data'] as Map);
      }
      final msg = decoded is Map ? (decoded['message']?.toString() ?? 'Export denied') : 'Export failed';
      throw EmotionalAssessmentException(msg, statusCode: res.statusCode);
    } catch (e) {
      if (e is EmotionalAssessmentException) rethrow;
      throw EmotionalAssessmentException('Research export failed: $e');
    } finally {
      if (ownsClient) httpClient.close();
    }
  }
}

/// Guards navigation away from the Elder Emotional Wellness page once activities
/// have started until all 3 Elder activities (Questionnaire 10/10, Facial FER,
/// Voice Analysis) are submitted, with an urgent-only exit path back to Elder Home.
class ElderAssessmentNavigationGuard {
  static final ValueNotifier<bool> sessionInProgress = ValueNotifier<bool>(false);
  static bool _isCompletedOrUnlocked = false;

  static void resetOnEnter() {
    _isCompletedOrUnlocked = false;
    if (sessionInProgress.value) {
      sessionInProgress.value = false;
    }
  }

  static void setSessionLocked(bool locked) {
    if (_isCompletedOrUnlocked && locked) return;
    if (sessionInProgress.value != locked) {
      sessionInProgress.value = locked;
    }
  }

  static void markCompletedAndUnlock() {
    _isCompletedOrUnlocked = true;
    if (sessionInProgress.value) {
      sessionInProgress.value = false;
    }
  }

  static Future<bool> handleNavigationAttempt(
    BuildContext context, {
    required String targetRoute,
    required bool isSinhala,
    VoidCallback? onConfirmUrgentExitToHome,
  }) async {
    if (!sessionInProgress.value) return true;
    if (targetRoute == '/dashboard/emotional') return true;

    final bool isHomeTarget = targetRoute == '/dashboard/elder-home';
    if (!isHomeTarget) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              isSinhala
                  ? '⚠️ ක්‍රියාකාරකම් ආරම්භ කර ඇති බැවින් ප්‍රශ්නාවලිය (10/10), හඬ සහ කැමරා ක්‍රියාකාරකම් 3ම සම්පූර්ණ කර සුරැකෙන තුරු වෙනත් පිටු වලට යා නොහැක.'
                  : '⚠️ Session in progress: complete and save Questionnaire (10/10), Voice & Facial activities before visiting other pages.',
            ),
            backgroundColor: const Color(0xFFB45309),
            behavior: SnackBarBehavior.floating,
          ),
        );
      return false;
    }

    final bool? confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Color(0xFFD97706)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                isSinhala ? 'හදිසි අවස්ථාවක්ද?' : 'Urgent Exit to Home?',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: Text(
          isSinhala
              ? 'ඔබගේ මානසික සුවතා ක්‍රියාකාරකම් 3ම (ප්‍රශ්නාවලිය, හඬ, කැමරාව) තවම සම්පූර්ණ කර සුරැකී නැත.\n\nහදිසි අවස්ථාවක් නම් පමණක් මුල් පිටුවට යා හැක.'
              : 'Your 3 emotional wellness activities (Questionnaire, Voice & Camera) are not completed and saved yet.\n\nOnly return to the Home page in an urgent situation.',
          style: const TextStyle(fontSize: 13.5, height: 1.45),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF6D28D9),
              foregroundColor: Colors.white,
            ),
            child: Text(isSinhala ? 'දිගටම කරගෙන යන්න' : 'Continue Session'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFB91C1C),
              side: const BorderSide(color: Color(0xFFFCA5A5)),
            ),
            child: Text(isSinhala ? 'හදිසියක්: මුල් පිටුවට යන්න' : 'Urgent: Go to Home'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      markCompletedAndUnlock();
      onConfirmUrgentExitToHome?.call();
      return true;
    }
    return false;
  }
}

