import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:carevora/features/assessment/application/voice_acoustic_analyzer.dart';
import 'package:carevora/features/assessment/application/vocal_emotion_ai_service.dart';

List<double> _synthHarmonic({
  required List<double> f0PerSample,
  required List<double> ampPerSample,
  int sampleRate = 16000,
  bool bright = false,
}) {
  final n = f0PerSample.length;
  final out = List<double>.filled(n, 0.0);
  double phase = 0.0;
  for (int i = 0; i < n; i++) {
    phase += (2.0 * math.pi * f0PerSample[i]) / sampleRate;
    final raw = bright
        ? (0.48 * math.sin(phase) +
            0.30 * math.sin(2.0 * phase) +
            0.22 * math.sin(3.0 * phase) +
            0.14 * math.sin(5.0 * phase) +
            0.10 * math.sin(7.0 * phase))
        : (0.70 * math.sin(phase) +
            0.28 * math.sin(2.0 * phase) +
            0.12 * math.sin(3.0 * phase) +
            0.04 * math.sin(4.0 * phase));
    out[i] = raw * ampPerSample[i];
  }
  return out;
}

void main() {
  const int sr = 16000;

  group('VoiceAcousticAnalyzer - All Real Audio Scenarios', () {
    test('Normal relaxed speech classifies as Calm with solid confidence', () {
      final n = (sr * 2.4).round();
      final f0 = List<double>.filled(n, 0.0);
      final amp = List<double>.filled(n, 0.0);
      const bursts = [(0.1, 0.7), (0.85, 1.55), (1.7, 2.3)];
      for (int i = 0; i < n; i++) {
        final t = i / sr;
        f0[i] = 135.0 + 4.0 * math.sin(2.0 * math.pi * 0.7 * t);
        for (final (s, e) in bursts) {
          if (t >= s && t <= e) {
            amp[i] = 0.22 * math.pow(math.sin(math.pi * (t - s) / (e - s)), 0.35);
          }
        }
      }
      final wav = _synthHarmonic(f0PerSample: f0, ampPerSample: amp, sampleRate: sr);
      final res = VoiceAcousticAnalyzer.analyzeWaveform(wav, sr);

      expect(res.summary.usableAudio, isTrue);
      expect(res.classification.isReliable, isTrue);
      expect(res.classification.profile, 'NEU');
      expect(res.classification.label, 'Calm');
    });

    test('Genuine laughter detects Happy laughter and is not confused with crying', () {
      final n = (sr * 2.2).round();
      final f0 = List<double>.filled(n, 0.0);
      final amp = List<double>.filled(n, 0.0);
      for (int i = 0; i < n; i++) {
        final t = i / sr;
        f0[i] = 230.0 + 18.0 * math.sin(2.0 * math.pi * 4.0 * t) + 10.0 * (t / 2.2);
        for (int b = 0; b < 8; b++) {
          final s = 0.12 + b * 0.25;
          final e = s + 0.135;
          if (t >= s && t < e) {
            amp[i] = 0.28 * math.sin(math.pi * (t - s) / (e - s));
          }
        }
      }
      final wav = _synthHarmonic(
        f0PerSample: f0,
        ampPerSample: amp,
        sampleRate: sr,
        bright: true,
      );
      final res = VoiceAcousticAnalyzer.analyzeWaveform(wav, sr);

      expect(res.classification.isReliable, isTrue);
      expect(res.classification.profile, 'HAP');
      expect(res.classification.isLaughingPattern, isTrue);
      expect(res.classification.label, contains('Happy'));
    });

    test('Loud crying / sobbing detects Sad rather than laughter', () {
      final n = (sr * 2.6).round();
      final f0 = List<double>.filled(n, 0.0);
      final amp = List<double>.filled(n, 0.0);
      const sobs = [(0.15, 0.70), (1.00, 1.55), (1.85, 2.40)];
      for (int i = 0; i < n; i++) {
        final t = i / sr;
        f0[i] = 215.0 - 28.0 * t;
        for (final (s, e) in sobs) {
          if (t >= s && t <= e) {
            amp[i] = 0.26 * math.pow(math.sin(math.pi * (t - s) / (e - s)), 0.5);
          }
        }
      }
      final wav = _synthHarmonic(f0PerSample: f0, ampPerSample: amp, sampleRate: sr);
      final res = VoiceAcousticAnalyzer.analyzeWaveform(wav, sr);

      expect(res.classification.isReliable, isTrue);
      expect(res.classification.profile, 'SAD');
      expect(res.classification.isLaughingPattern, isFalse);
    });

    test('Quiet crying detects Sad and must NOT automatically become Calm', () {
      final n = (sr * 2.5).round();
      final f0 = List<double>.filled(n, 0.0);
      final amp = List<double>.filled(n, 0.0);
      const sighs = [(0.2, 0.65), (1.05, 1.50), (1.85, 2.25)];
      for (int i = 0; i < n; i++) {
        final t = i / sr;
        f0[i] = 180.0 - 12.0 * t;
        for (final (s, e) in sighs) {
          if (t >= s && t <= e) {
            amp[i] = 0.032 * math.sin(math.pi * (t - s) / (e - s));
          }
        }
      }
      final wav = _synthHarmonic(f0PerSample: f0, ampPerSample: amp, sampleRate: sr);
      final res = VoiceAcousticAnalyzer.analyzeWaveform(wav, sr);

      expect(res.classification.isReliable, isTrue);
      expect(res.classification.profile, 'SAD');
      expect(res.classification.profile, isNot('NEU'));
    });

    test('Happy fluent speech detects Happy', () {
      final n = (sr * 2.4).round();
      final f0 = List<double>.filled(n, 0.0);
      final amp = List<double>.filled(n, 0.0);
      const phrases = [(0.1, 0.75), (0.9, 1.6), (1.7, 2.3)];
      for (int i = 0; i < n; i++) {
        final t = i / sr;
        f0[i] = 185.0 + 38.0 * math.sin(2.0 * math.pi * 1.4 * t) + 12.0 * (t / 2.4);
        for (final (s, e) in phrases) {
          if (t >= s && t <= e) {
            amp[i] = 0.25 * math.pow(math.sin(math.pi * (t - s) / (e - s)), 0.35);
          }
        }
      }
      final wav = _synthHarmonic(
        f0PerSample: f0,
        ampPerSample: amp,
        sampleRate: sr,
        bright: true,
      );
      final res = VoiceAcousticAnalyzer.analyzeWaveform(wav, sr);

      expect(res.classification.isReliable, isTrue);
      expect(res.classification.profile, 'HAP');
    });

    test('Fearful speech with vocal pitch instability detects Fear', () {
      final n = (sr * 2.2).round();
      final f0 = List<double>.filled(n, 0.0);
      final amp = List<double>.filled(n, 0.0);
      final rng = math.Random(42);
      const segs = [(0.1, 0.7), (0.85, 1.5), (1.65, 2.1)];
      double curJitter = 0.0;
      for (int i = 0; i < n; i++) {
        final t = i / sr;
        if (i % 400 == 0) {
          curJitter = (rng.nextDouble() * 68.0) - 34.0;
        }
        f0[i] = 210.0 + curJitter;
        for (final (s, e) in segs) {
          if (t >= s && t <= e) {
            amp[i] = 0.18 * (0.7 + 0.3 * math.sin(2.0 * math.pi * 7.5 * t));
          }
        }
      }
      final wav = _synthHarmonic(
        f0PerSample: f0,
        ampPerSample: amp,
        sampleRate: sr,
        bright: true,
      );
      final res = VoiceAcousticAnalyzer.analyzeWaveform(wav, sr);

      expect(res.classification.isReliable, isTrue);
      expect(res.classification.profile, 'FEA');
      expect(res.classification.label, 'Fear');
    });

    test('Fluent conversational speech with pauses and an octave flip does not lock to Anxious', () {
      final n = (sr * 3.0).round();
      final f0 = List<double>.filled(n, 0.0);
      final amp = List<double>.filled(n, 0.0);
      const phrases = [(0.1, 0.8), (1.1, 1.85), (2.15, 2.85)];
      for (int i = 0; i < n; i++) {
        final t = i / sr;
        // Normal prosodic contour with a brief octave-doubling artifact mid-utterance
        double pitch = 148.0 + 9.0 * math.sin(2.0 * math.pi * 0.6 * t);
        if (t >= 1.40 && t <= 1.48) {
          pitch *= 2.0;
        }
        f0[i] = pitch;
        for (final (s, e) in phrases) {
          if (t >= s && t <= e) {
            amp[i] = 0.028 * math.pow(math.sin(math.pi * (t - s) / (e - s)), 0.35);
          }
        }
      }
      final wav = _synthHarmonic(f0PerSample: f0, ampPerSample: amp, sampleRate: sr);
      final res = VoiceAcousticAnalyzer.analyzeWaveform(wav, sr);

      expect(res.summary.usableAudio, isTrue);
      expect(res.classification.profile, isNot('FEA'));
    });

    test('No speech and silence returns Insufficient Audio instead of Calm', () {
      final silence = List<double>.filled(sr * 2, 0.0);
      final res = VoiceAcousticAnalyzer.analyzeWaveform(silence, sr);

      expect(res.summary.usableAudio, isFalse);
      expect(res.classification.isReliable, isFalse);
      expect(res.classification.profile, 'INSUFFICIENT');
      expect(res.classification.confidence, 0.0);
    });

    test('Background noise must not be confidently classified as an emotion', () {
      final rng = math.Random(99);
      final noise = List<double>.generate(
        sr * 2,
        (_) => (rng.nextDouble() * 0.24) - 0.12,
      );
      final res = VoiceAcousticAnalyzer.analyzeWaveform(noise, sr);

      expect(res.classification.isReliable, isFalse);
      expect(res.classification.profile, 'INSUFFICIENT');
      expect(res.classification.confidence, lessThanOrEqualTo(0.35));
    });

    test('RIFF WAV encoder produces valid PCM16 header and payload length', () {
      final wavBytes = VoiceAcousticAnalyzer.encodePcm16ToWavBytes([0, 1000, -1000, 32767]);
      expect(wavBytes.length, 44 + 8);
      expect(String.fromCharCodes(wavBytes.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wavBytes.sublist(8, 12)), 'WAVE');
      final bd = ByteData.sublistView(wavBytes);
      expect(bd.getUint32(24, Endian.little), 16000);
      expect(bd.getUint16(34, Endian.little), 16);
      expect(bd.getInt16(46, Endian.little), 1000);
    });
  });

  group('VocalEmotionAiService - Empty STT Overwrite Protection', () {
    test('Empty spoken text returns Insufficient Audio instead of Calm 75%', () async {
      final res = await VocalEmotionAiService.analyzeSpokenSpeech(spokenText: '');
      expect(res.isReliable, isFalse);
      expect(res.acousticProfile, 'INSUFFICIENT');
      expect(res.confidence, 0.0);
      expect(res.profileLabel, isNot(contains('Calm')));
    });

    test('evaluateRecordedAudio uploads WAV to /api/ml/analyze-audio and parses RAVDESS inference', () async {
      late Uri requestedUri;
      late String contentType;
      final mockClient = MockClient((request) async {
        requestedUri = request.url;
        contentType = request.headers['content-type'] ?? '';
        return http.Response(
          jsonEncode({
            'success': true,
            'analysis': {
              'acoustic_profile': 'HAP',
              'profile_label': 'Happy',
              'vocal_wellness_score': 82.4,
              'confidence': 0.84,
              'is_reliable': true,
              'status': 'success',
              'probabilities': {'HAP': 0.84, 'NEU': 0.10, 'SAD': 0.06},
              'contributing_insight': 'Predicted by CAREVORA RAVDESS Speech Classifier.',
              'model_evaluation': {
                'used_ravdess_model': true,
                'used_synthetic_pca_model': false,
              },
            },
          }),
          200,
        );
      });

      final service = VocalEmotionAiService(client: mockClient, baseUrl: 'http://localhost:8000');
      final wavBytes = VoiceAcousticAnalyzer.encodePcm16ToWavBytes(List<int>.filled(1600, 1200));
      final res = await service.evaluateRecordedAudio(wavBytes: wavBytes);

      expect(requestedUri.path, '/api/ml/analyze-audio');
      expect(contentType, contains('multipart/form-data'));
      expect(res.isModelInference, isTrue);
      expect(res.isReliable, isTrue);
      expect(res.acousticProfile, 'HAP');
      expect(res.confidence, closeTo(0.84, 1e-6));
    });

    test('enrolled voice does not fall back to unverified acoustic features offline', () async {
      final mockClient = MockClient((_) async {
        throw const SocketException('AI service is offline');
      });
      final service = VocalEmotionAiService(client: mockClient, baseUrl: 'http://localhost:8000');
      final wavBytes = VoiceAcousticAnalyzer.encodePcm16ToWavBytes(List<int>.filled(1600, 1200));

      final result = await service.evaluateRecordedAudio(
        wavBytes: wavBytes,
        acousticFeatures: const {
          'usable_audio': true,
          'voiced_duration_sec': 2.0,
          'rms_mean': 0.08,
          'f0_jitter': 0.01,
          'f0_cv': 0.12,
        },
        speakerProfile: {'embedding': List<double>.filled(14, 0.25)},
      );

      expect(result.isReliable, isFalse);
      expect(result.isFromBackend, isFalse);
      expect(result.isServiceOffline, isTrue);
      expect(result.status, 'service_offline');
      expect(result.acousticProfile, 'INSUFFICIENT');
      expect(result.statusNote, contains('Could not verify the enrolled elder voice'));
    });

    test('online AI server returning HTTP 200 insufficient_audio is marked isFromBackend and not offline', () async {
      final mockClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'success': true,
            'analysis': {
              'acoustic_profile': 'INSUFFICIENT',
              'profile_label': 'Insufficient Audio',
              'vocal_wellness_score': 0.0,
              'confidence': 0.0,
              'is_reliable': false,
              'status': 'insufficient_audio',
              'probabilities': {'INSUFFICIENT': 1.0},
              'contributing_insight': 'Listening for clear speech.',
            },
          }),
          200,
        );
      });
      final service = VocalEmotionAiService(client: mockClient, baseUrl: 'http://localhost:8000');
      final wavBytes = VoiceAcousticAnalyzer.encodePcm16ToWavBytes(List<int>.filled(1600, 120));

      final result = await service.evaluateRecordedAudio(
        wavBytes: wavBytes,
        speakerProfile: {'embedding': List<double>.filled(14, 0.25)},
      );

      expect(result.isFromBackend, isTrue);
      expect(result.isServiceOffline, isFalse);
      expect(result.isModelInference, isFalse);
      expect(result.isReliable, isFalse);
      expect(result.status, 'insufficient_audio');
    });

    test('enrollVoiceBaseline & speaker_profile isolate background voices', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path == '/api/ml/enroll-voice') {
          return http.Response(
            jsonEncode({
              'success': true,
              'enrolled': true,
              'status': 'enrolled',
              'speaker_profile': {
                'embedding': List<double>.filled(14, 0.25),
                'f0_median_hz': 142.0,
              },
              'message': 'Elder voice baseline enrolled cleanly.',
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'success': true,
            'analysis': {
              'acoustic_profile': 'BACKGROUND_VOICE',
              'profile_label': 'Background voice detected / Ignored',
              'vocal_wellness_score': 0.0,
              'confidence': 0.0,
              'is_reliable': false,
              'status': 'background_voice_ignored',
              'probabilities': {'BACKGROUND_VOICE': 1.0},
              'contributing_insight': 'Background voice detected / Ignored.',
            },
          }),
          200,
        );
      });

      final service = VocalEmotionAiService(client: mockClient, baseUrl: 'http://localhost:8000');
      final wavBytes = VoiceAcousticAnalyzer.encodePcm16ToWavBytes(List<int>.filled(1600, 1200));

      final enrollRes = await service.enrollVoiceBaseline(wavBytes);
      expect(enrollRes.enrolled, isTrue);
      expect(enrollRes.speakerProfile, isNotNull);

      final res = await service.evaluateRecordedAudio(
        wavBytes: wavBytes,
        speakerProfile: enrollRes.speakerProfile,
      );
      expect(res.isBackgroundVoiceIgnored, isTrue);
      expect(res.isReliable, isFalse);
      expect(res.acousticProfile, 'BACKGROUND_VOICE');
      expect(res.profileLabel, 'Background voice detected / Ignored');
    });

    test('VoiceSessionEmotionAggregator averages mixed emotions across full session and skips background chatter', () {
      final agg = VoiceSessionEmotionAggregator();

      // Elder speaks mostly Sad (2 segments) & Anxious (1 segment), then briefly Happy at the end
      agg.addSample(const VocalEmotionResult(
        acousticProfile: 'SAD',
        profileLabel: 'Sad',
        vocalWellnessScore: 30.0,
        confidence: 0.90,
        probabilities: {'SAD': 0.85, 'FEA': 0.10, 'NEU': 0.05},
      ));
      agg.addSample(const VocalEmotionResult(
        acousticProfile: 'SAD',
        profileLabel: 'Sad',
        vocalWellnessScore: 32.0,
        confidence: 0.85,
        probabilities: {'SAD': 0.80, 'NEU': 0.15, 'FEA': 0.05},
      ));
      agg.addSample(const VocalEmotionResult(
        acousticProfile: 'FEA',
        profileLabel: 'Anxious',
        vocalWellnessScore: 42.0,
        confidence: 0.80,
        probabilities: {'FEA': 0.78, 'SAD': 0.14, 'ANG': 0.08},
      ));
      // Background chatter & silence must be excluded from elder session average
      agg.addSample(const VocalEmotionResult(
        acousticProfile: 'BACKGROUND_VOICE',
        profileLabel: 'Background voice detected / Ignored',
        vocalWellnessScore: 90.0,
        confidence: 0.0,
        probabilities: {'BACKGROUND_VOICE': 1.0},
        isReliable: false,
        status: 'background_voice_ignored',
      ));
      agg.addSample(VocalEmotionResult.insufficientAudio());
      // Brief Happy tail must not override 3 earlier distressed segments
      agg.addSample(const VocalEmotionResult(
        acousticProfile: 'HAP',
        profileLabel: 'Happy',
        vocalWellnessScore: 86.0,
        confidence: 0.75,
        probabilities: {'HAP': 0.80, 'NEU': 0.20},
      ));

      final summary = agg.summarize();
      expect(agg.sampleCount, 4);
      expect(summary.isReliable, isTrue);
      expect(summary.acousticProfile, 'SAD');
      expect(summary.profileLabel, 'Sad');
      // Weighted average: (30*0.9 + 32*0.85 + 42*0.8 + 86*0.75) / (0.9+0.85+0.8+0.75) = 46.1
      expect(summary.vocalWellnessScore, closeTo(46.1, 0.2));
      expect(summary.statusNote, contains('Session average (4 spoken segments)'));
    });

    test('Trusted Spring Boot proxy routes audio + enrollment with Bearer token and blocks 403 fallback', () async {
      final capturedPaths = <String>[];
      final capturedAuth = <String?>[];
      final mockClient = MockClient((req) async {
        capturedPaths.add(req.url.path);
        capturedAuth.add(req.headers['Authorization']);
        if (req.url.path.contains('/api/ai/enroll-voice')) {
          return http.Response(
            jsonEncode({
              'enrolled': true,
              'status': 'enrolled',
              'speaker_profile': {'embedding': [0.1, 0.2]},
              'message': 'Enrolled via trusted proxy',
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'detail': 'VOCAL consent revoked'}), 403);
      });

      final proxySvc = VocalEmotionAiService(
        client: mockClient,
        baseUrl: 'http://127.0.0.1:8000',
        forceUseTrustedProxy: true,
      );
      final wavBytes = VoiceAcousticAnalyzer.encodePcm16ToWavBytes(List<int>.filled(1600, 1200));

      final enrollRes = await proxySvc.enrollVoiceBaseline(
        wavBytes,
        residentId: 7,
        authToken: 'jwt-caregiver-token',
      );
      expect(enrollRes.enrolled, isTrue);
      expect(capturedPaths.last, '/api/ai/enroll-voice');
      expect(capturedAuth.last, 'Bearer jwt-caregiver-token');

      final analyzeRes = await proxySvc.evaluateRecordedAudio(
        wavBytes: wavBytes,
        acousticFeatures: {'usable_audio': true, 'voiced_duration_sec': 2.0, 'rms_mean': 0.08, 'harmonicity_mean': 0.8},
        residentId: 7,
        authToken: 'jwt-caregiver-token',
      );
      expect(capturedPaths.last, '/api/ai/analyze-audio');
      expect(analyzeRes.isReliable, isFalse);
      expect(analyzeRes.status, 'consent_denied');
      expect(analyzeRes.acousticProfile, 'INSUFFICIENT');
    });
  });
}
