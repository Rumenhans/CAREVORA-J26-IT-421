import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';

import '../../core/config/app_config.dart';
import '../../features/assessment/application/voice_acoustic_analyzer.dart';
import 'live_voice_capture_service.dart';

LiveVoiceCaptureService createLiveVoiceCaptureService() => WebLiveVoiceCaptureService();

/// Browser Web Audio API microphone capture using modern `dart:js_interop`.
///
/// Creates AudioContext synchronously within user interaction, supports fallback
/// getUserMedia constraints, monitors track disconnect / flat-zero streams, and
/// records gap-free 16 kHz mono PCM16 audio for RAVDESS backend inference.
class WebLiveVoiceCaptureService implements LiveVoiceCaptureService {
  JSObject? _stream;
  JSObject? _audioContext;
  JSObject? _analyser;
  JSObject? _source;
  JSObject? _processor;
  JSObject? _workletNode;
  JSObject? _workletPort;
  JSObject? _muteGain;
  JSObject? _activeTrack;
  JSFunction? _trackEndedHandler;
  JSFunction? _onAudioProcessHandler;
  JSFunction? _onWorkletMessageHandler;
  Timer? _analysisTimer;

  bool _isRecording = false;
  double _currentVolume = 0.0;
  String? _lastError;
  bool _capturedViaScriptProcessor = false;
  bool _capturedViaAudioWorklet = false;
  int _expectedWorkletSeq = 0;
  int _sessionNonce = 0;
  int _flushSeq = 0;
  Completer<void>? _flushCompleter;

  final VoiceAcousticWindowAnalyzer _slidingAnalyzer =
      VoiceAcousticWindowAnalyzer(windowDurationSec: 3.5);
  final VoiceAcousticWindowAnalyzer _sessionAnalyzer =
      VoiceAcousticWindowAnalyzer(windowDurationSec: 30.0);

  final List<int> _recordedPcm16 = [];
  static const int _targetWavSampleRate = 16000;
  // Rolling sliding window: retain latest 45s continuously without halting capture
  static const int _maxWavSamples = _targetWavSampleRate * 45;
  static const int _trimSlackSamples = _targetWavSampleRate * 2;

  // Hysteresis state to avoid noisy label flickering in live UI
  String? _smoothedProfile;
  String? _pendingProfile;
  int _pendingVotes = 0;

  @override
  bool get isRecording => _isRecording;

  @override
  double get currentVolume => _currentVolume;

  @override
  String? get lastError => _lastError;

