// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'package:flutter/foundation.dart';
import 'elder_music_player_service.dart';

ElderMusicPlayerService createElderMusicPlayerService() =>
    WebElderMusicPlayerService();

class WebElderMusicPlayerService implements ElderMusicPlayerService {
  html.AudioElement? _audio;
  Timer? _progressTimer;

  bool _isPlaying = false;
  bool _isPaused = false;
  bool _isBuffering = false;
  double _volume = 0.85;
  bool _loop = false;
  bool _attemptedFallback = false;
  int _sessionId = 0;

  void Function(double, double)? _onProgress;
  void Function(bool)? _onBufferingChanged;
  VoidCallback? _onStarted;
  VoidCallback? _onFallbackUsed;
  VoidCallback? _onEnded;
  void Function(String)? _onError;
  String? _fallbackAssetPath;

  @override
  bool get isPlaying => _isPlaying;

  @override
  bool get isPaused => _isPaused;

  @override
  bool get isBuffering => _isBuffering;

  @override
  double get currentPositionSeconds {
    final pos = _audio?.currentTime.toDouble() ?? 0.0;
    return pos.isFinite ? pos : 0.0;
  }

  @override
  double get totalDurationSeconds {
    final dur = _audio?.duration.toDouble() ?? 0.0;
    return dur.isFinite && dur > 0 ? dur : 0.0;
  }

  @override
  double get volume => _volume;

  @override
  bool get loop => _loop;

  String _normalizeUrl(String path) {
    if (path.startsWith('http://') ||
        path.startsWith('https://') ||
        path.startsWith('data:')) {
      return path;
    }
    if (path.startsWith('assets/')) return path;
    final trimmed = path.startsWith('/') ? path.substring(1) : path;
    return 'assets/$trimmed';
  }

  @override
  void playSong(
    String primaryUrl, {
    String? fallbackAssetPath,
    bool loop = false,
    double volume = 0.85,
    void Function(double positionSeconds, double durationSeconds)? onProgress,
    void Function(bool isBuffering)? onBufferingChanged,
    VoidCallback? onStarted,
    VoidCallback? onFallbackUsed,
    VoidCallback? onEnded,
    void Function(String message)? onError,
  }) {
    stop();
    _sessionId++;
    final activeSession = _sessionId;

    _loop = loop;
    _volume = volume.clamp(0.0, 1.0);
    _fallbackAssetPath = fallbackAssetPath;
    _attemptedFallback = false;
    _onProgress = onProgress;
    _onBufferingChanged = onBufferingChanged;
    _onStarted = onStarted;
    _onFallbackUsed = onFallbackUsed;
    _onEnded = onEnded;
    _onError = onError;

    _startElement(_normalizeUrl(primaryUrl), activeSession);
  }

  void _startElement(String url, int session) {
    _audio?.pause();
    _audio = null;
    _progressTimer?.cancel();

    final element = html.AudioElement(url);
    element.preload = 'auto';
    element.loop = _loop;
    element.volume = _volume;
    _audio = element;

    _isBuffering = true;
    _isPlaying = false;
    _isPaused = false;
    _onBufferingChanged?.call(true);

    element.onCanPlay.listen((_) {
      if (_sessionId != session) return;
      _isBuffering = false;
      _onBufferingChanged?.call(false);
    });

    element.onWaiting.listen((_) {
      if (_sessionId != session) return;
      _isBuffering = true;
      _onBufferingChanged?.call(true);
    });

    element.onPlaying.listen((_) {
      if (_sessionId != session) return;
      _isBuffering = false;
      _isPlaying = true;
      _isPaused = false;
      _onBufferingChanged?.call(false);
      _onStarted?.call();
    });

    element.onEnded.listen((_) {
      if (_sessionId != session) return;
      if (!_loop) {
        _isPlaying = false;
        _isPaused = false;
        _isBuffering = false;
        _progressTimer?.cancel();
        _onProgress?.call(totalDurationSeconds, totalDurationSeconds);
        _onEnded?.call();
      }
    });

    element.onError.listen((_) {
      if (_sessionId != session) return;
      final fb = _fallbackAssetPath;
      if (!_attemptedFallback && fb != null && fb.isNotEmpty) {
        _attemptedFallback = true;
        _onFallbackUsed?.call();
        _startElement(_normalizeUrl(fb), session);
      } else {
        _isBuffering = false;
        _isPlaying = false;
        _isPaused = false;
        _progressTimer?.cancel();
        _onBufferingChanged?.call(false);
        _onError?.call('Unable to play audio stream right now.');
      }
    });

    try {
      final playFuture = element.play();
      playFuture.catchError((err) {
        final msg = err.toString().toLowerCase();
        if (_sessionId != session ||
            msg.contains('aborterror') ||
            msg.contains('interrupted by a call to pause')) {
          return;
        }
        final fb = _fallbackAssetPath;
        if (!_attemptedFallback && fb != null && fb.isNotEmpty) {
          _attemptedFallback = true;
          _onFallbackUsed?.call();
          _startElement(_normalizeUrl(fb), session);
        } else {
          _isBuffering = false;
          _isPlaying = false;
          _onBufferingChanged?.call(false);
          _onError?.call(err.toString());
        }
      });
      _isPlaying = true;
    } catch (e) {
      debugPrint('Audio start error: $e');
    }

    _progressTimer = Timer.periodic(const Duration(milliseconds: 350), (_) {
      if (_sessionId != session || _audio == null) return;
      _onProgress?.call(currentPositionSeconds, totalDurationSeconds);
    });
  }

  @override
  void pause() {
    try {
      _audio?.pause();
      _isPlaying = false;
      _isPaused = true;
      _isBuffering = false;
      _onBufferingChanged?.call(false);
    } catch (_) {}
  }

  @override
  void resume() {
    try {
      final audio = _audio;
      if (audio != null) {
        final activeSession = _sessionId;
        audio.play().catchError((err) {
          final msg = err.toString().toLowerCase();
          if (_sessionId != activeSession ||
              msg.contains('aborterror') ||
              msg.contains('interrupted by a call to pause')) {
            return;
          }
          _isPlaying = false;
        });
        _isPlaying = true;
        _isPaused = false;
      }
    } catch (_) {}
  }

  @override
  void stop() {
    _sessionId++;
    _progressTimer?.cancel();
    _progressTimer = null;
    try {
      if (_audio != null) {
        _audio!.pause();
        _audio!.currentTime = 0;
        _audio!.src = '';
        _audio = null;
      }
    } catch (_) {}
    _isPlaying = false;
    _isPaused = false;
    _isBuffering = false;
    _onBufferingChanged?.call(false);
    _onProgress?.call(0.0, 0.0);
  }

  @override
  void seekTo(double seconds) {
    try {
      if (_audio != null) {
        final dur = totalDurationSeconds;
        final target = dur > 0 ? seconds.clamp(0.0, dur) : seconds;
        _audio!.currentTime = target;
        _onProgress?.call(target, dur);
      }
    } catch (_) {}
  }

  @override
  void setVolume(double volume) {
    _volume = volume.clamp(0.0, 1.0);
    try {
      if (_audio != null) {
        _audio!.volume = _volume;
      }
    } catch (_) {}
  }

  @override
  void setLoop(bool loop) {
    _loop = loop;
    try {
      if (_audio != null) {
        _audio!.loop = _loop;
      }
    } catch (_) {}
  }
}
