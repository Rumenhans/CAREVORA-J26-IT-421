import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../../../core/config/app_config.dart';
import 'voice_acoustic_analyzer.dart';

class VocalEmotionResult {
  final String acousticProfile; // 'HAP', 'NEU', 'SAD', 'ANG', 'FEA', 'DIS', 'INSUFFICIENT'
  final String profileLabel; // 'Happy', 'Calm', 'Sad', 'Fear', 'Insufficient Audio', etc.
  final double vocalWellnessScore; // 0 - 100
  final double confidence; // 0.0 - 1.0
  final Map<String, double> probabilities;
  final bool isModelInference;
  final bool isFromBackend;
  final bool isReliable;
  final String status; // 'success' | 'insufficient_audio' | 'low_confidence' | 'no_speech' | 'service_offline' | 'error'
  final String statusNote;

  const VocalEmotionResult({
    required this.acousticProfile,
    required this.profileLabel,
    required this.vocalWellnessScore,
    required this.confidence,
    required this.probabilities,
    this.isModelInference = true,
    this.isFromBackend = false,
    this.isReliable = true,
    this.status = 'success',
    this.statusNote = '',
  });

  bool get isBackgroundVoiceIgnored =>
      status == 'background_voice_ignored' || acousticProfile == 'BACKGROUND_VOICE';

  bool get isServiceOffline =>
      status == 'service_offline' || status == 'error';

  factory VocalEmotionResult.insufficientAudio({
    String label = 'Insufficient Audio',
    String status = 'insufficient_audio',
    String note = 'Not enough clear vocal audio to estimate emotion reliably.',
    double confidence = 0.0,
    double score = 0.0,
    bool isFromBackend = false,
  }) {
    return VocalEmotionResult(
      acousticProfile: 'INSUFFICIENT',
      profileLabel: label,
      vocalWellnessScore: score,
      confidence: confidence,
      probabilities: const {'INSUFFICIENT': 1.0},
      isModelInference: false,
      isFromBackend: isFromBackend,
      isReliable: false,
      status: status,
      statusNote: note,
    );
  }
}

class SpeakerEnrollmentResult {
  final bool enrolled;
  final String status;
  final Map<String, dynamic>? speakerProfile;
  final String message;

  const SpeakerEnrollmentResult({
    required this.enrolled,
    required this.status,
    required this.speakerProfile,
    required this.message,
  });
}

class VocalEmotionAiService {
  final http.Client _client;
  final String _baseUrl;
  final bool? _forceUseTrustedProxy;

  VocalEmotionAiService({
    http.Client? client,
    String? baseUrl,
    bool? forceUseTrustedProxy,
  })  : _client = client ?? http.Client(),
        _baseUrl = baseUrl ?? AppConfig.aiServiceBaseUrl,
        _forceUseTrustedProxy = forceUseTrustedProxy;

  static final VocalEmotionAiService _instance = VocalEmotionAiService();
  static VocalEmotionAiService get instance => _instance;

  DateTime? _lastServiceFailureTime;
  static const Duration _serviceRetryInterval = Duration(seconds: 3);

  /// Evaluates real client-extracted acoustic features via backend `/api/ml/analyze-audio-json`,
  /// falling back to the matching local DSP prosody analyzer when offline.
  /// Never fabricates a Calm fallback for empty or noisy audio.
  static Future<VocalEmotionResult> analyzeAcousticFeatures(
    Map<String, dynamic> acousticFeatures, {
    int? residentId,
    String? authToken,
  }) {
    return _instance.evaluateAcousticFeatures(
      acousticFeatures,
      residentId: residentId,
      authToken: authToken,
    );
  }

  static Future<SpeakerEnrollmentResult> enrollElderVoiceBaseline(
    Uint8List wavBytes, {
    int? residentId,
    String? authToken,
  }) {
    return _instance.enrollVoiceBaseline(
      wavBytes,
      residentId: residentId,
      authToken: authToken,
    );
  }

  /// Sends full recorded WAV audio bytes (if available) to `/api/ml/analyze-audio`,
  /// or real session `acousticFeatures` to `/api/ml/analyze-audio-json`, falling back
  /// locally using the exact same real DSP analyzer when offline.
  static Future<VocalEmotionResult> analyzeRecordedAudio({
    Uint8List? wavBytes,
    Map<String, dynamic>? acousticFeatures,
    Map<String, dynamic>? speakerProfile,
    String? spokenText,
    int? residentId,
    String? authToken,
  }) {
    return _instance.evaluateRecordedAudio(
      wavBytes: wavBytes,
      acousticFeatures: acousticFeatures,
      speakerProfile: speakerProfile,
      spokenText: spokenText,
      residentId: residentId,
      authToken: authToken,
    );
  }