  @override
  Future<bool> start({
    required void Function(VoiceAcousticFrame frame) onAcousticFrame,
    void Function(String reason)? onStreamError,
  }) async {
    stop();
    _sessionNonce++;
    final int activeNonce = _sessionNonce;
    _lastError = null;
    _capturedViaScriptProcessor = false;
    _capturedViaAudioWorklet = false;
    _expectedWorkletSeq = 0;
    _slidingAnalyzer.reset();
    _sessionAnalyzer.reset();
    _recordedPcm16.clear();
    _smoothedProfile = null;
    _pendingProfile = null;
    _pendingVotes = 0;

    try {
      final navigator = globalContext.getProperty<JSObject?>('navigator'.toJS);
      final mediaDevices = navigator?.getProperty<JSObject?>('mediaDevices'.toJS);
      if (mediaDevices == null) {
        _lastError = 'Microphone API (MediaDevices) requires Chrome/Edge on localhost or HTTPS.';
        onStreamError?.call(_lastError!);
        return false;
      }

      // Create AudioContext immediately inside the tap gesture before awaiting getUserMedia.
      final audioCtxCtor =
          globalContext.getProperty<JSFunction?>('AudioContext'.toJS) ??
          globalContext.getProperty<JSFunction?>('webkitAudioContext'.toJS);
      if (audioCtxCtor == null) {
        _lastError = 'Web Audio API is not supported in this browser.';
        onStreamError?.call(_lastError!);
        return false;
      }

      _audioContext = audioCtxCtor.callAsConstructor<JSObject>();
      await _ensureAudioContextRunning(_audioContext!);

      // Request clean microphone audio, falling back to basic audio:true if detailed constraints fail.
      JSObject? streamObj;
      try {
        final constraints = <String, Object>{
          'audio': <String, Object>{
            'echoCancellation': true,
            'noiseSuppression': true,
            'autoGainControl': false,
          },
        }.jsify()!;
        streamObj = await mediaDevices
            .callMethod<JSPromise<JSObject>>('getUserMedia'.toJS, constraints)
            .toDart;
      } catch (constraintErr) {
        final errText = constraintErr.toString();
        if (errText.contains('NotAllowedError') || errText.contains('Permission')) {
          rethrow;
        }
        debugPrint('Detailed getUserMedia constraints failed, retrying basic audio:true ($constraintErr)');
        final fallbackConstraints = <String, Object>{'audio': true}.jsify()!;
        streamObj = await mediaDevices
            .callMethod<JSPromise<JSObject>>('getUserMedia'.toJS, fallbackConstraints)
            .toDart;
      }
      _stream = streamObj;

      final audioTracks =
          streamObj.callMethod<JSArray<JSObject>>('getAudioTracks'.toJS).toDart;
      if (audioTracks.isEmpty) {
        _lastError = 'No active audio input track was returned by the microphone.';
        onStreamError?.call(_lastError!);
        stop();
        return false;
      }

      final activeTrack = audioTracks.first;
      _activeTrack = activeTrack;
      final trackState =
          (activeTrack.getProperty<JSString?>('readyState'.toJS)?.toDart) ?? '';
      if (trackState == 'ended') {
        _lastError = 'Microphone input track ended immediately.';
        onStreamError?.call(_lastError!);
        stop();
        return false;
      }

      _trackEndedHandler = ((JSAny? _) {
        _lastError = 'Microphone was disconnected or muted by the system.';
        onStreamError?.call(_lastError!);
        stop();
      }).toJS;
      activeTrack.callMethod('addEventListener'.toJS, 'ended'.toJS, _trackEndedHandler!);

      // Resume AudioContext again after async permission resolution if needed.
      await _ensureAudioContextRunning(_audioContext!);

      final num? srNum =
          (_audioContext!.getProperty<JSNumber?>('sampleRate'.toJS))?.toDartDouble;
      final int sampleRate = (srNum?.round() ?? 48000).clamp(8000, 192000);

      _analyser = _audioContext!.callMethod<JSObject>('createAnalyser'.toJS);
      _analyser!.setProperty('fftSize'.toJS, 2048.toJS);
      _analyser!.setProperty('smoothingTimeConstant'.toJS, 0.25.toJS);

      _source = _audioContext!.callMethod<JSObject>(
        'createMediaStreamSource'.toJS,
        streamObj,
      );
      _source!.callMethod('connect'.toJS, _analyser!);

      // Preferred V3.1 flag-gated 63-tap Hamming FIR AudioWorklet path with ordered chunks.
      // Automatically falls back to legacy ScriptProcessorNode when disabled or unsupported.
      bool attachedWorklet = false;
      if (AppConfig.enableAudioWorkletResampler && _audioContext!.has('audioWorklet')) {
        try {
          final worklet = _audioContext!.getProperty<JSObject?>('audioWorklet'.toJS);
          if (worklet != null && worklet.has('addModule')) {
            await worklet
                .callMethod<JSPromise<JSAny?>>(
                  'addModule'.toJS,
                  'audio_worklets/carevora_16k_resampler.js'.toJS,
                )
                .toDart;
            final workletCtor = globalContext.getProperty<JSFunction?>('AudioWorkletNode'.toJS);
            if (workletCtor != null) {
              final opts = <String, Object>{
                'numberOfInputs': 1,
                'numberOfOutputs': 1,
                'channelCount': 1,
                'processorOptions': <String, Object>{
                  'inputSampleRate': sampleRate,
                  'targetSampleRate': _targetWavSampleRate,
                  'numTaps': 63,
                  'batchSize': 800,
                },
              }.jsify()!;
              _workletNode = workletCtor.callAsConstructor<JSObject>(
                _audioContext!,
                'carevora-antialiased-16k-processor'.toJS,
                opts,
              );
              _workletPort = _workletNode!.getProperty<JSObject?>('port'.toJS);
              _muteGain = _audioContext!.callMethod<JSObject>('createGain'.toJS);
              _muteGain!.getProperty<JSObject>('gain'.toJS).setProperty('value'.toJS, 0.0.toJS);

              _onWorkletMessageHandler = ((JSObject event) {
                final bool flushWaiting =
                    _flushCompleter != null && !_flushCompleter!.isCompleted;
                if ((!_isRecording && !flushWaiting) || activeNonce != _sessionNonce) {
                  return;
                }
                try {
                  final data = event.getProperty<JSObject?>('data'.toJS);
                  if (data == null) return;
                  final num? seqNum = (data.getProperty<JSNumber?>('seq'.toJS))?.toDartDouble;
                  if (seqNum != null) {
                    final int seq = seqNum.toInt();
                    if (seq < _expectedWorkletSeq) return; // drop duplicate/stale chunk
                    _expectedWorkletSeq = seq + 1;
                  }
                  final pcmArr = data.getProperty<JSInt16Array?>('samples'.toJS);
                  if (pcmArr != null) {
                    final dartSamples = pcmArr.toDart;
                    if (dartSamples.isNotEmpty) {
                      _capturedViaAudioWorklet = true;
                      _recordedPcm16.addAll(dartSamples);
                      _trimRollingPcmBuffer();
                    }
                  }
                  final String? msgType =
                      data.getProperty<JSString?>('type'.toJS)?.toDart;
                  if (msgType == 'flushed' &&
                      _flushCompleter != null &&
                      !_flushCompleter!.isCompleted) {
                    _flushCompleter!.complete();
                  }
                } catch (e) {
                  debugPrint('AudioWorklet chunk receive error: $e');
                }
              }).toJS;

              if (_workletPort != null) {
                _workletPort!.setProperty('onmessage'.toJS, _onWorkletMessageHandler!);
              }
              _source!.callMethod('connect'.toJS, _workletNode!);
              _workletNode!.callMethod('connect'.toJS, _muteGain!);
              final dest = _audioContext!.getProperty<JSObject>('destination'.toJS);
              _muteGain!.callMethod('connect'.toJS, dest);
              attachedWorklet = true;
            }
          }
        } catch (e) {
          debugPrint('AudioWorklet unavailable, falling back to ScriptProcessorNode: $e');
          attachedWorklet = false;
        }
      }

      // Attach gap-free 16 kHz PCM16 capture via ScriptProcessorNode (widely supported fallback)
      if (!attachedWorklet && _audioContext!.has('createScriptProcessor')) {
        try {
          _processor = _audioContext!.callMethod<JSObject>(
            'createScriptProcessor'.toJS,
            2048.toJS,
            1.toJS,
            1.toJS,
          );
          _muteGain = _audioContext!.callMethod<JSObject>('createGain'.toJS);
          final gainParam = _muteGain!.getProperty<JSObject>('gain'.toJS);
          gainParam.setProperty('value'.toJS, 0.0.toJS);

          final double resampleRatio = sampleRate / _targetWavSampleRate;
          double sampleCursor = 0.0;

          _onAudioProcessHandler = ((JSObject event) {
            if (!_isRecording) return;
            try {
              final inputBuffer = event.getProperty<JSObject>('inputBuffer'.toJS);
              final channelData = inputBuffer.callMethod<JSFloat32Array>(
                'getChannelData'.toJS,
                0.toJS,
              );
              final list = channelData.toDart;
              _capturedViaScriptProcessor = true;
              while (sampleCursor < list.length) {
                final int startIdx = sampleCursor.floor();
                final double nextCursor = sampleCursor + resampleRatio;
                final int endIdx = math.min(list.length, math.max(startIdx + 1, nextCursor.floor()));
                double sum = 0.0;
                for (int i = startIdx; i < endIdx; i++) {
                  sum += list[i];
                }
                final double s = (sum / (endIdx - startIdx)).clamp(-1.0, 1.0);
                _recordedPcm16.add((s * 32767.0).round().clamp(-32768, 32767));
                sampleCursor = nextCursor;
              }
              _trimRollingPcmBuffer();
              sampleCursor -= list.length;
              if (sampleCursor < 0.0) sampleCursor = 0.0;
            } catch (e) {
              debugPrint('ScriptProcessor audio capture error: $e');
            }
          }).toJS;

          _processor!.setProperty('onaudioprocess'.toJS, _onAudioProcessHandler!);
          _source!.callMethod('connect'.toJS, _processor!);
          _processor!.callMethod('connect'.toJS, _muteGain!);
          final dest = _audioContext!.getProperty<JSObject>('destination'.toJS);
          _muteGain!.callMethod('connect'.toJS, dest);
        } catch (e) {
          debugPrint('ScriptProcessor fallback to Analyser hops: $e');
        }
      }

      final bool useFloat32 = _analyser!.has('getFloatTimeDomainData');
      final JSFloat32Array? floatBuf = useFloat32 ? JSFloat32Array.withLength(2048) : null;
      final JSUint8Array? byteBuf = !useFloat32 ? JSUint8Array.withLength(2048) : null;

      _isRecording = true;
      final startedAt = DateTime.now();
      int zeroFramesStreak = 0;
      const double hopSec = 0.06;
      final int captureStep = math.max(1, (sampleRate / _targetWavSampleRate).round());
      final int samplesPerHop = (sampleRate * hopSec).round().clamp(256, 2048);

      _analysisTimer = Timer.periodic(const Duration(milliseconds: 60), (_) {
        if (!_isRecording || _analyser == null || _audioContext == null) return;

        final ctxState =
            (_audioContext!.getProperty<JSString?>('state'.toJS)?.toDart) ?? '';
        if (ctxState == 'suspended') {
          _ensureAudioContextRunning(_audioContext!);
        }

        try {
          final samples = List<double>.filled(2048, 0.0);
          double maxAbs = 0.0;

          if (useFloat32 && floatBuf != null) {
            _analyser!.callMethod('getFloatTimeDomainData'.toJS, floatBuf);
            final dartFloats = floatBuf.toDart;
            for (int i = 0; i < 2048; i++) {
              final v = dartFloats[i].clamp(-1.0, 1.0);
              samples[i] = v;
              final a = v.abs();
              if (a > maxAbs) maxAbs = a;
            }
          } else if (byteBuf != null) {
            _analyser!.callMethod('getByteTimeDomainData'.toJS, byteBuf);
            final dartBytes = byteBuf.toDart;
            for (int i = 0; i < 2048; i++) {
              final v = ((dartBytes[i] - 128.0) / 128.0).clamp(-1.0, 1.0);
              samples[i] = v;
              final a = v.abs();
              if (a > maxAbs) maxAbs = a;
            }
          }

          if (maxAbs < 1e-5) {
            zeroFramesStreak++;
          } else {
            zeroFramesStreak = 0;
          }

          // Backup hop-sampling if neither AudioWorklet nor ScriptProcessorNode triggered.
          if (!_capturedViaScriptProcessor && !_capturedViaAudioWorklet) {
            final startIdx = math.max(0, 2048 - samplesPerHop);
            for (int i = startIdx; i < 2048; i += captureStep) {
              _recordedPcm16.add((samples[i] * 32767.0).round().clamp(-32768, 32767));
            }
            _trimRollingPcmBuffer();
          }

          final elapsedSec = DateTime.now().difference(startedAt).inMilliseconds / 1000.0;
          final frameMetrics = VoiceAcousticAnalyzer.extractFrameFeatures(
            samples,
            sampleRate,
            timestampSec: elapsedSec,
          );

          _slidingAnalyzer.addFrame(frameMetrics);
          _sessionAnalyzer.addFrame(frameMetrics);

          final normalizedVisVol = (frameMetrics.rms * 3.8).clamp(0.0, 1.0);
          _currentVolume = normalizedVisVol;

          final curTrackState =
              (_activeTrack?.getProperty<JSString?>('readyState'.toJS)?.toDart) ?? '';
          if (curTrackState == 'ended' || (zeroFramesStreak > 25 && elapsedSec > 1.5)) {
            onAcousticFrame(VoiceAcousticFrame(
              volume: 0.0,
              pitchModulation: 0.0,
              isLaughing: false,
              suggestedEmotion: 'No Usable Audio',
              confidence: 0.0,
              isReliable: false,
              status: 'no_usable_audio',
              statusNote: 'Microphone signal is silent or disconnected. Check browser mic settings.',
              voicedDurationSec: 0.0,
              wellnessScore: 0.0,
              acousticFeatures: _sessionAnalyzer.summarize(frameStepSec: hopSec).toJson(),
            ));
            return;
          }

          final summary = _slidingAnalyzer.summarize(frameStepSec: hopSec);
          final classification = VoiceAcousticAnalyzer.classifyFeatures(summary);

          String outLabel = classification.label;
          double outConf = classification.confidence;
          bool outReliable = classification.isReliable;
          String outStatus = classification.status;
          String outNote = classification.statusNote;
          double outScore = classification.wellnessScore;
          bool outLaugh = classification.isLaughingPattern;

          if (classification.isReliable) {
            if (_smoothedProfile == null || _smoothedProfile == classification.profile) {
              _smoothedProfile = classification.profile;
              _pendingProfile = null;
              _pendingVotes = 0;
            } else {
              if (_pendingProfile == classification.profile) {
                _pendingVotes++;
              } else {
                _pendingProfile = classification.profile;
                _pendingVotes = 1;
              }
              if (_pendingVotes >= 3) {
                _smoothedProfile = classification.profile;
                _pendingProfile = null;
                _pendingVotes = 0;
              } else {
                outLabel = _labelForProfile(_smoothedProfile!);
              }
            }
          }

          final pitchModNorm = summary.f0MeanHz > 0
              ? (summary.f0Cv * 4.5 + summary.harmonicityMean * 0.35).clamp(0.10, 0.98)
              : 0.0;

          onAcousticFrame(VoiceAcousticFrame(
            volume: normalizedVisVol,
            pitchModulation: pitchModNorm,
            isLaughing: outLaugh,
            suggestedEmotion: outLabel,
            confidence: outConf,
            isReliable: outReliable,
            status: outStatus,
            statusNote: outNote,
            voicedDurationSec: summary.voicedDurationSec,
            wellnessScore: outScore,
            acousticFeatures: summary.toJson(),
          ));
        } catch (e) {
          debugPrint('Acoustic frame parsing error: $e');
        }
      });

      return true;
    } catch (e) {
      debugPrint('Live microphone capture error: $e');
      _lastError = _friendlyMicError(e.toString());
      onStreamError?.call(_lastError!);
      _isRecording = false;
      stop();
      return false;
    }
  }

