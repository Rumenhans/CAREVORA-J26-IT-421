import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/theme/app_colors.dart';

/// Persistent marks, stars, best scores, daily streaks & achievements
/// for each elder playing Emotional Wellness Games.
class EmotionalGamesProgress {
  final int totalMarks;
  final int totalSessions;
  final int playedToday;
  final int dailyStreak;
  final String? lastPlayedDate;
  final Map<String, int> bestScores;
  final Map<String, int> bestStars;
  final List<Map<String, dynamic>> recentScores;

  const EmotionalGamesProgress({
    this.totalMarks = 0,
    this.totalSessions = 0,
    this.playedToday = 0,
    this.dailyStreak = 0,
    this.lastPlayedDate,
    this.bestScores = const {},
    this.bestStars = const {},
    this.recentScores = const [],
  });

  int get totalStars =>
      bestStars.values.fold<int>(0, (sum, stars) => sum + stars);

  int bestScoreFor(String gameId) => bestScores[gameId] ?? 0;

  int bestStarsFor(String gameId) => bestStars[gameId] ?? 0;

  Map<String, dynamic> toJson() => {
        'totalMarks': totalMarks,
        'totalSessions': totalSessions,
        'playedToday': playedToday,
        'dailyStreak': dailyStreak,
        'lastPlayedDate': lastPlayedDate,
        'bestScores': bestScores,
        'bestStars': bestStars,
        'recentScores': recentScores,
      };

  factory EmotionalGamesProgress.fromJson(Map<String, dynamic> json) {
    final rawScores = json['bestScores'];
    final scores = <String, int>{};
    if (rawScores is Map) {
      rawScores.forEach((k, v) {
        if (v is num) scores[k.toString()] = v.toInt();
      });
    }

    final rawStars = json['bestStars'];
    final stars = <String, int>{};
    if (rawStars is Map) {
      rawStars.forEach((k, v) {
        if (v is num) stars[k.toString()] = v.toInt();
      });
    }

    final rawRecent = json['recentScores'];
    final recent = <Map<String, dynamic>>[];
    if (rawRecent is List) {
      for (final item in rawRecent) {
        if (item is Map) {
          recent.add(Map<String, dynamic>.from(item));
        }
      }
    }

    return EmotionalGamesProgress(
      totalMarks: (json['totalMarks'] as num?)?.toInt() ?? 0,
      totalSessions: (json['totalSessions'] as num?)?.toInt() ?? 0,
      playedToday: (json['playedToday'] as num?)?.toInt() ?? 0,
      dailyStreak: (json['dailyStreak'] as num?)?.toInt() ?? 0,
      lastPlayedDate: json['lastPlayedDate'] as String?,
      bestScores: scores,
      bestStars: stars,
      recentScores: recent,
    );
  }
}

class EmotionalGamesProgressStore {
  static String _key(String elderKey) =>
      'carevora_emotional_games_progress_v1_$elderKey';

  static String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  static String _yesterdayKey() {
    final y = DateTime.now().subtract(const Duration(days: 1));
    return '${y.year}-${y.month.toString().padLeft(2, '0')}-${y.day.toString().padLeft(2, '0')}';
  }

  static Future<EmotionalGamesProgress> load(String elderKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(elderKey));
      if (raw == null || raw.isEmpty) {
        return const EmotionalGamesProgress();
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final loaded = EmotionalGamesProgress.fromJson(decoded);
        final today = _todayKey();
        if (loaded.lastPlayedDate != today) {
          return EmotionalGamesProgress(
            totalMarks: loaded.totalMarks,
            totalSessions: loaded.totalSessions,
            playedToday: 0,
            dailyStreak: loaded.lastPlayedDate == _yesterdayKey()
                ? loaded.dailyStreak
                : 0,
            lastPlayedDate: loaded.lastPlayedDate,
            bestScores: loaded.bestScores,
            bestStars: loaded.bestStars,
            recentScores: loaded.recentScores,
          );
        }
        return loaded;
      }
    } catch (_) {}
    return const EmotionalGamesProgress();
  }

  static Future<EmotionalGamesProgress> recordGameResult({
    required String elderKey,
    required String gameId,
    required String gameTitleEn,
    required String gameTitleSi,
    required int marksEarned,
    int? starsEarned,
  }) async {
    final current = await load(elderKey);
    final safeMarks = marksEarned < 0 ? 0 : marksEarned;
    final computedStars = starsEarned ??
        (safeMarks >= 120 ? 3 : (safeMarks >= 60 ? 2 : (safeMarks > 0 ? 1 : 0)));

    final today = _todayKey();
    final yesterday = _yesterdayKey();
    int nextStreak = current.dailyStreak;
    int nextPlayedToday = current.playedToday;

    if (current.lastPlayedDate == today) {
      nextPlayedToday += 1;
      if (nextStreak == 0) nextStreak = 1;
    } else if (current.lastPlayedDate == yesterday) {
      nextPlayedToday = 1;
      nextStreak += 1;
    } else {
      nextPlayedToday = 1;
      nextStreak = 1;
    }

    final updatedScores = Map<String, int>.from(current.bestScores);
    if (safeMarks > (updatedScores[gameId] ?? 0)) {
      updatedScores[gameId] = safeMarks;
    }

    final updatedStars = Map<String, int>.from(current.bestStars);
    if (computedStars > (updatedStars[gameId] ?? 0)) {
      updatedStars[gameId] = computedStars;
    }

    final updatedRecent = <Map<String, dynamic>>[
      {
        'gameId': gameId,
        'titleEn': gameTitleEn,
        'titleSi': gameTitleSi,
        'marks': safeMarks,
        'stars': computedStars,
        'date': today,
      },
      ...current.recentScores,
    ].take(8).toList();

    final updated = EmotionalGamesProgress(
      totalMarks: current.totalMarks + safeMarks,
      totalSessions: current.totalSessions + 1,
      playedToday: nextPlayedToday,
      dailyStreak: nextStreak,
      lastPlayedDate: today,
      bestScores: updatedScores,
      bestStars: updatedStars,
      recentScores: updatedRecent,
    );

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(elderKey), jsonEncode(updated.toJson()));
    } catch (_) {}

    return updated;
  }
}