  /// Preset/transcript-only analysis (used strictly when a user taps a Quick Speech demo chip
  /// or when explicit spoken text cues are evaluated separately from live acoustic capture).
  /// When `spokenText` is empty, returns `insufficientAudio` instead of Calm (75%).
  static Future<VocalEmotionResult> analyzeSpokenSpeech({
    required String spokenText,
    double? pitchModulation,
    double? rhythmCalmness,
  }) {
    return _instance.analyzeTextCues(
      spokenText: spokenText,
      pitchModulation: pitchModulation,
      rhythmCalmness: rhythmCalmness,
    );
  }

  bool _shouldUseTrustedBackendProxy(int? residentId, String? authToken) {
    final bool flagEnabled =
        _forceUseTrustedProxy ?? AppConfig.useTrustedVoiceBackendProxy;
    return flagEnabled &&
        residentId != null &&
        authToken != null &&
        authToken.trim().isNotEmpty;
  }

  Future<VocalEmotionResult> evaluateAcousticFeatures(
    Map<String, dynamic> acousticFeatures, {
    int? residentId,
    String? authToken,
  }) async {
    if (acousticFeatures.isEmpty || acousticFeatures['usable_audio'] == false) {
      return _localFromFeaturesMap(acousticFeatures);
    }

    final now = DateTime.now();
    final bool canTryService = _lastServiceFailureTime == null ||
        now.difference(_lastServiceFailureTime!) > _serviceRetryInterval;

    if (canTryService) {
      try {
        final bool useProxy = _shouldUseTrustedBackendProxy(residentId, authToken);
        final uri = useProxy
            ? Uri.parse(
                '${AppConfig.backendBaseUrl}/api/ai/analyze-audio-json?residentId=$residentId&pilot_opt_in=${AppConfig.voicePilotOptIn}',
              )
            : Uri.parse('$_baseUrl/api/ml/analyze-audio-json');
        final headers = <String, String>{'Content-Type': 'application/json'};
        if (useProxy) {
          headers['Authorization'] = 'Bearer ${authToken!.trim()}';
        }
        final response = await _client
            .post(
              uri,
              headers: headers,
              body: jsonEncode({
                'acoustic_features': acousticFeatures,
                if (useProxy) 'resident_id': residentId,
              }),
            )
            .timeout(const Duration(milliseconds: 900));

        if (response.statusCode == 200) {
          final parsed = _parseBackendResponse(response.body);
          if (parsed != null) {
            _lastServiceFailureTime = null;
            return parsed;
          }
        }
        if (useProxy && (response.statusCode == 401 || response.statusCode == 403)) {
          return VocalEmotionResult.insufficientAudio(
            label: 'Vocal Consent Required',
            status: 'consent_denied',
            note: 'Vocal consent is missing or revoked (HTTP ${response.statusCode}).',
          );
        }
        _lastServiceFailureTime = now;
      } catch (e) {
        _lastServiceFailureTime = now;
        debugPrint('Vocal AI acoustic_features fallback: $e');
      }
    }

    return _localFromFeaturesMap(acousticFeatures);
  }