  Future<void> _ensureAudioContextRunning(JSObject ctx) async {
    try {
      final state = (ctx.getProperty<JSString?>('state'.toJS)?.toDart) ?? '';
      if (state == 'suspended' && ctx.has('resume')) {
        await ctx
            .callMethod<JSPromise<JSAny?>>('resume'.toJS)
            .toDart
            .timeout(const Duration(milliseconds: 600), onTimeout: () => null);
      }
    } catch (e) {
      debugPrint('AudioContext resume error: $e');
    }
  }

  static String _friendlyMicError(String raw) {
    final low = raw.toLowerCase();
    if (low.contains('notallowed') || low.contains('permission') || low.contains('denied')) {
      return 'Microphone permission denied. Allow mic access in browser site settings.';
    }
    if (low.contains('notfound') || low.contains('devicenotfound') || low.contains('requested device not found')) {
      return 'No microphone hardware was found on this device.';
    }
    if (low.contains('notreadable') || low.contains('trackstarterror') || low.contains('in use')) {
      return 'Microphone is currently busy in another app or browser tab.';
    }
    return 'Microphone initialization failed: $raw';
  }

  static String _labelForProfile(String profile) {
    switch (profile) {
      case 'HAP':
        return 'Happy';
      case 'SAD':
        return 'Sad';
      case 'FEA':
        return 'Anxious';
      case 'NEU':
        return 'Calm';
      default:
        return 'Insufficient Audio';
    }
  }

