import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/localization/sinhala_name_transliterator.dart';
import '../../../core/services/tts_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/carevora_avatar.dart';
import '../../assessment/application/emotional_assessment_service.dart';
import '../../assessment/application/social_audit_service.dart';
import '../../auth/application/auth_controller.dart';

enum DayPeriod { morning, afternoon, evening, night }

enum DailyAssessmentSlot { morning, afternoon, night }

DailyAssessmentSlot _getCurrentAssessmentSlot(DateTime dt) {
  final hour = dt.hour;
  if (hour < 12) return DailyAssessmentSlot.morning;
  if (hour < 17) return DailyAssessmentSlot.afternoon;
  return DailyAssessmentSlot.night;
}

class ElderInteractiveHomePage extends ConsumerStatefulWidget {
  const ElderInteractiveHomePage({super.key});

  @override
  ConsumerState<ElderInteractiveHomePage> createState() =>
      _ElderInteractiveHomePageState();
}

class _ElderInteractiveHomePageState
    extends ConsumerState<ElderInteractiveHomePage>
    with TickerProviderStateMixin {
  late final AnimationController _ambientController;
  late final AnimationController _pulseController;
  Timer? _clockTimer;
  DateTime _now = DateTime.now();

  // Routine & hydration check state (persisted per day in SharedPreferences)
  bool _routineMealDone = false;
  bool _routineRestDone = false;
  int _waterGlassesCount = 0;
  bool _hasSpokenInitialGreeting = false;
  bool _isSpeakingVoice = false;

  // 3-Sessions Per Day Tracking State
  bool _emotionalMorningDone = false;
  bool _emotionalAfternoonDone = false;
  bool _emotionalNightDone = false;
  bool _memoryMorningDone = false;
  bool _memoryAfternoonDone = false;
  bool _memoryNightDone = false;

  // Interactive Slot Selection State
  DailyAssessmentSlot? _selectedEmotionalSlot;
  DailyAssessmentSlot? _selectedMemorySlot;

  // Track last synced resident/token so cold auth restore triggers a backend sync
  int? _lastSyncedResidentId;
  String? _lastSyncedToken;

  // Leisure quick-filter selection
  int _affirmationIndex = 0;

  static const int _waterGoal = 6;

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..repeat();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..repeat(reverse: true);

    _affirmationIndex = _now.day % 3;
    ElderActivityTelemetryService.telemetryVersion.addListener(
      _onTelemetryUpdated,
    );
    _loadDailySessionStatus(syncBackend: true);

    final isTestEnv =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (!isTestEnv) {
      _clockTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        if (mounted) {
          setState(() => _now = DateTime.now());
          _loadDailySessionStatus();
        }
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_hasSpokenInitialGreeting) {
          _hasSpokenInitialGreeting = true;
          final authState = ref.read(authProvider).state;
          final isSinhala = ref.read(languageProvider).isSinhala;
          final displayName = _resolveDisplayName(authState, isSinhala);
          final period = _getCurrentDayPeriod(_now);
          _speakInitialGreeting(displayName, period, isSinhala);
        }
      });
    }
  }

  @override
  void dispose() {
    ElderActivityTelemetryService.telemetryVersion.removeListener(
      _onTelemetryUpdated,
    );
    _clockTimer?.cancel();
    _ambientController.dispose();
    _pulseController.dispose();
    TtsService.instance.stop();
    super.dispose();
  }

  DayPeriod _getCurrentDayPeriod(DateTime dt) {
    final hour = dt.hour;
    if (hour < 12) return DayPeriod.morning;
    if (hour < 16) return DayPeriod.afternoon;
    if (hour < 19) return DayPeriod.evening;
    return DayPeriod.night;
  }

  static String _toSinhalaResidentName(String name) {
    if (name.isEmpty) return 'නේවාසික සාමාජිකයා';
    final trimmed = name.trim();
    if (RegExp(r'[\u0D80-\u0DFF]').hasMatch(trimmed)) {
      return trimmed;
    }

    final lower = trimmed.toLowerCase();
    if (lower == 'kumara' || lower == 'mr. kumara' || lower == 'mr kumara') {
      return 'කුමාර මහත්මයා';
    }
    if (lower == 'malini' ||
        lower == 'malini bandara' ||
        lower == 'mrs. malini bandara') {
      return 'මාලිනී බණ්ඩාර';
    }
    if (lower == 'arthur' ||
        lower == 'arthur pendleton' ||
        lower == 'mr. arthur pendleton') {
      return 'ආතර් පෙන්ඩ්ල්ටන්';
    }
    if (lower == 'sarah' ||
        lower == 'sarah jenkins' ||
        lower == 'mrs. sarah jenkins') {
      return 'සාරා ජෙන්කින්ස්';
    }
    if (lower == 'margaret' ||
        lower == 'margaret chen' ||
        lower == 'mrs. margaret chen') {
      return 'මාග්‍රට් චෙන්';
    }
    if (lower == 'seetha' ||
        lower == 'seetha wickramasinghe' ||
        lower == 'mrs. seetha wickramasinghe') {
      return 'සීතා වික්‍රමසිංහ';
    }
    if (lower == 'kamal' ||
        lower == 'kamal perera' ||
        lower == 'mr. kamal perera') {
      return 'කමල් පෙරේරා';
    }
    if (lower == 'sunil' ||
        lower == 'sunil silva' ||
        lower == 'mr. sunil silva') {
      return 'සුනිල් සිල්වා';
    }
    if (lower == 'nimal' || lower == 'nimal perera') return 'නිමල්';
    if (lower == 'resident' || lower == 'senior resident') {
      return 'නේවාසික සාමාජිකයා';
    }

    try {
      final trans = SinhalaNameTransliterator.toSinhala(trimmed);
      if (trans.isNotEmpty) return trans;
    } catch (_) {}

    return trimmed;
  }

  String _resolveDisplayName(AuthState authState, bool isSinhala) {
    String rawName = '';
    if (authState.userName != null && authState.userName!.trim().isNotEmpty) {
      rawName = authState.userName!.trim();
    } else if (authState.email != null && authState.email!.isNotEmpty) {
      final handle = authState.email!.split('@').first.replaceAll('.', ' ');
      rawName = handle.isNotEmpty
          ? handle[0].toUpperCase() + handle.substring(1)
          : 'Kumara';
    } else {
      rawName = isSinhala ? 'කුමාර' : 'Kumara';
    }
    return isSinhala ? _toSinhalaResidentName(rawName) : rawName;
  }

  String _formatElderHonorific(String name, bool isSinhala) {
    return name
        .replaceAll(RegExp(r'\s*(මහත්මිය|මහත්මයා|මහතා)\s*'), ' ')
        .trim();
  }

  void _speakInitialGreeting(
    String displayName,
    DayPeriod period,
    bool isSinhala,
  ) {
    final String greeting;
    if (isSinhala) {
      switch (period) {
        case DayPeriod.morning:
          greeting =
              'සුබ උදෑසනක්! ඔබගේ සුවබර දිනය අදත් හොඳින් ගතවෙනවාද? ඔබ ගැන අදත් හොඳින් සලකමු!';
          break;
        case DayPeriod.afternoon:
          greeting =
              'සුබ දහවලක්! ඔබගේ සුවබර දිනය අදත් හොඳින් ගතවෙනවාද? ඔබ ගැන අදත් හොඳින් සලකමු!';
          break;
        case DayPeriod.evening:
          greeting =
              'සුබ සන්ධ්‍යාවක්! ඔබගේ සුවබර දිනය අදත් හොඳින් ගතවෙනවාද? ඔබ ගැන අදත් හොඳින් සලකමු!';
          break;
        case DayPeriod.night:
          greeting =
              'සුබ රාත්‍රියක්! ඔබගේ සුවබර දිනය අදත් හොඳින් ගතවෙනවාද? ඔබ ගැන අදත් හොඳින් සලකමු!';
          break;
      }
    } else {
      switch (period) {
        case DayPeriod.morning:
          greeting = 'Good morning, $displayName! Wishing you a peaceful day.';
          break;
        case DayPeriod.afternoon:
          greeting = 'Good afternoon, $displayName! Hope your day is going well.';
          break;
        case DayPeriod.evening:
          greeting = 'Good evening, $displayName! Take time to unwind calmly.';
          break;
        case DayPeriod.night:
          greeting = 'Good night, $displayName! Wishing you restful peace.';
          break;
      }
    }
    TtsService.instance.speak(greeting, isSinhala: isSinhala);
  }

  Future<void> _speak(String text, {bool? isSinhala}) async {
    final si = isSinhala ?? ref.read(languageProvider).isSinhala;
    if (mounted) setState(() => _isSpeakingVoice = true);
    await TtsService.instance.speak(text, isSinhala: si);
    if (mounted) setState(() => _isSpeakingVoice = false);
  }

  String _todayKey() {
    return "${_now.year.toString().padLeft(4, '0')}-${_now.month.toString().padLeft(2, '0')}-${_now.day.toString().padLeft(2, '0')}";
  }

  void _onTelemetryUpdated() {
    if (mounted) {
      _loadDailySessionStatus(syncBackend: false, reloadStorage: false);
    }
  }

  Future<void> _loadDailySessionStatus({
    bool syncBackend = false,
    bool reloadStorage = true,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (reloadStorage) {
        await ElderActivityTelemetryService.loadFromStorage();
      }
      if (!mounted) return;

      final authState = ref.read(authProvider).state;
      final key = _todayKey();
      final int? residentId = authState.residentId;
      final String? scopedPrefix = (residentId != null && residentId > 0)
          ? 'carevora_${key}_r${residentId}_'
          : null;
      final int? legacyOwnerRid = prefs.getInt('carevora_${key}_owner_rid');
      final bool allowLegacyFallback = scopedPrefix == null ||
          legacyOwnerRid == null ||
          legacyOwnerRid == residentId;

      bool readBoolFlag(String suffix) {
        if (scopedPrefix != null) {
          final scopedVal = prefs.getBool('$scopedPrefix$suffix');
          if (scopedVal != null) return scopedVal;
        }
        if (allowLegacyFallback) {
          return prefs.getBool('carevora_${key}_$suffix') ?? false;
        }
        return false;
      }

      int readIntValue(String suffix) {
        if (scopedPrefix != null) {
          final scopedVal = prefs.getInt('$scopedPrefix$suffix');
          if (scopedVal != null) return scopedVal;
        }
        if (allowLegacyFallback) {
          return prefs.getInt('carevora_${key}_$suffix') ?? 0;
        }
        return 0;
      }

      bool emMorning = readBoolFlag('emotional_morning');
      bool emAfternoon = readBoolFlag('emotional_afternoon');
      bool emNight = readBoolFlag('emotional_night');
      bool memMorning = readBoolFlag('memory_morning');
      bool memAfternoon = readBoolFlag('memory_afternoon');
      bool memNight = readBoolFlag('memory_night');
      bool mealDone = readBoolFlag('routine_meal');
      bool restDone = readBoolFlag('routine_rest');
      final int waterCount = readIntValue('water_glasses');

      void applyReport(ElderDailyActivityReport report) {
        void applyPeriod(
          String period,
          void Function() markEmotional,
          void Function() markMemory,
        ) {
          for (final item in report.activitiesForPeriod(period)) {
            if (!item.completed) continue;
            if (item.activityType == 'emotional') {
              markEmotional();
            } else if (item.activityType == 'cognitive' ||
                item.activityType == 'memory' ||
                item.activityType == 'games') {
              markMemory();
            } else if (item.activityType == 'meal') {
              mealDone = true;
            } else if (item.activityType == 'rest') {
              restDone = true;
            }
          }
        }

        applyPeriod('morning', () => emMorning = true, () => memMorning = true);
        applyPeriod(
          'afternoon',
          () => emAfternoon = true,
          () => memAfternoon = true,
        );
        applyPeriod('night', () => emNight = true, () => memNight = true);
      }

      applyReport(
        ElderActivityTelemetryService.getReportForResidentSync(
          residentId: residentId,
          residentName: authState.userName,
          date: _now,
        ),
      );

      if (residentId != null && residentId > 0) {
        for (final local in EmotionalAssessmentService.getLocalAssessments(residentId)) {
          final tsRaw = (local['timestamp'] ?? local['createdAt'])?.toString();
          final dt = tsRaw != null ? DateTime.tryParse(tsRaw)?.toLocal() : null;
          if (dt != null && ElderActivityTelemetryService.dateKeyFor(dt) == key) {
            final slot = _getCurrentAssessmentSlot(dt);
            if (slot == DailyAssessmentSlot.morning) emMorning = true;
            if (slot == DailyAssessmentSlot.afternoon) emAfternoon = true;
            if (slot == DailyAssessmentSlot.night) emNight = true;
          }
        }
      }

      if (!mounted) return;
      setState(() {
        _emotionalMorningDone = emMorning;
        _emotionalAfternoonDone = emAfternoon;
        _emotionalNightDone = emNight;
        _memoryMorningDone = memMorning;
        _memoryAfternoonDone = memAfternoon;
        _memoryNightDone = memNight;
        _routineMealDone = mealDone;
        _routineRestDone = restDone;
        _waterGlassesCount = waterCount;
      });

      final isTestEnv =
          WidgetsBinding.instance.runtimeType.toString().contains('Test');
      if (syncBackend &&
          !isTestEnv &&
          residentId != null &&
          residentId > 0 &&
          authState.token != null &&
          authState.token!.isNotEmpty) {
        _lastSyncedResidentId = residentId;
        _lastSyncedToken = authState.token;
        await ElderActivityTelemetryService.syncResidentActivitiesFromBackend(
          residentId: residentId,
          residentName: authState.userName,
          token: authState.token,
          date: _now,
        );
        if (!mounted) return;
        applyReport(
          ElderActivityTelemetryService.getReportForResidentSync(
            residentId: residentId,
            residentName: authState.userName,
            date: _now,
          ),
        );
        setState(() {
          _emotionalMorningDone = emMorning;
          _emotionalAfternoonDone = emAfternoon;
          _emotionalNightDone = emNight;
          _memoryMorningDone = memMorning;
          _memoryAfternoonDone = memAfternoon;
          _memoryNightDone = memNight;
          _routineMealDone = mealDone;
          _routineRestDone = restDone;
        });
      }
    } catch (_) {}
  }

  Future<void> _saveRoutinePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _todayKey();
      final int? residentId = ref.read(authProvider).state.residentId;
      if (residentId != null && residentId > 0) {
        final scopedPrefix = 'carevora_${key}_r${residentId}_';
        await prefs.setInt('carevora_${key}_owner_rid', residentId);
        await prefs.setBool('${scopedPrefix}routine_meal', _routineMealDone);
        await prefs.setBool('${scopedPrefix}routine_rest', _routineRestDone);
        await prefs.setInt('${scopedPrefix}water_glasses', _waterGlassesCount);
      }
      await prefs.setBool('carevora_${key}_routine_meal', _routineMealDone);
      await prefs.setBool('carevora_${key}_routine_rest', _routineRestDone);
      await prefs.setInt('carevora_${key}_water_glasses', _waterGlassesCount);
    } catch (_) {}
  }

  Future<void> _markSessionCompleted(
    String activity,
    DailyAssessmentSlot slot,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _todayKey();
      final int? residentId = ref.read(authProvider).state.residentId;
      if (residentId != null && residentId > 0) {
        await prefs.setInt('carevora_${key}_owner_rid', residentId);
        await prefs.setBool(
          'carevora_${key}_r${residentId}_${activity}_${slot.name}',
          true,
        );
      }
      await prefs.setBool('carevora_${key}_${activity}_${slot.name}', true);
      await _loadDailySessionStatus();
    } catch (_) {}
  }

  bool _isSlotDone(String activity, DailyAssessmentSlot slot) {
    if (activity == 'emotional') {
      switch (slot) {
        case DailyAssessmentSlot.morning:
          return _emotionalMorningDone;
        case DailyAssessmentSlot.afternoon:
          return _emotionalAfternoonDone;
        case DailyAssessmentSlot.night:
          return _emotionalNightDone;
      }
    }
    switch (slot) {
      case DailyAssessmentSlot.morning:
        return _memoryMorningDone;
      case DailyAssessmentSlot.afternoon:
        return _memoryAfternoonDone;
      case DailyAssessmentSlot.night:
        return _memoryNightDone;
    }
  }

  String _slotLabel(DailyAssessmentSlot slot, bool isSinhala) {
    if (isSinhala) {
      switch (slot) {
        case DailyAssessmentSlot.morning:
          return 'උදෑසන';
        case DailyAssessmentSlot.afternoon:
          return 'දවල්';
        case DailyAssessmentSlot.night:
          return 'රාත්‍රී';
      }
    }
    switch (slot) {
      case DailyAssessmentSlot.morning:
        return 'Morning';
      case DailyAssessmentSlot.afternoon:
        return 'Afternoon';
      case DailyAssessmentSlot.night:
        return 'Evening';
    }
  }

  String _nextSlotInfo(DailyAssessmentSlot slot, bool isSinhala) {
    if (isSinhala) {
      switch (slot) {
        case DailyAssessmentSlot.morning:
          return 'දහවල් 12:00 ට';
        case DailyAssessmentSlot.afternoon:
          return 'සවස 05:00 ට';
        case DailyAssessmentSlot.night:
          return 'හෙට උදෑසන';
      }
    }
    switch (slot) {
      case DailyAssessmentSlot.morning:
        return '12:00 PM';
      case DailyAssessmentSlot.afternoon:
        return '5:00 PM';
      case DailyAssessmentSlot.night:
        return 'Tomorrow morning';
    }
  }

  int get _todayCompletedCount {
    int count = 0;
    if (_routineMealDone) count++;
    if (_routineRestDone) count++;
    if (_waterGlassesCount >= 3) count++;
    if (_emotionalMorningDone ||
        _emotionalAfternoonDone ||
        _emotionalNightDone) {
      count++;
    }
    if (_memoryMorningDone || _memoryAfternoonDone || _memoryNightDone) {
      count++;
    }
    return count;
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider).state;
    if (authState.isAuthenticated &&
        authState.residentId != null &&
        authState.residentId! > 0 &&
        (authState.residentId != _lastSyncedResidentId ||
            authState.token != _lastSyncedToken)) {
      _lastSyncedResidentId = authState.residentId;
      _lastSyncedToken = authState.token;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _loadDailySessionStatus(syncBackend: true);
        }
      });
    }
    final isSinhala = ref.watch(languageProvider).isSinhala;
    final displayName = _resolveDisplayName(authState, isSinhala);
    final period = _getCurrentDayPeriod(_now);
    final currentSlot = _getCurrentAssessmentSlot(_now);

    return Scaffold(
      backgroundColor: AppColors.page,
      body: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _ambientController,
                builder: (context, _) => CustomPaint(
                  painter: _ModernCareAuraPainter(t: _ambientController.value),
                ),
              ),
            ),
          ),
          SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Hero Wellness Portal + Daily Care Pulse Ring
                    _buildHeroPortal(
                      displayName: displayName,
                      period: period,
                      avatarUrl: authState.avatarUrl,
                      isSinhala: isSinhala,
                    ),
                    const SizedBox(height: 18),

                    // 2. Daily Self-Care Pulse (Meal, Rest & Interactive Hydration)
                    _buildDailyCheckinStrip(period, isSinhala),
                    const SizedBox(height: 24),

                    // 3. Today's Guided Care Journey (Emotional + Memory Bento Cards)
                    _buildGuidedCareJourney(context, currentSlot, isSinhala),
                    const SizedBox(height: 24),

                    // 5. Mindful Leisure Studio (Books, Creative Arts, Calm Music)
                    _buildLeisureStudioSection(context, isSinhala),
                    const SizedBox(height: 20),

                    // 6. Calm Daily Affirmation & Breathing Prompt
                    _buildDailyAffirmationBanner(isSinhala),
                    const SizedBox(height: 14),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 1. HERO WELLNESS PORTAL
  // =========================================================================
  Widget _buildHeroPortal({
    required String displayName,
    required DayPeriod period,
    required String? avatarUrl,
    required bool isSinhala,
  }) {
    final honorific = _formatElderHonorific(displayName, isSinhala);

    final String greetingTitle;
    final String badgeText;
    final String subtitle;
    final IconData periodIcon;
    final List<Color> gradientColors;

    switch (period) {
      case DayPeriod.morning:
        greetingTitle = isSinhala
            ? 'සුබ උදෑසනක්, $honorific!'
            : 'Good Morning, $honorific!';
        badgeText = isSinhala ? 'උදෑසන සුවතා මධ්‍යස්ථානය' : 'MORNING CARE HUB';
        subtitle = isSinhala
            ? 'අදත් ප්‍රබෝධයෙන් ඔබගේ දවසේ ක්‍රියාකාරකම් සතුටින් ආරම්භ කරමු.'
            : 'Start your morning calmly with today\'s guided wellness activities.';
        periodIcon = LucideIcons.sunrise;
        gradientColors = const [
          Color(0xFF2E1065),
          Color(0xFF5B21B6),
          Color(0xFF7C3AED),
          Color(0xFF0F766E),
        ];
        break;
      case DayPeriod.afternoon:
        greetingTitle = isSinhala
            ? 'සුබ දහවලක්, $honorific!'
            : 'Good Afternoon, $honorific!';
        badgeText = isSinhala ? 'දහවල් සුවතා මධ්‍යස්ථානය' : 'AFTERNOON CARE HUB';
        subtitle = isSinhala
            ? 'සන්සුන් මනසකින් හා ප්‍රබෝධයෙන් දවසේ ඉතිරි කාලය ගත කරමු.'
            : 'Keep your mind fresh with gentle afternoon games and hydration.';
        periodIcon = LucideIcons.sun;
        gradientColors = const [
          Color(0xFF311068),
          Color(0xFF6D28D9),
          Color(0xFF4F46E5),
          Color(0xFF0D9488),
        ];
        break;
      case DayPeriod.evening:
        greetingTitle = isSinhala
            ? 'සුබ සන්ධ්‍යාවක්, $honorific!'
            : 'Good Evening, $honorific!';
        badgeText = isSinhala ? 'සන්ධ්‍යා සුවතා මධ්‍යස්ථානය' : 'EVENING CARE HUB';
        subtitle = isSinhala
            ? 'සවස සිසිලස විඳිමින් මනස සැහැල්ලු කරන ක්‍රියාකාරකම් බලමු.'
            : 'Unwind peacefully with gentle music, reading, and evening reflection.';
        periodIcon = LucideIcons.sunset;
        gradientColors = const [
          Color(0xFF1E1B4B),
          Color(0xFF581C87),
          Color(0xFF7E22CE),
          Color(0xFF0F766E),
        ];
        break;
      case DayPeriod.night:
        greetingTitle = isSinhala
            ? 'සුබ රාත්‍රියක්, $honorific!'
            : 'Good Evening, $honorific!';
        badgeText = isSinhala ? 'රාත්‍රී සුවතා මධ්‍යස්ථානය' : 'NIGHT REST HUB';
        subtitle = isSinhala
            ? 'සුවබර නින්දකට පෙර සන්සුන්ව ඔබගේ දවසේ සටහන් සම්පූර්ණ කරමු.'
            : 'Prepare for restful sleep with a calm check-in and gentle reflection.';
        periodIcon = LucideIcons.moonStar;
        gradientColors = const [
          Color(0xFF1E1B4B),
          Color(0xFF3730A3),
          Color(0xFF5B21B6),
          Color(0xFF115E59),
        ];
        break;
    }

    final doneCount = _todayCompletedCount;
    const totalCount = 5;
    final progress = (doneCount / totalCount).clamp(0.0, 1.0);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradientColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: const Color(0xFFC4B5FD).withValues(alpha: 0.48),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4C1D95).withValues(alpha: 0.25),
            blurRadius: 30,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(27),
        child: Stack(
          children: [
            // Soft geometric orbital rings matching Carevora portal pages
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _ambientController,
                  builder: (context, _) => CustomPaint(
                    painter: _HeroOrbitalBackdropPainter(
                      progress: _ambientController.value,
                    ),
                  ),
                ),
              ),
            ),

            LayoutBuilder(
              builder: (context, constraints) {
                final showPulseRing = constraints.maxWidth >= 700;
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 26,
                    vertical: 22,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Elder avatar with luminous pulse halo
                      AnimatedBuilder(
                        animation: _pulseController,
                        builder: (context, child) {
                          final glow = 0.25 + 0.15 * _pulseController.value;
                          return Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.55),
                                width: 2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF5EEAD4)
                                      .withValues(alpha: glow),
                                  blurRadius: 20,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: child,
                          );
                        },
                        child: Container(
                          width: 84,
                          height: 84,
                          padding: const EdgeInsets.all(3),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                          ),
                          child: CarevoraAvatar(
                            avatarUrl: avatarUrl,
                            radius: 39,
                            initials: displayName
                                .trim()
                                .split(RegExp(r'\s+'))
                                .where((p) => p.isNotEmpty)
                                .take(2)
                                .map((p) => p[0])
                                .join(),
                            backgroundColor: const Color(0xFFEDE9FE),
                            foregroundColor: const Color(0xFF5B21B6),
                          ),
                        ),
                      ),
                      const SizedBox(width: 22),

                      // Greeting & Glass Action Chips
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Time Period Glass Tag
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: const Color(0xFF5EEAD4)
                                      .withValues(alpha: 0.50),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    periodIcon,
                                    size: 14,
                                    color: const Color(0xFF5EEAD4),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    badgeText,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),

                            Text(
                              greetingTitle,
                              style: const TextStyle(
                                fontSize: 27,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: -0.3,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              subtitle,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                                color: Colors.white.withValues(alpha: 0.90),
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 14),

                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: [
                                _buildHeroGlassButton(
                                  icon: _isSpeakingVoice
                                      ? LucideIcons.volumeX
                                      : LucideIcons.volume2,
                                  label: isSinhala
                                      ? (_isSpeakingVoice
                                          ? 'කියවමින් පවතී...'
                                          : 'සවන් දෙන්න')
                                      : (_isSpeakingVoice
                                          ? 'Speaking...'
                                          : 'Listen'),
                                  accentColor: const Color(0xFFFDE68A),
                                  onTap: () => _speak(
                                    '$greetingTitle $subtitle',
                                    isSinhala: isSinhala,
                                  ),
                                ),
                                _buildHeroGlassButton(
                                  icon: LucideIcons.utensils,
                                  label: isSinhala
                                      ? 'අද ආහාර සටහන'
                                      : 'Today\'s Meals',
                                  accentColor: const Color(0xFF5EEAD4),
                                  onTap: () =>
                                      context.go('/dashboard/elder-meal'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      if (showPulseRing) ...[
                        const SizedBox(width: 24),
                        _buildHeroWellnessRing(
                          doneCount: doneCount,
                          totalCount: totalCount,
                          progress: progress,
                          isSinhala: isSinhala,
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroGlassButton({
    required IconData icon,
    required String label,
    required Color accentColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: accentColor.withValues(alpha: 0.55)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: accentColor),
              const SizedBox(width: 7),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeroWellnessRing({
    required int doneCount,
    required int totalCount,
    required double progress,
    required bool isSinhala,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 82,
            height: 82,
            child: Stack(
              alignment: Alignment.center,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: progress),
                  duration: const Duration(milliseconds: 650),
                  curve: Curves.easeOutCubic,
                  builder: (context, val, _) {
                    return CustomPaint(
                      size: const Size(82, 82),
                      painter: _RingProgressPainter(progress: val),
                    );
                  },
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$doneCount/$totalCount',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      isSinhala ? 'සම්පූර්ණයි' : 'DONE',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isSinhala ? 'දවසේ සුවතා ප්‍රගතිය' : 'Daily Care Pulse',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 2. DAILY CHECK-IN STRIP (MEAL, REST & INTERACTIVE HYDRATION)
  // =========================================================================
  Widget _buildDailyCheckinStrip(DayPeriod period, bool isSinhala) {
    final String mealTitle;
    final String mealSubtitle;
    final String restTitle;
    final String restSubtitle;

    switch (period) {
      case DayPeriod.morning:
        mealTitle = isSinhala ? 'උදෑසන ආහාරය ගත්තාද?' : 'Had Breakfast?';
        mealSubtitle = isSinhala
            ? 'ආහාර සටහන් කිරීමට ඔබන්න'
            : 'Tap to log morning meal';
        restTitle = isSinhala ? 'උදෑසන විවේකය හොඳින්ද?' : 'Rested Well?';
        restSubtitle =
            isSinhala ? 'සුවපහසු නම් සලකුණු කරන්න' : 'Tap to mark morning rest';
        break;
      case DayPeriod.afternoon:
        mealTitle = isSinhala ? 'දිවා ආහාරය ගත්තාද?' : 'Had Lunch?';
        mealSubtitle = isSinhala
            ? 'දිවා ආහාර විස්තර බලන්න'
            : 'Tap to review afternoon meal';
        restTitle = isSinhala ? 'දහවල් විවේකයක් ගත්තාද?' : 'Afternoon Break?';
        restSubtitle =
            isSinhala ? 'කෙටි විවේකයක් ගත්තා නම් ඔබන්න' : 'Tap when refreshed';
        break;
      case DayPeriod.evening:
        mealTitle = isSinhala ? 'සවස තේ පැන් ගත්තාද?' : 'Evening Tea & Snack?';
        mealSubtitle = isSinhala
            ? 'සවස ආහාර සටහන බලන්න'
            : 'Tap to view evening menu';
        restTitle = isSinhala ? 'නැවුම් සුළඟ වින්දාද?' : 'Fresh Air Break?';
        restSubtitle = isSinhala
            ? 'සිත සැහැල්ලු නම් සලකුණු කරන්න'
            : 'Tap after relaxing outdoors';
        break;
      case DayPeriod.night:
        mealTitle =
            isSinhala ? 'රාත්‍රී ආහාර හා ඖෂධ?' : 'Dinner & Evening Meds?';
        mealSubtitle = isSinhala
            ? 'රාත්‍රී ආහාර සටහන බලන්න'
            : 'Tap to confirm dinner log';
        restTitle =
            isSinhala ? 'සුව නින්දට සූදානම්ද?' : 'Ready for Rest?';
        restSubtitle =
            isSinhala ? 'සැහැල්ලුවෙන් නින්දට යන්න' : 'Tap when winding down';
        break;
    }

    final mealCard = _buildCheckinTile(
      icon: LucideIcons.utensilsCrossed,
      iconBg: const Color(0xFFFFF7ED),
      iconColor: const Color(0xFFEA580C),
      title: mealTitle,
      subtitle: mealSubtitle,
      isDone: _routineMealDone,
      actionLabel: _routineMealDone
          ? (isSinhala ? 'ගත්තා ✓' : 'Logged ✓')
          : (isSinhala ? 'සටහන් කරන්න' : 'Log Meal'),
      onTap: () {
        setState(() => _routineMealDone = true);
        _saveRoutinePrefs();
        final auth = ref.read(authProvider).state;
        if (auth.isElder) {
          unawaited(
            ElderActivityTelemetryService.recordCompletedActivity(
              residentId: auth.residentId,
              residentName: auth.userName,
              activityType: 'meal',
              details: mealTitle,
              secondsDelta: 11,
              token: auth.token,
            ),
          );
        }
        _speak(
          isSinhala
              ? 'අද දින ආහාර සටහන විවෘත කරමු.'
              : 'Opening today\'s meal schedule.',
          isSinhala: isSinhala,
        );
        context.go('/dashboard/elder-meal');
      },
    );

    final restCard = _buildCheckinTile(
      icon: LucideIcons.bedDouble,
      iconBg: const Color(0xFFF0F9FF),
      iconColor: const Color(0xFF0284C7),
      title: restTitle,
      subtitle: restSubtitle,
      isDone: _routineRestDone,
      actionLabel: _routineRestDone
          ? (isSinhala ? 'විවේක ගත්තා ✓' : 'Rested ✓')
          : (isSinhala ? 'තවම නැහැ' : 'Mark Rest'),
      onTap: () {
        setState(() => _routineRestDone = !_routineRestDone);
        _saveRoutinePrefs();
        final auth = ref.read(authProvider).state;
        if (auth.isElder && _routineRestDone) {
          unawaited(
            ElderActivityTelemetryService.recordCompletedActivity(
              residentId: auth.residentId,
              residentName: auth.userName,
              activityType: 'rest',
              details: restTitle,
              token: auth.token,
            ),
          );
        }
        _speak(
          _routineRestDone
              ? (isSinhala
                  ? 'ඉතා හොඳයි! විවේකයෙන් ඔබේ සිරුරට හා මනසට සුවයක් ලැබේ.'
                  : 'Wonderful! Taking gentle rest refreshes your body and mind.')
              : (isSinhala
                  ? 'කෙටි විවේකයක් ලබා ගැනීමට අමතක නොකරන්න.'
                  : 'Remember to take a peaceful rest whenever you need.'),
          isSinhala: isSinhala,
        );
      },
    );

    final hydrationCard = _buildHydrationTile(isSinhala);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Row(
            children: [
              Expanded(child: mealCard),
              const SizedBox(width: 14),
              Expanded(child: restCard),
              const SizedBox(width: 14),
              Expanded(child: hydrationCard),
            ],
          );
        }
        return Column(
          children: [
            mealCard,
            const SizedBox(height: 12),
            restCard,
            const SizedBox(height: 12),
            hydrationCard,
          ],
        );
      },
    );
  }

  Widget _buildCheckinTile({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool isDone,
    required String actionLabel,
    required VoidCallback onTap,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: isDone ? const Color(0xFFF0FDF4) : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDone
              ? const Color(0xFF86EFAC)
              : AppColors.border,
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: (isDone ? const Color(0xFF16A34A) : AppColors.primary)
                .withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: isDone ? const Color(0xFFDCFCE7) : iconBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    isDone ? LucideIcons.checkCircle2 : icon,
                    color: isDone ? const Color(0xFF15803D) : iconColor,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.muted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: isDone
                        ? const Color(0xFF15803D)
                        : AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    actionLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: isDone ? Colors.white : AppColors.primaryDeep,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHydrationTile(bool isSinhala) {
    final isHydrated = _waterGlassesCount >= _waterGoal;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      decoration: BoxDecoration(
        color: isHydrated ? const Color(0xFFECFEFF) : Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isHydrated
              ? const Color(0xFF67E8F9)
              : AppColors.border,
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0891B2).withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            setState(() {
              if (_waterGlassesCount < _waterGoal) {
                _waterGlassesCount++;
              } else {
                _waterGlassesCount = 1;
              }
            });
            _saveRoutinePrefs();
            final auth = ref.read(authProvider).state;
            if (auth.isElder) {
              unawaited(
                ElderActivityTelemetryService.recordCompletedActivity(
                  residentId: auth.residentId,
                  residentName: auth.userName,
                  activityType: 'hydration',
                  details: 'Water & Hydration ($_waterGlassesCount/$_waterGoal)',
                  token: auth.token,
                ),
              );
            }
            _speak(
              isSinhala
                  ? 'අපූරුයි! ඔබ අද ජල වීදුරු $_waterGlassesCount ක් පානය කර ඇත.'
                  : 'Great job! You have had $_waterGlassesCount glasses of water today.',
              isSinhala: isSinhala,
            );
          },
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0F2FE),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    LucideIcons.droplets,
                    color: Color(0xFF0284C7),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isSinhala ? 'ජලය පානය කළාද?' : 'Water & Hydration',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: List.generate(_waterGoal, (index) {
                          final filled = index < _waterGlassesCount;
                          return Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: 14,
                              height: 7,
                              decoration: BoxDecoration(
                                color: filled
                                    ? const Color(0xFF0284C7)
                                    : const Color(0xFFE2E8F0),
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0284C7), Color(0xFF0D9488)],
                    ),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '$_waterGlassesCount/$_waterGoal +1',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // 3. GUIDED CARE JOURNEY (EMOTIONAL WELLNESS & MEMORY CARE)
  // =========================================================================
  Widget _buildGuidedCareJourney(
    BuildContext context,
    DailyAssessmentSlot currentSlot,
    bool isSinhala,
  ) {
    final emotionalSlot = _selectedEmotionalSlot ?? currentSlot;
    final memorySlot = _selectedMemorySlot ?? currentSlot;

    Widget buildEmotionalCard({required bool stretchHeight}) =>
        _buildJourneyCard(
          context: context,
          isSinhala: isSinhala,
          stretchHeight: stretchHeight,
          activityKey: 'emotional',
          imageAsset: 'assets/images/journey_emotional.jpg',
          emoji: '💜',
          badgeText: isSinhala ? 'හදවතට සමීප සුවය' : 'Calm & Care',
          title: isSinhala ? 'මානසික සුවතාවය' : 'Emotional Wellness',
          subtitle: isSinhala
              ? 'ඔබගේ හැඟීම් බෙදාගෙන සිත සැහැල්ලු කරගමු'
              : 'Share your thoughts and calm your mind with AI companion',
          icon: LucideIcons.heartHandshake,
          headerGradient: const [Color(0xFF6D28D9), Color(0xFF9333EA)],
          accentColor: AppColors.primary,
          softBg: AppColors.primarySoft,
          selectedSlot: emotionalSlot,
          currentSlot: currentSlot,
          onSlotChanged: (slot) {
            setState(() => _selectedEmotionalSlot = slot);
            _speak(
              '${_slotLabel(slot, isSinhala)} ${isSinhala ? 'මානසික සුවතා සැසිය' : 'emotional session'}',
              isSinhala: isSinhala,
            );
          },
          slotTitle: _emotionalSlotTitle(emotionalSlot, isSinhala),
          slotTime: _slotTimeRange(emotionalSlot, isSinhala),
          activities: _emotionalActivities(emotionalSlot, isSinhala),
          primaryButtonText: _isSlotDone('emotional', emotionalSlot)
              ? (isSinhala
                  ? 'සම්පූර්ණයි (${_nextSlotInfo(emotionalSlot, true)}) ✓'
                  : 'Completed (${_nextSlotInfo(emotionalSlot, false)}) ✓')
              : (isSinhala ? 'මෙම සැසිය ආරම්භ කරන්න' : 'Open Wellness Session'),
          onPrimaryTap: () {
            if (_isSlotDone('emotional', emotionalSlot)) {
              _showSessionAlreadyCompletedDialog(
                context: context,
                activityTitle:
                    isSinhala ? 'මානසික ක්‍රියාකාරකම්' : 'Emotional Wellness',
                slot: emotionalSlot,
                isSinhala: isSinhala,
                onContinueAnyway: () => context.go('/dashboard/emotional'),
              );
            } else {
              _markSessionCompleted('emotional', emotionalSlot);
              _speak(
                isSinhala
                    ? 'මානසික සුවතා කතාබහ වෙත පිවිසෙමු.'
                    : 'Opening emotional wellness check-in.',
                isSinhala: isSinhala,
              );
              context.go('/dashboard/emotional');
            }
          },
          footerHintText: isSinhala
              ? 'හඬින් හෝ අතින් පහසුවෙන් කතා කරන්න'
              : 'Voice-friendly calm AI companion',
        );

    Widget buildMemoryCard({required bool stretchHeight}) => _buildJourneyCard(
          context: context,
          isSinhala: isSinhala,
          stretchHeight: stretchHeight,
          activityKey: 'memory',
          imageAsset: 'assets/images/journey_memory.jpg',
          emoji: '🧩',
          badgeText: isSinhala ? 'මනස ප්‍රබෝධය' : 'Brain Boost',
          title: isSinhala ? 'මතක ශක්තිය හා ක්‍රීඩා' : 'Memory & Mind Games',
          subtitle: isSinhala
              ? 'මතකය සහ අවධානය සතුටින් වර්ධනය කරන ක්‍රීඩා'
              : 'Fun puzzles & recall challenges to keep your mind sharp',
          icon: LucideIcons.brainCircuit,
          headerGradient: const [Color(0xFF1D4ED8), Color(0xFF0D9488)],
          accentColor: const Color(0xFF0F766E),
          softBg: const Color(0xFFE0F2FE),
          selectedSlot: memorySlot,
          currentSlot: currentSlot,
          onSlotChanged: (slot) {
            setState(() => _selectedMemorySlot = slot);
            _speak(
              '${_slotLabel(slot, isSinhala)} ${isSinhala ? 'මනස ක්‍රීඩා සැසිය' : 'memory session'}',
              isSinhala: isSinhala,
            );
          },
          slotTitle: _memorySlotTitle(memorySlot, isSinhala),
          slotTime: _slotTimeRange(memorySlot, isSinhala),
          activities: _memoryActivities(memorySlot, isSinhala),
          primaryButtonText: _isSlotDone('memory', memorySlot)
              ? (isSinhala
                  ? 'සම්පූර්ණයි (${_nextSlotInfo(memorySlot, true)}) ✓'
                  : 'Completed (${_nextSlotInfo(memorySlot, false)}) ✓')
              : (isSinhala ? 'මෙම සැසිය ආරම්භ කරන්න' : 'Open Memory Session'),
          onPrimaryTap: () {
            if (_isSlotDone('memory', memorySlot)) {
              _showSessionAlreadyCompletedDialog(
                context: context,
                activityTitle:
                    isSinhala ? 'මතක පරීක්ෂාව' : 'Memory Assessment',
                slot: memorySlot,
                isSinhala: isSinhala,
                onContinueAnyway: () => context.go('/dashboard/cognitive/session'),
              );
            } else {
              _markSessionCompleted('memory', memorySlot);
              _speak(
                isSinhala
                    ? 'මතක පරීක්ෂාව වෙත පිවිසෙමු.'
                    : 'Opening memory assessment.',
                isSinhala: isSinhala,
              );
              context.go('/dashboard/cognitive/session');
            }
          },
          secondaryActionText:
              isSinhala ? 'මතක පරීක්ෂාව කරන්න' : 'Take Memory Check',
          onSecondaryTap: () => context.go('/dashboard/cognitive/session'),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          icon: LucideIcons.calendarHeart,
          iconColor: AppColors.primary,
          iconBg: AppColors.primarySoft,
          title: isSinhala
              ? 'අද දින සුවතා ගමන'
              : "Today's Guided Care Journey",
          badgeText: isSinhala ? 'දිනකට සැසි 3ක්' : '3 Sessions Daily',
          badgeColor: AppColors.primary,
          badgeBg: AppColors.primarySoft,
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 900) {
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: buildEmotionalCard(stretchHeight: true)),
                    const SizedBox(width: 22),
                    Expanded(child: buildMemoryCard(stretchHeight: true)),
                  ],
                ),
              );
            }
            return Column(
              children: [
                buildEmotionalCard(stretchHeight: false),
                const SizedBox(height: 18),
                buildMemoryCard(stretchHeight: false),
              ],
            );
          },
        ),
      ],
    );
  }

  String _slotTimeRange(DailyAssessmentSlot slot, bool isSinhala) {
    switch (slot) {
      case DailyAssessmentSlot.morning:
        return isSinhala ? 'පෙ.ව. 6:00 – 12:00' : '6:00 AM – 12:00 PM';
      case DailyAssessmentSlot.afternoon:
        return isSinhala ? 'ප.ව. 12:00 – 5:00' : '12:00 PM – 5:00 PM';
      case DailyAssessmentSlot.night:
        return isSinhala ? 'ප.ව. 5:00 – 10:00' : '5:00 PM – 10:00 PM';
    }
  }

  String _emotionalSlotTitle(DailyAssessmentSlot slot, bool isSinhala) {
    if (isSinhala) {
      switch (slot) {
        case DailyAssessmentSlot.morning:
          return 'උදෑසන සිත සනසන සැසිය';
        case DailyAssessmentSlot.afternoon:
          return 'දහවල් ප්‍රබෝධමත් සැසිය';
        case DailyAssessmentSlot.night:
          return 'රාත්‍රී සන්සුන් භාවනා සැසිය';
      }
    }
    switch (slot) {
      case DailyAssessmentSlot.morning:
        return 'Morning Calm Check-In';
      case DailyAssessmentSlot.afternoon:
        return 'Afternoon Mood Refresh';
      case DailyAssessmentSlot.night:
        return 'Evening Peace & Gratitude';
    }
  }

  List<String> _emotionalActivities(DailyAssessmentSlot slot, bool isSinhala) {
    if (isSinhala) {
      switch (slot) {
        case DailyAssessmentSlot.morning:
          return [
            'හෙමින් හුස්ම ගැනීම (Breathing Exercise)',
            'හඬින් සිතැඟි බෙදාගැනීම (AI Companion)',
            'සිතට සතුට ගෙනෙන අදහස් සටහන',
          ];
        case DailyAssessmentSlot.afternoon:
          return [
            'දිවා විවේක සුවය හා සංසුන් බව',
            'සිත සනසන සංගීත චිකිත්සාව',
            'AI මිතුරා සමඟ කෙටි කතාබහ',
          ];
        case DailyAssessmentSlot.night:
          return [
            'සුවබර නින්දට සූදානම් වීම',
            'දවසේ සුන්දර මතක ආවර්ජනය',
            'රාත්‍රී සන්සුන් සෙත් පිරිත් ශ්‍රවණය',
          ];
      }
    }
    switch (slot) {
      case DailyAssessmentSlot.morning:
        return [
          'Slow mindful breathing exercise',
          'Warm voice check-in with AI friend',
          'Positive intention for today',
        ];
      case DailyAssessmentSlot.afternoon:
        return [
          'Relaxed afternoon mood check-in',
          'Soothing acoustic music therapy',
          'Friendly guided conversation',
        ];
      case DailyAssessmentSlot.night:
        return [
          'Calm evening wind-down',
          'Gratitude reflection for the day',
          'Peaceful night relaxation chant',
        ];
    }
  }

  String _memorySlotTitle(DailyAssessmentSlot slot, bool isSinhala) {
    if (isSinhala) {
      switch (slot) {
        case DailyAssessmentSlot.morning:
          return 'උදෑසන මනස ප්‍රබෝධමත් ක්‍රීඩා';
        case DailyAssessmentSlot.afternoon:
          return 'දහවල් අවධානය හා රටා ක්‍රීඩා';
        case DailyAssessmentSlot.night:
          return 'රාත්‍රී සැහැල්ලු මතක ආවර්ජනය';
      }
    }
    switch (slot) {
      case DailyAssessmentSlot.morning:
        return 'Morning Brain Warm-Up';
      case DailyAssessmentSlot.afternoon:
        return 'Afternoon Pattern & Focus';
      case DailyAssessmentSlot.night:
        return 'Evening Gentle Recall';
    }
  }

  List<String> _memoryActivities(DailyAssessmentSlot slot, bool isSinhala) {
    if (isSinhala) {
      switch (slot) {
        case DailyAssessmentSlot.morning:
          return [
            'වර්ණ හා අංක අනුපිළිවෙල (Sequence)',
            'රූප යුගල ගැලපීම (Matching Pairs)',
            'මතක භාණ්ඩ හඳුනාගැනීම',
          ];
        case DailyAssessmentSlot.afternoon:
          return [
            'මිතුරෙකු සමඟ සාමූහික ක්‍රීඩාව',
            'අවධානය සහ රටා හඳුනාගැනීම',
            'සරල තර්ක ප්‍රශ්න (Brain Quiz)',
          ];
        case DailyAssessmentSlot.night:
          return [
            'දවසේ මතකය සැහැල්ලුවෙන් සිහිපත් කිරීම',
            'සරල වචන ප්‍රහේලිකා',
            'සන්සුන් මනෝ ක්‍රීඩා',
          ];
      }
    }
    switch (slot) {
      case DailyAssessmentSlot.morning:
        return [
          'Color & number sequence recall',
          'Card matching pairs challenge',
          'Everyday object memory recall',
        ];
      case DailyAssessmentSlot.afternoon:
        return [
          'Play together with a friend (Live Room)',
          'Visual pattern recognition',
          'Gentle brain focus quiz',
        ];
      case DailyAssessmentSlot.night:
        return [
          'Calm end-of-day recall reflection',
          'Light word & symbol puzzle',
          'Relaxed unhurried play',
        ];
    }
  }

  Widget _buildJourneyCard({
    required BuildContext context,
    required bool isSinhala,
    required bool stretchHeight,
    required String activityKey,
    required String imageAsset,
    required String emoji,
    required String badgeText,
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Color> headerGradient,
    required Color accentColor,
    required Color softBg,
    required DailyAssessmentSlot selectedSlot,
    required DailyAssessmentSlot currentSlot,
    required ValueChanged<DailyAssessmentSlot> onSlotChanged,
    required String slotTitle,
    required String slotTime,
    required List<String> activities,
    required String primaryButtonText,
    required VoidCallback onPrimaryTap,
    String? secondaryActionText,
    VoidCallback? onSecondaryTap,
    String? footerHintText,
  }) {
    final isCurrentSelectedDone = _isSlotDone(activityKey, selectedSlot);

    final bodyContent = Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Title & Subtitle Band (cleanly aligned with Leisure Cards)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: headerGradient,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: accentColor.withValues(alpha: 0.22),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(icon, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.muted,
                        height: 1.35,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Segmented Time Slot Switcher
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F4F9),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: DailyAssessmentSlot.values.map((slot) {
                final selected = slot == selectedSlot;
                final done = _isSlotDone(activityKey, slot);
                final isNow = slot == currentSlot;
                return Expanded(
                  child: InkWell(
                    onTap: () => onSlotChanged(slot),
                    borderRadius: BorderRadius.circular(10),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: selected ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: selected
                            ? [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.06),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            slot == DailyAssessmentSlot.morning
                                ? LucideIcons.sunrise
                                : (slot == DailyAssessmentSlot.afternoon
                                    ? LucideIcons.sun
                                    : LucideIcons.moon),
                            size: 13.5,
                            color: selected ? accentColor : AppColors.muted,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              _slotLabel(slot, isSinhala),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight:
                                    selected ? FontWeight.w800 : FontWeight.w600,
                                color: selected ? AppColors.navy : AppColors.body,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (done) ...[
                            const SizedBox(width: 4),
                            const Icon(
                              LucideIcons.checkCircle2,
                              size: 13,
                              color: Color(0xFF16A34A),
                            ),
                          ] else if (isNow) ...[
                            const SizedBox(width: 4),
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: accentColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 15),

          AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            child: KeyedSubtree(
              key: ValueKey('${activityKey}_${selectedSlot.name}_$isSinhala'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          slotTitle,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: softBg,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.clock,
                              size: 12,
                              color: accentColor,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              slotTime,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: accentColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ...activities.map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: Row(
                        children: [
                          Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: isCurrentSelectedDone
                                  ? const Color(0xFFDCFCE7)
                                  : softBg,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              LucideIcons.check,
                              size: 13,
                              color: isCurrentSelectedDone
                                  ? const Color(0xFF15803D)
                                  : accentColor,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              item,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.body,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (stretchHeight) const Spacer() else const SizedBox(height: 12),

          // Primary CTA Button
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onPrimaryTap,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isCurrentSelectedDone
                        ? const [Color(0xFF16A34A), Color(0xFF15803D)]
                        : headerGradient,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: (isCurrentSelectedDone
                              ? const Color(0xFF16A34A)
                              : accentColor)
                          .withValues(alpha: 0.25),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      primaryButtonText,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(
                      LucideIcons.arrowRight,
                      color: Colors.white,
                      size: 17,
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 8),
          // Equal-Height Footer Slot so both cards align pixel-perfectly
          SizedBox(
            height: 36,
            child: Center(
              child: (secondaryActionText != null && onSecondaryTap != null)
                  ? TextButton.icon(
                      onPressed: onSecondaryTap,
                      icon: Icon(
                        LucideIcons.clipboardCheck,
                        size: 15,
                        color: accentColor,
                      ),
                      label: Text(
                        secondaryActionText,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: accentColor,
                        ),
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.sparkles,
                          size: 14,
                          color: accentColor.withValues(alpha: 0.8),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          footerHintText ?? '',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: accentColor.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppColors.border, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: accentColor.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(25),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Illustrated Banner Header Picture (Cohesive with Leisure Studio Cards)
            SizedBox(
              height: 156,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    imageAsset,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: headerGradient,
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(icon, color: Colors.white, size: 46),
                    ),
                  ),
                  // Subtle bottom white gradient blend into card surface
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 48,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.white.withValues(alpha: 0.92),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Floating Top-Left Pill Badge
                  Positioned(
                    top: 14,
                    left: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: accentColor.withValues(alpha: 0.25),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, color: accentColor, size: 16),
                          const SizedBox(width: 6),
                          Text(emoji, style: const TextStyle(fontSize: 14)),
                          const SizedBox(width: 5),
                          Text(
                            badgeText,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: accentColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Top-Right Status Badge
                  Positioned(
                    top: 14,
                    right: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: isCurrentSelectedDone
                              ? const [Color(0xFF16A34A), Color(0xFF15803D)]
                              : headerGradient,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.14),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isCurrentSelectedDone
                                ? LucideIcons.checkCircle2
                                : LucideIcons.sparkles,
                            color: Colors.white,
                            size: 13.5,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isCurrentSelectedDone
                                ? (isSinhala ? 'සම්පූර්ණයි ✓' : 'Done ✓')
                                : _slotLabel(selectedSlot, isSinhala),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (stretchHeight) Expanded(child: bodyContent) else bodyContent,
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // 5. MINDFUL LEISURE STUDIO (READING, ART, MUSIC)
  // =========================================================================
  Widget _buildLeisureStudioSection(BuildContext context, bool isSinhala) {
    final cards = [
      _buildLeisureCard(
        icon: LucideIcons.bookOpenCheck,
        emoji: '📖',
        imageAsset: 'assets/images/leisure_reading.jpg',
        title: isSinhala ? 'පොත් කියවීම' : 'Story & Wisdom Corner',
        subtitle: isSinhala
            ? 'හිත සැනසෙන කතා, පුවත් සහ ජීවිත උපදෙස්'
            : 'Inspiring tales, uplifting news & health tips',
        buttonText: isSinhala ? 'පොත් කියවන්න' : 'Open Library',
        accent: const Color(0xFF7C3AED),
        bgTint: const Color(0xFFFAF5FF),
        onTap: () => context.go('/dashboard/elder-reading'),
      ),
      _buildLeisureCard(
        icon: LucideIcons.palette,
        emoji: '🎨',
        imageAsset: 'assets/images/leisure_creative.jpg',
        title: isSinhala ? 'නිර්මාණාත්මක විනෝදාංශ' : 'Creative & Garden Joy',
        subtitle: isSinhala
            ? 'චිත්‍ර, මල් වගාව සහ සරල අත්කම් විනෝදය'
            : 'Relaxing art ideas, flower care & crafts',
        buttonText: isSinhala ? 'නිර්මාණය කරන්න' : 'Explore Ideas',
        accent: const Color(0xFF059669),
        bgTint: const Color(0xFFF0FDF4),
        onTap: () {
          _speak(
            isSinhala
                ? 'නිර්මාණාත්මක විනෝදාංශ මැදිරිය ඔබ වෙනුවෙන් විවෘත කළා.'
                : 'Opening Creative Art & Garden Joy Studio.',
            isSinhala: isSinhala,
          );
          context.go('/dashboard/elder-creative');
        },
      ),
      _buildLeisureCard(
        icon: LucideIcons.headphones,
        emoji: '🎧',
        imageAsset: 'assets/images/leisure_music.jpg',
        title: isSinhala ? 'සන්සුන් සංගීතය' : 'Calming Soundscapes',
        subtitle: isSinhala
            ? 'මිහිරි තනු සහ ස්වභාවික කුරුළු නාද අසන්න'
            : 'Soothing acoustic melodies & nature sounds',
        buttonText: isSinhala ? 'සංගීතය අහන්න' : 'Listen Calmly',
        accent: const Color(0xFF0284C7),
        bgTint: const Color(0xFFF0F9FF),
        onTap: () {
          _speak(
            isSinhala
                ? 'සන්සුන් සිංහල ගීත මැදිරිය ඔබ වෙනුවෙන් විවෘත කළා.'
                : 'Opening Classic Sinhala Music Lounge.',
            isSinhala: isSinhala,
          );
          context.go('/dashboard/elder-music');
        },
      ),
      _buildLeisureCard(
        icon: LucideIcons.gamepad2,
        emoji: '🎮',
        imageAsset: 'assets/images/journey_memory.jpg',
        title: isSinhala ? 'ක්‍රීඩා කරමු' : "Let's Play Games",
        subtitle: isSinhala
            ? 'සතුටු හැඟීම් ක්‍රීඩා කර ලකුණු සහ තරු දිනාගන්න'
            : 'Play joyful emotional games & earn marks and stars',
        buttonText: isSinhala ? 'ක්‍රීඩා කරන්න' : 'Play Games',
        accent: const Color(0xFFDB2777),
        bgTint: const Color(0xFFFDF2F8),
        onTap: () {
          _speak(
            isSinhala
                ? 'සතුටු හැඟීම් ක්‍රීඩා උයන ඔබ වෙනුවෙන් විවෘත කළා.'
                : 'Opening Emotional Wellness Games Studio.',
            isSinhala: isSinhala,
          );
          context.go('/dashboard/emotional-games');
        },
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          icon: LucideIcons.sparkles,
          iconColor: const Color(0xFF059669),
          iconBg: const Color(0xFFDCFCE7),
          title: isSinhala
              ? 'නිදහසේ කාලය ගත කරන්න කැමතිද?'
              : 'Relax & Enjoy Your Free Time',
          badgeText: isSinhala ? 'මගේ කැමැත්ත තෝරන්න' : 'Choose Your Joy',
          badgeColor: const Color(0xFF15803D),
          badgeBg: const Color(0xFFDCFCE7),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 1000) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: cards[0]),
                  const SizedBox(width: 16),
                  Expanded(child: cards[1]),
                  const SizedBox(width: 16),
                  Expanded(child: cards[2]),
                  const SizedBox(width: 16),
                  Expanded(child: cards[3]),
                ],
              );
            }
            if (constraints.maxWidth >= 620) {
              return Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: cards[0]),
                      const SizedBox(width: 16),
                      Expanded(child: cards[1]),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: cards[2]),
                      const SizedBox(width: 16),
                      Expanded(child: cards[3]),
                    ],
                  ),
                ],
              );
            }
            return Column(
              children: [
                cards[0],
                const SizedBox(height: 14),
                cards[1],
                const SizedBox(height: 14),
                cards[2],
                const SizedBox(height: 14),
                cards[3],
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildLeisureCard({
    required IconData icon,
    required String emoji,
    required String imageAsset,
    required String title,
    required String subtitle,
    required String buttonText,
    required Color accent,
    required Color bgTint,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(23),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Illustrated Header Banner Picture
                SizedBox(
                  height: 158,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.asset(
                        imageAsset,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          color: bgTint,
                          alignment: Alignment.center,
                          child: Icon(icon, color: accent, size: 42),
                        ),
                      ),
                      // Subtle bottom gradient blend into card surface
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 44,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.white.withValues(alpha: 0.85),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Floating Icon Pill
                      Positioned(
                        top: 12,
                        left: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.90),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.25),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.08),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(icon, color: accent, size: 17),
                              const SizedBox(width: 5),
                              Text(emoji, style: const TextStyle(fontSize: 15)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 17.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: AppColors.body,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: bgTint,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.28),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                buttonText,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(LucideIcons.arrowRight, size: 15, color: accent),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // 6. DAILY AFFIRMATION & BREATHING PROMPT
  // =========================================================================
  Widget _buildDailyAffirmationBanner(bool isSinhala) {
    final quotesSi = [
      '“හෙමින් ගැඹුරු හුස්මක් ගෙන සිනහවකින් දවස විඳින්න — ඔබ සැමවිටම ආරක්ෂිත හා ආදරණීය පරිසරයක සිටී.”',
      '“කුඩා සතුටු මොහොතක් සිතට මහත් ශක්තියක් ගෙනදෙයි. අදත් ඔබේ සුවබර බව අපට ඉතා වටී.”',
      '“ඔබගේ මතකය, සිනහව සහ සන්සුන් බව අප සැමට ආලෝකයකි. සැහැල්ලුවෙන් විවේක ගන්න.”',
    ];
    final quotesEn = [
      '"Take a gentle breath and smile — you are surrounded by warmth, care, and peaceful support."',
      '"Every small joyful moment brings renewed strength. Your peace and comfort matter deeply today."',
      '"Your wisdom, smile, and calm presence brighten every day. Enjoy things at your own gentle pace."',
    ];
    final quote = isSinhala
        ? quotesSi[_affirmationIndex % quotesSi.length]
        : quotesEn[_affirmationIndex % quotesEn.length];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.lavenderBg,
            const Color(0xFFFDF2F8),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.lilac, width: 1.4),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.lilac),
            ),
            child: const Icon(
              LucideIcons.feather,
              color: AppColors.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              quote,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.navy,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(width: 12),
          IconButton(
            tooltip: isSinhala ? 'වෙනස් උපුටා දැක්වීමක්' : 'Next thought',
            onPressed: () {
              setState(() => _affirmationIndex++);
            },
            icon: const Icon(LucideIcons.refreshCw, size: 18),
            color: AppColors.primary,
          ),
          ElevatedButton.icon(
            onPressed: () => _speak(quote, isSinhala: isSinhala),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
              elevation: 0,
            ),
            icon: const Icon(LucideIcons.volume2, size: 15),
            label: Text(
              isSinhala ? 'අසන්න' : 'Listen',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader({
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String title,
    required String badgeText,
    required Color badgeColor,
    required Color badgeBg,
  }) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, size: 20, color: iconColor),
        ),
        Text(
          title,
          style: const TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w900,
            color: AppColors.navy,
            letterSpacing: -0.2,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: badgeBg,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            badgeText,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: badgeColor,
            ),
          ),
        ),
      ],
    );
  }

  // =========================================================================
  // DIALOG & MODALS (PRESERVED & MODERNIZED)
  // =========================================================================
  void _showSessionAlreadyCompletedDialog({
    required BuildContext context,
    required String activityTitle,
    required DailyAssessmentSlot slot,
    required bool isSinhala,
    required VoidCallback onContinueAnyway,
  }) {
    final slotName = _slotLabel(slot, isSinhala);
    final nextSlot = _nextSlotInfo(slot, isSinhala);
    final speechText = isSinhala
        ? 'ඔබ අද $slotName $activityTitle දැනටමත් සම්පූර්ණ කර ඇත. මීළඟ සැසිය $nextSlot විවෘත වේ.'
        : 'You have already completed your $slotName $activityTitle. Next session opens at $nextSlot.';

    _speak(speechText, isSinhala: isSinhala);

    showDialog(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: Container(
            padding: const EdgeInsets.all(24),
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: const BoxDecoration(
                    color: AppColors.primarySoft,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Text('🎉', style: TextStyle(fontSize: 32)),
                ),
                const SizedBox(height: 14),
                Text(
                  isSinhala
                      ? 'අද $slotName සැසිය සම්පූර්ණයි! ✓'
                      : '$slotName Session Complete! ✓',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  isSinhala
                      ? 'ඔබ අද $slotName $activityTitle සාර්ථකව සම්පූර්ණ කර ඇත. මීළඟ සැසිය $nextSlot සූදානම් වේ.'
                      : 'You completed $activityTitle cleanly. Your next session will be ready at $nextSlot.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.body,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onContinueAnyway();
                        },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          isSinhala ? 'නැවත යන්න' : 'Open Again',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          isSinhala ? 'හරි, ස්තූතියි' : 'Okay, Thanks',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RingProgressPainter extends CustomPainter {
  final double progress;

  const _RingProgressPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 5;

    final trackPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.20)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7.5;
    canvas.drawCircle(center, radius, trackPaint);

    final activePaint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF5EEAD4), Color(0xFFFDE68A)],
      ).createShader(Rect.fromCircle(center: center, radius: radius))
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 7.5;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _RingProgressPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _HeroOrbitalBackdropPainter extends CustomPainter {
  final double progress;

  const _HeroOrbitalBackdropPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final ringPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final rightCenter = Offset(size.width * 0.92, size.height * 0.25);
    canvas.drawCircle(rightCenter, 90, ringPaint);
    canvas.drawCircle(rightCenter, 145, ringPaint);

    final angle = progress * math.pi * 2;
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF5EEAD4).withValues(alpha: 0.16),
          Colors.transparent,
        ],
      ).createShader(
        Rect.fromCircle(
          center: Offset(
            size.width * 0.80 + math.sin(angle) * 18,
            size.height * 0.65 + math.cos(angle) * 12,
          ),
          radius: 130,
        ),
      );
    canvas.drawCircle(
      Offset(
        size.width * 0.80 + math.sin(angle) * 18,
        size.height * 0.65 + math.cos(angle) * 12,
      ),
      130,
      glowPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _HeroOrbitalBackdropPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _ModernCareAuraPainter extends CustomPainter {
  final double t;

  const _ModernCareAuraPainter({required this.t});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final angle = t * math.pi * 2;

    // 1. Soft breathing aurora halos framing the page corners & margins
    void drawHalo(Offset center, double radius, Color color) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0.0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    drawHalo(
      Offset(
        size.width * 0.04 + math.sin(angle) * 26,
        size.height * 0.14 + math.cos(angle) * 20,
      ),
      280,
      const Color(0xFF7C3AED).withValues(alpha: 0.11),
    );
    drawHalo(
      Offset(
        size.width * 0.96 + math.cos(angle) * 24,
        size.height * 0.22 + math.sin(angle) * 22,
      ),
      260,
      const Color(0xFF0D9488).withValues(alpha: 0.10),
    );
    drawHalo(
      Offset(
        size.width * 0.05 + math.cos(angle * 1.1) * 22,
        size.height * 0.84 + math.sin(angle * 1.1) * 20,
      ),
      260,
      const Color(0xFFEC4899).withValues(alpha: 0.09),
    );
    drawHalo(
      Offset(
        size.width * 0.95 + math.sin(angle * 0.9) * 24,
        size.height * 0.80 + math.cos(angle * 0.9) * 18,
      ),
      250,
      const Color(0xFFF59E0B).withValues(alpha: 0.08),
    );

    // 2. Calm pulsing water-serenity ripples near the outer edges
    void drawRipple(Offset center, double phaseOffset, Color color) {
      final p = (t + phaseOffset) % 1.0;
      for (int ring = 0; ring < 2; ring++) {
        final rp = (p + ring * 0.48) % 1.0;
        final radius = 26.0 + rp * 110.0;
        final alpha = (1.0 - rp) * 0.16;
        final paint = Paint()
          ..color = color.withValues(alpha: alpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4;
        canvas.drawCircle(center, radius, paint);
      }
    }

    drawRipple(
      Offset(size.width * 0.03, size.height * 0.42),
      0.0,
      const Color(0xFF8B5CF6),
    );
    drawRipple(
      Offset(size.width * 0.97, size.height * 0.56),
      0.35,
      const Color(0xFF14B8A6),
    );
    drawRipple(
      Offset(size.width * 0.94, size.height * 0.12),
      0.7,
      const Color(0xFFEC4899),
    );

    // 3. Flowing translucent silk breeze wave along the outer margins
    final leftWave = Path();
    for (double y = 0; y <= size.height; y += 24) {
      final norm = y / size.height;
      final x = 18 + math.sin(norm * math.pi * 3 + angle) * 14;
      if (y == 0) {
        leftWave.moveTo(x, y);
      } else {
        leftWave.lineTo(x, y);
      }
    }
    canvas.drawPath(
      leftWave,
      Paint()
        ..color = const Color(0xFF7C3AED).withValues(alpha: 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );

    final rightWave = Path();
    for (double y = 0; y <= size.height; y += 24) {
      final norm = y / size.height;
      final x = size.width - 18 + math.cos(norm * math.pi * 3 - angle) * 14;
      if (y == 0) {
        rightWave.moveTo(x, y);
      } else {
        rightWave.lineTo(x, y);
      }
    }
    canvas.drawPath(
      rightWave,
      Paint()
        ..color = const Color(0xFF0D9488).withValues(alpha: 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );

    // 4. Gently drifting botanical leaves & lotus petals along page borders
    void drawLeafPetal(
      Offset pos,
      double length,
      double width,
      double rot,
      Color color,
    ) {
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(rot);

      final path = Path()
        ..moveTo(0, -length * 0.55)
        ..quadraticBezierTo(width, -length * 0.1, 0, length * 0.55)
        ..quadraticBezierTo(-width, -length * 0.1, 0, -length * 0.55)
        ..close();

      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill,
      );

      // Subtle central vein
      canvas.drawLine(
        Offset(0, -length * 0.36),
        Offset(0, length * 0.38),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.45)
          ..strokeWidth = 0.9
          ..strokeCap = StrokeCap.round,
      );
      canvas.restore();
    }

    const borderItems = [
      // Left margin floating petals & leaves
      (0.025, 0.10, 17.0, 9.0, 0.0, Color(0xFF8B5CF6), 0.24),
      (0.042, 0.30, 15.0, 8.0, 0.18, Color(0xFF10B981), 0.26),
      (0.022, 0.54, 18.0, 9.5, 0.34, Color(0xFFEC4899), 0.22),
      (0.038, 0.76, 16.0, 8.5, 0.56, Color(0xFF0D9488), 0.25),
      (0.028, 0.92, 15.0, 8.0, 0.78, Color(0xFFF59E0B), 0.24),
      // Right margin floating petals & leaves
      (0.975, 0.14, 17.0, 9.0, 0.12, Color(0xFF0D9488), 0.25),
      (0.958, 0.36, 16.0, 8.5, 0.29, Color(0xFF8B5CF6), 0.24),
      (0.978, 0.58, 18.0, 9.5, 0.47, Color(0xFFF59E0B), 0.23),
      (0.962, 0.78, 16.0, 8.5, 0.66, Color(0xFFEC4899), 0.24),
      (0.972, 0.93, 15.0, 8.0, 0.85, Color(0xFF10B981), 0.25),
      // Gentle top/bottom open edge accents
      (0.24, 0.025, 13.0, 7.0, 0.22, Color(0xFF7C3AED), 0.20),
      (0.76, 0.028, 14.0, 7.5, 0.61, Color(0xFF0D9488), 0.20),
    ];

    for (final item in borderItems) {
      final (bx, by, len, wid, phase, color, baseAlpha) = item;
      final driftY = ((by + t * 0.22 + phase) % 1.08) - 0.04;
      final swayX = math.sin(angle + phase * math.pi * 2) * 10.0;
      final rot = math.sin(angle * 0.9 + phase * 6.0) * 0.55 + phase * 1.4;
      final shimmer = 0.78 + 0.22 * math.sin(angle * 2 + phase * 8.0);
      drawLeafPetal(
        Offset(size.width * bx + swayX, size.height * driftY),
        len,
        wid,
        rot,
        color.withValues(alpha: baseAlpha * shimmer),
      );
    }

    // 5. Soft twinkling 4-point wellness sparkles framing the edges
    void drawSparkle(Offset c, double r, Color color) {
      final path = Path()
        ..moveTo(c.dx, c.dy - r)
        ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
        ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
        ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
        ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    const sparkles = [
      (0.05, 0.20, 6.5, 0.1, Color(0xFF8B5CF6)),
      (0.03, 0.66, 5.5, 0.4, Color(0xFFF59E0B)),
      (0.95, 0.25, 6.5, 0.25, Color(0xFF14B8A6)),
      (0.97, 0.68, 6.0, 0.55, Color(0xFFEC4899)),
      (0.94, 0.88, 5.5, 0.8, Color(0xFF8B5CF6)),
      (0.06, 0.88, 6.0, 0.65, Color(0xFF14B8A6)),
    ];

    for (final sp in sparkles) {
      final (sx, sy, r, phase, color) = sp;
      final twinkle = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(angle * 2 + phase * math.pi * 2));
      drawSparkle(
        Offset(
          size.width * sx + math.cos(angle + phase * 4) * 6,
          size.height * sy + math.sin(angle + phase * 4) * 8,
        ),
        r * (0.8 + 0.35 * twinkle),
        color.withValues(alpha: 0.36 * twinkle),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ModernCareAuraPainter oldDelegate) =>
      oldDelegate.t != t;
}