/// Shared joyful completion medal card used by the new Emotional Wellness games.
class _JoyCompletionCelebration extends StatelessWidget {
  final bool isSinhala;
  final String gameTitle;
  final int marks;
  final int stars;
  final String praiseMessage;
  final Color primaryColor;
  final VoidCallback onPlayAgain;
  final VoidCallback onCollectAndReturn;

  const _JoyCompletionCelebration({
    required this.isSinhala,
    required this.gameTitle,
    required this.marks,
    required this.stars,
    required this.praiseMessage,
    required this.primaryColor,
    required this.onPlayAgain,
    required this.onCollectAndReturn,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.white,
            primaryColor.withValues(alpha: 0.08),
            const Color(0xFFFFFBEB),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: primaryColor.withValues(alpha: 0.28),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: primaryColor.withValues(alpha: 0.14),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            width: 82,
            height: 82,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [primaryColor, const Color(0xFFF59E0B)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: primaryColor.withValues(alpha: 0.3),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: const Center(
              child: Text('🏆', style: TextStyle(fontSize: 40)),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isSinhala ? 'විශිෂ්ටයි! ඔබ ජයගත්තා 🎉' : 'Wonderful Job! Well Done 🎉',
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: AppColors.navy,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            gameTitle,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: primaryColor,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          // Star Rating Row
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(3, (i) {
              final earned = i < stars;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Icon(
                  earned ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: 42,
                  color: earned
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFFCBD5E1),
                ),
              );
            }),
          ),
          const SizedBox(height: 16),
          // Big Marks Pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.14),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              children: [
                Text(
                  isSinhala ? 'ඔබ ලබාගත් ලකුණු' : 'MARKS EARNED',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.muted,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '+$marks ⭐',
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    color: primaryColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            praiseMessage,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.body,
              height: 1.5,
              fontWeight: FontWeight.w500,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 22),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: onPlayAgain,
                icon: const Icon(Icons.replay_rounded, size: 18),
                label: Text(
                  isSinhala ? 'නැවත ක්‍රීඩා කරන්න' : 'Play Again',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: primaryColor,
                  side: BorderSide(color: primaryColor, width: 1.5),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
              ElevatedButton.icon(
                onPressed: onCollectAndReturn,
                icon: const Icon(Icons.check_circle_outline_rounded, size: 19),
                label: Text(
                  isSinhala
                      ? 'ලකුණු එකතු කර ආපසු යන්න'
                      : 'Collect Marks & Return',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// NEW GAME 1: CALM BREATHING & JOY BUBBLE POND (සැනසුම් බුබුළු පොකුණ)
// ============================================================================
class _JoyBubbleItem {
  final int id;
  final String emoji;
  final String wordSi;
  final String wordEn;
  final int points;
  final Color color;
  final double xFraction; // 0.08 .. 0.82
  double yFraction; // 1.05 -> -0.15
  final double speed;
  final double size;
  bool popped = false;

  _JoyBubbleItem({
    required this.id,
    required this.emoji,
    required this.wordSi,
    required this.wordEn,
    required this.points,
    required this.color,
    required this.xFraction,
    required this.yFraction,
    required this.speed,
    required this.size,
  });
}

class CalmBubblesHarmonyGame extends StatefulWidget {
  final String elderName;
  final bool isSinhala;
  final VoidCallback onBack;
  final void Function(int marks, int stars) onComplete;

  const CalmBubblesHarmonyGame({
    super.key,
    required this.elderName,
    required this.isSinhala,
    required this.onBack,
    required this.onComplete,
  });

  @override
  State<CalmBubblesHarmonyGame> createState() => _CalmBubblesHarmonyGameState();
}

class _CalmBubblesHarmonyGameState extends State<CalmBubblesHarmonyGame> {
  static const int _roundSeconds = 60;
  final math.Random _rng = math.Random();

  final List<_JoyBubbleItem> _bubbles = [];
  int _nextId = 1;
  int _marks = 0;
  int _poppedCount = 0;
  int _combo = 0;
  int _secondsLeft = _roundSeconds;
  int _breathTick = 0;
  bool _isFinished = false;
  String? _lastPraise;
  Timer? _tickTimer;
  Timer? _clockTimer;

  static const List<Map<String, dynamic>> _bubbleCatalog = [
    {
      'emoji': '🌸',
      'si': 'සතුට',
      'en': 'Joy',
      'points': 10,
      'color': Color(0xFFEC4899),
    },
    {
      'emoji': '☀️',
      'si': 'ආලෝකය',
      'en': 'Warmth',
      'points': 15,
      'color': Color(0xFFF59E0B),
    },
    {
      'emoji': '🕊️',
      'si': 'සාමය',
      'en': 'Peace',
      'points': 15,
      'color': Color(0xFF0EA5E9),
    },
    {
      'emoji': '💛',
      'si': 'ආදරය',
      'en': 'Love',
      'points': 20,
      'color': Color(0xFF10B981),
    },
    {
      'emoji': '🦋',
      'si': 'සැනසුම',
      'en': 'Calm',
      'points': 15,
      'color': Color(0xFF8B5CF6),
    },
    {
      'emoji': '⭐',
      'si': 'තරුව',
      'en': 'Star!',
      'points': 25,
      'color': Color(0xFFD97706),
    },
  ];

  @override
  void initState() {
    super.initState();
    _startRound();
  }

  void _startRound() {
    _tickTimer?.cancel();
    _clockTimer?.cancel();
    setState(() {
      _bubbles.clear();
      _marks = 0;
      _poppedCount = 0;
      _combo = 0;
      _secondsLeft = _roundSeconds;
      _breathTick = 0;
      _isFinished = false;
      _lastPraise = null;
    });

    for (int i = 0; i < 4; i++) {
      _spawnBubble(initialY: 0.25 + i * 0.2);
    }

    _tickTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (!mounted || _isFinished) return;
      setState(() {
        for (final b in _bubbles) {
          b.yFraction -= b.speed;
        }
        _bubbles.removeWhere((b) => b.popped || b.yFraction < -0.18);
        if (_bubbles.length < 6 && _rng.nextDouble() < 0.14) {
          _spawnBubble();
        }
      });
    });

    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _isFinished) return;
      setState(() {
        _breathTick = (_breathTick + 1) % 10;
        if (_secondsLeft > 1) {
          _secondsLeft -= 1;
        } else {
          _secondsLeft = 0;
          _isFinished = true;
          _tickTimer?.cancel();
          _clockTimer?.cancel();
        }
      });
    });
  }