  Future<SpeakerEnrollmentResult> enrollVoiceBaseline(
    Uint8List wavBytes, {
    int? residentId,
    String? authToken,
  }) async {
    if (wavBytes.length <= 64) {
      return const SpeakerEnrollmentResult(
        enrolled: false,
        status: 'insufficient_audio',
        speakerProfile: null,
        message: 'No voice audio captured. Please speak clearly for ~3 seconds.',
      );
    }
    try {
      final bool useProxy = _shouldUseTrustedBackendProxy(residentId, authToken);
      final uri = useProxy
          ? Uri.parse(
              '${AppConfig.backendBaseUrl}/api/ai/enroll-voice?residentId=$residentId&pilot_opt_in=${AppConfig.voicePilotOptIn}',
            )
          : Uri.parse('$_baseUrl/api/ml/enroll-voice');
      final req = http.MultipartRequest('POST', uri);
      if (useProxy) {
        req.headers['Authorization'] = 'Bearer ${authToken!.trim()}';
      }
      req.files.add(
        http.MultipartFile.fromBytes(
          'file',
          wavBytes,
          filename: 'elder_enrollment.wav',
        ),
      );
      final streamed = await _client.send(req).timeout(const Duration(seconds: 10));
      final resp = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        final bool ok = data['enrolled'] == true;
        final rawProf = data['speaker_profile'];
        final Map<String, dynamic>? profileMap = rawProf is Map
            ? Map<String, dynamic>.from(rawProf)
            : null;
        return SpeakerEnrollmentResult(
          enrolled: ok && profileMap != null,
          status: (data['status'] ?? (ok ? 'enrolled' : 'insufficient_audio')).toString(),
          speakerProfile: profileMap,
          message: (data['message'] ?? '').toString(),
        );
      }
      return SpeakerEnrollmentResult(
        enrolled: false,
        status: 'error',
        speakerProfile: null,
        message: 'Voice enrollment server returned HTTP ${resp.statusCode}.',
      );
    } catch (e) {
      return SpeakerEnrollmentResult(
        enrolled: false,
        status: 'error',
        speakerProfile: null,
        message: 'Could not reach AI service for voice enrollment: $e',
      );
    }
  }

  Future<VocalEmotionResult> evaluateRecordedAudio({
    Uint8List? wavBytes,
    Map<String, dynamic>? acousticFeatures,
    Map<String, dynamic>? speakerProfile,
    String? spokenText,
    int? residentId,
    String? authToken,
  }) async {
    final now = DateTime.now();
    final bool canTryService = _lastServiceFailureTime == null ||
        now.difference(_lastServiceFailureTime!) > _serviceRetryInterval;

    // 1. Prefer real WAV multipart upload (via Spring Boot DB-consent proxy when enabled)
    if (wavBytes != null && wavBytes.length > 64 && canTryService) {
      try {
        final bool useProxy = _shouldUseTrustedBackendProxy(residentId, authToken);
        final uri = useProxy
            ? Uri.parse(
                '${AppConfig.backendBaseUrl}/api/ai/analyze-audio?residentId=$residentId&pilot_opt_in=${AppConfig.voicePilotOptIn}',
              )
            : Uri.parse('$_baseUrl/api/ml/analyze-audio');
        final req = http.MultipartRequest('POST', uri);
        if (useProxy) {
          req.headers['Authorization'] = 'Bearer ${authToken!.trim()}';
        }
        req.files.add(
          http.MultipartFile.fromBytes(
            'file',
            wavBytes,
            filename: 'elder_voice_session.wav',
          ),
        );
        if (speakerProfile != null && speakerProfile['embedding'] != null) {
          req.fields['speaker_profile'] = jsonEncode(speakerProfile);
        }
        final trimmedSpeech = spokenText?.trim() ?? '';
        if (trimmedSpeech.isNotEmpty) {
          req.fields['spoken_text'] = trimmedSpeech;
        }
        final streamed = await _client.send(req).timeout(const Duration(seconds: 6));
        final resp = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 6));
        if (resp.statusCode == 200) {
          final parsed = _parseBackendResponse(resp.body);
          if (parsed != null) {
            _lastServiceFailureTime = null;
            return parsed;
          }
        }
        if (resp.statusCode == 401 || resp.statusCode == 403) {
          return VocalEmotionResult.insufficientAudio(
            label: 'Vocal Consent Required',
            status: 'consent_denied',
            note: 'Vocal consent is missing or revoked (HTTP ${resp.statusCode}).',
            isFromBackend: true,
          );
        }
        if (resp.statusCode == 422) {
          _lastServiceFailureTime = null;
          return VocalEmotionResult.insufficientAudio(
            label: 'Re-enroll Elder Voice',
            status: 'invalid_speaker_profile',
            note: 'Saved voice lock profile is invalid or outdated. Please lock voice again.',
            isFromBackend: true,
          );
        }
        _lastServiceFailureTime = now;
      } catch (e) {
        _lastServiceFailureTime = now;
        debugPrint('Vocal AI WAV upload fallback: $e');
      }
    }

    // 2. Try acoustic_features JSON endpoint if WAV wasn't uploaded
    if (speakerProfile == null &&
        acousticFeatures != null &&
        acousticFeatures.isNotEmpty) {
      return evaluateAcousticFeatures(
        acousticFeatures,
        residentId: residentId,
        authToken: authToken,
      );
    }

    final bool hasWavUpload = wavBytes != null && wavBytes.length > 64;
    if (!hasWavUpload && speakerProfile != null) {
      return VocalEmotionResult.insufficientAudio(
        status: 'insufficient_audio',
        note: 'Waiting for recorded elder audio frames.',
      );
    }

    return VocalEmotionResult.insufficientAudio(
      status: hasWavUpload ? 'service_offline' : 'insufficient_audio',
      note: speakerProfile != null
          ? 'Could not verify the enrolled elder voice. Recorded audio and AI service are required.'
          : 'No recorded audio or usable acoustic features available.',
    );
  }

  Future<VocalEmotionResult> analyzeTextCues({
    required String spokenText,
    double? pitchModulation,
    double? rhythmCalmness,
  }) async {
    final cleanText = spokenText.trim().toLowerCase();
    if (cleanText.isEmpty) {
      return VocalEmotionResult.insufficientAudio(
        note: 'No speech text or acoustic cues provided.',
      );
    }

    final now = DateTime.now();
    final bool canTryService = _lastServiceFailureTime == null ||
        now.difference(_lastServiceFailureTime!) > _serviceRetryInterval;

    if (canTryService) {
      try {
        final uri = Uri.parse('$_baseUrl/api/ml/analyze-audio-json');
        final response = await _client
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'spoken_text': cleanText,
                'pitch_modulation': ?pitchModulation,
                'rhythm_calmness': ?rhythmCalmness,
              }),
            )
            .timeout(const Duration(milliseconds: 800));

        if (response.statusCode == 200) {
          final parsed = _parseBackendResponse(response.body);
          if (parsed != null) {
            _lastServiceFailureTime = null;
            return parsed;
          }
        }
        _lastServiceFailureTime = now;
      } catch (e) {
        _lastServiceFailureTime = now;
        debugPrint('Vocal AI text-cue fallback: $e');
      }
    }

    return _evaluateClientTextCues(
      cleanText,
      pitchModulation: pitchModulation,
      rhythmCalmness: rhythmCalmness,
    );
  }

  VocalEmotionResult? _parseBackendResponse(String body) {
    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      final analysis = data['analysis'] as Map<String, dynamic>?;
      if (analysis == null) return null;

      final profile = (analysis['acoustic_profile'] ?? 'INSUFFICIENT').toString().toUpperCase();
      final status = (analysis['status'] ?? 'success').toString();
      final bool isReliable = analysis['is_reliable'] is bool
          ? analysis['is_reliable'] as bool
          : (profile != 'INSUFFICIENT' && status == 'success');

      final String label = (analysis['profile_label'] ?? _defaultLabelForProfile(profile)).toString();
      final double score = (analysis['vocal_wellness_score'] is num)
          ? (analysis['vocal_wellness_score'] as num).toDouble()
          : 0.0;
      final double conf = (analysis['confidence'] is num)
          ? (analysis['confidence'] as num).toDouble()
          : 0.0;

      final rawProb = analysis['probabilities'] as Map<String, dynamic>?;
      final Map<String, double> parsedProbs = {};
      if (rawProb != null) {
        rawProb.forEach((k, v) {
          if (v is num) parsedProbs[k] = v.toDouble();
        });
      }

      return VocalEmotionResult(
        acousticProfile: profile,
        profileLabel: label,
        vocalWellnessScore: score,
        confidence: conf,
        probabilities: parsedProbs.isEmpty ? {profile: conf} : parsedProbs,
        isModelInference: analysis['model_evaluation']?['used_sinhala_hybrid_model'] == true ||
            analysis['model_evaluation']?['used_ravdess_model'] == true ||
            analysis['model_evaluation']?['used_synthetic_pca_model'] == true,
        isFromBackend: true,
        isReliable: isReliable,
        status: status,
        statusNote: (analysis['contributing_insight'] ?? '').toString(),
      );
    } catch (_) {
      return null;
    }
  }

  VocalEmotionResult _localFromFeaturesMap(Map<String, dynamic> raw) {
    if (raw.isEmpty) {
      return VocalEmotionResult.insufficientAudio();
    }
    final feats = AcousticSummaryFeatures(
      durationSec: (raw['duration_sec'] as num?)?.toDouble() ?? 0.0,
      voicedDurationSec: (raw['voiced_duration_sec'] as num?)?.toDouble() ?? 0.0,
      voicedRatio: (raw['voiced_ratio'] as num?)?.toDouble() ?? 0.0,
      pauseRatio: (raw['pause_ratio'] as num?)?.toDouble() ?? 1.0,
      rmsMean: (raw['rms_mean'] as num?)?.toDouble() ?? 0.0,
      rmsCv: (raw['rms_cv'] as num?)?.toDouble() ?? 0.0,
      noiseFloorRms: (raw['noise_floor_rms'] as num?)?.toDouble() ?? 0.004,
      snrRatio: (raw['snr_ratio'] as num?)?.toDouble() ?? 0.0,
      zcrMean: (raw['zcr_mean'] as num?)?.toDouble() ?? 0.0,
      f0MeanHz: (raw['f0_mean_hz'] as num?)?.toDouble() ?? 0.0,
      f0StdHz: (raw['f0_std_hz'] as num?)?.toDouble() ?? 0.0,
      f0Cv: (raw['f0_cv'] as num?)?.toDouble() ?? 0.0,
      f0Jitter: (raw['f0_jitter'] as num?)?.toDouble() ?? 0.0,
      f0SlopeHzPerSec: (raw['f0_slope_hz_per_sec'] as num?)?.toDouble() ?? 0.0,
      harmonicityMean: (raw['harmonicity_mean'] as num?)?.toDouble() ?? 0.0,
      spectralCentroidMeanHz:
          (raw['spectral_centroid_mean_hz'] as num?)?.toDouble() ?? 0.0,
      spectralFlatnessMean:
          (raw['spectral_flatness_mean'] as num?)?.toDouble() ?? 1.0,
      highFreqRatioMean: (raw['high_freq_ratio_mean'] as num?)?.toDouble() ?? 0.0,
      burstCount: (raw['burst_count'] as num?)?.toInt() ?? 0,
      burstRateHz: (raw['burst_rate_hz'] as num?)?.toDouble() ?? 0.0,
      meanBurstDurationMs:
          (raw['mean_burst_duration_ms'] as num?)?.toDouble() ?? 0.0,
      envelopeModulation: (raw['envelope_modulation'] as num?)?.toDouble() ?? 0.0,
      usableAudio: raw['usable_audio'] == true,
      hasNonZeroSignal: raw['has_non_zero_signal'] != false,
    );

    final cls = VoiceAcousticAnalyzer.classifyFeatures(feats);
    return VocalEmotionResult(
      acousticProfile: cls.profile,
      profileLabel: cls.label,
      vocalWellnessScore: cls.wellnessScore,
      confidence: cls.confidence,
      probabilities: cls.probabilities,
      isModelInference: false,
      isReliable: cls.isReliable,
      status: cls.status,
      statusNote: cls.statusNote,
    );
  }

  static String _defaultLabelForProfile(String profile) {
    switch (profile) {
      case 'HAP':
        return 'Happy';
      case 'SAD':
        return 'Sad';
      case 'ANG':
        return 'Angry';
      case 'FEA':
        return 'Fear';
      case 'DIS':
        return 'Confused';
      case 'NEU':
        return 'Calm';
      case 'BACKGROUND_VOICE':
        return 'Background voice detected / Ignored';
      default:
        return 'Insufficient Audio';
    }
  }

  VocalEmotionResult _evaluateClientTextCues(
    String cleanText, {
    double? pitchModulation,
    double? rhythmCalmness,
  }) {
    if (cleanText.isEmpty) {
      return VocalEmotionResult.insufficientAudio();
    }

    final lower = cleanText.toLowerCase();

    final hapKeywords = [
      'happy', 'good', 'great', 'fine', 'peace', 'peaceful', 'joy', 'wonderful',
      'smile', 'laugh', 'cheerful', 'grateful', 'blessed', 'love', 'pleasant',
      'hondin', 'hodin', 'hari', 'sathutu', 'sathutin', 'yes', 'ow',
      'හොඳින්', 'හොඳයි', 'සතුටින්', 'සතුටුයි', 'සැනසීමක්', 'සුවෙන්', 'ඔව්', 'සතුට'
    ];
    final hapHits = _countKeywordHits(lower, hapKeywords);

    final sadKeywords = [
      'sad', 'lonely', 'alone', 'cry', 'crying', 'tired', 'bad', 'pain',
      'hopeless', 'depressed', 'grief', 'miserable', 'unhappy', 'sorrow',
      'duk', 'dukai', 'paalu', 'palui', 'amarui', 'thanikama',
      'දුකයි', 'පාළුයි', 'තනිකම', 'තනියම', 'අමාරුයි', 'වේදනයි', 'දුක්', 'දුක'
    ];
    final sadHits = _countKeywordHits(lower, sadKeywords);

    final angKeywords = [
      'angry', 'hate', 'shout', 'mad', 'annoyed', 'furious',
      'taraha', 'tarahai', 'kenthara', 'තරහයි', 'කේන්තියි', 'තරහ'
    ];
    final angHits = _countKeywordHits(lower, angKeywords);

    final feaKeywords = [
      'fear', 'scared', 'worry', 'worried', 'nervous', 'anxious', 'panic',
      'afraid', 'stress', 'stressed', 'baya', 'bayai', 'බයයි', 'කලබලයි', 'බියයි'
    ];
    final feaHits = _countKeywordHits(lower, feaKeywords);

    if (hapHits > 0 && hapHits >= sadHits && hapHits >= angHits && hapHits >= feaHits) {
      final conf = (0.82 + (hapHits * 0.03)).clamp(0.80, 0.90);
      return VocalEmotionResult(
        acousticProfile: 'HAP',
        profileLabel: 'Happy',
        vocalWellnessScore: 85.0,
        confidence: double.parse(conf.toStringAsFixed(2)),
        probabilities: {'HAP': conf, 'NEU': double.parse((1.0 - conf).toStringAsFixed(3))},
        isModelInference: false,
        isReliable: true,
        statusNote: 'Derived from preset/text cue (non-waveform).',
      );
    }

    if (sadHits > 0 && sadHits >= angHits && sadHits >= feaHits) {
      final conf = (0.81 + (sadHits * 0.03)).clamp(0.78, 0.89);
      return VocalEmotionResult(
        acousticProfile: 'SAD',
        profileLabel: 'Sad',
        vocalWellnessScore: 34.0,
        confidence: double.parse(conf.toStringAsFixed(2)),
        probabilities: {'SAD': conf, 'NEU': double.parse((1.0 - conf).toStringAsFixed(3))},
        isModelInference: false,
        isReliable: true,
        statusNote: 'Derived from preset/text cue (non-waveform).',
      );
    }

    if (angHits > 0 && angHits >= feaHits) {
      return const VocalEmotionResult(
        acousticProfile: 'ANG',
        profileLabel: 'Angry',
        vocalWellnessScore: 34.5,
        confidence: 0.82,
        probabilities: {'ANG': 0.82, 'NEU': 0.18},
        isModelInference: false,
        isReliable: true,
      );
    }

    if (feaHits > 0) {
      return const VocalEmotionResult(
        acousticProfile: 'FEA',
        profileLabel: 'Fear',
        vocalWellnessScore: 42.0,
        confidence: 0.82,
        probabilities: {'FEA': 0.82, 'NEU': 0.18},
        isModelInference: false,
        isReliable: true,
      );
    }

    return const VocalEmotionResult(
      acousticProfile: 'NEU',
      profileLabel: 'Calm',
      vocalWellnessScore: 72.0,
      confidence: 0.70,
      probabilities: {'NEU': 0.70, 'HAP': 0.15, 'SAD': 0.15},
      isModelInference: false,
      isReliable: true,
      statusNote: 'Neutral speech text cue.',
    );
  }

  int _countKeywordHits(String text, List<String> keywords) {
    int count = 0;
    final tokenSet = text
        .split(RegExp(r'[^\w\u0D80-\u0DFF]+'))
        .map((w) => w.trim().toLowerCase())
        .where((w) => w.isNotEmpty)
        .toSet();

    for (final kw in keywords) {
      final kwClean = kw.trim().toLowerCase();
      if (kwClean.contains(' ')) {
        if (text.contains(kwClean)) count += 2;
      } else if (tokenSet.contains(kwClean)) {
        count++;
      }
    }
    return count;
  }
}

