// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'package:flutter/foundation.dart';
import 'audio_player_service.dart';

AudioPlayerService createAudioPlayerService() => WebAudioPlayerService();

class WebAudioPlayerService implements AudioPlayerService {
  html.AudioElement? _audio;
  VoidCallback? _onEndedCallback;
  bool _isPlaying = false;
  int _playbackToken = 0;

  @override
  bool get isPlaying => _isPlaying;

  @override
  double get currentPositionSeconds => _audio?.currentTime.toDouble() ?? 0.0;

  @override
  double get totalDurationSeconds => _audio?.duration.toDouble() ?? 0.0;

  bool _isAbortError(Object err) {
    final msg = err.toString().toLowerCase();
    return msg.contains('aborterror') ||
        msg.contains('interrupted by a call to pause');
  }

  void _safePlay(html.AudioElement audio, int token, String label) {
    try {
      audio.play().catchError((err) {
        if (_playbackToken != token || _audio != audio || _isAbortError(err)) {
          return;
        }
        _isPlaying = false;
        debugPrint('Web audio play() failed on $label: $err');
      });
    } catch (e) {
      _isPlaying = false;
      debugPrint('Error starting audio playback ($label): $e');
    }
  }

  @override
  void play(String audioPath, {VoidCallback? onEnded}) {
    stop();
    _onEndedCallback = onEnded;
    final token = ++_playbackToken;
    try {
      final audioUrl = (audioPath.startsWith('http') ||
              audioPath.startsWith('data:') ||
              audioPath.startsWith('blob:'))
          ? audioPath
          : (audioPath.startsWith('/') ? audioPath.substring(1) : audioPath);
      final logLabel = audioUrl.startsWith('data:') ? 'data:audio' : audioUrl;

      final element = html.AudioElement(audioUrl);
      element.loop = true;
      _audio = element;
      element.onEnded.listen((_) {
        if (_playbackToken != token || _audio != element) return;
        _isPlaying = false;
        _onEndedCallback?.call();
      });
      element.onError.listen((e) {
        if (_playbackToken != token || _audio != element) return;
        _isPlaying = false;
        debugPrint('Web audio playback error on $logLabel: $e');
      });
      _isPlaying = true;
      _safePlay(element, token, logLabel);
    } catch (e) {
      _isPlaying = false;
      debugPrint('Error starting audio playback: $e');
    }
  }

  @override
  void pause() {
    _playbackToken++;
    try {
      _audio?.pause();
      _isPlaying = false;
    } catch (e) {
      debugPrint('Error pausing audio: $e');
    }
  }

  @override
  void resume() {
    try {
      final audio = _audio;
      if (audio == null) return;
      final token = ++_playbackToken;
      _isPlaying = true;
      _safePlay(audio, token, 'resume');
    } catch (e) {
      _isPlaying = false;
      debugPrint('Error resuming audio: $e');
    }
  }

  @override
  void stop() {
    _playbackToken++;
    try {
      if (_audio != null) {
        _audio!.pause();
        _audio!.currentTime = 0;
        _audio = null;
      }
      _isPlaying = false;
    } catch (e) {
      debugPrint('Error stopping audio: $e');
    }
  }
}