  void _spawnBubble({double? initialY}) {
    final tpl = _bubbleCatalog[_rng.nextInt(_bubbleCatalog.length)];
    final isStar = tpl['emoji'] == '⭐';
    _bubbles.add(
      _JoyBubbleItem(
        id: _nextId++,
        emoji: tpl['emoji'] as String,
        wordSi: tpl['si'] as String,
        wordEn: tpl['en'] as String,
        points: tpl['points'] as int,
        color: tpl['color'] as Color,
        xFraction: 0.06 + _rng.nextDouble() * 0.72,
        yFraction: initialY ?? 1.02,
        speed: isStar ? 0.0058 : (0.0038 + _rng.nextDouble() * 0.0024),
        size: isStar ? 88.0 : (78.0 + _rng.nextDouble() * 14.0),
      ),
    );
  }

  void _popBubble(_JoyBubbleItem b) {
    if (b.popped || _isFinished) return;
    final bonus = _combo >= 4 ? 10 : (_combo >= 2 ? 5 : 0);
    final gained = b.points + bonus;
    setState(() {
      b.popped = true;
      _combo += 1;
      _poppedCount += 1;
      _marks += gained;
      _lastPraise = widget.isSinhala
          ? '${b.emoji} ${b.wordSi}! +$gained ලකුණු!'
          : '${b.emoji} ${b.wordEn}! +$gained marks!';
    });
  }

  void _finishNow() {
    _tickTimer?.cancel();
    _clockTimer?.cancel();
    setState(() => _isFinished = true);
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _clockTimer?.cancel();
    super.dispose();
  }

  String _breathPhaseLabel() {
    if (_breathTick < 4) {
      return widget.isSinhala
          ? '🌬️ සෙමින් හුස්ම ගන්න (Inhale)'
          : '🌬️ Breathe In Slowly';
    } else if (_breathTick < 6) {
      return widget.isSinhala
          ? '✨ මොහොතක් රඳවා ගන්න (Hold)'
          : '✨ Gently Hold';
    }
    return widget.isSinhala
        ? '🍃 සන්සුන්ව හුස්ම පිටකරන්න (Exhale)'
        : '🍃 Breathe Out Softly';
  }