/// Aggregates every verified vocal emotion segment across an entire assessment session
/// (Sad, Happy, Angry, Anxious/Fear, Calm) into a confidence-weighted session summary.
class VoiceSessionEmotionAggregator {
  static const int _maxSamples = 500;
  final List<VocalEmotionResult> _samples = [];

  void reset() => _samples.clear();

  bool get hasSamples => _samples.isNotEmpty;
  int get sampleCount => _samples.length;

  void addSample(VocalEmotionResult res) {
    if (!res.isReliable ||
        res.isBackgroundVoiceIgnored ||
        res.acousticProfile == 'INSUFFICIENT' ||
        res.acousticProfile == 'BACKGROUND_VOICE') {
      return;
    }
    if (_samples.length >= _maxSamples) {
      _samples.removeAt(0);
    }
    _samples.add(res);
  }

  /// Summarizes all verified vocal segments collected during the session using
  /// confidence-weighted probability & wellness-score averaging.
  VocalEmotionResult summarize() {
    if (_samples.isEmpty) {
      return VocalEmotionResult.insufficientAudio();
    }

    // Prefer full ML backend inferences if any succeeded during the session
    final mlSamples = _samples.where((s) => s.isModelInference).toList();
    final active = mlSamples.isNotEmpty ? mlSamples : _samples;

    final Map<String, double> probMass = {};
    double weightedScoreSum = 0.0;
    double weightedConfSum = 0.0;
    double totalWeight = 0.0;

    for (final s in active) {
      final double w = s.confidence.clamp(0.25, 1.0);
      totalWeight += w;
      weightedScoreSum += s.vocalWellnessScore * w;
      weightedConfSum += s.confidence * w;

      double pSum = 0.0;
      s.probabilities.forEach((k, v) {
        if (k != 'INSUFFICIENT' && k != 'BACKGROUND_VOICE' && v > 0) {
          pSum += v;
        }
      });

      if (pSum > 1e-6) {
        s.probabilities.forEach((k, v) {
          if (k != 'INSUFFICIENT' && k != 'BACKGROUND_VOICE' && v > 0) {
            probMass[k] = (probMass[k] ?? 0.0) + w * (v / pSum);
          }
        });
      } else {
        probMass[s.acousticProfile] = (probMass[s.acousticProfile] ?? 0.0) + w;
      }
    }

    if (totalWeight <= 1e-6 || probMass.isEmpty) {
      return active.last;
    }

    final Map<String, double> avgProbs = {};
    probMass.forEach((k, v) {
      avgProbs[k] = double.parse((v / totalWeight).toStringAsFixed(3));
    });

    final ordered = avgProbs.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final String dominantCls = ordered.first.key;
    final double dominantShare = ordered.first.value;
    final double avgScore = (weightedScoreSum / totalWeight).clamp(15.0, 95.0);
    final double avgConf = (weightedConfSum / totalWeight).clamp(0.20, 0.98);
    final double finalConf = active.length == 1
        ? avgConf
        : (0.5 * dominantShare + 0.5 * avgConf).clamp(0.45, 0.98);

    String baseLabel = VocalEmotionAiService._defaultLabelForProfile(dominantCls);
    if (dominantCls == 'SAD') {
      final quietCount = active
          .where((s) => s.acousticProfile == 'SAD' && s.profileLabel.contains('Quiet'))
          .length;
      if (quietCount > 0) {
        baseLabel = 'Sad (Quiet / Low Energy)';
      }
    } else if (dominantCls == 'HAP') {
      final laughCount = active
          .where((s) => s.acousticProfile == 'HAP' && s.profileLabel.contains('Laughter'))
          .length;
      if (laughCount > active.length / 2) {
        baseLabel = 'Happy (Laughter Detected)';
      }
    }

    final topSummaryParts = ordered
        .where((e) => e.value >= 0.08)
        .take(3)
        .map((e) => '${VocalEmotionAiService._defaultLabelForProfile(e.key)} ${(e.value * 100).round()}%')
        .join(', ');

    return VocalEmotionResult(
      acousticProfile: dominantCls,
      profileLabel: baseLabel,
      vocalWellnessScore: double.parse(avgScore.toStringAsFixed(1)),
      confidence: double.parse(finalConf.toStringAsFixed(2)),
      probabilities: avgProbs,
      isModelInference: mlSamples.isNotEmpty,
      isReliable: true,
      status: 'success',
      statusNote: active.length == 1
          ? active.first.statusNote
          : 'Session average (${active.length} spoken segments): $topSummaryParts.',
    );
  }
}