  void _trimRollingPcmBuffer() {
    if (_recordedPcm16.length > _maxWavSamples + _trimSlackSamples) {
      _recordedPcm16.removeRange(0, _recordedPcm16.length - _maxWavSamples);
    }
  }

  @override
  Map<String, dynamic> getSessionAcousticFeatures() {
    return _sessionAnalyzer.summarize(frameStepSec: 0.06).toJson();
  }

  @override
  Uint8List? exportRecordedWavBytes() {
    if (_recordedPcm16.length < 800) {
      return null;
    }
    return VoiceAcousticAnalyzer.encodePcm16ToWavBytes(
      _recordedPcm16,
      sampleRate: _targetWavSampleRate,
    );
  }

  @override
  Uint8List? exportRecentWavBytes({int maxSeconds = 4}) {
    final int maxSamples = _targetWavSampleRate * maxSeconds;
    if (_recordedPcm16.length < _targetWavSampleRate ~/ 2) {
      return null;
    }
    final int start = math.max(0, _recordedPcm16.length - maxSamples);
    final slice = _recordedPcm16.sublist(start);
    return VoiceAcousticAnalyzer.encodePcm16ToWavBytes(
      slice,
      sampleRate: _targetWavSampleRate,
    );
  }

  @override
  Future<void> flush() async {
    if (_workletPort == null || !_workletPort!.has('postMessage')) {
      return;
    }
    if (_flushCompleter != null && !_flushCompleter!.isCompleted) {
      _flushCompleter!.complete();
    }
    final completer = Completer<void>();
    _flushCompleter = completer;
    _flushSeq++;
    try {
      _workletPort!.callMethod(
        'postMessage'.toJS,
        (<String, Object>{'type': 'flush', 'flushId': _flushSeq}).jsify()!,
      );
      await completer.future.timeout(
        const Duration(milliseconds: 180),
        onTimeout: () {},
      );
    } catch (e) {
      debugPrint('AudioWorklet flush error: $e');
    } finally {
      if (identical(_flushCompleter, completer)) {
        _flushCompleter = null;
      }
    }
  }