  @override
  Widget build(BuildContext context) {
    final isSi = widget.isSinhala;
    final stars = _marks >= 180 ? 3 : (_marks >= 90 ? 2 : (_marks > 0 ? 1 : 0));

    if (_isFinished) {
      return _JoyCompletionCelebration(
        isSinhala: isSi,
        gameTitle: isSi
            ? 'සැනසුම් බුබුළු පොකුණ (Calm Joy Bubbles)'
            : 'Calm Joy Bubbles Pond',
        marks: _marks,
        stars: stars == 0 ? 1 : stars,
        praiseMessage: isSi
            ? 'ඔබ සතුටු බුබුළු $_poppedCount ක් අල්ලාගෙන සිතට ලොකු සැනසීමක් එක් කරගත්තා!'
            : 'You popped $_poppedCount joyful bubbles and brought peaceful calm to your mind!',
        primaryColor: const Color(0xFF0EA5E9),
        onPlayAgain: _startRound,
        onCollectAndReturn: () =>
            widget.onComplete(_marks, stars == 0 ? 1 : stars),
      );
    }

    final isInhaling = _breathTick < 4;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top Header & HUD
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: widget.onBack,
              icon: const Icon(LucideIcons.arrowLeft, size: 16),
              label: Text(
                isSi ? 'ක්‍රීඩා පිටුවට' : 'Back to Games',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0369A1),
                side: const BorderSide(color: Color(0xFFBAE6FD)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _hudBadge(
                  icon: Icons.star_rounded,
                  label: isSi ? 'ලකුණු: $_marks' : 'Marks: $_marks',
                  bg: const Color(0xFFFFFBEB),
                  fg: const Color(0xFFB45309),
                ),
                _hudBadge(
                  icon: Icons.timer_outlined,
                  label: '${_secondsLeft}s',
                  bg: const Color(0xFFE0F2FE),
                  fg: const Color(0xFF0369A1),
                ),
                if (_combo >= 2)
                  _hudBadge(
                    icon: Icons.local_fire_department_rounded,
                    label: '${_combo}x',
                    bg: const Color(0xFFFCE7F3),
                    fg: const Color(0xFFBE185D),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Breathing Lotus Companion Strip
        AnimatedContainer(
          duration: const Duration(milliseconds: 800),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isInhaling
                  ? const [Color(0xFFE0F2FE), Color(0xFFF0FDFA)]
                  : const [Color(0xFFEDE9FE), Color(0xFFFCE7F3)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isInhaling
                  ? const Color(0xFF7DD3FC)
                  : const Color(0xFFD8B4FE),
            ),
          ),
          child: Row(
            children: [
              AnimatedScale(
                scale: isInhaling ? 1.15 : 0.92,
                duration: const Duration(milliseconds: 900),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Text('🪷', style: TextStyle(fontSize: 22)),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _breathPhaseLabel(),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _lastPraise ??
                          (isSi
                              ? 'ඉහළට පාවෙන සතුටු බුබුළු මත ඔබා ලකුණු එකතු කරන්න!'
                              : 'Tap the floating joyful bubbles below to collect marks & calm!'),
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.body,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Interactive Floating Bubble Sky Pond
        Container(
          width: double.infinity,
          height: 410,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [
                Color(0xFF0F172A),
                Color(0xFF1E3A5F),
                Color(0xFF0F766E),
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: const Color(0xFF38BDF8).withValues(alpha: 0.45),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0EA5E9).withValues(alpha: 0.2),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(23),
            child: LayoutBuilder(
              builder: (context, box) {
                return Stack(
                  children: [
                    // Subtle decorative moon & stars
                    Positioned(
                      top: 20,
                      right: 28,
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFFFEF08A).withValues(alpha: 0.2),
                        ),
                        child: const Center(
                          child: Text('🌙', style: TextStyle(fontSize: 24)),
                        ),
                      ),
                    ),
                    // Floating interactive bubbles
                    ..._bubbles.map((b) {
                      final left =
                          (b.xFraction * (box.maxWidth - b.size)).clamp(8.0, box.maxWidth - b.size - 8.0);
                      final top = b.yFraction * box.maxHeight;
                      return Positioned(
                        key: ValueKey('bubble_${b.id}'),
                        left: left,
                        top: top,
                        child: GestureDetector(
                          onTap: () => _popBubble(b),
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: Container(
                              width: b.size,
                              height: b.size,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [
                                    Colors.white.withValues(alpha: 0.92),
                                    b.color.withValues(alpha: 0.78),
                                    b.color.withValues(alpha: 0.96),
                                  ],
                                  center: const Alignment(-0.3, -0.35),
                                ),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.75),
                                  width: 2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: b.color.withValues(alpha: 0.45),
                                    blurRadius: 16,
                                    offset: const Offset(0, 5),
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    b.emoji,
                                    style: const TextStyle(fontSize: 26),
                                  ),
                                  Text(
                                    isSi ? b.wordSi : b.wordEn,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    '+${b.points}',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white.withValues(alpha: 0.95),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _finishNow,
            icon: const Icon(Icons.flag_outlined, size: 17),
            label: Text(
              isSi
                  ? 'දැන් අවසන් කර ලකුණු ගන්න'
                  : 'Finish Round & Collect Marks',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }

  Widget _hudBadge({
    required IconData icon,
    required String label,
    required Color bg,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: fg.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// NEW GAME 2: SMILE & HAPPY MOOD MATCH (සිනහව හා හැඟීම් ගැලපීම)
// ============================================================================
class _MoodScenario {
  final String emoji;
  final String sceneSi;
  final String sceneEn;
  final String correctMoodId;
  final String warmNoteSi;
  final String warmNoteEn;

  const _MoodScenario({
    required this.emoji,
    required this.sceneSi,
    required this.sceneEn,
    required this.correctMoodId,
    required this.warmNoteSi,
    required this.warmNoteEn,
  });
}

class HappyMoodMatchGame extends StatefulWidget {
  final String elderName;
  final bool isSinhala;
  final VoidCallback onBack;
  final void Function(int marks, int stars) onComplete;

  const HappyMoodMatchGame({
    super.key,
    required this.elderName,
    required this.isSinhala,
    required this.onBack,
    required this.onComplete,
  });

  @override
  State<HappyMoodMatchGame> createState() => _HappyMoodMatchGameState();
}

class _HappyMoodMatchGameState extends State<HappyMoodMatchGame> {
  int _roundIndex = 0;
  int _marks = 0;
  int _streak = 0;
  int _firstTryCorrect = 0;
  bool _hadWrongTryThisRound = false;
  bool _roundSolved = false;
  bool _isFinished = false;
  String? _feedbackText;
  bool _feedbackPositive = true;

  static const List<Map<String, dynamic>> _moodChoices = [
    {
      'id': 'joy',
      'emoji': '😊',
      'si': 'සතුට (Joy)',
      'en': 'Happy Joy',
      'color': Color(0xFFF59E0B),
    },
    {
      'id': 'peace',
      'emoji': '😌',
      'si': 'සැනසුම (Peace)',
      'en': 'Peaceful Calm',
      'color': Color(0xFF0D9488),
    },
    {
      'id': 'love',
      'emoji': '🥰',
      'si': 'ආදරය (Warm Love)',
      'en': 'Warm Love',
      'color': Color(0xFFDB2777),
    },
    {
      'id': 'gratitude',
      'emoji': '🙏',
      'si': 'කෘතඥතාව (Gratitude)',
      'en': 'Gratitude',
      'color': Color(0xFF7C3AED),
    },
  ];

  static const List<_MoodScenario> _scenarios = [
    _MoodScenario(
      emoji: '👧💐',
      sceneSi: 'මුණුපුරෙකු සිනාසෙමින් දුවගෙන ඇවිත් ඔබට ලස්සන මල් පොකුරක් දී වැළඳගනී.',
      sceneEn: 'A grandchild runs over with a bright smile, hands you fresh flowers, and gives you a warm hug.',
      correctMoodId: 'love',
      warmNoteSi: 'ආදරණීය පවුලේ සෙනෙහස හදවත උණුසුම් කරයි! 💖',
      warmNoteEn: 'Family affection fills the heart with warmth! 💖',
    ),
    _MoodScenario(
      emoji: '🌅🐦',
      sceneSi: 'උදෑසන සිසිල් සුළඟ මැද කුරුල්ලන් ගී ගයන මල් උයනක නිස්කලංකව වාඩි වී සිටීම.',
      sceneEn: 'Sitting quietly in a blooming morning garden listening to gentle birdsong and a cool breeze.',
      correctMoodId: 'peace',
      warmNoteSi: 'ස්වභාවධර්මයේ නිහඬතාවය සිතට සැබෑ සැනසුම ගෙනදෙයි! 🌿',
      warmNoteEn: 'Nature’s quiet beauty brings deep inner peace! 🌿',
    ),
    _MoodScenario(
      emoji: '☕🍰',
      sceneSi: 'කෙනෙකු ඔබ වෙනුවෙන් ආදරයෙන් උණු තේ කෝප්පයක් සාදා ගෙනැවිත් පිළිගැන්වීම.',
      sceneEn: 'Someone thoughtfully prepares a warm cup of tea and serves it to you with kindness.',
      correctMoodId: 'gratitude',
      warmNoteSi: 'කුඩා උදව්වකටත් ස්තූතිවන්ත වීම සිත ප්‍රබෝධමත් කරයි! 🙏',
      warmNoteEn: 'Appreciating small kindnesses multiplies happiness! 🙏',
    ),
    _MoodScenario(
      emoji: '🎶💃',
      sceneSi: 'ඔබේ තරුණ කාලයේ ප්‍රියතම ගීතයක් ඇසී සියලු මිතුරන් සමඟ සිනාසෙමින් අත්පුඩි ගැසීම.',
      sceneEn: 'Hearing your favorite classic song and clapping along with smiling friends.',
      correctMoodId: 'joy',
      warmNoteSi: 'සංගීතය හා සිනහව හදවතට නව ජවයක් ලබා දෙයි! 🎵',
      warmNoteEn: 'Music and shared laughter spark pure joy! 🎵',
    ),
    _MoodScenario(
      emoji: '📞💛',
      sceneSi: 'බොහෝ කලකට පසු පැරණි හොඳම මිතුරෙකු කතා කර ඔබේ සුවදුක් විමසීම.',
      sceneEn: 'An old cherished friend calls out of the blue to ask how you are doing and share warm stories.',
      correctMoodId: 'love',
      warmNoteSi: 'සැබෑ මිතුදම් කාලයත් සමඟ තවත් මිහිරි වේ! 💛',
      warmNoteEn: 'True friendships grow sweeter through the years! 💛',
    ),
    _MoodScenario(
      emoji: '🪷🕯️',
      sceneSi: 'සවස මල් පහන් පූජා කර සියලු සත්ත්වයින්ට මෙත් වඩා සිත නිදහස් කරගැනීම.',
      sceneEn: 'Lighting an evening lamp with flowers and wishing peace and kindness to everyone.',
      correctMoodId: 'peace',
      warmNoteSi: 'මෛත්‍රී සිතුවිලි මනස සන්සුන් හා සුන්දර කරයි! 🪷',
      warmNoteEn: 'Loving-kindness fills the heart with serene calm! 🪷',
    ),
  ];

  void _restart() {
    setState(() {
      _roundIndex = 0;
      _marks = 0;
      _streak = 0;
      _firstTryCorrect = 0;
      _hadWrongTryThisRound = false;
      _roundSolved = false;
      _isFinished = false;
      _feedbackText = null;
      _feedbackPositive = true;
    });
  }

  void _selectMood(String moodId) {
    if (_roundSolved || _isFinished) return;
    final current = _scenarios[_roundIndex];
    final isSi = widget.isSinhala;

    if (moodId == current.correctMoodId) {
      final base = _hadWrongTryThisRound ? 15 : 25;
      final streakBonus = _streak >= 2 ? 10 : 0;
      final gained = base + streakBonus;
      setState(() {
        _roundSolved = true;
        _marks += gained;
        if (!_hadWrongTryThisRound) {
          _firstTryCorrect += 1;
          _streak += 1;
        } else {
          _streak = 1;
        }
        _feedbackPositive = true;
        _feedbackText = isSi
            ? 'හරිම නිවැරදියි! +$gained ලකුණු — ${current.warmNoteSi}'
            : 'Spot on! +$gained marks — ${current.warmNoteEn}';
      });
    } else {
      setState(() {
        _hadWrongTryThisRound = true;
        _streak = 0;
        _feedbackPositive = false;
        _feedbackText = isSi
            ? 'හොඳ උත්සාහයක්! මේ අවස්ථාවට වඩාත්ම ගැළපෙන හැඟීම තව වරක් තෝරා බලන්න 😊'
            : 'Nice try! Think about the warm feeling in this moment and try another card 😊';
      });
    }
  }

  void _nextRound() {
    if (_roundIndex + 1 >= _scenarios.length) {
      setState(() => _isFinished = true);
    } else {
      setState(() {
        _roundIndex += 1;
        _hadWrongTryThisRound = false;
        _roundSolved = false;
        _feedbackText = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSi = widget.isSinhala;
    final stars = _firstTryCorrect >= 5 ? 3 : (_firstTryCorrect >= 3 ? 2 : 1);

    if (_isFinished) {
      return _JoyCompletionCelebration(
        isSinhala: isSi,
        gameTitle: isSi
            ? 'සිනහව හා හැඟීම් ගැලපීම (Smile & Mood Match)'
            : 'Smile & Happy Mood Match',
        marks: _marks,
        stars: stars,
        praiseMessage: isSi
            ? 'ඔබ සියලුම සුබවාදී හැඟීම් අවස්ථා ${_scenarios.length} ම ඉතා ලස්සනට හඳුනාගත්තා!'
            : 'You recognized all ${_scenarios.length} heartwarming moments beautifully!',
        primaryColor: const Color(0xFFDB2777),
        onPlayAgain: _restart,
        onCollectAndReturn: () => widget.onComplete(_marks, stars),
      );
    }

    final current = _scenarios[_roundIndex];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: widget.onBack,
              icon: const Icon(LucideIcons.arrowLeft, size: 16),
              label: Text(
                isSi ? 'ක්‍රීඩා පිටුවට' : 'Back to Games',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFBE185D),
                side: const BorderSide(color: Color(0xFFFBCFE8)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Text(
                    isSi ? '⭐ ලකුණු: $_marks' : '⭐ Marks: $_marks',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFB45309),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFCE7F3),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFF9A8D4)),
                  ),
                  child: Text(
                    isSi
                        ? 'අවස්ථාව ${_roundIndex + 1} / ${_scenarios.length}'
                        : 'Card ${_roundIndex + 1} / ${_scenarios.length}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF9D174D),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Progress Bar
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: LinearProgressIndicator(
            value: (_roundIndex + (_roundSolved ? 1 : 0)) / _scenarios.length,
            minHeight: 8,
            backgroundColor: const Color(0xFFFCE7F3),
            valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFDB2777)),
          ),
        ),
        const SizedBox(height: 18),

        // Heartwarming Scenario Card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFFFF1F2), Color(0xFFFDF4FF), Colors.white],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFFFBCFE8), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFDB2777).withValues(alpha: 0.08),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFDB2777).withValues(alpha: 0.1),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Text(
                  current.emoji,
                  style: const TextStyle(fontSize: 42),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isSi ? current.sceneSi : current.sceneEn,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy,
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                isSi
                    ? 'මෙම සුන්දර අවස්ථාවට වඩාත්ම ගැළපෙන හැඟීම තෝරන්න:'
                    : 'Choose the warm emotion that best matches this moment:',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.muted,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // 4 Big Friendly Mood Option Cards
        LayoutBuilder(
          builder: (context, box) {
            final isTwoCol = box.maxWidth >= 520;
            final cardWidth = isTwoCol ? (box.maxWidth - 14) / 2 : box.maxWidth;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: _moodChoices.map((choice) {
                final id = choice['id'] as String;
                final color = choice['color'] as Color;
                final isCorrectChoice = _roundSolved && id == current.correctMoodId;
                return SizedBox(
                  width: cardWidth,
                  child: Material(
                    color: isCorrectChoice
                        ? const Color(0xFFECFDF5)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      onTap: () => _selectMood(id),
                      borderRadius: BorderRadius.circular(18),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 16,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: isCorrectChoice
                                ? const Color(0xFF10B981)
                                : color.withValues(alpha: 0.35),
                            width: isCorrectChoice ? 2.2 : 1.4,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: color.withValues(alpha: 0.08),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Center(
                                child: Text(
                                  choice['emoji'] as String,
                                  style: const TextStyle(fontSize: 26),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                isSi
                                    ? choice['si'] as String
                                    : choice['en'] as String,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: isCorrectChoice
                                      ? const Color(0xFF065F46)
                                      : AppColors.navy,
                                ),
                              ),
                            ),
                            if (isCorrectChoice)
                              const Icon(
                                Icons.check_circle_rounded,
                                color: Color(0xFF059669),
                                size: 24,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),

        if (_feedbackText != null) ...[
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _feedbackPositive
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _feedbackPositive
                    ? const Color(0xFF6EE7B7)
                    : const Color(0xFFFDE68A),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  _feedbackPositive
                      ? Icons.celebration_rounded
                      : Icons.lightbulb_outline_rounded,
                  color: _feedbackPositive
                      ? const Color(0xFF059669)
                      : const Color(0xFFD97706),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _feedbackText!,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: _feedbackPositive
                          ? const Color(0xFF065F46)
                          : const Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        if (_roundSolved) ...[
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton.icon(
              onPressed: _nextRound,
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: Text(
                _roundIndex + 1 >= _scenarios.length
                    ? (isSi ? 'අවසන් ලකුණු බලන්න 🏆' : 'See Final Marks 🏆')
                    : (isSi ? 'ඊළඟ අවස්ථාව →' : 'Next Moment →'),
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDB2777),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ============================================================================
// NEW GAME 3: GOLDEN LANTERN FESTIVAL HARMONY (පහන් ආලෝක රිද්මය)
// ============================================================================
class GoldenLanternHarmonyGame extends StatefulWidget {
  final String elderName;
  final bool isSinhala;
  final VoidCallback onBack;
  final void Function(int marks, int stars) onComplete;

  const GoldenLanternHarmonyGame({
    super.key,
    required this.elderName,
    required this.isSinhala,
    required this.onBack,
    required this.onComplete,
  });

  @override
  State<GoldenLanternHarmonyGame> createState() =>
      _GoldenLanternHarmonyGameState();
}

class _GoldenLanternHarmonyGameState extends State<GoldenLanternHarmonyGame> {
  static const int _maxLevel = 5;
  final math.Random _rng = math.Random();

  int _level = 1;
  int _marks = 0;
  List<int> _sequence = [];
  int _inputStep = 0;
  int? _litLanternIndex;
  bool _isShowingSequence = false;
  bool _isFinished = false;
  String? _statusMessage;

  static const List<Map<String, dynamic>> _lanterns = [
    {
      'emoji': '🪷',
      'si': 'නෙළුම්',
      'en': 'Lotus',
      'color': Color(0xFFEC4899),
    },
    {
      'emoji': '🏮',
      'si': 'පහන',
      'en': 'Lantern',
      'color': Color(0xFFF59E0B),
    },
    {
      'emoji': '🦚',
      'si': 'මොනර',
      'en': 'Peacock',
      'color': Color(0xFF0D9488),
    },
    {
      'emoji': '🌟',
      'si': 'තරුව',
      'en': 'Star',
      'color': Color(0xFF3B82F6),
    },
    {
      'emoji': '🪻',
      'si': 'මල් පොකුර',
      'en': 'Lavender',
      'color': Color(0xFF8B5CF6),
    },
    {
      'emoji': '🍃',
      'si': 'බෝපත්',
      'en': 'Leaf',
      'color': Color(0xFF10B981),
    },
  ];

  @override
  void initState() {
    super.initState();
    _prepareLevel(1);
  }

  void _restart() {
    setState(() {
      _level = 1;
      _marks = 0;
      _isFinished = false;
    });
    _prepareLevel(1);
  }

  Future<void> _prepareLevel(int level) async {
    final len = level + 1; // Level 1 => 2 lanterns, Level 5 => 6 lanterns
    final seq = List<int>.generate(len, (_) => _rng.nextInt(_lanterns.length));
    setState(() {
      _level = level;
      _sequence = seq;
      _inputStep = 0;
      _statusMessage = widget.isSinhala
          ? 'පහන් දැල්වෙන පිළිවෙළ සන්සුන්ව බලා සිටින්න...'
          : 'Watch the glowing lanterns light up gently...';
    });
    await _playSequence();
  }

  Future<void> _playSequence() async {
    if (_isShowingSequence || !mounted) return;
    setState(() {
      _isShowingSequence = true;
      _litLanternIndex = null;
    });
    await Future.delayed(const Duration(milliseconds: 450));
    for (final idx in _sequence) {
      if (!mounted) return;
      setState(() => _litLanternIndex = idx);
      await Future.delayed(const Duration(milliseconds: 680));
      if (!mounted) return;
      setState(() => _litLanternIndex = null);
      await Future.delayed(const Duration(milliseconds: 260));
    }
    if (!mounted) return;
    setState(() {
      _isShowingSequence = false;
      _statusMessage = widget.isSinhala
          ? 'දැන් ඒ පිළිවෙළටම පහන් මත ඔබන්න! (${_sequence.length}ක්)'
          : 'Now tap the lanterns in the same peaceful order! (${_sequence.length})';
    });
  }

  Future<void> _tapLantern(int idx) async {
    if (_isShowingSequence || _isFinished) return;
    setState(() => _litLanternIndex = idx);
    Future.delayed(const Duration(milliseconds: 280), () {
      if (mounted && !_isShowingSequence && _litLanternIndex == idx) {
        setState(() => _litLanternIndex = null);
      }
    });

    if (idx == _sequence[_inputStep]) {
      final nextStep = _inputStep + 1;
      if (nextStep >= _sequence.length) {
        final levelBonus = 25 + (_level * 15);
        setState(() {
          _marks += levelBonus;
          _inputStep = nextStep;
          _statusMessage = widget.isSinhala
              ? 'විශිෂ්ටයි! මට්ටම $_level සම්පූර්ණයි • +$levelBonus ලකුණු ✨'
              : 'Lovely! Level $_level complete • +$levelBonus marks ✨';
        });
        await Future.delayed(const Duration(milliseconds: 900));
        if (!mounted) return;
        if (_level >= _maxLevel) {
          setState(() => _isFinished = true);
        } else {
          _prepareLevel(_level + 1);
        }
      } else {
        setState(() {
          _inputStep = nextStep;
          _marks += 5;
        });
      }
    } else {
      setState(() {
        _inputStep = 0;
        _statusMessage = widget.isSinhala
            ? 'කමක් නැහැ! අපි නැවත පිළිවෙළ බලමු 😊'
            : 'No worries at all! Let us watch the glowing order again 😊';
      });
      await Future.delayed(const Duration(milliseconds: 700));
      if (mounted) _playSequence();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSi = widget.isSinhala;
    final stars = _marks >= 200 ? 3 : (_marks >= 100 ? 2 : 1);

    if (_isFinished) {
      return _JoyCompletionCelebration(
        isSinhala: isSi,
        gameTitle: isSi
            ? 'පහන් ආලෝක රිද්මය (Golden Lantern Harmony)'
            : 'Golden Lantern Festival Harmony',
        marks: _marks,
        stars: stars,
        praiseMessage: isSi
            ? 'ඔබ සියලුම පහන් ආලෝක මට්ටම් $_maxLevel ම ඉතා සන්සුන්ව සහ නිවැරදිව දැල්වුවා! 🏮✨'
            : 'You lit up all $_maxLevel glowing lantern levels with calm focus! 🏮✨',
        primaryColor: const Color(0xFFD97706),
        onPlayAgain: _restart,
        onCollectAndReturn: () => widget.onComplete(_marks, stars),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: widget.onBack,
              icon: const Icon(LucideIcons.arrowLeft, size: 16),
              label: Text(
                isSi ? 'ක්‍රීඩා පිටුවට' : 'Back to Games',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFB45309),
                side: const BorderSide(color: Color(0xFFFDE68A)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFCD34D)),
                  ),
                  child: Text(
                    isSi ? '⭐ ලකුණු: $_marks' : '⭐ Marks: $_marks',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFB45309),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDE9FE),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFDDD6FE)),
                  ),
                  child: Text(
                    isSi
                        ? 'මට්ටම $_level / $_maxLevel'
                        : 'Level $_level / $_maxLevel',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF5B21B6),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Evening Festival Courtyard Board
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF1E1B4B), Color(0xFF312E81), Color(0xFF4C1D95)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: const Color(0xFFFBBF24).withValues(alpha: 0.45),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF312E81).withValues(alpha: 0.25),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.22),
                  ),
                ),
                child: Text(
                  _statusMessage ?? '',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 20),

              // 6 Glowing Lanterns Grid
              LayoutBuilder(
                builder: (context, box) {
                  final cols = box.maxWidth >= 540 ? 3 : 2;
                  final tileW = (box.maxWidth - (cols - 1) * 14) / cols;
                  return Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: List.generate(_lanterns.length, (i) {
                      final item = _lanterns[i];
                      final color = item['color'] as Color;
                      final isLit = _litLanternIndex == i;
                      return SizedBox(
                        width: tileW,
                        child: GestureDetector(
                          onTap: () => _tapLantern(i),
                          child: MouseRegion(
                            cursor: _isShowingSequence
                                ? SystemMouseCursors.basic
                                : SystemMouseCursors.click,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              padding: const EdgeInsets.symmetric(
                                vertical: 18,
                                horizontal: 10,
                              ),
                              decoration: BoxDecoration(
                                color: isLit
                                    ? color
                                    : Colors.white.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: isLit
                                      ? const Color(0xFFFEF08A)
                                      : color.withValues(alpha: 0.55),
                                  width: isLit ? 2.5 : 1.4,
                                ),
                                boxShadow: isLit
                                    ? [
                                        BoxShadow(
                                          color: color.withValues(alpha: 0.75),
                                          blurRadius: 24,
                                          spreadRadius: 2,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: Column(
                                children: [
                                  AnimatedScale(
                                    scale: isLit ? 1.24 : 1.0,
                                    duration: const Duration(milliseconds: 200),
                                    child: Text(
                                      item['emoji'] as String,
                                      style: const TextStyle(fontSize: 36),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    isSi
                                        ? item['si'] as String
                                        : item['en'] as String,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  );
                },
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isShowingSequence ? null : _playSequence,
                    icon: const Icon(Icons.replay_rounded, size: 17),
                    label: Text(
                      isSi ? 'පිළිවෙළ නැවත පෙන්වන්න' : 'Replay Glowing Order',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.45),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  if (_marks > 0)
                    ElevatedButton.icon(
                      onPressed: () => setState(() => _isFinished = true),
                      icon: const Icon(Icons.emoji_events_rounded, size: 17),
                      label: Text(
                        isSi ? 'ලකුණු ගෙන අවසන් කරන්න' : 'Collect Marks',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF59E0B),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
