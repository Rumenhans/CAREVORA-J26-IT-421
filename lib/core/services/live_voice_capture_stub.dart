import 'dart:typed_data';

import 'live_voice_capture_service.dart';

LiveVoiceCaptureService createLiveVoiceCaptureService() => StubLiveVoiceCaptureService();

class StubLiveVoiceCaptureService implements LiveVoiceCaptureService {
  @override
  bool get isRecording => false;

  @override
  double get currentVolume => 0.0;

  @override
  String? get lastError => 'Live browser audio capture is unavailable on this platform.';

  @override
  Future<bool> start({
    required void Function(VoiceAcousticFrame frame) onAcousticFrame,
    void Function(String reason)? onStreamError,
  }) async {
    onStreamError?.call('Live microphone capture is unavailable on this platform.');
    return false;
  }

  @override
  Future<void> flush() async {}

  @override
  void stop() {}

  @override
  Map<String, dynamic> getSessionAcousticFeatures() => const {'usable_audio': false};

  @override
  Uint8List? exportRecordedWavBytes() => null;

  @override
  Uint8List? exportRecentWavBytes({int maxSeconds = 4}) => null;
}