  @override
  void stop() {
    if (_flushCompleter != null && !_flushCompleter!.isCompleted) {
      _flushCompleter!.complete();
    }
    _flushCompleter = null;
    if (_workletPort != null && _workletPort!.has('postMessage')) {
      try {
        _workletPort!.callMethod('postMessage'.toJS, (<String, Object>{'type': 'stop'}).jsify()!);
      } catch (_) {}
    }
    _sessionNonce++;
    _isRecording = false;
    _analysisTimer?.cancel();
    _analysisTimer = null;

    if (_activeTrack != null && _trackEndedHandler != null) {
      try {
        _activeTrack!.callMethod('removeEventListener'.toJS, 'ended'.toJS, _trackEndedHandler!);
      } catch (_) {}
    }
    _trackEndedHandler = null;
    _activeTrack = null;

    try {
      _workletPort?.setProperty('onmessage'.toJS, null);
    } catch (_) {}
    _onWorkletMessageHandler = null;
    _workletPort = null;

    try {
      _workletNode?.callMethod('disconnect'.toJS);
    } catch (_) {}
    _workletNode = null;

    try {
      _processor?.setProperty('onaudioprocess'.toJS, null);
      _processor?.callMethod('disconnect'.toJS);
    } catch (_) {}
    _onAudioProcessHandler = null;
    _processor = null;

    try {
      _muteGain?.callMethod('disconnect'.toJS);
    } catch (_) {}
    _muteGain = null;

    try {
      _source?.callMethod('disconnect'.toJS);
    } catch (_) {}
    _source = null;

    try {
      if (_audioContext != null && _audioContext!.has('close')) {
        _audioContext!.callMethod('close'.toJS);
      }
    } catch (_) {}
    _audioContext = null;
    _analyser = null;

    try {
      if (_stream != null && _stream!.has('getTracks')) {
        final tracks = _stream!.callMethod<JSArray<JSObject>>('getTracks'.toJS).toDart;
        for (final track in tracks) {
          track.callMethod('stop'.toJS);
        }
      }
    } catch (_) {}
    _stream = null;
    _currentVolume = 0.0;
  }
}
