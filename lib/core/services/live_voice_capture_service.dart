import 'dart:typed_data';

import 'live_voice_capture_stub.dart'
    if (dart.library.js_interop) 'live_voice_capture_web.dart';

class VoiceAcousticFrame {
  final double volume; // 0.0 to 1.0 (normalized RMS level for waveform)
  final double pitchModulation; // 0.0 to 1.0
  final bool isLaughing; // True only when rhythmic cheerful bursts match laughter pattern
  final String suggestedEmotion; // 'Happy', 'Sad', 'Calm', 'Anxious', 'Insufficient Audio', etc.
  final double confidence; // 0.0 to 1.0 calibrated confidence
  final bool isReliable; // True when enough clear voiced audio exists
  final String status; // 'success' | 'insufficient_audio' | 'no_usable_audio'
  final String statusNote;
  final double voicedDurationSec;
  final double wellnessScore;
  final Map<String, dynamic> acousticFeatures;

  const VoiceAcousticFrame({
    required this.volume,
    required this.pitchModulation,
    required this.isLaughing,
    required this.suggestedEmotion,
    required this.confidence,
    this.isReliable = false,
    this.status = 'insufficient_audio',
    this.statusNote = '',
    this.voicedDurationSec = 0.0,
    this.wellnessScore = 0.0,
    this.acousticFeatures = const {},
  });
}

abstract class LiveVoiceCaptureService {
  static final LiveVoiceCaptureService instance = createLiveVoiceCaptureService();

  Future<bool> start({
    required void Function(VoiceAcousticFrame frame) onAcousticFrame,
    void Function(String reason)? onStreamError,
  });

  /// Flushes any pending AudioWorklet FIR/batch samples into the export buffer.
  Future<void> flush();

  void stop();

  bool get isRecording;
  double get currentVolume;
  String? get lastError;

  /// Returns full-session aggregated acoustic features collected since start().
  Map<String, dynamic> getSessionAcousticFeatures();

  /// Returns encoded 16kHz mono RIFF WAV bytes of the captured session, if usable audio was captured.
  Uint8List? exportRecordedWavBytes();

  /// Returns encoded 16kHz mono RIFF WAV bytes for the trailing [maxSeconds] window for live model sync.
  Uint8List? exportRecentWavBytes({int maxSeconds = 4});
}
