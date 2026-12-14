import 'dart:convert';
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/config/app_config.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/localization/sinhala_name_transliterator.dart';
import '../../../core/services/caregiver_greeting_voice.dart';
import '../../../shared/widgets/carevora_avatar.dart';
import '../../assessment/application/cognitive_assessment_service.dart';
import '../../assessment/application/emotional_assessment_service.dart';
import '../../auth/application/auth_controller.dart';
import '../../metabolic/application/metabolic_risk_service.dart';

List<({DateTime timestamp, double score})> _collectLast7DaysPoints(
  Iterable<({DateTime? timestamp, double? score})> entries, {
  DateTime? nowOverride,
}) {
  final now = nowOverride ?? DateTime.now();
  final cutoff = now.subtract(const Duration(days: 7));
  final points = <({DateTime timestamp, double score})>[];
  for (final e in entries) {
    final ts = e.timestamp?.toLocal();
    final val = e.score;
    if (ts == null || val == null) continue;
    if (!ts.isBefore(cutoff)) {
      points.add((timestamp: ts, score: val));
    }
  }
  points.sort((a, b) => a.timestamp.compareTo(b.timestamp));
  return points;
}

/// Returns the previous completed Mon–Sun week window matching the
/// Cognitive and Emotional past-week summary sections.
({DateTime start, DateTime endInclusive, DateTime endExclusive})
    _pastMonSunWeekRange([DateTime? nowOverride]) {
  final now = nowOverride ?? DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final thisMonday = today.subtract(Duration(days: today.weekday - 1));
  final prevMonday = thisMonday.subtract(const Duration(days: 7));
  final prevSunday = thisMonday.subtract(const Duration(days: 1));
  return (
    start: prevMonday,
    endInclusive: prevSunday,
    endExclusive: thisMonday,
  );
}

List<({DateTime timestamp, double score})> _collectPastWeekPoints(
  Iterable<({DateTime? timestamp, double? score})> entries, {
  required DateTime startInclusive,
  required DateTime endExclusive,
}) {
  final points = <({DateTime timestamp, double score})>[];
  for (final e in entries) {
    final ts = e.timestamp?.toLocal();
    final val = e.score;
    if (ts == null || val == null) continue;
    if (!ts.isBefore(startInclusive) && ts.isBefore(endExclusive)) {
      points.add((timestamp: ts, score: val));
    }
  }
  points.sort((a, b) => a.timestamp.compareTo(b.timestamp));
  return points;
}

/// Computes the arithmetic mean of [entries] whose timestamp falls within the
/// last 7 days relative to [nowOverride] (or `DateTime.now()`). Returns `null`
/// if no valid scored entries exist in that 7-day window.
double? computeLast7DaysAverage(
  Iterable<({DateTime? timestamp, double? score})> entries, {
  DateTime? nowOverride,
}) {
  final points = _collectLast7DaysPoints(entries, nowOverride: nowOverride);
  if (points.isEmpty) return null;
  final sum = points.fold<double>(0.0, (acc, p) => acc + p.score);
  return sum / points.length;
}

double? _scoreForMetabolicRecord(MetabolicAssessmentRecord rec) {
  final probs = rec.outcomes
      .where((o) => o.isOk && o.probability != null)
      .map((o) => o.probability!.clamp(0.0, 1.0))
      .toList();
  if (probs.isEmpty) return null;
  final avgRisk = probs.reduce((a, b) => a + b) / probs.length;
  return ((1.0 - avgRisk) * 100.0).clamp(0.0, 100.0);
}

/// Unified Tri-Domain Analytics Snapshot for a single resident.
class _ResidentAnalyticsRow {
  final int id;
  final String name;
  final int? age;
  final String roomNumber;
  final String elderHomeName;
  final int elderHomeId;
  final String? avatarUrl;
  final double? cognitiveScore; // 0..100
  final double? emotionalScore; // 0..100
  final String? backendRiskLevel; // HIGH / MODERATE / LOW
  final String? lastAssessmentDate;
  final MetabolicAssessmentRecord? latestMetabolic;
  final double? metabolicSevenDayAvg;
  final int metabolicScreeningCount;
  final List<({DateTime timestamp, double score})> cognitiveHistory7d;
  final List<({DateTime timestamp, double score})> emotionalHistory7d;
  final List<({DateTime timestamp, double score})> metabolicHistory7d;
  final Map<String, dynamic>? weeklyEmotionalSummary;

  const _ResidentAnalyticsRow({
    required this.id,
    required this.name,
    this.age,
    required this.roomNumber,
    required this.elderHomeName,
    required this.elderHomeId,
    this.avatarUrl,
    this.cognitiveScore,
    this.emotionalScore,
    this.backendRiskLevel,
    this.lastAssessmentDate,
    this.latestMetabolic,
    this.metabolicSevenDayAvg,
    this.metabolicScreeningCount = 0,
    this.cognitiveHistory7d = const [],
    this.emotionalHistory7d = const [],
    this.metabolicHistory7d = const [],
    this.weeklyEmotionalSummary,
  });

  MetabolicOutcomeResult? outcomeFor(String key) {
    final rec = latestMetabolic;
    if (rec == null) return null;
    for (final o in rec.outcomes) {
      if (o.key == key && o.isOk) return o;
    }
    return null;
  }

  /// Metabolic health index (0..100, higher = healthier) derived from real risk probabilities.
  double? get metabolicHealthScore {
    if (metabolicSevenDayAvg != null) return metabolicSevenDayAvg;
    final rec = latestMetabolic;
    if (rec == null) return null;
    return _scoreForMetabolicRecord(rec);
  }

  /// Worst metabolic risk tier across Diabetes, CVD, and Fatty Liver ('high' | 'watch' | 'low' | null).
  String? get metabolicWorstTier {
    final rec = latestMetabolic;
    if (rec == null) return null;
    final tiers = rec.outcomes
        .where((o) => o.isOk && o.riskTier != null)
        .map((o) => o.riskTier!.toLowerCase())
        .toList();
    if (tiers.isEmpty) return null;
    if (tiers.any((t) => t == 'high')) return 'high';
    if (tiers.any((t) => t == 'watch' || t == 'moderate')) return 'watch';
    return 'low';
  }

  String get cognitiveTier {
    final s = cognitiveScore;
    if (s == null) return 'UNSCREENED';
    if (s < 50.0) return 'HIGH';
    if (s < 70.0) return 'MODERATE';
    return 'LOW';
  }

  String get emotionalTier {
    final s = emotionalScore;
    if (s == null) return 'UNSCREENED';
    if (s < 50.0) return 'HIGH';
    if (s < 70.0) return 'MODERATE';
    return 'LOW';
  }

  /// Composite clinical priority across Cognitive, Emotional, and Metabolic domains.
  String get compositePriority {
    final br = (backendRiskLevel ?? '').toUpperCase();
    if (br.contains('HIGH') ||
        cognitiveTier == 'HIGH' ||
        emotionalTier == 'HIGH' ||
        metabolicWorstTier == 'high') {
      return 'HIGH';
    }
    if (br.contains('MOD') ||
        cognitiveTier == 'MODERATE' ||
        emotionalTier == 'MODERATE' ||
        metabolicWorstTier == 'watch') {
      return 'MODERATE';
    }
    if (cognitiveScore == null && emotionalScore == null && metabolicWorstTier == null) {
      return 'UNSCREENED';
    }
    return 'LOW';
  }

  double? get compositeHealthScore {
    final vals = <double>[
      ?cognitiveScore,
      ?emotionalScore,
      ?metabolicHealthScore,
    ];
    if (vals.isEmpty) return null;
    return vals.reduce((a, b) => a + b) / vals.length;
  }

  String displayName(bool isSi) {
    final clean = name.trim();
    if (clean.isEmpty || clean == '-') {
      return isSi ? 'නේවාසිකයා #$id' : 'Resident #$id';
    }
    return isSi ? SinhalaNameTransliterator.toSinhala(clean) : clean;
  }

  String shortFirstName(bool isSi) {
    final full = displayName(isSi);
    final parts = full.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '#$id';
    final first = parts.first;
    return first.length > 9 ? '${first.substring(0, 8)}…' : first;
  }
}

/// Resident-level Daily End-of-Day and 7-Day Weekly multimodal emotional scores.
class _EmotionalScoresSnapshot {
  final double? dailyFinalScore;
  final DateTime? dailyDate;
  final int dailySessionCount;
  final bool dailyUsesMultimodalSessions;
  final List<Map<String, dynamic>> dailySessions;
  final double? weeklyFinalScore;
  final int weeklyActiveDays;
  final String weeklyRangeLabel;

  const _EmotionalScoresSnapshot({
    this.dailyFinalScore,
    this.dailyDate,
    this.dailySessionCount = 0,
    this.dailyUsesMultimodalSessions = false,
    this.dailySessions = const [],
    this.weeklyFinalScore,
    this.weeklyActiveDays = 0,
    required this.weeklyRangeLabel,
  });
}

class _CognitiveScoresSnapshot {
  final double? dailyFinalScore;
  final DateTime? dailyDate;
  final int dailySessionCount;
  final List<CognitiveSubmissionResult> dailySessions;
  final double? weeklyFinalScore;
  final int weeklyActiveDays;
  final String weeklyRangeLabel;

  const _CognitiveScoresSnapshot({
    this.dailyFinalScore,
    this.dailyDate,
    this.dailySessionCount = 0,
    this.dailySessions = const [],
    this.weeklyFinalScore,
    this.weeklyActiveDays = 0,
    required this.weeklyRangeLabel,
  });
}

enum _AnalyticsLens { all, cognitive, emotional, metabolic }

class ReportsAnalyticsPage extends ConsumerStatefulWidget {
  const ReportsAnalyticsPage({super.key});

  @override
  ConsumerState<ReportsAnalyticsPage> createState() => _ReportsAnalyticsPageState();
}

class _ReportsAnalyticsPageState extends ConsumerState<ReportsAnalyticsPage> {
  bool _isLoading = true;
  bool _isLoadingMetabolic = false;
  String? _errorMessage;
  String? _lastFetchedToken;
  List<_ResidentAnalyticsRow> _residents = [];
  _AnalyticsLens _lens = _AnalyticsLens.all;
  String _matrixFilter = 'ALL'; // ALL | HIGH | MODERATE | LOW | NEEDS_META
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  DateTime? _lastUpdatedAt;
  late DateTime _selectedEmotionalDailyDate = _defaultYesterdayDate();
  DateTime? _selectedCognitiveDailyDate;
  int? _cognitiveWeekOffset; // 0 = current week (Mon..Sun), -1 = previous week
  Map<int, List<CognitiveSubmissionResult>>? _cognitiveHistoryByResident;

  DateTime get _effectiveCognitiveDailyDate =>
      _selectedCognitiveDailyDate ?? _defaultYesterdayDate();
  int get _effectiveCognitiveWeekOffset => _cognitiveWeekOffset ?? 0;

  static DateTime _defaultYesterdayDate() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1));
  }

  // Domain palette
  static const Color _cogColor = Color(0xFF6366F1); // Indigo
  static const Color _emoColor = Color(0xFF7C3AED); // Carevora Royal Violet
  static const Color _metaColor = Color(0xFF0D9488); // Clinical Teal
  static const Color _highColor = Color(0xFFEF4444);
  static const Color _modColor = Color(0xFFF59E0B);
  static const Color _lowColor = Color(0xFF10B981);

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      if (mounted) {
        setState(() => _searchQuery = _searchController.text.trim().toLowerCase());
      }
    });
    EmotionalAssessmentService.liveElderSummariesNotifier.addListener(_onEmotionalSummariesChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fetchAllAnalytics();
    });
  }

  @override
  void dispose() {
    EmotionalAssessmentService.liveElderSummariesNotifier.removeListener(_onEmotionalSummariesChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onEmotionalSummariesChanged() {
    if (mounted) setState(() {});
  }

  double? _normalizePct(dynamic raw) {
    if (raw == null) return null;
    final val = (raw as num?)?.toDouble();
    if (val == null) return null;
    if (val > 0.0 && val <= 1.0) return (val * 100.0).clamp(0.0, 100.0);
    return val.clamp(0.0, 100.0);
  }

  Future<void> _fetchAllAnalytics() async {
    final auth = ref.read(authProvider).state;
    String? token = auth.token;
    if (token == null || token.isEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        token = prefs.getString('carevora_token');
      } catch (_) {}
    }

    if (mounted && (!_isLoading || _errorMessage != null)) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    if (token == null || token.isEmpty) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Please sign in to load live facility analytics.';
        });
      }
      return;
    }
    _lastFetchedToken = token;

    try {
      final res = await http
          .get(
            Uri.parse('${AppConfig.backendBaseUrl}/api/residents'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 20));

      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }

      final decoded = jsonDecode(res.body);
      final rawList = (decoded['data'] as List?) ?? const [];

      final now = DateTime.now();
      final pastWeek = _pastMonSunWeekRange(now);
      final weekStart = pastWeek.start;
      final weekEndExclusive = pastWeek.endExclusive;

      final baseRows = rawList.map<_ResidentAnalyticsRow>((item) {
        final map = (item as Map).cast<String, dynamic>();
        final rawRoom = (map['roomNumber'] ?? map['roomNo'] ?? '101').toString();
        final cleanRoom = rawRoom.replaceFirst(RegExp(r'^Room\s*', caseSensitive: false), '').trim();
        return _ResidentAnalyticsRow(
          id: (map['id'] as num).toInt(),
          name: (map['name']?.toString() ?? 'Resident').trim(),
          age: (map['age'] as num?)?.toInt(),
          roomNumber: cleanRoom.isEmpty ? '101' : cleanRoom,
          elderHomeName: (map['elderHomeName']?.toString() ?? auth.elderHomeName ?? 'Care Facility').trim(),
          elderHomeId: (map['elderHomeId'] as num?)?.toInt() ?? (auth.elderHomeId ?? 1),
          avatarUrl: map['avatarUrl']?.toString(),
          cognitiveScore: null,
          emotionalScore: null,
          backendRiskLevel: map['riskLevel']?.toString(),
          lastAssessmentDate: map['lastAssessmentDate']?.toString(),
        );
      }).toList();

      if (!mounted) return;
      setState(() {
        _residents = baseRows;
        _isLoading = false;
        _isLoadingMetabolic = baseRows.isNotEmpty;
        _lastUpdatedAt = DateTime.now();
      });

      // Compute each resident's separate last-7-days average across Cognitive, Emotional, and Metabolic
      if (baseRows.isNotEmpty) {
        final emotionalSyncFuture = EmotionalAssessmentService.syncRecentBackendElderSummaries(
          token: token,
          fallbackResidents: {for (final r in baseRows) r.id: r.name},
        );

        final Map<int, List<CognitiveSubmissionResult>> cogHistoryByResident = {};

        final enrichedFuture = Future.wait(
          baseRows.map((row) async {
            final cogFuture = () async {
              try {
                final cogList = await CognitiveAssessmentService.fetchHistory(
                  residentId: row.id,
                  token: token,
                );
                final pts = _collectPastWeekPoints(
                  cogList.map(
                    (c) => (
                      timestamp: c.createdAt != null
                          ? DateTime.tryParse(c.createdAt!)
                          : null,
                      score: _normalizePct(c.acrfScore),
                    ),
                  ),
                  startInclusive: weekStart,
                  endExclusive: weekEndExclusive,
                );
                final avg = pts.isEmpty
                    ? null
                    : pts.fold<double>(0.0, (s, p) => s + p.score) / pts.length;
                return (avg: avg, points: pts, history: cogList);
              } catch (_) {
                return (
                  avg: null as double?,
                  points: const <({DateTime timestamp, double score})>[],
                  history: const <CognitiveSubmissionResult>[],
                );
              }
            }();

            final emoFuture = () async {
              try {
                final emoRecords = await EmotionalAssessmentService.fetchResidentAssessments(
                  residentId: row.id,
                  token: token,
                );
                final seenIds = <String>{};
                final entries = <({DateTime? timestamp, double? score})>[];
                final Map<String, dynamic> mergedReasons = {};
                String? latestFaceEmo;
                String? latestVoiceEmo;
                double? latestRisk;

                for (final rec in emoRecords) {
                  final idStr = rec['id']?.toString();
                  if (idStr != null && idStr.isNotEmpty) seenIds.add(idStr);
                  final ts = DateTime.tryParse(rec['timestamp']?.toString() ?? '');
                  final rawScore = rec['overallScore'] ?? rec['emotionalScore'];
                  entries.add((timestamp: ts, score: _normalizePct(rawScore)));
                  if (ts != null &&
                      !ts.toLocal().isBefore(weekStart) &&
                      ts.toLocal().isBefore(weekEndExclusive)) {
                    if (rec['negativeReasons'] is Map) {
                      (rec['negativeReasons'] as Map).forEach((k, v) {
                        mergedReasons[k.toString()] = v;
                      });
                    }
                  }
                }
                for (final live in EmotionalAssessmentService.liveElderSummariesNotifier.value) {
                  if (live['residentId']?.toString() != row.id.toString()) continue;
                  final bId = live['backendAssessmentId']?.toString();
                  final ts = DateTime.tryParse(live['timestamp']?.toString() ?? '');
                  if (ts != null &&
                      !ts.toLocal().isBefore(weekStart) &&
                      ts.toLocal().isBefore(weekEndExclusive)) {
                    if (live['negativeReasons'] is Map) {
                      (live['negativeReasons'] as Map).forEach((k, v) {
                        mergedReasons[k.toString()] = v;
                      });
                    }
                    latestFaceEmo ??= live['dominantFaceEmotion']?.toString();
                    latestVoiceEmo ??= live['voiceEmotion']?.toString();
                    latestRisk ??= (live['lonelinessRisk'] as num?)?.toDouble();
                  }
                  if (bId != null && seenIds.contains(bId)) continue;
                  final rawScore = live['wellnessScore'];
                  entries.add((timestamp: ts, score: _normalizePct(rawScore)));
                }
                final pts = _collectPastWeekPoints(
                  entries,
                  startInclusive: weekStart,
                  endExclusive: weekEndExclusive,
                );
                final avg = pts.isEmpty
                    ? null
                    : pts.fold<double>(0.0, (s, p) => s + p.score) / pts.length;
                final Map<String, dynamic>? emoSummary =
                    (mergedReasons.isNotEmpty ||
                            latestFaceEmo != null ||
                            latestVoiceEmo != null ||
                            latestRisk != null)
                        ? {
                            'residentId': row.id,
                            'residentName': row.name,
                            'negativeReasons': mergedReasons,
                            'dominantFaceEmotion': latestFaceEmo,
                            'voiceEmotion': latestVoiceEmo,
                            'lonelinessRisk': latestRisk ?? 0.0,
                          }
                        : null;
                return (avg: avg, points: pts, summary: emoSummary);
              } catch (_) {
                return (
                  avg: null as double?,
                  points: const <({DateTime timestamp, double score})>[],
                  summary: null as Map<String, dynamic>?,
                );
              }
            }();

            final metaFuture = () async {
              try {
                final hist = await MetabolicRiskService.fetchHistoryPage(
                  residentId: row.id,
                  page: 0,
                  size: 20,
                  token: token,
                );
                final sevenDayItems = hist.items
                    .where((m) =>
                        m.createdAt != null &&
                        !m.createdAt!.toLocal().isBefore(weekStart) &&
                        m.createdAt!.toLocal().isBefore(weekEndExclusive))
                    .toList();
                final pts = _collectPastWeekPoints(
                  sevenDayItems.map(
                    (m) => (
                      timestamp: m.createdAt,
                      score: _scoreForMetabolicRecord(m),
                    ),
                  ),
                  startInclusive: weekStart,
                  endExclusive: weekEndExclusive,
                );
                final avg = pts.isEmpty
                    ? null
                    : pts.fold<double>(0.0, (s, p) => s + p.score) / pts.length;
                return (
                  latest: sevenDayItems.isNotEmpty ? sevenDayItems.first : null,
                  avg: avg,
                  count: sevenDayItems.length,
                  points: pts,
                );
              } catch (_) {
                return (
                  latest: null as MetabolicAssessmentRecord?,
                  avg: null as double?,
                  count: 0,
                  points: const <({DateTime timestamp, double score})>[],
                );
              }
            }();

            final cogRes = await cogFuture;
            cogHistoryByResident[row.id] = cogRes.history;
            final emoRes = await emoFuture;
            final metaRes = await metaFuture;

            final cogSevenDay = cogRes.avg;
            final emoSevenDay = emoRes.avg;
            final latestMeta7 = metaRes.latest;
            final metaSevenDay = metaRes.avg;
            final metaCount7 = metaRes.count;

            final hasAnySevenDay =
                cogSevenDay != null || emoSevenDay != null || metaSevenDay != null;

            return _ResidentAnalyticsRow(
              id: row.id,
              name: row.name,
              age: row.age,
              roomNumber: row.roomNumber,
              elderHomeName: row.elderHomeName,
              elderHomeId: row.elderHomeId,
              avatarUrl: row.avatarUrl,
              cognitiveScore: cogSevenDay,
              emotionalScore: emoSevenDay,
              backendRiskLevel: hasAnySevenDay ? row.backendRiskLevel : null,
              lastAssessmentDate: row.lastAssessmentDate,
              latestMetabolic: latestMeta7,
              metabolicSevenDayAvg: metaSevenDay,
              metabolicScreeningCount: metaCount7,
              cognitiveHistory7d: cogRes.points,
              emotionalHistory7d: emoRes.points,
              metabolicHistory7d: metaRes.points,
              weeklyEmotionalSummary: emoRes.summary,
            );
          }),
        );
        await emotionalSyncFuture;
        final enriched = await enrichedFuture;

        if (mounted) {
          setState(() {
            _residents = enriched;
            _cognitiveHistoryByResident = cogHistoryByResident;
            _isLoadingMetabolic = false;
            _lastUpdatedAt = DateTime.now();
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isLoadingMetabolic = false;
          _errorMessage = 'Could not load live analytics data. Please try refreshing.';
        });
      }
    }
  }

  // ---------- Computed Aggregates ----------
  double? get _avgCognitive {
    final vals = _residents.where((r) => r.cognitiveScore != null).map((r) => r.cognitiveScore!).toList();
    if (vals.isEmpty) return null;
    return vals.reduce((a, b) => a + b) / vals.length;
  }

  double? get _avgEmotional {
    final vals = _residents.where((r) => r.emotionalScore != null).map((r) => r.emotionalScore!).toList();
    if (vals.isEmpty) return null;
    return vals.reduce((a, b) => a + b) / vals.length;
  }

  double? get _avgMetabolicHealth {
    final vals = _residents.where((r) => r.metabolicHealthScore != null).map((r) => r.metabolicHealthScore!).toList();
    if (vals.isEmpty) return null;
    return vals.reduce((a, b) => a + b) / vals.length;
  }

  double? get _compositeFacilityIndex {
    final parts = <double>[
      ?_avgCognitive,
      ?_avgEmotional,
      ?_avgMetabolicHealth,
    ];
    if (parts.isEmpty) return null;
    return parts.reduce((a, b) => a + b) / parts.length;
  }

  int get _metabolicScreenedCount => _residents.where((r) => r.latestMetabolic != null).length;
  int get _totalMetabolicScreenings =>
      _residents.fold<int>(0, (sum, r) => sum + r.metabolicScreeningCount);

  ({int high, int mod, int low, int unscreened}) _riskBreakdownForLens(_AnalyticsLens lens) {
    int high = 0, mod = 0, low = 0, unscreened = 0;
    for (final r in _residents) {
      String tier;
      switch (lens) {
        case _AnalyticsLens.all:
          tier = r.compositePriority;
          break;
        case _AnalyticsLens.cognitive:
          tier = r.cognitiveTier;
          break;
        case _AnalyticsLens.emotional:
          tier = r.emotionalTier;
          break;
        case _AnalyticsLens.metabolic:
          final mt = r.metabolicWorstTier;
          tier = mt == null
              ? 'UNSCREENED'
              : (mt == 'high' ? 'HIGH' : (mt == 'watch' ? 'MODERATE' : 'LOW'));
          break;
      }
      if (tier == 'HIGH') {
        high++;
      } else if (tier == 'MODERATE') {
        mod++;
      } else if (tier == 'LOW') {
        low++;
      } else {
        unscreened++;
      }
    }
    return (high: high, mod: mod, low: low, unscreened: unscreened);
  }

  ({int screened, int high, int watch, int low, double? avgProb}) _metabolicOutcomeStats(String key) {
    int screened = 0, high = 0, watch = 0, low = 0;
    final probs = <double>[];
    for (final r in _residents) {
      final o = r.outcomeFor(key);
      if (o == null) continue;
      screened++;
      if (o.probability != null) probs.add(o.probability!.clamp(0.0, 1.0));
      final t = (o.riskTier ?? '').toLowerCase();
      if (t == 'high') {
        high++;
      } else if (t == 'watch' || t == 'moderate') {
        watch++;
      } else {
        low++;
      }
    }
    final avgProb = probs.isEmpty ? null : (probs.reduce((a, b) => a + b) / probs.length);
    return (screened: screened, high: high, watch: watch, low: low, avgProb: avgProb);
  }

  List<_ResidentAnalyticsRow> get _filteredMatrixResidents {
    return _residents.where((r) {
      if (_matrixFilter == 'HIGH' && r.compositePriority != 'HIGH') return false;
      if (_matrixFilter == 'MODERATE' && r.compositePriority != 'MODERATE') return false;
      if (_matrixFilter == 'LOW' && r.compositePriority != 'LOW') return false;
      if (_matrixFilter == 'NEEDS_META' && r.latestMetabolic != null) return false;
      if (_searchQuery.isNotEmpty) {
        final hay = '${r.name} ${r.roomNumber} #${r.id} ${r.elderHomeName}'.toLowerCase();
        if (!hay.contains(_searchQuery)) return false;
      }
      return true;
    }).toList()
      ..sort((a, b) {
        int rank(String p) => p == 'HIGH' ? 0 : (p == 'MODERATE' ? 1 : (p == 'UNSCREENED' ? 2 : 3));
        final cmp = rank(a.compositePriority).compareTo(rank(b.compositePriority));
        if (cmp != 0) return cmp;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
  }

  // ---------- Executive Report Text Builder ----------
  String _buildExecutiveSummaryText(bool isSi, String facilityName) {
    final allStats = _riskBreakdownForLens(_AnalyticsLens.all);
    final cogAvg = _avgCognitive != null ? '${_avgCognitive!.toStringAsFixed(1)}%' : '--';
    final emoAvg = _avgEmotional != null ? '${_avgEmotional!.toStringAsFixed(1)}%' : '--';
    final metaAvg = _avgMetabolicHealth != null ? '${_avgMetabolicHealth!.toStringAsFixed(1)}%' : '--';
    final compAvg = _compositeFacilityIndex != null ? '${_compositeFacilityIndex!.toStringAsFixed(1)}%' : '--';
    final dm = _metabolicOutcomeStats('diabetes');
    final cvd = _metabolicOutcomeStats('cvd');
    final fl = _metabolicOutcomeStats('fatty_liver');

    final buf = StringBuffer();
    if (isSi) {
      buf.writeln('CAREVORA — සෞඛ්‍ය වාර්තා සාරාංශය');
      buf.writeln('මධ්‍යස්ථානය: $facilityName');
      buf.writeln('මුළු නේවාසිකයින්: ${_residents.length} | සමස්ත සෞඛ්‍ය ලකුණු: $compAvg');
      buf.writeln('--------------------------------------------------');
      buf.writeln('1. මතක සෞඛ්‍යය (Cognitive) සාමාන්‍යය: $cogAvg');
      buf.writeln('2. මානසික සුවය (Emotional) සාමාන්‍යය: $emoAvg');
      buf.writeln('3. ශරීර සෞඛ්‍යය (Metabolic) ලකුණු: $metaAvg (පරීක්ෂා කළ: $_metabolicScreenedCount/${_residents.length})');
      buf.writeln('   • දියවැඩියාව: ඉහළ ${dm.high} | අවධානය ${dm.watch} | අඩු ${dm.low}');
      buf.writeln('   • හෘද සෞඛ්‍යය: ඉහළ ${cvd.high} | අවධානය ${cvd.watch} | අඩු ${cvd.low}');
      buf.writeln('   • අක්මාවේ මේදය: ඉහළ ${fl.high} | අවධානය ${fl.watch} | අඩු ${fl.low}');
      buf.writeln('--------------------------------------------------');
      buf.writeln('අවදානම් සාරාංශය: ඉහළ අවදානම් ${allStats.high} | අවධානයට ${allStats.mod} | හොඳ තත්ත්වයේ ${allStats.low}');
    } else {
      buf.writeln('CAREVORA — FACILITY HEALTH SUMMARY REPORT');
      buf.writeln('Care Home: $facilityName');
      buf.writeln('Total Residents: ${_residents.length} | Overall Health Score: $compAvg');
      buf.writeln('--------------------------------------------------');
      buf.writeln('1. Cognitive Health Avg: $cogAvg');
      buf.writeln('2. Emotional Health Avg: $emoAvg');
      buf.writeln('3. Metabolic Health Score: $metaAvg (Checked: $_metabolicScreenedCount/${_residents.length})');
      buf.writeln('   • Diabetes Risk: High ${dm.high} | Watch ${dm.watch} | Low ${dm.low}');
      buf.writeln('   • Heart Health Risk: High ${cvd.high} | Watch ${cvd.watch} | Low ${cvd.low}');
      buf.writeln('   • Fatty Liver Risk: High ${fl.high} | Watch ${fl.watch} | Low ${fl.low}');
      buf.writeln('--------------------------------------------------');
      buf.writeln('Risk Summary: High Risk ${allStats.high} | Needs Watch ${allStats.mod} | Doing Well ${allStats.low}');
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider).state;
    final currentToken = auth.token;
    if (currentToken != null &&
        currentToken.isNotEmpty &&
        currentToken != _lastFetchedToken &&
        !_isLoading) {
      _lastFetchedToken = currentToken;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fetchAllAnalytics();
      });
    }
    final isSi = ref.watch(languageProvider).isSinhala;
    final facilityName = _residents.isNotEmpty
        ? _residents.first.elderHomeName
        : (auth.elderHomeName?.trim().isNotEmpty == true
            ? auth.elderHomeName!.trim()
            : 'Serenity Elder Home');

    return Stack(
      children: [
        // Unique animated analytics constellation & pulse backdrop (strictly behind content)
        const Positioned.fill(
          child: IgnorePointer(
            child: _ReportsAnalyticsBackdrop(),
          ),
        ),
        SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1280),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildExecutiveHeader(facilityName, isSi),
                  const SizedBox(height: 18),
                  _buildDomainLensSwitcher(isSi),
                  const SizedBox(height: 18),
                  if (_isLoading)
                    _buildLoadingState(isSi)
                  else if (_errorMessage != null)
                    _buildErrorCard(isSi)
                  else ...[
                    _buildKpiBentoRow(isSi),
                    const SizedBox(height: 38),
                    _buildChartsRow(isSi),
                    if (_lens == _AnalyticsLens.all || _lens == _AnalyticsLens.metabolic) ...[
                      const SizedBox(height: 20),
                      _buildMetabolicDeepDiveSection(isSi),
                    ],
                    if (_lens == _AnalyticsLens.all) ...[
                      const SizedBox(height: 22),
                      _buildResidentClinicalMatrix(isSi),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ============================================================================
  // 1. EXECUTIVE COMMAND HEADER (Distinct Deep Slate-Ocean-Teal Aesthetic)
  // ============================================================================
  Widget _buildExecutiveHeader(String facilityName, bool isSi) {
    final timeStr = _lastUpdatedAt != null
        ? '${_lastUpdatedAt!.hour.toString().padLeft(2, '0')}:${_lastUpdatedAt!.minute.toString().padLeft(2, '0')}'
        : '--:--';

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFF312E81),
            Color(0xFF6D28D9),
            Color(0xFF0D9488),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4F46E5).withValues(alpha: 0.22),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 18,
        runSpacing: 16,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2DD4BF).withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFF2DD4BF).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(LucideIcons.sparkles, size: 13, color: Color(0xFF5EEAD4)),
                          const SizedBox(width: 6),
                          Text(
                            isSi
                                ? 'සෞඛ්‍ය වාර්තා • $facilityName'
                                : 'HEALTH REPORTS • $facilityName',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFCCFBF1),
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFF34D399),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isSi ? 'යාවත්කාලීන $timeStr' : 'Updated $timeStr',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF6366F1), Color(0xFF14B8A6)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(LucideIcons.barChart3, color: Colors.white, size: 24),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isSi ? 'ප්‍රගති පුවරුව' : 'Analytics Dashboard',
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isSi
                                ? 'සියලුම නේවාසිකයින්ගේ මතකය, මානසික සුවය සහ ශරීර සෞඛ්‍යය (දියවැඩියාව, හෘද රෝග, අක්මාව) එකම තැනකින් සරලව බලන්න.'
                                : 'Easy overview of Cognitive, Emotional, and Metabolic (Diabetes, Heart & Liver) health for all residents.',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.white.withValues(alpha: 0.82),
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (ref.read(authProvider).state.isCaregiver)
                OutlinedButton.icon(
                  onPressed: () {
                    final auth = ref.read(authProvider).state;
                    CaregiverGreetingVoice.speakWelcome(
                      userName: auth.userName,
                      isSinhala: isSi,
                    );
                  },
                  icon: const Icon(LucideIcons.volume2, size: 15),
                  label: Text(
                    CaregiverGreetingVoice.shortGreetingLabel(isSinhala: isSi),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.35),
                    ),
                    backgroundColor: Colors.white.withValues(alpha: 0.14),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ElevatedButton.icon(
                onPressed: _residents.isEmpty
                    ? null
                    : () => _openFacilityReportDialog(facilityName, isSi),
                icon: const Icon(LucideIcons.fileText, size: 16),
                label: Text(isSi ? 'සමස්ත වාර්තාව' : 'Summary Report'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF4F46E5),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _isLoading ? null : _fetchAllAnalytics,
                icon: _isLoadingMetabolic
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(LucideIcons.refreshCw, size: 15),
                label: Text(isSi ? 'නැවුම් කරන්න' : 'Refresh'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.35)),
                  padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // 2. INTERACTIVE 4-LENS SWITCHER RIBBON
  // ============================================================================
  Widget _buildDomainLensSwitcher(bool isSi) {
    final tabs = [
      (
        lens: _AnalyticsLens.all,
        label: isSi ? 'සියල්ල (3ම)' : 'All Areas',
        icon: LucideIcons.layers,
        color: const Color(0xFF4F46E5),
      ),
      (
        lens: _AnalyticsLens.cognitive,
        label: isSi ? 'මතකය' : 'Cognitive',
        icon: LucideIcons.brain,
        color: _cogColor,
      ),
      (
        lens: _AnalyticsLens.emotional,
        label: isSi ? 'මානසික සුවය' : 'Emotional',
        icon: LucideIcons.heartPulse,
        color: _emoColor,
      ),
      (
        lens: _AnalyticsLens.metabolic,
        label: isSi ? 'ශරීර සෞඛ්‍යය' : 'Metabolic',
        icon: LucideIcons.activity,
        color: _metaColor,
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 640;
          final items = tabs.map((t) {
            final selected = _lens == t.lens;
            final pill = InkWell(
              onTap: () => setState(() => _lens = t.lens),
              borderRadius: BorderRadius.circular(13),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: selected ? t.color : Colors.transparent,
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: t.color.withValues(alpha: 0.28),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: isCompact ? MainAxisSize.min : MainAxisSize.max,
                  children: [
                    Icon(
                      t.icon,
                      size: 16,
                      color: selected ? Colors.white : t.color,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        t.label,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: selected ? Colors.white : const Color(0xFF334155),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
            return isCompact ? pill : Expanded(child: pill);
          }).toList();

          if (isCompact) {
            return Wrap(spacing: 6, runSpacing: 6, children: items);
          }
          return Row(children: items);
        },
      ),
    );
  }

  // ============================================================================
  // 3. 4-CARD BENTO KPI ROW (Radial Gauge + 3 Domain Pulses)
  // ============================================================================
  Widget _buildKpiBentoRow(bool isSi) {
    final comp = _compositeFacilityIndex;
    final cogAvg = _avgCognitive;
    final emoAvg = _avgEmotional;
    final metaAvg = _avgMetabolicHealth;
    final cogStats = _riskBreakdownForLens(_AnalyticsLens.cognitive);
    final emoStats = _riskBreakdownForLens(_AnalyticsLens.emotional);
    final metaStats = _riskBreakdownForLens(_AnalyticsLens.metabolic);

    final pastWeek = _pastMonSunWeekRange();
    final startDay = pastWeek.start;
    final endDay = pastWeek.endInclusive;
    final weekRangeLabel =
        '${startDay.day} ${_monthShort(startDay.month)} – ${endDay.day} ${_monthShort(endDay.month)} ${endDay.year}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildWeeklyOverallBanner(
          score: comp,
          weekRangeLabel: weekRangeLabel,
          isSi: isSi,
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 1060
                ? 4
                : (constraints.maxWidth >= 640 ? 2 : 1);
            final cardWidth = (constraints.maxWidth - (cols - 1) * 14) / cols;

            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: [
                // Card 1: Composite Wellness Index Gauge
                SizedBox(
                  width: cardWidth,
                  child: _buildCompositeGaugeCard(comp, weekRangeLabel, isSi),
                ),
                // Card 2: Cognitive Domain Pulse
                SizedBox(
                  width: cardWidth,
                  child: _buildDomainPulseCard(
                    title: isSi ? 'මතක සෞඛ්‍යය' : 'Cognitive Health',
                    subtitle: isSi
                        ? 'පරීක්ෂා කළ: ${_residents.length - cogStats.unscreened} / ${_residents.length}'
                        : 'Checked: ${_residents.length - cogStats.unscreened} of ${_residents.length}',
                    metricValue: cogAvg != null ? '${cogAvg.toStringAsFixed(1)}%' : '--',
                    metricCaption: isSi ? 'සාමාන්‍ය ලකුණු' : 'Avg Score',
                    icon: LucideIcons.brain,
                    accent: _cogColor,
                    high: cogStats.high,
                    mod: cogStats.mod,
                    low: cogStats.low,
                    isActive: _lens == _AnalyticsLens.cognitive,
                    onTap: () => setState(() => _lens = _AnalyticsLens.cognitive),
                    isSi: isSi,
                  ),
                ),
                // Card 3: Emotional Domain Pulse
                SizedBox(
                  width: cardWidth,
                  child: _buildDomainPulseCard(
                    title: isSi ? 'මානසික සුවය' : 'Emotional Health',
                    subtitle: isSi
                        ? 'පරීක්ෂා කළ: ${_residents.length - emoStats.unscreened} / ${_residents.length}'
                        : 'Checked: ${_residents.length - emoStats.unscreened} of ${_residents.length}',
                    metricValue: emoAvg != null ? '${emoAvg.toStringAsFixed(1)}%' : '--',
                    metricCaption: isSi ? 'සාමාන්‍ය ලකුණු' : 'Avg Score',
                    icon: LucideIcons.heartPulse,
                    accent: _emoColor,
                    high: emoStats.high,
                    mod: emoStats.mod,
                    low: emoStats.low,
                    isActive: _lens == _AnalyticsLens.emotional,
                    onTap: () => setState(() => _lens = _AnalyticsLens.emotional),
                    isSi: isSi,
                  ),
                ),
                // Card 4: Metabolic Domain Pulse
                SizedBox(
                  width: cardWidth,
                  child: _buildDomainPulseCard(
                    title: isSi ? 'ශරීර සෞඛ්‍යය' : 'Metabolic Health',
                    subtitle: _isLoadingMetabolic
                        ? (isSi ? 'වාර්තා ලබාගනිමින්...' : 'Loading checkups...')
                        : (isSi
                            ? 'පරීක්ෂා කළ: $_metabolicScreenedCount / ${_residents.length}'
                            : 'Checked: $_metabolicScreenedCount of ${_residents.length} ($_totalMetabolicScreenings checks)'),
                    metricValue: metaAvg != null ? '${metaAvg.toStringAsFixed(0)}%' : '--',
                    metricCaption: isSi ? 'සෞඛ්‍ය ලකුණු' : 'Health Score',
                    icon: LucideIcons.activity,
                    accent: _metaColor,
                    high: metaStats.high,
                    mod: metaStats.mod,
                    low: metaStats.low,
                    isActive: _lens == _AnalyticsLens.metabolic,
                    onTap: () => setState(() => _lens = _AnalyticsLens.metabolic),
                    isSi: isSi,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildWeeklyOverallBanner({
    required double? score,
    required String weekRangeLabel,
    required bool isSi,
  }) {
    final pct = (score ?? 0.0).clamp(0.0, 100.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFF5F3FF), Color(0xFFFFFFFF), Color(0xFFF0FDFA)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF818CF8).withValues(alpha: 0.45), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4F46E5).withValues(alpha: 0.07),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 760;
          final leftInfo = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF4F46E5), Color(0xFF0D9488)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(LucideIcons.calendarRange, size: 19, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isSi
                          ? 'සමස්ත සෞඛ්‍ය ලකුණු — සියලුම නේවාසිකයින්ගේ සති 1 සාමාන්‍යය'
                          : 'Overall Health Score — All Residents 1-Week Average',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isSi
                          ? 'සියලුම නේවාසිකයින් ${_residents.length} දෙනාගේ අවසන් දින 7 ($weekRangeLabel) සාමාන්‍ය අගය'
                          : 'Combined 7-day average across all ${_residents.length} residents from $weekRangeLabel',
                      style: const TextStyle(
                        fontSize: 11.8,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

          final rightPills = Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFC7D2FE)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.calendar, size: 13.5, color: Color(0xFF4F46E5)),
                    const SizedBox(width: 6),
                    Text(
                      weekRangeLabel,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF3730A3),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.users, size: 13.5, color: Color(0xFF64748B)),
                    const SizedBox(width: 5),
                    Text(
                      isSi ? 'නේවාසිකයින් ${_residents.length}' : '${_residents.length} Elders',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF4F46E5), Color(0xFF0D9488)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      isSi ? 'සතියේ සාමාන්‍යය' : 'Weekly Avg',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.88),
                      ),
                    ),
                    Text(
                      score != null ? '${pct.toStringAsFixed(0)}%' : '--',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

          if (isWide) {
            return Row(
              children: [
                Expanded(child: leftInfo),
                const SizedBox(width: 14),
                rightPills,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              leftInfo,
              const SizedBox(height: 10),
              rightPills,
            ],
          );
        },
      ),
    );
  }

  Widget _buildCompositeGaugeCard(double? score, String weekRangeLabel, bool isSi) {
    final pct = (score ?? 0.0).clamp(0.0, 100.0);
    final Color ringColor = score == null
        ? const Color(0xFF94A3B8)
        : (pct >= 75 ? _lowColor : (pct >= 55 ? _modColor : _highColor));
    final String statusText = score == null
        ? (isSi ? 'දත්ත නැත' : 'No Data')
        : (pct >= 75
            ? (isSi ? 'හොඳ තත්ත්වයේ' : 'Doing Well')
            : (pct >= 55
                ? (isSi ? 'අවධානයට' : 'Needs Watch')
                : (isSi ? 'ඉක්මන් අවධානය' : 'Needs Care')));

    return InkWell(
      onTap: () => setState(() => _lens = _AnalyticsLens.all),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFF5F3FF), Color(0xFFEEF2FF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: _lens == _AnalyticsLens.all
                ? const Color(0xFF4F46E5)
                : const Color(0xFFDDD6FE),
            width: _lens == _AnalyticsLens.all ? 1.8 : 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF4F46E5).withValues(alpha: 0.10),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            SizedBox(
              width: 72,
              height: 72,
              child: CustomPaint(
                painter: _RadialGaugePainter(
                  fraction: score == null ? 0.0 : pct / 100.0,
                  color: ringColor,
                  trackColor: const Color(0xFFCBD5E1).withValues(alpha: 0.55),
                ),
                child: Center(
                  child: Text(
                    score != null ? '${pct.toStringAsFixed(0)}%' : '--',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isSi ? 'සමස්ත සෞඛ්‍ය ලකුණු' : 'Overall Health Score',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: ringColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      statusText,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: ringColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isSi
                        ? 'නේවාසිකයින් ${_residents.length} • සති 1 සාමාන්‍යය'
                        : '${_residents.length} elders • 1-Week Avg',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    weekRangeLabel,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF4F46E5),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDomainPulseCard({
    required String title,
    required String subtitle,
    required String metricValue,
    required String metricCaption,
    required IconData icon,
    required Color accent,
    required int high,
    required int mod,
    required int low,
    required bool isActive,
    required VoidCallback onTap,
    required bool isSi,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isActive ? accent : const Color(0xFFE2E8F0),
              width: isActive ? 1.8 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: isActive ? 0.14 : 0.05),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(height: 4, color: accent),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(icon, size: 18, color: accent),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              Text(
                                subtitle,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              metricValue,
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w900,
                                color: accent,
                              ),
                            ),
                            Text(
                              metricCaption,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Stacked proportional risk bar
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: SizedBox(
                        height: 7,
                        child: Row(
                          children: [
                            if (low > 0)
                              Expanded(
                                flex: low,
                                child: Container(color: _lowColor),
                              ),
                            if (mod > 0)
                              Expanded(
                                flex: mod,
                                child: Container(color: _modColor),
                              ),
                            if (high > 0)
                              Expanded(
                                flex: high,
                                child: Container(color: _highColor),
                              ),
                            if (low + mod + high == 0)
                              Expanded(
                                child: Container(color: const Color(0xFFE2E8F0)),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _buildMicroCount(isSi ? 'හොඳයි' : 'Good', low, _lowColor),
                        _buildMicroCount(isSi ? 'මධ්‍යම' : 'Watch', mod, _modColor),
                        _buildMicroCount(isSi ? 'ඉහළ' : 'High', high, _highColor),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMicroCount(String label, int count, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          '$label: $count',
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF475569),
          ),
        ),
      ],
    );
  }

  // ============================================================================
  // 4. INTERACTIVE CHARTS ROW (Grouped Bar Chart + Risk Distribution Donut)
  // ============================================================================
  Widget _buildChartsRow(bool isSi) {
    if (_lens == _AnalyticsLens.cognitive) {
      return _buildCognitiveFourChartsSection(isSi);
    }
    if (_lens == _AnalyticsLens.emotional) {
      return _buildEmotionalFourChartsSection(isSi);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 900;
        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: _buildResidentComparisonBarCard(isSi)),
              const SizedBox(width: 16),
              Expanded(flex: 4, child: _buildRiskDonutCard(isSi)),
            ],
          );
        }
        return Column(
          children: [
            _buildResidentComparisonBarCard(isSi),
            const SizedBox(height: 16),
            _buildRiskDonutCard(isSi),
          ],
        );
      },
    );
  }

  String _monthShort(int m) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return (m >= 1 && m <= 12) ? months[m - 1] : '';
  }

  String _formatDateRange(DateTime start, DateTime end) {
    if (start.month == end.month && start.year == end.year) {
      return '${start.day} – ${end.day} ${_monthShort(end.month)}';
    }
    return '${start.day} ${_monthShort(start.month)} – ${end.day} ${_monthShort(end.month)}';
  }

  bool _summaryMatchesResident(Map<String, dynamic> s, _ResidentAnalyticsRow r) {
    final rawId = s['residentId']?.toString().trim() ?? '';
    if (rawId.isNotEmpty && rawId != '-') {
      return rawId == '${r.id}';
    }
    final sName = (s['residentName']?.toString() ?? '').trim().toLowerCase();
    final rName = r.name.trim().toLowerCase();
    return sName.isNotEmpty && sName == rName;
  }

  _EmotionalScoresSnapshot _computeEmotionalSnapshot(
    _ResidentAnalyticsRow r,
    List<Map<String, dynamic>> allSummaries,
    DateTime selectedDailyDate,
  ) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final thisMonday = today.subtract(Duration(days: today.weekday - 1));
    final prevMonday = thisMonday.subtract(const Duration(days: 7));
    final prevSunday = thisMonday.subtract(const Duration(days: 1));
    final rollingStart = today.subtract(const Duration(days: 6));

    final Map<DateTime, List<Map<String, dynamic>>> dailySessionMap = {};
    final Map<DateTime, List<double>> dailyMap = {};
    for (final s in allSummaries) {
      if (!_summaryMatchesResident(s, r)) continue;
      final ts = DateTime.tryParse(s['timestamp']?.toString().trim() ?? '')?.toLocal();
      final score = (s['wellnessScore'] as num?)?.toDouble();
      if (ts == null || score == null) continue;
      final dayKey = DateTime(ts.year, ts.month, ts.day);
      dailyMap.putIfAbsent(dayKey, () => []).add(score.clamp(0.0, 100.0));
      dailySessionMap.putIfAbsent(dayKey, () => []).add(s);
    }

    final Map<DateTime, double> dailyAvgs = {
      for (final entry in dailyMap.entries)
        entry.key: double.parse(
          (entry.value.reduce((a, b) => a + b) / entry.value.length).toStringAsFixed(1),
        ),
    };

    // 1. Selected Day End-of-Day Final Score: strictly residents active on selectedDailyDate (no stale fallback)
    final targetDay = DateTime(
      selectedDailyDate.year,
      selectedDailyDate.month,
      selectedDailyDate.day,
    );
    double? dailyFinalScore;
    DateTime? dailyDate;
    int dailySessionCount = 0;
    bool dailyUsesMultimodalSessions = false;
    List<Map<String, dynamic>> dailySessions = const [];

    if (dailyAvgs.containsKey(targetDay)) {
      final rawDaySessions = List<Map<String, dynamic>>.from(
        dailySessionMap[targetDay] ?? const [],
      )..sort((a, b) {
          final dtA = DateTime.tryParse(a['timestamp']?.toString() ?? '') ??
              DateTime.fromMillisecondsSinceEpoch(0);
          final dtB = DateTime.tryParse(b['timestamp']?.toString() ?? '') ??
              DateTime.fromMillisecondsSinceEpoch(0);
          return dtA.compareTo(dtB);
        });
      dailyDate = targetDay;
      dailyFinalScore = dailyAvgs[targetDay];
      dailySessionCount = rawDaySessions.length;
      dailyUsesMultimodalSessions = true;
      dailySessions = rawDaySessions;
    }

    // 2. 7-Day Weekly Final Score: Previous week (Mon-Sun) if assessed, else past 7 rolling days
    double? weeklyFinalScore;
    int weeklyActiveDays = 0;
    String weeklyRangeLabel = _formatDateRange(prevMonday, prevSunday);

    final prevWeekDays = dailyAvgs.keys
        .where((d) => !d.isBefore(prevMonday) && !d.isAfter(prevSunday))
        .toList();
    if (prevWeekDays.isNotEmpty) {
      final total = prevWeekDays.map((d) => dailyAvgs[d]!).reduce((a, b) => a + b);
      weeklyFinalScore = double.parse((total / prevWeekDays.length).toStringAsFixed(1));
      weeklyActiveDays = prevWeekDays.length;
      weeklyRangeLabel = _formatDateRange(prevMonday, prevSunday);
    } else {
      final rollingDays = dailyAvgs.keys
          .where((d) => !d.isBefore(rollingStart) && !d.isAfter(today))
          .toList();
      if (rollingDays.isNotEmpty) {
        final total = rollingDays.map((d) => dailyAvgs[d]!).reduce((a, b) => a + b);
        weeklyFinalScore = double.parse((total / rollingDays.length).toStringAsFixed(1));
        weeklyActiveDays = rollingDays.length;
        weeklyRangeLabel = _formatDateRange(rollingStart, today);
      }
    }

    return _EmotionalScoresSnapshot(
      dailyFinalScore: dailyFinalScore,
      dailyDate: dailyDate,
      dailySessionCount: dailySessionCount,
      dailyUsesMultimodalSessions: dailyUsesMultimodalSessions,
      dailySessions: dailySessions,
      weeklyFinalScore: weeklyFinalScore,
      weeklyActiveDays: weeklyActiveDays,
      weeklyRangeLabel: weeklyRangeLabel,
    );
  }

  ({int high, int mod, int low, int unscreened}) _emotionalTierStats(
    Iterable<double?> scores,
  ) {
    int high = 0, mod = 0, low = 0, unscreened = 0;
    for (final s in scores) {
      if (s == null) {
        unscreened++;
      } else if (s < 50.0) {
        high++;
      } else if (s < 70.0) {
        mod++;
      } else {
        low++;
      }
    }
    return (high: high, mod: mod, low: low, unscreened: unscreened);
  }

  // ============================================================================
  // COGNITIVE 4-CHART DAILY + WEEKLY SECTION (100% Real DB Data)
  // ============================================================================
  double? _extractCognitiveSessionScore(CognitiveSubmissionResult c) {
    final acrf = _normalizePct(c.acrfScore);
    if (acrf != null) return acrf;
    final domains = <double>[
      if (_normalizePct(c.orientation) != null) _normalizePct(c.orientation)!,
      if (_normalizePct(c.memory) != null) _normalizePct(c.memory)!,
      if (_normalizePct(c.attention) != null) _normalizePct(c.attention)!,
      if (_normalizePct(c.recall) != null) _normalizePct(c.recall)!,
      if (_normalizePct(c.reasoning) != null) _normalizePct(c.reasoning)!,
    ];
    if (domains.isEmpty) return null;
    return domains.reduce((a, b) => a + b) / domains.length;
  }

  DateTime? _latestAssessedCognitiveDate() {
    final map = _cognitiveHistoryByResident;
    if (map == null || map.isEmpty) return null;
    DateTime? latest;
    for (final list in map.values) {
      for (final c in list) {
        if (_extractCognitiveSessionScore(c) == null) continue;
        final ts = c.createdAt != null
            ? DateTime.tryParse(c.createdAt!)?.toLocal()
            : null;
        if (ts == null) continue;
        final day = DateTime(ts.year, ts.month, ts.day);
        if (latest == null || day.isAfter(latest)) {
          latest = day;
        }
      }
    }
    return latest;
  }

  _CognitiveScoresSnapshot _computeCognitiveSnapshot(
    _ResidentAnalyticsRow r,
    List<CognitiveSubmissionResult> history,
    DateTime selectedDailyDate,
    DateTime weekStart,
    DateTime weekEnd,
  ) {
    final Map<DateTime, List<CognitiveSubmissionResult>> dailySessionMap = {};
    final Map<DateTime, List<double>> dailyMap = {};

    for (final c in history) {
      final ts = c.createdAt != null
          ? DateTime.tryParse(c.createdAt!)?.toLocal()
          : null;
      final score = _extractCognitiveSessionScore(c);
      if (ts == null || score == null) continue;
      final dayKey = DateTime(ts.year, ts.month, ts.day);
      dailyMap.putIfAbsent(dayKey, () => []).add(score.clamp(0.0, 100.0));
      dailySessionMap.putIfAbsent(dayKey, () => []).add(c);
    }

    final Map<DateTime, double> dailyAvgs = {
      for (final entry in dailyMap.entries)
        entry.key: double.parse(
          (entry.value.reduce((a, b) => a + b) / entry.value.length)
              .toStringAsFixed(1),
        ),
    };

    // 1. Selected Day End-of-Day Cognitive Final Score
    final targetDay = DateTime(
      selectedDailyDate.year,
      selectedDailyDate.month,
      selectedDailyDate.day,
    );
    double? dailyFinalScore;
    DateTime? dailyDate;
    int dailySessionCount = 0;
    List<CognitiveSubmissionResult> dailySessions = const [];

    if (dailyAvgs.containsKey(targetDay)) {
      final rawDaySessions = List<CognitiveSubmissionResult>.from(
        dailySessionMap[targetDay] ?? const [],
      )..sort((a, b) {
          final dtA = a.createdAt != null
              ? (DateTime.tryParse(a.createdAt!) ??
                  DateTime.fromMillisecondsSinceEpoch(0))
              : DateTime.fromMillisecondsSinceEpoch(0);
          final dtB = b.createdAt != null
              ? (DateTime.tryParse(b.createdAt!) ??
                  DateTime.fromMillisecondsSinceEpoch(0))
              : DateTime.fromMillisecondsSinceEpoch(0);
          return dtA.compareTo(dtB);
        });
      dailyDate = targetDay;
      dailyFinalScore = dailyAvgs[targetDay];
      dailySessionCount = rawDaySessions.length;
      dailySessions = rawDaySessions;
    }

    // 2. Weekly Calendar Window (Mon-Sun), matching Weekly Cognitive Wellness
    double? weeklyFinalScore;
    int weeklyActiveDays = 0;
    final String weeklyRangeLabel = _formatDateRange(weekStart, weekEnd);

    final weekDays = dailyAvgs.keys
        .where((d) => !d.isBefore(weekStart) && !d.isAfter(weekEnd))
        .toList();
    if (weekDays.isNotEmpty) {
      final total = weekDays.map((d) => dailyAvgs[d]!).reduce((a, b) => a + b);
      weeklyFinalScore =
          double.parse((total / weekDays.length).toStringAsFixed(1));
      weeklyActiveDays = weekDays.length;
    }

    return _CognitiveScoresSnapshot(
      dailyFinalScore: dailyFinalScore,
      dailyDate: dailyDate,
      dailySessionCount: dailySessionCount,
      dailySessions: dailySessions,
      weeklyFinalScore: weeklyFinalScore,
      weeklyActiveDays: weeklyActiveDays,
      weeklyRangeLabel: weeklyRangeLabel,
    );
  }

  Widget _buildCognitiveFourChartsSection(bool isSi) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final minSelectableDate = today.subtract(const Duration(days: 365));

    final rawSelected = _effectiveCognitiveDailyDate;
    final selectedDate = DateTime(
      rawSelected.year,
      rawSelected.month,
      rawSelected.day,
    );

    final int weekOffset = _effectiveCognitiveWeekOffset;
    final thisMonday = today.subtract(Duration(days: today.weekday - 1));
    final weekStart = thisMonday.add(Duration(days: weekOffset * 7));
    final weekEnd = weekStart.add(const Duration(days: 6));
    final String weekRangeText = weekStart.year == weekEnd.year
        ? '${_formatDateRange(weekStart, weekEnd)} ${weekEnd.year}'
        : '${weekStart.day} ${_monthShort(weekStart.month)} ${weekStart.year} – ${weekEnd.day} ${_monthShort(weekEnd.month)} ${weekEnd.year}';

    final historyMap = _cognitiveHistoryByResident ?? const {};
    final Map<int, _CognitiveScoresSnapshot> snapshots = {
      for (final r in _residents)
        r.id: _computeCognitiveSnapshot(
          r,
          historyMap[r.id] ?? const [],
          selectedDate,
          weekStart,
          weekEnd,
        ),
    };

    final dailyScores =
        _residents.map((r) => snapshots[r.id]?.dailyFinalScore).toList();
    final weeklyScores =
        _residents.map((r) => snapshots[r.id]?.weeklyFinalScore).toList();

    final dailyVals = dailyScores.whereType<double>().toList();
    final weeklyVals = weeklyScores.whereType<double>().toList();
    final double? dailyFacilityAvg = dailyVals.isEmpty
        ? null
        : dailyVals.reduce((a, b) => a + b) / dailyVals.length;
    final double? weeklyFacilityAvg = weeklyVals.isEmpty
        ? null
        : weeklyVals.reduce((a, b) => a + b) / weeklyVals.length;

    final dailyStats = _emotionalTierStats(dailyScores);
    final weeklyStats = _emotionalTierStats(weeklyScores);

    String dayNameSi(int weekday) {
      const names = [
        'සඳුදා',
        'අඟහ.',
        'බදාදා',
        'බ්‍රහස්.',
        'සිකු.',
        'සෙන.',
        'ඉරිදා',
      ];
      return (weekday >= 1 && weekday <= 7) ? names[weekday - 1] : '';
    }

    String dayNameEn(int weekday) {
      const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return (weekday >= 1 && weekday <= 7) ? names[weekday - 1] : '';
    }

    final String rawDayText = isSi
        ? '${dayNameSi(selectedDate.weekday)}, ${selectedDate.day} ${_monthShort(selectedDate.month)} ${selectedDate.year}'
        : '${dayNameEn(selectedDate.weekday)}, ${selectedDate.day} ${_monthShort(selectedDate.month)} ${selectedDate.year}';

    final String selectedDateLabel;
    if (selectedDate == yesterday) {
      selectedDateLabel = isSi ? 'ඊයේ • $rawDayText' : 'Yesterday • $rawDayText';
    } else if (selectedDate == today) {
      selectedDateLabel = isSi ? 'අද • $rawDayText' : 'Today • $rawDayText';
    } else {
      selectedDateLabel = rawDayText;
    }

    final bool canGoPrev = selectedDate.isAfter(minSelectableDate);
    final bool canGoNext = selectedDate.isBefore(today);

    final dailyDateControl = Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: _cogColor.withValues(alpha: 0.35),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: _cogColor.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: canGoPrev
                ? () => setState(
                      () => _selectedCognitiveDailyDate =
                          selectedDate.subtract(const Duration(days: 1)),
                    )
                : null,
            icon: Icon(
              LucideIcons.chevronLeft,
              size: 16,
              color: canGoPrev ? _cogColor : const Color(0xFFCBD5E1),
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            tooltip: isSi ? 'පෙර දිනය' : 'Previous day',
          ),
          InkWell(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: selectedDate.isAfter(today)
                    ? today
                    : (selectedDate.isBefore(minSelectableDate)
                        ? minSelectableDate
                        : selectedDate),
                firstDate: minSelectableDate,
                lastDate: today,
                builder: (ctx, child) {
                  return Theme(
                    data: Theme.of(ctx).copyWith(
                      colorScheme: const ColorScheme.light(
                        primary: _cogColor,
                        onPrimary: Colors.white,
                        surface: Colors.white,
                        onSurface: Color(0xFF0F172A),
                      ),
                    ),
                    child: child!,
                  );
                },
              );
              if (picked != null && mounted) {
                setState(() {
                  _selectedCognitiveDailyDate =
                      DateTime(picked.year, picked.month, picked.day);
                });
              }
            },
            borderRadius: BorderRadius.circular(99),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(LucideIcons.calendar, size: 13.5, color: _cogColor),
                  const SizedBox(width: 6),
                  Text(
                    selectedDateLabel,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: _cogColor,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(LucideIcons.chevronDown, size: 13, color: _cogColor),
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: canGoNext
                ? () => setState(
                      () => _selectedCognitiveDailyDate =
                          selectedDate.add(const Duration(days: 1)),
                    )
                : null,
            icon: Icon(
              LucideIcons.chevronRight,
              size: 16,
              color: canGoNext ? _cogColor : const Color(0xFFCBD5E1),
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            tooltip: isSi ? 'ඊළඟ දිනය' : 'Next day',
          ),
        ],
      ),
    );

    const Color weeklyAccent = Color(0xFF2563EB);
    final latestAssessedDay = _latestAssessedCognitiveDate();

    final bool canGoPrevWeek = weekOffset > -52;
    final bool canGoNextWeek = weekOffset < 0;

    final weeklyDateControl = Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: weeklyAccent.withValues(alpha: 0.35),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: weeklyAccent.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: canGoPrevWeek
                ? () => setState(() => _cognitiveWeekOffset = weekOffset - 1)
                : null,
            icon: Icon(
              LucideIcons.chevronLeft,
              size: 16,
              color: canGoPrevWeek ? weeklyAccent : const Color(0xFFCBD5E1),
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            tooltip: isSi ? 'පෙර සතිය' : 'Previous week',
          ),
          InkWell(
            onTap: weekOffset != 0
                ? () => setState(() => _cognitiveWeekOffset = 0)
                : null,
            borderRadius: BorderRadius.circular(99),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.calendar,
                    size: 13.5,
                    color: weeklyAccent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    weekRangeText,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: weeklyAccent,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: canGoNextWeek
                ? () => setState(() => _cognitiveWeekOffset = weekOffset + 1)
                : null,
            icon: Icon(
              LucideIcons.chevronRight,
              size: 16,
              color: canGoNextWeek ? weeklyAccent : const Color(0xFFCBD5E1),
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            tooltip: isSi ? 'ඊළඟ සතිය' : 'Next week',
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ------------------------------------------------------------------
        // SECTION 1 (Charts 1 & 2): Selected Day End-of-Day Cognitive Score
        // ------------------------------------------------------------------
        _buildEmotionalPairBanner(
          title: isSi
              ? 'දවස අවසාන මතක සුව ලකුණු — දෛනික ප්‍රගතිය'
              : 'End-of-Day Cognitive Score — Daily Snapshot',
          subtitle: isSi
              ? 'තෝරාගත් දිනයේ මතක සුව ඇගයීම් සිදු කළ නේවාසිකයින් පමණක් පෙන්වයි'
              : 'Shows only residents who completed cognitive assessments on the selected date',
          dateControl: dailyDateControl,
          formulaChips: isSi
              ? const [
                  '🧭 දිශානතිය',
                  '🧠 මතකය',
                  '👁️ අවධානය',
                  '✨ සිහිකැඳවීම',
                  '💡 තර්කනය',
                ]
              : const [
                  '🧭 Orientation',
                  '🧠 Memory',
                  '👁️ Attention',
                  '✨ Recall',
                  '💡 Reasoning',
                ],
          checkedLabel: isSi ? 'පරීක්ෂා කළ' : 'Checked',
          checkedValue: '${dailyVals.length} / ${_residents.length}',
          avgLabel: isSi ? 'දෛනික සාමාන්‍යය' : 'Daily Avg',
          avgValue: dailyFacilityAvg != null
              ? '${dailyFacilityAvg.toStringAsFixed(1)}%'
              : '--',
          icon: LucideIcons.brain,
          accent: _cogColor,
          secondaryAccent: _metaColor,
          bgColors: const [
            Color(0xFFEEF2FF),
            Color(0xFFF5F7FF),
            Color(0xFFFFFFFF),
          ],
        ),
        const SizedBox(height: 12),
        _buildResponsivePairLayout(
          barCard: _buildCognitiveScoreBarCard(
            isSi: isSi,
            title: isSi
                ? 'දවස අවසාන මතක සුව ලකුණු (%)'
                : 'End-of-Day Cognitive Final Score (%)',
            subtitle: isSi
                ? '$selectedDateLabel දින පරීක්ෂා කළ අය (විස්තර බැලීමට bar මත click කරන්න)'
                : 'Active elders on $selectedDateLabel (click any bar for summary)',
            legendLabel: isSi ? 'දෛනික අවසන්' : 'Daily Final',
            accent: _cogColor,
            snapshots: snapshots,
            isWeekly: false,
            onTapResidentBar: (r, snap) {
              if (snap.dailySessions.isNotEmpty) {
                _showCognitiveDaySummaryDialog(
                  resident: r,
                  snap: snap,
                  selectedDateLabel: selectedDateLabel,
                  isSi: isSi,
                );
              }
            },
          ),
          donutCard: _buildEmotionalRiskDonutCard(
            isSi: isSi,
            title: isSi
                ? 'දවස අවසාන අවදානම් සාරාංශය'
                : 'End-of-Day Risk Summary',
            subtitle: isSi
                ? '$selectedDateLabel දිනයේ හොඳ තත්ත්වයේ සහ අවධානය අවශ්‍ය ගණන'
                : 'Risk breakdown for $selectedDateLabel',
            stats: dailyStats,
          ),
        ),
        const SizedBox(height: 16),
        _buildCognitiveSelectedDaySummaryPanel(
          isSi: isSi,
          selectedDateLabel: selectedDateLabel,
          snapshots: snapshots,
          latestAssessedDay: latestAssessedDay,
          selectedDate: selectedDate,
        ),
        const SizedBox(height: 32),

        // ------------------------------------------------------------------
        // SECTION 2 (Charts 3 & 4): Weekly 7-Day Calculated Cognitive Score
        // ------------------------------------------------------------------
        _buildEmotionalPairBanner(
          title: weekOffset == 0
              ? (isSi
                  ? 'මේ සතියේ දින 7 මතක සුව ලකුණු — සතිපතා සාරාංශය'
                  : 'Weekly 7-Day Cognitive Score — Current Week')
              : (isSi
                  ? 'පසුගිය සතියේ දින 7 මතක සුව ලකුණු — සතිපතා සාරාංශය'
                  : 'Weekly 7-Day Cognitive Score — Past Week Summary'),
          subtitle: isSi
              ? 'සඳුදා – ඉරිදා සතිය තුළ සිදු කළ දෛනික මතක සුව ලකුණුවලින් ගණනය කළ සාමාන්‍යය'
              : 'Final cognitive score calculated across all assessed days in the selected Mon–Sun week',
          dateControl: weeklyDateControl,
          formulaChips: isSi
              ? const ['📅 සඳුදා – ඉරිදා සතිය', '📊 දෛනික ලකුණු සාමාන්‍යය']
              : const ['📅 Mon – Sun Week', '📊 Avg of Daily Finals'],
          checkedLabel: isSi ? 'පරීක්ෂා කළ' : 'Checked',
          checkedValue: '${weeklyVals.length} / ${_residents.length}',
          avgLabel: isSi ? 'සතිපතා සාමාන්‍යය' : 'Weekly Avg',
          avgValue: weeklyFacilityAvg != null
              ? '${weeklyFacilityAvg.toStringAsFixed(1)}%'
              : '--',
          icon: LucideIcons.calendarDays,
          accent: weeklyAccent,
          secondaryAccent: const Color(0xFF4F46E5),
          bgColors: const [
            Color(0xFFEFF6FF),
            Color(0xFFF8FAFF),
            Color(0xFFFFFFFF),
          ],
        ),
        const SizedBox(height: 12),
        _buildResponsivePairLayout(
          barCard: _buildCognitiveScoreBarCard(
            isSi: isSi,
            title: isSi
                ? 'සතියේ දින 7 මතක සුව අවසන් ලකුණු (%)'
                : 'Weekly 7-Day Cognitive Final Score (%)',
            subtitle: isSi
                ? 'දින 7ම ගණනය වී එන සතිපතා මතක සුව ලකුණු'
                : 'Weekly calculated cognitive wellness score per resident',
            legendLabel: isSi ? 'දින 7 අවසන්' : '7-Day Final',
            accent: weeklyAccent,
            snapshots: snapshots,
            isWeekly: true,
          ),
          donutCard: _buildEmotionalRiskDonutCard(
            isSi: isSi,
            title: isSi
                ? 'සතිපතා දින 7 අවදානම් සාරාංශය'
                : 'Weekly 7-Day Risk Summary',
            subtitle: isSi
                ? 'දින 7 අවසන් ලකුණු අනුව හොඳ තත්ත්වයේ සහ අවධානය අවශ්‍ය ගණන'
                : 'Risk breakdown from the 7-day weekly final scores',
            stats: weeklyStats,
          ),
        ),
      ],
    );
  }

  Widget _buildCognitiveScoreBarCard({
    required bool isSi,
    required String title,
    required String subtitle,
    required String legendLabel,
    required Color accent,
    required Map<int, _CognitiveScoresSnapshot> snapshots,
    required bool isWeekly,
    void Function(
      _ResidentAnalyticsRow resident,
      _CognitiveScoresSnapshot snap,
    )? onTapResidentBar,
  }) {
    final chartRows = _residents;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  _buildLegendDot(legendLabel, accent),
                  _buildLegendDot(
                    isSi ? 'අවධානයට (50-69%)' : 'Watch (50-69%)',
                    _modColor,
                  ),
                  _buildLegendDot(
                    isSi ? 'ඉහළ අවදානම් (<50%)' : 'High (<50%)',
                    _highColor,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 255,
            child: chartRows.isEmpty
                ? Center(
                    child: Text(
                      isSi
                          ? 'පෙන්වීමට දත්ත නොමැත'
                          : 'No resident data available yet',
                      style: const TextStyle(color: Color(0xFF64748B)),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final double minWidth =
                          math.max(constraints.maxWidth, chartRows.length * 56.0);
                      final double barWidth = chartRows.length > 9 ? 16.0 : 22.0;

                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: minWidth,
                          height: 255,
                          child: BarChart(
                            BarChartData(
                              maxY: 100,
                              minY: 0,
                              alignment: BarChartAlignment.spaceAround,
                              groupsSpace: 10,
                              barTouchData: BarTouchData(
                                enabled: true,
                                touchCallback: (event, response) {
                                  if (event is FlTapUpEvent &&
                                      response?.spot != null &&
                                      onTapResidentBar != null) {
                                    final idx =
                                        response!.spot!.touchedBarGroupIndex;
                                    if (idx >= 0 && idx < chartRows.length) {
                                      final tappedResident = chartRows[idx];
                                      final tappedSnap =
                                          snapshots[tappedResident.id];
                                      if (tappedSnap != null) {
                                        onTapResidentBar(
                                          tappedResident,
                                          tappedSnap,
                                        );
                                      }
                                    }
                                  }
                                },
                                touchTooltipData: BarTouchTooltipData(
                                  getTooltipColor: (_) =>
                                      const Color(0xFF0F172A),
                                  tooltipBorderRadius: BorderRadius.circular(10),
                                  getTooltipItem:
                                      (group, groupIndex, rod, rodIndex) {
                                    final r = chartRows[group.x.toInt()];
                                    final snap = snapshots[r.id];
                                    final double? val = isWeekly
                                        ? snap?.weeklyFinalScore
                                        : snap?.dailyFinalScore;

                                    String detailLine;
                                    if (val == null) {
                                      detailLine = isWeekly
                                          ? (isSi
                                              ? 'දින 7 වාර්තා නැත'
                                              : 'No 7-day data')
                                          : (isSi
                                              ? 'මෙදින පරීක්ෂා නැත'
                                              : 'Not checked this day');
                                    } else if (isWeekly) {
                                      final days = snap?.weeklyActiveDays ?? 0;
                                      final range = snap?.weeklyRangeLabel ?? '';
                                      detailLine =
                                          '${val.toStringAsFixed(1)}% (${isSi ? 'දින' : 'Days'} $days/7 • $range)';
                                    } else if (snap != null &&
                                        snap.dailyDate != null) {
                                      final d = snap.dailyDate!;
                                      final dStr =
                                          '${d.day} ${_monthShort(d.month)}';
                                      detailLine =
                                          '${val.toStringAsFixed(1)}% ($dStr • ${isSi ? 'සැසි' : 'Sessions'} ${snap.dailySessionCount})';
                                    } else {
                                      detailLine = '${val.toStringAsFixed(1)}%';
                                    }

                                    return BarTooltipItem(
                                      '${r.displayName(isSi)}\n$detailLine',
                                      const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    );
                                  },
                                ),
                              ),
                              gridData: FlGridData(
                                show: true,
                                drawVerticalLine: false,
                                horizontalInterval: 25,
                                getDrawingHorizontalLine: (v) => FlLine(
                                  color: const Color(0xFFE2E8F0),
                                  strokeWidth: 1,
                                  dashArray: [4, 4],
                                ),
                              ),
                              borderData: FlBorderData(show: false),
                              titlesData: FlTitlesData(
                                topTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                rightTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                leftTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    reservedSize: 38,
                                    interval: 25,
                                    getTitlesWidget: (val, meta) => Text(
                                      '${val.toInt()}%',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ),
                                ),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    reservedSize: 32,
                                    getTitlesWidget: (val, meta) {
                                      final idx = val.toInt();
                                      if (idx < 0 || idx >= chartRows.length) {
                                        return const SizedBox.shrink();
                                      }
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: Text(
                                          chartRows[idx].shortFirstName(isSi),
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF334155),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              barGroups: List.generate(chartRows.length, (i) {
                                final r = chartRows[i];
                                final snap = snapshots[r.id];
                                final double? val = isWeekly
                                    ? snap?.weeklyFinalScore
                                    : snap?.dailyFinalScore;
                                final Color rodColor = val == null
                                    ? const Color(0xFFCBD5E1)
                                    : (val >= 70
                                        ? accent
                                        : (val >= 50
                                            ? _modColor
                                            : _highColor));
                                return BarChartGroupData(
                                  x: i,
                                  barRods: [
                                    BarChartRodData(
                                      toY: val ?? 0,
                                      color: rodColor,
                                      width: barWidth,
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(7),
                                      ),
                                      backDrawRodData:
                                          BackgroundBarChartRodData(
                                        show: true,
                                        toY: 100,
                                        color: accent.withValues(alpha: 0.08),
                                      ),
                                    ),
                                  ],
                                );
                              }),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCognitiveSelectedDaySummaryPanel({
    required bool isSi,
    required String selectedDateLabel,
    required Map<int, _CognitiveScoresSnapshot> snapshots,
    required DateTime? latestAssessedDay,
    required DateTime selectedDate,
  }) {
    final assessed = <({
      _ResidentAnalyticsRow resident,
      _CognitiveScoresSnapshot snap,
    })>[];
    for (final r in _residents) {
      final snap = snapshots[r.id];
      if (snap != null &&
          snap.dailyFinalScore != null &&
          snap.dailySessions.isNotEmpty) {
        assessed.add((resident: r, snap: snap));
      }
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: _cogColor.withValues(alpha: 0.22),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: _cogColor.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _cogColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      LucideIcons.clipboardList,
                      size: 17,
                      color: _cogColor,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSi
                              ? '$selectedDateLabel — මතක සුව පරීක්ෂා කළ නේවාසිකයින්ගේ සාරාංශය'
                              : '$selectedDateLabel — Cognitive Assessed Residents Summary',
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          isSi
                              ? 'සවිස්තර සැසි සහ දක්ෂතා වාර්තා බැලීමට කාඩ්පතක් මත click කරන්න'
                              : 'Click any resident card to view full cognitive session breakdown for this date',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  color: _cogColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: _cogColor.withValues(alpha: 0.25)),
                ),
                child: Text(
                  isSi
                      ? 'සහභාගී වූ: ${assessed.length} / ${_residents.length}'
                      : 'Active: ${assessed.length} / ${_residents.length}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: _cogColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (assessed.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        LucideIcons.calendarX,
                        size: 18,
                        color: Color(0xFF64748B),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          isSi
                              ? '$selectedDateLabel දිනයේ කිසිදු නේවාසිකයෙකු මතක සුව ඇගයීම් සිදු කර නොමැත. වෙනත් දිනයක් තෝරා බලන්න.'
                              : 'No residents completed cognitive assessments on $selectedDateLabel. Choose another date above.',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (latestAssessedDay != null &&
                      latestAssessedDay != selectedDate)
                    InkWell(
                      onTap: () {
                        setState(() {
                          _selectedCognitiveDailyDate = latestAssessedDay;
                        });
                      },
                      borderRadius: BorderRadius.circular(99),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: _cogColor.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: _cogColor.withValues(alpha: 0.30),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              LucideIcons.calendarCheck,
                              size: 14,
                              color: _cogColor,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isSi
                                  ? 'අවසන් පරීක්ෂණ දිනයට යන්න (${latestAssessedDay.day} ${_monthShort(latestAssessedDay.month)} ${latestAssessedDay.year})'
                                  : 'Jump to latest assessed day (${latestAssessedDay.day} ${_monthShort(latestAssessedDay.month)} ${latestAssessedDay.year})',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: _cogColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final int cols = constraints.maxWidth >= 980
                    ? 3
                    : (constraints.maxWidth >= 620 ? 2 : 1);
                final double cardW =
                    (constraints.maxWidth - (cols - 1) * 12) / cols;

                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: assessed.map((entry) {
                    final r = entry.resident;
                    final snap = entry.snap;
                    final score = snap.dailyFinalScore!;
                    final Color tierColor = score >= 70
                        ? _lowColor
                        : (score >= 50 ? _modColor : _highColor);
                    final String tierLabel = score >= 70
                        ? (isSi ? 'හොඳ තත්ත්වයේ' : 'Doing Well')
                        : (score >= 50
                            ? (isSi ? 'අවධානයට' : 'Needs Watch')
                            : (isSi ? 'ඉහළ අවදානම්' : 'High Risk'));

                    double? avgDomain(double? Function(CognitiveSubmissionResult) pick) {
                      final vals = snap.dailySessions
                          .map((s) => _normalizePct(pick(s)))
                          .whereType<double>()
                          .toList();
                      if (vals.isEmpty) return null;
                      return vals.reduce((a, b) => a + b) / vals.length;
                    }

                    final avgOri = avgDomain((s) => s.orientation);
                    final avgMem = avgDomain((s) => s.memory);
                    final avgAtt = avgDomain((s) => s.attention);
                    final avgRec = avgDomain((s) => s.recall);
                    final avgRea = avgDomain((s) => s.reasoning);

                    final n = snap.dailySessions.length;
                    final initials = r.name.trim().isNotEmpty
                        ? r.name
                            .trim()
                            .substring(0, math.min(2, r.name.trim().length))
                            .toUpperCase()
                        : 'EL';

                    return SizedBox(
                      width: cardW,
                      child: InkWell(
                        onTap: () => _showCognitiveDaySummaryDialog(
                          resident: r,
                          snap: snap,
                          selectedDateLabel: selectedDateLabel,
                          isSi: isSi,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF5F7FF),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: tierColor.withValues(alpha: 0.35),
                              width: 1.2,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CarevoraAvatar(
                                    avatarUrl: r.avatarUrl,
                                    initials: initials,
                                    radius: 19,
                                    backgroundColor:
                                        _cogColor.withValues(alpha: 0.14),
                                    foregroundColor: _cogColor,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          r.displayName(isSi),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF0F172A),
                                          ),
                                        ),
                                        Text(
                                          isSi
                                              ? 'කාමර ${r.roomNumber} • සැසි $n'
                                              : 'Room ${r.roomNumber} • $n ${n == 1 ? 'session' : 'sessions'}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF64748B),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tierColor.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '${score.toStringAsFixed(1)}%',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                        color: tierColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  if (avgOri != null)
                                    _buildMicroMetricBadge(
                                      '🧭 ${isSi ? 'දිශා' : 'Ori'} ${avgOri.round()}%',
                                      _cogColor,
                                    ),
                                  if (avgMem != null)
                                    _buildMicroMetricBadge(
                                      '🧠 ${isSi ? 'මතක' : 'Mem'} ${avgMem.round()}%',
                                      const Color(0xFF2563EB),
                                    ),
                                  if (avgAtt != null)
                                    _buildMicroMetricBadge(
                                      '👁️ ${isSi ? 'අවධාන' : 'Att'} ${avgAtt.round()}%',
                                      _metaColor,
                                    ),
                                  if (avgRec != null)
                                    _buildMicroMetricBadge(
                                      '✨ ${isSi ? 'සිහි' : 'Rec'} ${avgRec.round()}%',
                                      _emoColor,
                                    ),
                                  if (avgRea != null)
                                    _buildMicroMetricBadge(
                                      '💡 ${isSi ? 'තර්ක' : 'Rea'} ${avgRea.round()}%',
                                      const Color(0xFFD97706),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tierColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      tierLabel,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: tierColor,
                                      ),
                                    ),
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        isSi ? 'විස්තර බලන්න' : 'View Summary',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: _cogColor,
                                        ),
                                      ),
                                      const SizedBox(width: 3),
                                      const Icon(
                                        LucideIcons.arrowRight,
                                        size: 12,
                                        color: _cogColor,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
        ],
      ),
    );
  }

  void _showCognitiveDaySummaryDialog({
    required _ResidentAnalyticsRow resident,
    required _CognitiveScoresSnapshot snap,
    required String selectedDateLabel,
    required bool isSi,
  }) {
    final score = snap.dailyFinalScore ?? 0.0;
    final Color tierColor =
        score >= 70 ? _lowColor : (score >= 50 ? _modColor : _highColor);
    final initials = resident.name.trim().isNotEmpty
        ? resident.name
            .trim()
            .substring(0, math.min(2, resident.name.trim().length))
            .toUpperCase()
        : 'EL';

    String formatSessionTime(String? iso) {
      if (iso == null || iso.isEmpty) return '--:--';
      final dt = DateTime.tryParse(iso)?.toLocal();
      if (dt == null) return '--:--';
      final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final minute = dt.minute.toString().padLeft(2, '0');
      final period = dt.hour >= 12 ? 'PM' : 'AM';
      return '$hour12:$minute $period';
    }

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          backgroundColor: Colors.white,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640, maxHeight: 680),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Container(
                  padding: const EdgeInsets.fromLTRB(22, 20, 16, 18),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFFEEF2FF), Color(0xFFFFFFFF)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                    border: Border(
                      bottom: BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                  child: Row(
                    children: [
                      CarevoraAvatar(
                        avatarUrl: resident.avatarUrl,
                        initials: initials,
                        radius: 24,
                        backgroundColor: _cogColor.withValues(alpha: 0.14),
                        foregroundColor: _cogColor,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              resident.displayName(isSi),
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isSi
                                  ? 'කාමර ${resident.roomNumber} • $selectedDateLabel'
                                  : 'Room ${resident.roomNumber} • $selectedDateLabel',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: tierColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: tierColor.withValues(alpha: 0.30),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isSi ? 'දෛනික අවසන්' : 'Daily Avg',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: tierColor,
                              ),
                            ),
                            Text(
                              '${score.toStringAsFixed(1)}%',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: tierColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(
                          LucideIcons.x,
                          size: 18,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),

                // Sessions list
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSi
                              ? 'මෙදින සිදු කළ මතක සුව සැසි (${snap.dailySessions.length})'
                              : 'Completed Cognitive Sessions (${snap.dailySessions.length})',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 12),
                        ...List.generate(snap.dailySessions.length, (idx) {
                          final s = snap.dailySessions[idx];
                          final sScore = _extractCognitiveSessionScore(s) ?? 0.0;
                          final Color sColor = sScore >= 70
                              ? _lowColor
                              : (sScore >= 50 ? _modColor : _highColor);
                          final riskRaw =
                              (s.riskLevel ?? s.mlPrediction ?? '').trim();
                          final ori = _normalizePct(s.orientation);
                          final mem = _normalizePct(s.memory);
                          final att = _normalizePct(s.attention);
                          final rec = _normalizePct(s.recall);
                          final rea = _normalizePct(s.reasoning);

                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _cogColor.withValues(
                                              alpha: 0.12,
                                            ),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            isSi
                                                ? 'සැසිය #${idx + 1}'
                                                : 'Session #${idx + 1}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color: _cogColor,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          formatSessionTime(s.createdAt),
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF475569),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (riskRaw.isNotEmpty) ...[
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: sColor.withValues(
                                                alpha: 0.12,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(99),
                                            ),
                                            child: Text(
                                              riskRaw,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                color: sColor,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                        ],
                                        Text(
                                          '${sScore.toStringAsFixed(1)}%',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w900,
                                            color: sColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                if (s.assessedBy != null &&
                                    s.assessedBy!.trim().isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    isSi
                                        ? 'පරීක්ෂා කළේ: ${s.assessedBy}'
                                        : 'Assessed by: ${s.assessedBy}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFF64748B),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    if (ori != null)
                                      _buildMicroMetricBadge(
                                        '🧭 ${isSi ? 'දිශානතිය' : 'Orientation'}: ${ori.round()}%',
                                        _cogColor,
                                      ),
                                    if (mem != null)
                                      _buildMicroMetricBadge(
                                        '🧠 ${isSi ? 'මතකය' : 'Memory'}: ${mem.round()}%',
                                        const Color(0xFF2563EB),
                                      ),
                                    if (att != null)
                                      _buildMicroMetricBadge(
                                        '👁️ ${isSi ? 'අවධානය' : 'Attention'}: ${att.round()}%',
                                        _metaColor,
                                      ),
                                    if (rec != null)
                                      _buildMicroMetricBadge(
                                        '✨ ${isSi ? 'සිහිකැඳවීම' : 'Recall'}: ${rec.round()}%',
                                        _emoColor,
                                      ),
                                    if (rea != null)
                                      _buildMicroMetricBadge(
                                        '💡 ${isSi ? 'තර්කනය' : 'Reasoning'}: ${rea.round()}%',
                                        const Color(0xFFD97706),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmotionalFourChartsSection(bool isSi) {
    final allSummaries = EmotionalAssessmentService.liveElderSummariesNotifier.value;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final minSelectableDate = today.subtract(const Duration(days: 30));

    final selectedDate = DateTime(
      _selectedEmotionalDailyDate.year,
      _selectedEmotionalDailyDate.month,
      _selectedEmotionalDailyDate.day,
    );

    final Map<int, _EmotionalScoresSnapshot> snapshots = {
      for (final r in _residents)
        r.id: _computeEmotionalSnapshot(r, allSummaries, selectedDate),
    };

    final dailyScores = _residents.map((r) => snapshots[r.id]?.dailyFinalScore).toList();
    final weeklyScores = _residents.map((r) => snapshots[r.id]?.weeklyFinalScore).toList();

    final dailyVals = dailyScores.whereType<double>().toList();
    final weeklyVals = weeklyScores.whereType<double>().toList();
    final double? dailyFacilityAvg = dailyVals.isEmpty
        ? null
        : dailyVals.reduce((a, b) => a + b) / dailyVals.length;
    final double? weeklyFacilityAvg = weeklyVals.isEmpty
        ? null
        : weeklyVals.reduce((a, b) => a + b) / weeklyVals.length;

    final dailyStats = _emotionalTierStats(dailyScores);
    final weeklyStats = _emotionalTierStats(weeklyScores);

    final thisMonday = today.subtract(Duration(days: today.weekday - 1));
    final prevMonday = thisMonday.subtract(const Duration(days: 7));
    final prevSunday = thisMonday.subtract(const Duration(days: 1));
    final String defaultWeekRange = _formatDateRange(prevMonday, prevSunday);

    String activeWeekBadge = defaultWeekRange;
    for (final r in _residents) {
      final snap = snapshots[r.id];
      if (snap != null && snap.weeklyActiveDays > 0) {
        activeWeekBadge = snap.weeklyRangeLabel;
        break;
      }
    }

    String dayNameSi(int weekday) {
      const names = ['සඳුදා', 'අඟහ.', 'බදාදා', 'බ්‍රහස්.', 'සිකු.', 'සෙන.', 'ඉරිදා'];
      return (weekday >= 1 && weekday <= 7) ? names[weekday - 1] : '';
    }

    String dayNameEn(int weekday) {
      const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return (weekday >= 1 && weekday <= 7) ? names[weekday - 1] : '';
    }

    final String rawDayText = isSi
        ? '${dayNameSi(selectedDate.weekday)}, ${selectedDate.day} ${_monthShort(selectedDate.month)} ${selectedDate.year}'
        : '${dayNameEn(selectedDate.weekday)}, ${selectedDate.day} ${_monthShort(selectedDate.month)} ${selectedDate.year}';

    final String selectedDateLabel;
    if (selectedDate == yesterday) {
      selectedDateLabel = isSi ? 'ඊයේ • $rawDayText' : 'Yesterday • $rawDayText';
    } else if (selectedDate == today) {
      selectedDateLabel = isSi ? 'අද • $rawDayText' : 'Today • $rawDayText';
    } else {
      selectedDateLabel = rawDayText;
    }

    final bool canGoPrev = selectedDate.isAfter(minSelectableDate);
    final bool canGoNext = selectedDate.isBefore(today);

    final dailyDateControl = Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(
          color: _emoColor.withValues(alpha: 0.35),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: _emoColor.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: canGoPrev
                ? () => setState(
                      () => _selectedEmotionalDailyDate =
                          selectedDate.subtract(const Duration(days: 1)),
                    )
                : null,
            icon: Icon(
              LucideIcons.chevronLeft,
              size: 16,
              color: canGoPrev ? _emoColor : const Color(0xFFCBD5E1),
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            tooltip: isSi ? 'පෙර දිනය' : 'Previous day',
          ),
          InkWell(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: selectedDate.isAfter(today)
                    ? today
                    : (selectedDate.isBefore(minSelectableDate)
                        ? minSelectableDate
                        : selectedDate),
                firstDate: minSelectableDate,
                lastDate: today,
                builder: (ctx, child) {
                  return Theme(
                    data: Theme.of(ctx).copyWith(
                      colorScheme: const ColorScheme.light(
                        primary: _emoColor,
                        onPrimary: Colors.white,
                        surface: Colors.white,
                        onSurface: Color(0xFF0F172A),
                      ),
                    ),
                    child: child!,
                  );
                },
              );
              if (picked != null && mounted) {
                setState(() {
                  _selectedEmotionalDailyDate =
                      DateTime(picked.year, picked.month, picked.day);
                });
              }
            },
            borderRadius: BorderRadius.circular(99),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(LucideIcons.calendar, size: 13.5, color: _emoColor),
                  const SizedBox(width: 6),
                  Text(
                    selectedDateLabel,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: _emoColor,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(LucideIcons.chevronDown, size: 13, color: _emoColor),
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: canGoNext
                ? () => setState(
                      () => _selectedEmotionalDailyDate =
                          selectedDate.add(const Duration(days: 1)),
                    )
                : null,
            icon: Icon(
              LucideIcons.chevronRight,
              size: 16,
              color: canGoNext ? _emoColor : const Color(0xFFCBD5E1),
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            tooltip: isSi ? 'ඊළඟ දිනය' : 'Next day',
          ),
        ],
      ),
    );

    const Color weeklyAccent = Color(0xFF2563EB);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ------------------------------------------------------------------
        // SECTION 1 (Charts 1 & 2): Selected Day End-of-Day Emotional Score
        // ------------------------------------------------------------------
        _buildEmotionalPairBanner(
          title: isSi
              ? 'දවස අවසාන අවසන් ලකුණු — දෛනික ප්‍රගතිය'
              : 'End-of-Day Final Score — Daily Snapshot',
          subtitle: isSi
              ? 'තෝරාගත් දිනයේ 50% ප්‍රශ්නාවලිය + 30% මුහුණ + 20% හඬ සැසි සිදු කළ නේවාසිකයින් පමණක් පෙන්වයි'
              : 'Shows only residents who completed multimodal sessions on the selected date',
          dateControl: dailyDateControl,
          formulaChips: isSi
              ? const ['📝 50% ප්‍රශ්නාවලිය', '😊 30% මුහුණේ හැඟීම්', '🎙️ 20% හඬ ස්වරය']
              : const ['📝 50% Survey', '😊 30% Facial', '🎙️ 20% Voice'],
          checkedLabel: isSi ? 'පරීක්ෂා කළ' : 'Checked',
          checkedValue: '${dailyVals.length} / ${_residents.length}',
          avgLabel: isSi ? 'දෛනික සාමාන්‍යය' : 'Daily Avg',
          avgValue: dailyFacilityAvg != null ? '${dailyFacilityAvg.toStringAsFixed(1)}%' : '--',
          icon: LucideIcons.sun,
          accent: _emoColor,
          secondaryAccent: const Color(0xFF0D9488),
          bgColors: const [Color(0xFFF5F3FF), Color(0xFFFAF8FF), Color(0xFFFFFFFF)],
        ),
        const SizedBox(height: 12),
        _buildResponsivePairLayout(
          barCard: _buildEmotionalScoreBarCard(
            isSi: isSi,
            title: isSi
                ? 'දවස අවසාන මානසික සුව ලකුණු (%)'
                : 'End-of-Day Emotional Final Score (%)',
            subtitle: isSi
                ? '$selectedDateLabel දින සැසි සිදු කළ අය (විස්තර බැලීමට bar මත click කරන්න)'
                : 'Active elders on $selectedDateLabel (click any bar for summary)',
            legendLabel: isSi ? 'දෛනික අවසන්' : 'Daily Final',
            accent: _emoColor,
            snapshots: snapshots,
            isWeekly: false,
            onTapResidentBar: (r, snap) {
              if (snap.dailySessions.isNotEmpty) {
                _showElderDaySummaryDialog(
                  resident: r,
                  snap: snap,
                  selectedDateLabel: selectedDateLabel,
                  isSi: isSi,
                );
              }
            },
          ),
          donutCard: _buildEmotionalRiskDonutCard(
            isSi: isSi,
            title: isSi
                ? 'දවස අවසාන අවදානම් සාරාංශය'
                : 'End-of-Day Risk Summary',
            subtitle: isSi
                ? '$selectedDateLabel දිනයේ හොඳ තත්ත්වයේ සහ අවධානය අවශ්‍ය ගණන'
                : 'Risk breakdown for $selectedDateLabel',
            stats: dailyStats,
          ),
        ),
        const SizedBox(height: 16),
        _buildSelectedDaySummaryPanel(
          isSi: isSi,
          selectedDateLabel: selectedDateLabel,
          snapshots: snapshots,
        ),
        const SizedBox(height: 32),

        // ------------------------------------------------------------------
        // SECTION 2 (Charts 3 & 4): Weekly 7-Day Calculated Final Score
        // ------------------------------------------------------------------
        _buildEmotionalPairBanner(
          title: isSi
              ? 'පසුගිය සතියේ දින 7 අවසන් ලකුණු — සතිපතා සාරාංශය'
              : 'Weekly 7-Day Final Score — Past Week Summary',
          subtitle: isSi
              ? 'පසුගිය සතියේ දින 7 පුරා සිදු කළ දෛනික අවසන් ලකුණුවලින් ගණනය කළ සාමාන්‍යය'
              : 'Final score calculated across all assessed days in the 7-day week window',
          dateBadge: '$activeWeekBadge ${prevSunday.year}',
          formulaChips: isSi
              ? const ['📅 දින 7 කාලසීමාව', '📊 දෛනික ලකුණු සාමාන්‍යය']
              : const ['📅 7-Day Window', '📊 Avg of Daily Finals'],
          checkedLabel: isSi ? 'පරීක්ෂා කළ' : 'Checked',
          checkedValue: '${weeklyVals.length} / ${_residents.length}',
          avgLabel: isSi ? 'දින 7 සාමාන්‍යය' : '7-Day Avg',
          avgValue: weeklyFacilityAvg != null ? '${weeklyFacilityAvg.toStringAsFixed(1)}%' : '--',
          icon: LucideIcons.calendarDays,
          accent: weeklyAccent,
          secondaryAccent: const Color(0xFF4F46E5),
          bgColors: const [Color(0xFFEFF6FF), Color(0xFFF8FAFF), Color(0xFFFFFFFF)],
        ),
        const SizedBox(height: 12),
        _buildResponsivePairLayout(
          barCard: _buildEmotionalScoreBarCard(
            isSi: isSi,
            title: isSi
                ? 'සතියේ දින 7 මානසික සුව අවසන් ලකුණු (%)'
                : 'Weekly 7-Day Emotional Final Score (%)',
            subtitle: isSi
                ? 'දින 7ම ගණනය වී එන සතිපතා අවසන් ලකුණු'
                : 'Weekly calculated emotional wellness score per resident',
            legendLabel: isSi ? 'දින 7 අවසන්' : '7-Day Final',
            accent: weeklyAccent,
            snapshots: snapshots,
            isWeekly: true,
          ),
          donutCard: _buildEmotionalRiskDonutCard(
            isSi: isSi,
            title: isSi
                ? 'සතිපතා දින 7 අවදානම් සාරාංශය'
                : 'Weekly 7-Day Risk Summary',
            subtitle: isSi
                ? 'දින 7 අවසන් ලකුණු අනුව හොඳ තත්ත්වයේ සහ අවධානය අවශ්‍ය ගණන'
                : 'Risk breakdown from the 7-day weekly final scores',
            stats: weeklyStats,
          ),
        ),
      ],
    );
  }

  Widget _buildResponsivePairLayout({
    required Widget barCard,
    required Widget donutCard,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 900;
        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: barCard),
              const SizedBox(width: 16),
              Expanded(flex: 4, child: donutCard),
            ],
          );
        }
        return Column(
          children: [
            barCard,
            const SizedBox(height: 16),
            donutCard,
          ],
        );
      },
    );
  }

  Widget _buildEmotionalPairBanner({
    required String title,
    required String subtitle,
    String? dateBadge,
    Widget? dateControl,
    required List<String> formulaChips,
    required String checkedLabel,
    required String checkedValue,
    required String avgLabel,
    required String avgValue,
    required IconData icon,
    required Color accent,
    required Color secondaryAccent,
    required List<Color> bgColors,
  }) {
    return Container(
      padding: const EdgeInsets.all(2.8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [accent, secondaryAccent],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.14),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: bgColors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(19.5),
        ),
        child: LayoutBuilder(
                builder: (context, constraints) {
                  final bool isCompact = constraints.maxWidth < 820;

                  final leftContent = Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [accent, secondaryAccent],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.28),
                              blurRadius: 12,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Icon(icon, size: 26, color: Colors.white),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  title,
                                  style: const TextStyle(
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF0F172A),
                                    letterSpacing: -0.25,
                                  ),
                                ),
                                if (dateControl != null)
                                  dateControl
                                else if (dateBadge != null && dateBadge.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(99),
                                      border: Border.all(
                                        color: accent.withValues(alpha: 0.35),
                                        width: 1.2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: accent.withValues(alpha: 0.08),
                                          blurRadius: 8,
                                          offset: const Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(LucideIcons.calendar, size: 13.5, color: accent),
                                        const SizedBox(width: 6),
                                        Text(
                                          dateBadge,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: accent,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              subtitle,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF475569),
                                fontWeight: FontWeight.w500,
                                height: 1.35,
                              ),
                            ),
                            if (formulaChips.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: formulaChips.map((chip) {
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.08),
                                      borderRadius: BorderRadius.circular(9),
                                      border: Border.all(color: accent.withValues(alpha: 0.18)),
                                    ),
                                    child: Text(
                                      chip,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: accent,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  );

                  final rightStats = Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      // Mini KPI Tile 1: Checked residents
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(color: accent.withValues(alpha: 0.25), width: 1.2),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.users, size: 13, color: accent),
                                const SizedBox(width: 5),
                                Text(
                                  checkedLabel,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              checkedValue,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Mini KPI Tile 2: Average Final Score highlight
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [accent, secondaryAccent],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(15),
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(alpha: 0.30),
                              blurRadius: 14,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(LucideIcons.sparkles, size: 13, color: Colors.white70),
                                const SizedBox(width: 5),
                                Text(
                                  avgLabel,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              avgValue,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );

                  if (isCompact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        leftContent,
                        const SizedBox(height: 16),
                        rightStats,
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: leftContent),
                      const SizedBox(width: 20),
                      rightStats,
                    ],
                  );
                },
              ),
      ),
    );
  }

  Widget _buildEmotionalScoreBarCard({
    required bool isSi,
    required String title,
    required String subtitle,
    required String legendLabel,
    required Color accent,
    required Map<int, _EmotionalScoresSnapshot> snapshots,
    required bool isWeekly,
    void Function(_ResidentAnalyticsRow resident, _EmotionalScoresSnapshot snap)?
        onTapResidentBar,
  }) {
    final chartRows = _residents;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  _buildLegendDot(legendLabel, accent),
                  _buildLegendDot(isSi ? 'අවධානයට (50-69%)' : 'Watch (50-69%)', _modColor),
                  _buildLegendDot(isSi ? 'ඉහළ අවදානම් (<50%)' : 'High (<50%)', _highColor),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 255,
            child: chartRows.isEmpty
                ? Center(
                    child: Text(
                      isSi ? 'පෙන්වීමට දත්ත නොමැත' : 'No resident data available yet',
                      style: const TextStyle(color: Color(0xFF64748B)),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      final double minWidth =
                          math.max(constraints.maxWidth, chartRows.length * 56.0);
                      final double barWidth = chartRows.length > 9 ? 16.0 : 22.0;

                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: minWidth,
                          height: 255,
                          child: BarChart(
                            BarChartData(
                              maxY: 100,
                              minY: 0,
                              alignment: BarChartAlignment.spaceAround,
                              groupsSpace: 10,
                              barTouchData: BarTouchData(
                                enabled: true,
                                touchCallback: (event, response) {
                                  if (event is FlTapUpEvent &&
                                      response?.spot != null &&
                                      onTapResidentBar != null) {
                                    final idx = response!.spot!.touchedBarGroupIndex;
                                    if (idx >= 0 && idx < chartRows.length) {
                                      final tappedResident = chartRows[idx];
                                      final tappedSnap = snapshots[tappedResident.id];
                                      if (tappedSnap != null) {
                                        onTapResidentBar(tappedResident, tappedSnap);
                                      }
                                    }
                                  }
                                },
                                touchTooltipData: BarTouchTooltipData(
                                  getTooltipColor: (_) => const Color(0xFF0F172A),
                                  tooltipBorderRadius: BorderRadius.circular(10),
                                  getTooltipItem: (group, groupIndex, rod, rodIndex) {
                                    final r = chartRows[group.x.toInt()];
                                    final snap = snapshots[r.id];
                                    final double? val = isWeekly
                                        ? snap?.weeklyFinalScore
                                        : snap?.dailyFinalScore;

                                    String detailLine;
                                    if (val == null) {
                                      detailLine = isWeekly
                                          ? (isSi ? 'දින 7 වාර්තා නැත' : 'No 7-day data')
                                          : (isSi ? 'මෙදින පරීක්ෂා නැත' : 'Not checked this day');
                                    } else if (isWeekly) {
                                      final days = snap?.weeklyActiveDays ?? 0;
                                      final range = snap?.weeklyRangeLabel ?? '';
                                      detailLine =
                                          '${val.toStringAsFixed(1)}% (${isSi ? 'දින' : 'Days'} $days/7 • $range)';
                                    } else if (snap != null &&
                                        snap.dailyUsesMultimodalSessions &&
                                        snap.dailyDate != null) {
                                      final d = snap.dailyDate!;
                                      final dStr = '${d.day} ${_monthShort(d.month)}';
                                      detailLine =
                                          '${val.toStringAsFixed(1)}% ($dStr • ${isSi ? 'සැසි' : 'Sessions'} ${snap.dailySessionCount})';
                                    } else {
                                      detailLine = '${val.toStringAsFixed(1)}%';
                                    }

                                    return BarTooltipItem(
                                      '${r.displayName(isSi)}\n$detailLine',
                                      const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    );
                                  },
                                ),
                              ),
                              gridData: FlGridData(
                                show: true,
                                drawVerticalLine: false,
                                horizontalInterval: 25,
                                getDrawingHorizontalLine: (v) => FlLine(
                                  color: const Color(0xFFE2E8F0),
                                  strokeWidth: 1,
                                  dashArray: [4, 4],
                                ),
                              ),
                              borderData: FlBorderData(show: false),
                              titlesData: FlTitlesData(
                                topTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                rightTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                leftTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    reservedSize: 38,
                                    interval: 25,
                                    getTitlesWidget: (val, meta) => Text(
                                      '${val.toInt()}%',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ),
                                ),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    reservedSize: 32,
                                    getTitlesWidget: (val, meta) {
                                      final idx = val.toInt();
                                      if (idx < 0 || idx >= chartRows.length) {
                                        return const SizedBox.shrink();
                                      }
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: Text(
                                          chartRows[idx].shortFirstName(isSi),
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF334155),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              barGroups: List.generate(chartRows.length, (i) {
                                final r = chartRows[i];
                                final snap = snapshots[r.id];
                                final double? val = isWeekly
                                    ? snap?.weeklyFinalScore
                                    : snap?.dailyFinalScore;
                                final Color rodColor = val == null
                                    ? const Color(0xFFCBD5E1)
                                    : (val >= 70
                                        ? accent
                                        : (val >= 50 ? _modColor : _highColor));
                                return BarChartGroupData(
                                  x: i,
                                  barRods: [
                                    BarChartRodData(
                                      toY: val ?? 0,
                                      color: rodColor,
                                      width: barWidth,
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(7),
                                      ),
                                      backDrawRodData: BackgroundBarChartRodData(
                                        show: true,
                                        toY: 100,
                                        color: accent.withValues(alpha: 0.08),
                                      ),
                                    ),
                                  ],
                                );
                              }),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmotionalRiskDonutCard({
    required bool isSi,
    required String title,
    required String subtitle,
    required ({int high, int mod, int low, int unscreened}) stats,
  }) {
    final total = _residents.length;

    final sections = <PieChartSectionData>[
      if (stats.low > 0)
        PieChartSectionData(
          value: stats.low.toDouble(),
          color: _lowColor,
          radius: 34,
          title: '${stats.low}',
          titleStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Colors.white),
        ),
      if (stats.mod > 0)
        PieChartSectionData(
          value: stats.mod.toDouble(),
          color: _modColor,
          radius: 34,
          title: '${stats.mod}',
          titleStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Colors.white),
        ),
      if (stats.high > 0)
        PieChartSectionData(
          value: stats.high.toDouble(),
          color: _highColor,
          radius: 34,
          title: '${stats.high}',
          titleStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Colors.white),
        ),
      if (stats.unscreened > 0)
        PieChartSectionData(
          value: stats.unscreened.toDouble(),
          color: const Color(0xFFCBD5E1),
          radius: 30,
          title: '${stats.unscreened}',
          titleStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF334155)),
        ),
    ];

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 175,
            child: Stack(
              alignment: Alignment.center,
              children: [
                PieChart(
                  PieChartData(
                    sectionsSpace: 3,
                    centerSpaceRadius: 46,
                    sections: sections.isEmpty
                        ? [
                            PieChartSectionData(
                              value: 1,
                              color: const Color(0xFFE2E8F0),
                              radius: 28,
                              title: '',
                            ),
                          ]
                        : sections,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$total',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      isSi ? 'නේවාසිකයින්' : 'Residents',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildDonutStatChip(isSi ? 'හොඳ තත්ත්වයේ' : 'Doing Well', stats.low, _lowColor),
              _buildDonutStatChip(isSi ? 'අවධානයට' : 'Needs Watch', stats.mod, _modColor),
              _buildDonutStatChip(isSi ? 'ඉහළ අවදානම්' : 'High Risk', stats.high, _highColor),
              if (stats.unscreened > 0)
                _buildDonutStatChip(
                  isSi ? 'පරීක්ෂා නැත' : 'Not Checked',
                  stats.unscreened,
                  const Color(0xFF64748B),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedDaySummaryPanel({
    required bool isSi,
    required String selectedDateLabel,
    required Map<int, _EmotionalScoresSnapshot> snapshots,
  }) {
    final assessed = <({
      _ResidentAnalyticsRow resident,
      _EmotionalScoresSnapshot snap,
    })>[];
    for (final r in _residents) {
      final snap = snapshots[r.id];
      if (snap != null &&
          snap.dailyFinalScore != null &&
          snap.dailySessions.isNotEmpty) {
        assessed.add((resident: r, snap: snap));
      }
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _emoColor.withValues(alpha: 0.22), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: _emoColor.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _emoColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(LucideIcons.clipboardList, size: 17, color: _emoColor),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSi
                              ? '$selectedDateLabel — ඇගයීම් සිදු කළ නේවාසිකයින්ගේ සාරාංශය'
                              : '$selectedDateLabel — Assessed Residents Summary',
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          isSi
                              ? 'සවිස්තර සැසි වාර්තා බැලීමට කාඩ්පතක් මත click කරන්න'
                              : 'Click any resident card to view full session breakdown for this date',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  color: _emoColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: _emoColor.withValues(alpha: 0.25)),
                ),
                child: Text(
                  isSi
                      ? 'සහභාගී වූ: ${assessed.length} / ${_residents.length}'
                      : 'Active: ${assessed.length} / ${_residents.length}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: _emoColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (assessed.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.calendarX, size: 18, color: Color(0xFF64748B)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isSi
                          ? '$selectedDateLabel දිනයේ කිසිදු නේවාසිකයෙකු මානසික සුව ඇගයීම් සිදු කර නොමැත. වෙනත් දිනයක් තෝරා බලන්න.'
                          : 'No residents completed emotional wellness activities on $selectedDateLabel. Choose another date above.',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF475569),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final int cols = constraints.maxWidth >= 980
                    ? 3
                    : (constraints.maxWidth >= 620 ? 2 : 1);
                final double cardW = (constraints.maxWidth - (cols - 1) * 12) / cols;

                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: assessed.map((entry) {
                    final r = entry.resident;
                    final snap = entry.snap;
                    final score = snap.dailyFinalScore!;
                    final Color tierColor = score >= 70
                        ? _lowColor
                        : (score >= 50 ? _modColor : _highColor);
                    final String tierLabel = score >= 70
                        ? (isSi ? 'හොඳ තත්ත්වයේ' : 'Doing Well')
                        : (score >= 50
                            ? (isSi ? 'අවධානයට' : 'Needs Watch')
                            : (isSi ? 'ඉහළ අවදානම්' : 'High Risk'));

                    double avgQ = 0, avgF = 0, avgV = 0;
                    for (final s in snap.dailySessions) {
                      avgQ += (s['questionnaireWellness'] as num?)?.toDouble() ?? 0.0;
                      avgF += (s['hasFacialActivity'] == true
                              ? ((s['facialScore'] as num?)?.toDouble() ?? 0.0)
                              : 0.0);
                      avgV += (s['hasVoiceSession'] == true
                              ? ((s['voiceScore'] as num?)?.toDouble() ?? 0.0)
                              : 0.0);
                    }
                    final n = snap.dailySessions.length;
                    avgQ = avgQ / n;
                    avgF = avgF / n;
                    avgV = avgV / n;

                    final initials = r.name.trim().isNotEmpty
                        ? r.name.trim().substring(0, math.min(2, r.name.trim().length)).toUpperCase()
                        : 'EL';

                    return SizedBox(
                      width: cardW,
                      child: InkWell(
                        onTap: () => _showElderDaySummaryDialog(
                          resident: r,
                          snap: snap,
                          selectedDateLabel: selectedDateLabel,
                          isSi: isSi,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFAF8FF),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: tierColor.withValues(alpha: 0.35), width: 1.2),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CarevoraAvatar(
                                    avatarUrl: r.avatarUrl,
                                    initials: initials,
                                    radius: 19,
                                    backgroundColor: _emoColor.withValues(alpha: 0.14),
                                    foregroundColor: _emoColor,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          r.displayName(isSi),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF0F172A),
                                          ),
                                        ),
                                        Text(
                                          isSi
                                              ? 'කාමර ${r.roomNumber} • සැසි $n'
                                              : 'Room ${r.roomNumber} • $n sessions',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF64748B),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: tierColor.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '${score.toStringAsFixed(1)}%',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                        color: tierColor,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _buildMicroMetricBadge('📝 Q ${avgQ.round()}%', _emoColor),
                                  _buildMicroMetricBadge('😊 F ${avgF.round()}%', const Color(0xFF2563EB)),
                                  _buildMicroMetricBadge('🎙️ V ${avgV.round()}%', _metaColor),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: tierColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      tierLabel,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: tierColor,
                                      ),
                                    ),
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        isSi ? 'විස්තර බලන්න' : 'View Summary',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: _emoColor,
                                        ),
                                      ),
                                      const SizedBox(width: 3),
                                      const Icon(LucideIcons.arrowRight, size: 12, color: _emoColor),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildMicroMetricBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  String _formatSessionTime(String? iso) {
    final dt = DateTime.tryParse(iso?.trim() ?? '')?.toLocal();
    if (dt == null) return '--:--';
    final int hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final String amPm = dt.hour >= 12 ? 'PM' : 'AM';
    final String minStr = dt.minute.toString().padLeft(2, '0');
    return '$hour12:$minStr $amPm';
  }

  Future<void> _showElderDaySummaryDialog({
    required _ResidentAnalyticsRow resident,
    required _EmotionalScoresSnapshot snap,
    required String selectedDateLabel,
    required bool isSi,
  }) async {
    final finalScore = snap.dailyFinalScore ?? 0.0;
    final Color tierColor = finalScore >= 70
        ? _lowColor
        : (finalScore >= 50 ? _modColor : _highColor);
    final String tierLabel = finalScore >= 70
        ? (isSi ? 'හොඳ තත්ත්වයේ' : 'Doing Well')
        : (finalScore >= 50
            ? (isSi ? 'අවධානයට' : 'Needs Watch')
            : (isSi ? 'ඉහළ අවදානම්' : 'High Risk'));

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          backgroundColor: Colors.white,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640, maxHeight: 620),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 18, 14, 16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF312E81), _emoColor],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              resident.displayName(isSi),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '$selectedDateLabel • ${isSi ? 'කාමර ${resident.roomNumber}' : 'Room ${resident.roomNumber}'}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.white70,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Text(
                              '${finalScore.toStringAsFixed(1)}%',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: tierColor,
                              ),
                            ),
                            Text(
                              tierLabel,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: tierColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(LucideIcons.x, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (int i = 0; i < snap.dailySessions.length; i++) ...[
                          Builder(
                            builder: (_) {
                              final s = snap.dailySessions[i];
                              final w = (s['wellnessScore'] as num?)?.toDouble() ?? 0.0;
                              final q = (s['questionnaireWellness'] as num?)?.toDouble() ?? 0.0;
                              final hasF = s['hasFacialActivity'] == true;
                              final f = hasF ? ((s['facialScore'] as num?)?.toDouble() ?? 0.0) : 0.0;
                              final hasV = s['hasVoiceSession'] == true;
                              final v = hasV ? ((s['voiceScore'] as num?)?.toDouble() ?? 0.0) : 0.0;
                              final timeStr = _formatSessionTime(s['timestamp']?.toString());
                              final rawReasons = s['negativeReasons'] is Map
                                  ? Map<String, dynamic>.from(s['negativeReasons'] as Map)
                                  : <String, dynamic>{};
                              final Color sColor = w >= 70
                                  ? _lowColor
                                  : (w >= 50 ? _modColor : _highColor);

                              return Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 9,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: _emoColor,
                                                borderRadius: BorderRadius.circular(99),
                                              ),
                                              child: Text(
                                                isSi
                                                    ? 'සැසිය ${i + 1}'
                                                    : 'Session ${i + 1}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              timeStr,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF475569),
                                              ),
                                            ),
                                          ],
                                        ),
                                        Text(
                                          '${w.toStringAsFixed(1)}%',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w900,
                                            color: sColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        _buildMicroMetricBadge(
                                          '📝 50% Q: ${q.toStringAsFixed(0)}%',
                                          _emoColor,
                                        ),
                                        _buildMicroMetricBadge(
                                          hasF
                                              ? '😊 30% F: ${f.toStringAsFixed(0)}%'
                                              : (isSi ? '😊 මුහුණ: නැත' : '😊 Facial: N/A'),
                                          const Color(0xFF2563EB),
                                        ),
                                        _buildMicroMetricBadge(
                                          hasV
                                              ? '🎙️ 20% V: ${v.toStringAsFixed(0)}%'
                                              : (isSi ? '🎙️ හඬ: නැත' : '🎙️ Voice: N/A'),
                                          _metaColor,
                                        ),
                                      ],
                                    ),
                                    if (rawReasons.isNotEmpty) ...[
                                      const SizedBox(height: 10),
                                      Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFFBEB),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: const Color(0xFFFDE68A)),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              isSi
                                                  ? '💬 වැඩිහිටියා සටහන් කළ හේතු:'
                                                  : '💬 Elder Noted Reasons:',
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFF92400E),
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            ...rawReasons.entries.map((e) {
                                              final clean = e.value
                                                  .toString()
                                                  .replaceAll('\n', ' • ');
                                              return Padding(
                                                padding: const EdgeInsets.only(top: 2),
                                                child: Text(
                                                  'Q${e.key}: $clean',
                                                  style: const TextStyle(
                                                    fontSize: 11.5,
                                                    color: Color(0xFF78350F),
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              );
                                            }),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildResidentComparisonBarCard(bool isSi) {
    // Take up to 8 residents with data for crisp readable bars
    final chartRows = _residents.take(8).toList();

    final String chartTitle = switch (_lens) {
      _AnalyticsLens.all => isSi
          ? 'නේවාසිකයින්ගේ සෞඛ්‍ය ලකුණු'
          : 'Resident Health Scores',
      _AnalyticsLens.cognitive => isSi
          ? 'නේවාසිකයින්ගේ මතක ලකුණු (%)'
          : 'Cognitive Scores by Resident (%)',
      _AnalyticsLens.emotional => isSi
          ? 'නේවාසිකයින්ගේ මානසික සුව ලකුණු (%)'
          : 'Emotional Scores by Resident (%)',
      _AnalyticsLens.metabolic => isSi
          ? 'නේවාසිකයින්ගේ ශරීර සෞඛ්‍ය ලකුණු (%)'
          : 'Metabolic Health Scores by Resident (%)',
    };

    final String chartSub = switch (_lens) {
      _AnalyticsLens.all => isSi
          ? 'මතකය, මානසික සුවය සහ ශරීර සෞඛ්‍ය ලකුණු සංසන්දනය (වැඩි ලකුණු වඩා හොඳයි)'
          : 'Compare Cognitive, Emotional & Metabolic scores side by side (higher is better)',
      _AnalyticsLens.cognitive => isSi
          ? 'මෑත මතක පරීක්ෂණ ලකුණු'
          : 'Latest memory & thinking checkup scores',
      _AnalyticsLens.emotional => isSi
          ? 'මෑත මානසික සුවතා ලකුණු'
          : 'Latest mood & social wellness scores',
      _AnalyticsLens.metabolic => isSi
          ? 'දියවැඩියාව, හෘද රෝග සහ අක්මාවේ සාමාන්‍ය සෞඛ්‍ය ලකුණු'
          : 'Based on Diabetes, Heart & Fatty Liver checkups (higher is healthier)',
    };

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    chartTitle,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    chartSub,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  if (_lens == _AnalyticsLens.all || _lens == _AnalyticsLens.cognitive)
                    _buildLegendDot(isSi ? 'මතකය' : 'Cognitive', _cogColor),
                  if (_lens == _AnalyticsLens.all || _lens == _AnalyticsLens.emotional)
                    _buildLegendDot(isSi ? 'මානසික' : 'Emotional', _emoColor),
                  if (_lens == _AnalyticsLens.all || _lens == _AnalyticsLens.metabolic)
                    _buildLegendDot(isSi ? 'ශරීර සෞඛ්‍යය' : 'Metabolic', _metaColor),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 250,
            child: chartRows.isEmpty
                ? Center(
                    child: Text(
                      isSi ? 'පෙන්වීමට දත්ත නොමැත' : 'No resident data available yet',
                      style: const TextStyle(color: Color(0xFF64748B)),
                    ),
                  )
                : BarChart(
                    BarChartData(
                      maxY: 100,
                      minY: 0,
                      alignment: BarChartAlignment.spaceAround,
                      groupsSpace: 14,
                      barTouchData: BarTouchData(
                        enabled: true,
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipColor: (_) => const Color(0xFF0F172A),
                          tooltipBorderRadius: BorderRadius.circular(10),
                          getTooltipItem: (group, groupIndex, rod, rodIndex) {
                            final r = chartRows[group.x.toInt()];
                            final label = _lens == _AnalyticsLens.all
                                ? (rodIndex == 0
                                    ? (isSi ? 'මතකය' : 'Cognitive')
                                    : (rodIndex == 1
                                        ? (isSi ? 'මානසික' : 'Emotional')
                                        : (isSi ? 'ශරීර සෞඛ්‍යය' : 'Metabolic')))
                                : (_lens == _AnalyticsLens.cognitive
                                    ? (isSi ? 'මතකය' : 'Cognitive')
                                    : (_lens == _AnalyticsLens.emotional
                                        ? (isSi ? 'මානසික' : 'Emotional')
                                        : (isSi ? 'ශරීර සෞඛ්‍යය' : 'Metabolic')));
                            return BarTooltipItem(
                              '${r.displayName(isSi)}\n$label: ${rod.toY > 0 ? '${rod.toY.toStringAsFixed(0)}%' : '--'}',
                              const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            );
                          },
                        ),
                      ),
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: 25,
                        getDrawingHorizontalLine: (v) => FlLine(
                          color: const Color(0xFFE2E8F0),
                          strokeWidth: 1,
                          dashArray: [4, 4],
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 38,
                            interval: 25,
                            getTitlesWidget: (val, meta) => Text(
                              '${val.toInt()}%',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 32,
                            getTitlesWidget: (val, meta) {
                              final idx = val.toInt();
                              if (idx < 0 || idx >= chartRows.length) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  chartRows[idx].shortFirstName(isSi),
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF334155),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: List.generate(chartRows.length, (i) {
                        final r = chartRows[i];
                        if (_lens == _AnalyticsLens.all) {
                          return BarChartGroupData(
                            x: i,
                            barsSpace: 3,
                            barRods: [
                              BarChartRodData(
                                toY: r.cognitiveScore ?? 0,
                                color: _cogColor,
                                width: 9,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                                backDrawRodData: BackgroundBarChartRodData(
                                  show: true,
                                  toY: 100,
                                  color: _cogColor.withValues(alpha: 0.07),
                                ),
                              ),
                              BarChartRodData(
                                toY: r.emotionalScore ?? 0,
                                color: _emoColor,
                                width: 9,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                                backDrawRodData: BackgroundBarChartRodData(
                                  show: true,
                                  toY: 100,
                                  color: _emoColor.withValues(alpha: 0.07),
                                ),
                              ),
                              BarChartRodData(
                                toY: r.metabolicHealthScore ?? 0,
                                color: _metaColor,
                                width: 9,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                                backDrawRodData: BackgroundBarChartRodData(
                                  show: true,
                                  toY: 100,
                                  color: _metaColor.withValues(alpha: 0.07),
                                ),
                              ),
                            ],
                          );
                        }

                        final double? singleVal = switch (_lens) {
                          _AnalyticsLens.cognitive => r.cognitiveScore,
                          _AnalyticsLens.emotional => r.emotionalScore,
                          _AnalyticsLens.metabolic => r.metabolicHealthScore,
                          _AnalyticsLens.all => r.compositeHealthScore,
                        };
                        final Color baseAccent = switch (_lens) {
                          _AnalyticsLens.cognitive => _cogColor,
                          _AnalyticsLens.emotional => _emoColor,
                          _AnalyticsLens.metabolic => _metaColor,
                          _AnalyticsLens.all => _cogColor,
                        };
                        final Color rodColor = singleVal == null
                            ? const Color(0xFFCBD5E1)
                            : (singleVal >= 70
                                ? baseAccent
                                : (singleVal >= 50 ? _modColor : _highColor));
                        return BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: singleVal ?? 0,
                              color: rodColor,
                              width: 22,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
                              backDrawRodData: BackgroundBarChartRodData(
                                show: true,
                                toY: 100,
                                color: baseAccent.withValues(alpha: 0.08),
                              ),
                            ),
                          ],
                        );
                      }),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildRiskDonutCard(bool isSi) {
    final stats = _riskBreakdownForLens(_lens);
    final String lensLabel = switch (_lens) {
      _AnalyticsLens.all => isSi ? 'අවදානම් සාරාංශය' : 'Risk Summary',
      _AnalyticsLens.cognitive => isSi ? 'මතක අවදානම් සාරාංශය' : 'Cognitive Risk Summary',
      _AnalyticsLens.emotional => isSi ? 'මානසික අවදානම් සාරාංශය' : 'Emotional Risk Summary',
      _AnalyticsLens.metabolic => isSi ? 'ශරීර සෞඛ්‍ය සාරාංශය' : 'Metabolic Risk Summary',
    };

    return _buildEmotionalRiskDonutCard(
      isSi: isSi,
      title: lensLabel,
      subtitle: isSi
          ? 'හොඳ තත්ත්වයේ සහ අවධානය අවශ්‍ය නේවාසිකයින් ගණන'
          : 'How many residents are doing well or need extra care',
      stats: stats,
    );
  }

  Widget _buildDonutStatChip(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            '$label: $count',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendDot(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF475569),
          ),
        ),
      ],
    );
  }

  // ============================================================================
  // 5. METABOLIC 3-CONDITION DEEP-DIVE STRIP (Diabetes, CVD, Fatty Liver)
  // ============================================================================
  Widget _buildMetabolicDeepDiveSection(bool isSi) {
    final dm = _metabolicOutcomeStats('diabetes');
    final cvd = _metabolicOutcomeStats('cvd');
    final fl = _metabolicOutcomeStats('fatty_liver');
    final unscreened = _residents.length - _metabolicScreenedCount;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFF0FDFA), Color(0xFFFFFFFF), Color(0xFFF8FAFC)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF99F6E4)),
        boxShadow: [
          BoxShadow(
            color: _metaColor.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: _metaColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(LucideIcons.activity, size: 20, color: _metaColor),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSi
                              ? 'ශරීර සෞඛ්‍ය පරීක්ෂණ (Metabolic)'
                              : 'Metabolic Health Checks',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          isSi
                              ? 'දියවැඩියාව, හෘද සෞඛ්‍යය සහ අක්මාවේ මේදය පිළිබඳ මෑත වාර්තා'
                              : 'Latest checkup results for Diabetes, Heart Health & Fatty Liver',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (unscreened > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFCD34D)),
                      ),
                      child: Text(
                        isSi
                            ? 'තවම පරීක්ෂා නොකළ: $unscreened'
                            : '$unscreened not checked yet',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFB45309),
                        ),
                      ),
                    ),
                  ElevatedButton.icon(
                    onPressed: () => context.go('/dashboard/metabolic'),
                    icon: const Icon(LucideIcons.plus, size: 15),
                    label: Text(isSi ? 'නව පරීක්ෂණයක්' : 'New Checkup'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _metaColor,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 780 ? 3 : 1;
              final w = (constraints.maxWidth - (cols - 1) * 14) / cols;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  SizedBox(
                    width: w,
                    child: _buildConditionTelemetryCard(
                      title: isSi ? 'දියවැඩියා අවදානම' : 'Diabetes Risk',
                      icon: LucideIcons.droplets,
                      accent: const Color(0xFF0284C7),
                      stats: dm,
                      isSi: isSi,
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: _buildConditionTelemetryCard(
                      title: isSi ? 'හෘද රෝග අවදානම' : 'Heart Health Risk',
                      icon: LucideIcons.heart,
                      accent: const Color(0xFFE11D48),
                      stats: cvd,
                      isSi: isSi,
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: _buildConditionTelemetryCard(
                      title: isSi ? 'අක්මාවේ මේද අවදානම' : 'Fatty Liver Risk',
                      icon: LucideIcons.shieldAlert,
                      accent: const Color(0xFFD97706),
                      stats: fl,
                      isSi: isSi,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildConditionTelemetryCard({
    required String title,
    required IconData icon,
    required Color accent,
    required ({int screened, int high, int watch, int low, double? avgProb}) stats,
    required bool isSi,
  }) {
    final avgPct = stats.avgProb != null ? '${(stats.avgProb! * 100).toStringAsFixed(0)}%' : '--';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 17, color: accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      isSi
                          ? 'පරීක්ෂා කළ: ${stats.screened}'
                          : 'Checked: ${stats.screened}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    avgPct,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: stats.avgProb != null ? accent : const Color(0xFF94A3B8),
                    ),
                  ),
                  Text(
                    isSi ? 'සාමාන්‍ය අවදානම' : 'Avg Risk',
                    style: const TextStyle(fontSize: 9.5, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildTierPill(isSi ? 'අඩු' : 'Low', stats.low, _lowColor),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildTierPill(isSi ? 'අවධානය' : 'Watch', stats.watch, _modColor),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildTierPill(isSi ? 'ඉහළ' : 'High', stats.high, _highColor),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTierPill(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        children: [
          Text(
            '$count',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: color),
          ),
          Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: Color(0xFF475569),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // 6. TRI-DOMAIN RESIDENT CLINICAL MATRIX
  // ============================================================================
  Widget _buildResidentClinicalMatrix(bool isSi) {
    final rows = _filteredMatrixResidents;
    final highCount = _residents.where((r) => r.compositePriority == 'HIGH').length;
    final modCount = _residents.where((r) => r.compositePriority == 'MODERATE').length;
    final lowCount = _residents.where((r) => r.compositePriority == 'LOW').length;
    final needsMeta = _residents.where((r) => r.latestMetabolic == null).length;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 14,
            runSpacing: 12,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isSi
                        ? 'සියලුම නේවාසිකයින්ගේ සෞඛ්‍ය සාරාංශය'
                        : 'All Residents Health Summary',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  Text(
                    isSi
                        ? 'එක් එක් නේවාසිකයාගේ අංශ 3ම ලකුණු බලන්න හෝ සම්පූර්ණ වාර්තාව විවෘත කරන්න'
                        : 'See each resident\'s scores across all 3 areas or open their full report',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                ],
              ),
              SizedBox(
                width: 280,
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: isSi ? 'නම හෝ කාමර අංකය සොයන්න...' : 'Search resident or room...',
                    hintStyle: const TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8)),
                    prefixIcon: const Icon(LucideIcons.search, size: 16, color: Color(0xFF64748B)),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () => _searchController.clear(),
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildFilterChip('ALL', isSi ? 'සියල්ල' : 'All Residents', _residents.length, const Color(0xFF4F46E5)),
              _buildFilterChip('HIGH', isSi ? 'ඉහළ අවදානම්' : 'High Risk', highCount, _highColor),
              _buildFilterChip('MODERATE', isSi ? 'අවධානයට' : 'Needs Watch', modCount, _modColor),
              _buildFilterChip('LOW', isSi ? 'හොඳ තත්ත්වයේ' : 'Doing Well', lowCount, _lowColor),
              _buildFilterChip('NEEDS_META', isSi ? 'ශරීර පරීක්ෂාව අවශ්‍ය' : 'Needs Metabolic Check', needsMeta, _metaColor),
            ],
          ),
          const SizedBox(height: 16),
          if (rows.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 32),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  const Icon(LucideIcons.searchX, size: 30, color: Color(0xFF94A3B8)),
                  const SizedBox(height: 8),
                  Text(
                    isSi ? 'ගැලපෙන නේවාසිකයින් හමු නොවීය' : 'No matching residents found',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF475569)),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: rows.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) => _buildMatrixRowCard(rows[index], isSi),
            ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String key, String label, int count, Color color) {
    final active = _matrixFilter == key;
    return InkWell(
      onTap: () => setState(() => _matrixFilter = key),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? color : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: active ? color : const Color(0xFFE2E8F0)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: active ? Colors.white : const Color(0xFF334155),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: active ? Colors.white.withValues(alpha: 0.22) : color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: active ? Colors.white : color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMatrixRowCard(_ResidentAnalyticsRow r, bool isSi) {
    final prioColor = r.compositePriority == 'HIGH'
        ? _highColor
        : (r.compositePriority == 'MODERATE'
            ? _modColor
            : (r.compositePriority == 'LOW' ? _lowColor : const Color(0xFF64748B)));
    final prioLabel = switch (r.compositePriority) {
      'HIGH' => isSi ? 'ඉහළ අවදානම්' : 'High Risk',
      'MODERATE' => isSi ? 'අවධානයට' : 'Needs Watch',
      'LOW' => isSi ? 'හොඳ තත්ත්වයේ' : 'Doing Well',
      _ => isSi ? 'පරීක්ෂා නැත' : 'Not Checked',
    };

    final displayName = r.displayName(isSi);
    final initials = displayName
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0])
        .join()
        .toUpperCase();

    final metaTier = r.metabolicWorstTier;
    final metaLabel = metaTier == null
        ? (isSi ? 'පරීක්ෂා නැත' : 'Not Checked')
        : (metaTier == 'high'
            ? (isSi ? 'ඉහළ' : 'High Risk')
            : (metaTier == 'watch'
                ? (isSi ? 'අවධානය' : 'Watch')
                : (isSi ? 'හොඳයි' : 'Good')));
    final metaBadgeColor = metaTier == null
        ? const Color(0xFF64748B)
        : (metaTier == 'high' ? _highColor : (metaTier == 'watch' ? _modColor : _lowColor));

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: r.compositePriority == 'HIGH'
              ? _highColor.withValues(alpha: 0.35)
              : const Color(0xFFE2E8F0),
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 14,
        runSpacing: 12,
        children: [
          // Identity
          SizedBox(
            width: 230,
            child: Row(
              children: [
                CarevoraAvatar(
                  avatarUrl: r.avatarUrl,
                  radius: 22,
                  initials: initials.isEmpty ? 'R' : initials,
                  backgroundColor: prioColor.withValues(alpha: 0.14),
                  foregroundColor: prioColor,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isSi
                            ? 'කාමරය ${r.roomNumber} • #${r.id}'
                            : 'Room ${r.roomNumber} • #${r.id}',
                        style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // 3 Domain Score Pills
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildDomainValueChip(
                icon: LucideIcons.brain,
                label: isSi ? 'මතකය' : 'Cognitive',
                value: r.cognitiveScore != null ? '${r.cognitiveScore!.toStringAsFixed(0)}%' : '--',
                color: _cogColor,
              ),
              _buildDomainValueChip(
                icon: LucideIcons.heartPulse,
                label: isSi ? 'මානසික' : 'Emotional',
                value: r.emotionalScore != null ? '${r.emotionalScore!.toStringAsFixed(0)}%' : '--',
                color: _emoColor,
              ),
              _buildDomainValueChip(
                icon: LucideIcons.activity,
                label: isSi ? 'ශරීර' : 'Metabolic',
                value: metaLabel,
                color: metaBadgeColor,
              ),
            ],
          ),

          // Priority Badge + Actions
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: prioColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: prioColor.withValues(alpha: 0.3)),
                ),
                child: Text(
                  prioLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: prioColor,
                  ),
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => _openResidentReportDialog(r, isSi),
                icon: const Icon(LucideIcons.fileBarChart2, size: 14),
                label: Text(isSi ? 'වාර්තාව' : 'Report'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
              OutlinedButton(
                onPressed: () => context.go('/dashboard/care-plans?residentId=${r.id}'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _cogColor,
                  side: BorderSide(color: _cogColor.withValues(alpha: 0.4)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  textStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                child: Text(isSi ? 'සැලැස්ම' : 'Care Plan'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDomainValueChip({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            '$label: ',
            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
          ),
          Text(
            value,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color),
          ),
        ],
      ),
    );
  }

  // ============================================================================
  // 7. MODALS: RESIDENT 3-DOMAIN WEEKLY REPORT & FACILITY EXECUTIVE REPORT
  // ============================================================================
  ({
    double? delta,
    double? minVal,
    double? maxVal,
    int count,
  }) _computeWeeklyFluctuation(List<({DateTime timestamp, double score})> pts) {
    if (pts.isEmpty) {
      return (delta: null, minVal: null, maxVal: null, count: 0);
    }
    double minV = pts.first.score;
    double maxV = pts.first.score;
    for (final p in pts) {
      if (p.score < minV) minV = p.score;
      if (p.score > maxV) maxV = p.score;
    }
    final double? delta = pts.length >= 2 ? (pts.last.score - pts.first.score) : null;
    return (delta: delta, minVal: minV, maxVal: maxV, count: pts.length);
  }

  List<FlSpot> _build7DaySpots(
    List<({DateTime timestamp, double score})> pts,
    DateTime startDay,
  ) {
    final Map<int, List<double>> byDay = {};
    for (final p in pts) {
      final d = DateTime(p.timestamp.year, p.timestamp.month, p.timestamp.day);
      final idx = d.difference(startDay).inDays;
      if (idx >= 0 && idx <= 6) {
        byDay.putIfAbsent(idx, () => []).add(p.score);
      }
    }
    final sortedKeys = byDay.keys.toList()..sort();
    return sortedKeys.map((dayIdx) {
      final vals = byDay[dayIdx]!;
      final avg = vals.reduce((a, b) => a + b) / vals.length;
      return FlSpot(dayIdx.toDouble(), double.parse(avg.toStringAsFixed(1)));
    }).toList();
  }

  String _shortDayLabel(DateTime day, bool isSi) {
    const siDays = ['සඳු', 'අඟ', 'බදා', 'බ්‍රහ', 'සිකු', 'සෙන', 'ඉරි'];
    const enDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final w = day.weekday - 1;
    final prefix = isSi ? siDays[w] : enDays[w];
    return '$prefix ${day.day}';
  }

  void _openResidentReportDialog(_ResidentAnalyticsRow r, bool isSi) {
    final dm = r.outcomeFor('diabetes');
    final cvd = r.outcomeFor('cvd');
    final fl = r.outcomeFor('fatty_liver');
    final name = r.displayName(isSi);

    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final weekStartDay = todayStart.subtract(const Duration(days: 6));

    final cogStats = _computeWeeklyFluctuation(r.cognitiveHistory7d);
    final emoStats = _computeWeeklyFluctuation(r.emotionalHistory7d);
    final metaStats = _computeWeeklyFluctuation(r.metabolicHistory7d);

    final cogSpots = _build7DaySpots(r.cognitiveHistory7d, weekStartDay);
    final emoSpots = _build7DaySpots(r.emotionalHistory7d, weekStartDay);
    final metaSpots = _build7DaySpots(r.metabolicHistory7d, weekStartDay);

    final reportText = StringBuffer()
      ..writeln(isSi
          ? 'CAREVORA — සතිපතා ත්‍රි-අංශ සෞඛ්‍ය වාර්තාව (අවසන් දින 7)'
          : 'CAREVORA — 7-DAY RESIDENT 3-DOMAIN REPORT')
      ..writeln('${isSi ? 'නම' : 'Resident'}: $name (#${r.id}, ${isSi ? 'කාමරය' : 'Room'} ${r.roomNumber})')
      ..writeln('${isSi ? 'මධ්‍යස්ථානය' : 'Facility'}: ${r.elderHomeName}')
      ..writeln('${isSi ? 'කාලසීමාව' : 'Period'}: ${_shortDayLabel(weekStartDay, isSi)} – ${_shortDayLabel(todayStart, isSi)}')
      ..writeln('----------------------------------------')
      ..writeln(
          '${isSi ? '1. මතක පරීක්ෂාව (Cognitive 7d Avg)' : '1. Cognitive 7d Avg'}: ${r.cognitiveScore != null ? '${r.cognitiveScore!.toStringAsFixed(1)}%' : '--'}${cogStats.delta != null ? ' (${cogStats.delta! >= 0 ? '+' : ''}${cogStats.delta!.toStringAsFixed(1)}%)' : ''}')
      ..writeln(
          '${isSi ? '2. මානසික සුවතාවය (Emotional 7d Avg)' : '2. Emotional 7d Avg'}: ${r.emotionalScore != null ? '${r.emotionalScore!.toStringAsFixed(1)}%' : '--'}${emoStats.delta != null ? ' (${emoStats.delta! >= 0 ? '+' : ''}${emoStats.delta!.toStringAsFixed(1)}%)' : ''}')
      ..writeln(
          '${isSi ? '3. ශරීර සෞඛ්‍යය (Metabolic 7d Avg)' : '3. Metabolic 7d Avg'}: ${r.metabolicHealthScore != null ? '${r.metabolicHealthScore!.toStringAsFixed(1)}%' : (isSi ? 'පරීක්ෂා නැත' : 'Not Screened')}');

    final compositeScore = r.compositeHealthScore;
    final priority = r.compositePriority;
    final Color statusColor = priority == 'HIGH'
        ? _highColor
        : (priority == 'MODERATE'
            ? _modColor
            : (priority == 'UNSCREENED' ? const Color(0xFF94A3B8) : _lowColor));
    final String statusLabel = priority == 'HIGH'
        ? (isSi ? 'ඉහළ අවදානම' : 'High Risk')
        : (priority == 'MODERATE'
            ? (isSi ? 'අවධානයට' : 'Needs Watch')
            : (priority == 'UNSCREENED'
                ? (isSi ? 'පරීක්ෂා නැත' : 'Unscreened')
                : (isSi ? 'හොඳ තත්ත්වයේ' : 'Doing Well')));

    showDialog(
      context: context,
      builder: (ctx) {
        int chartFilter = 0; // 0 = All 3, 1 = Cognitive, 2 = Emotional, 3 = Metabolic
        return StatefulBuilder(
          builder: (context, setModalState) {
            final List<LineChartBarData> chartBars = [];
            if ((chartFilter == 0 || chartFilter == 1) && cogSpots.isNotEmpty) {
              chartBars.add(
                LineChartBarData(
                  spots: cogSpots,
                  isCurved: true,
                  preventCurveOverShooting: true,
                  color: _cogColor,
                  barWidth: 3.2,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, p, b, i) => FlDotCirclePainter(
                      radius: 4.5,
                      color: Colors.white,
                      strokeWidth: 2.5,
                      strokeColor: _cogColor,
                    ),
                  ),
                  belowBarData: BarAreaData(
                    show: true,
                    color: _cogColor.withValues(alpha: 0.08),
                  ),
                ),
              );
            }
            if ((chartFilter == 0 || chartFilter == 2) && emoSpots.isNotEmpty) {
              chartBars.add(
                LineChartBarData(
                  spots: emoSpots,
                  isCurved: true,
                  preventCurveOverShooting: true,
                  color: _emoColor,
                  barWidth: 3.2,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, p, b, i) => FlDotCirclePainter(
                      radius: 4.5,
                      color: Colors.white,
                      strokeWidth: 2.5,
                      strokeColor: _emoColor,
                    ),
                  ),
                  belowBarData: BarAreaData(
                    show: true,
                    color: _emoColor.withValues(alpha: 0.08),
                  ),
                ),
              );
            }
            if ((chartFilter == 0 || chartFilter == 3) && metaSpots.isNotEmpty) {
              chartBars.add(
                LineChartBarData(
                  spots: metaSpots,
                  isCurved: true,
                  preventCurveOverShooting: true,
                  color: _metaColor,
                  barWidth: 3.2,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, p, b, i) => FlDotCirclePainter(
                      radius: 4.5,
                      color: Colors.white,
                      strokeWidth: 2.5,
                      strokeColor: _metaColor,
                    ),
                  ),
                  belowBarData: BarAreaData(
                    show: true,
                    color: _metaColor.withValues(alpha: 0.08),
                  ),
                ),
              );
            }

            return Dialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              backgroundColor: const Color(0xFFF8FAFC),
              insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 880,
                  maxHeight: MediaQuery.of(ctx).size.height * 0.90,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 1. Modern Gradient Header with Elder Name & Week Summary
                    Container(
                      padding: const EdgeInsets.fromLTRB(22, 18, 16, 18),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFF4F46E5), Color(0xFF7C3AED), Color(0xFF0D9488)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                      ),
                      child: Row(
                        children: [
                          CarevoraAvatar(
                            avatarUrl: r.avatarUrl,
                            radius: 26,
                            initials: name.isNotEmpty ? name[0].toUpperCase() : 'E',
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      name,
                                      style: const TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: statusColor.withValues(alpha: 0.25),
                                        borderRadius: BorderRadius.circular(99),
                                        border: Border.all(
                                          color: Colors.white.withValues(alpha: 0.45),
                                        ),
                                      ),
                                      child: Text(
                                        statusLabel,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  isSi
                                      ? 'කාමරය ${r.roomNumber} • #${r.id} • අවසන් දින 7 වාර්තාව (${_shortDayLabel(weekStartDay, true)} – ${_shortDayLabel(todayStart, true)})'
                                      : 'Room ${r.roomNumber} • #${r.id} • 7-Day Report (${_shortDayLabel(weekStartDay, false)} – ${_shortDayLabel(todayStart, false)})',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.white.withValues(alpha: 0.9),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (compositeScore != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    '${compositeScore.toStringAsFixed(0)}%',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    isSi ? 'සතියේ සමස්තය' : '7d Overall',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white.withValues(alpha: 0.9),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const Icon(Icons.close_rounded, color: Colors.white),
                          ),
                        ],
                      ),
                    ),

                    // 2. Scrollable Body: 3 Score+Fluctuation Cards, 7-Day Line Chart, Recommendations
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 3 Weekly Domain Score & Fluctuation Cards
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final bool stack = constraints.maxWidth < 660;
                                final cogCard = _buildWeeklyDomainReportCard(
                                  icon: LucideIcons.brain,
                                  color: _cogColor,
                                  title: isSi ? 'මතක සෞඛ්‍යය' : 'Cognitive',
                                  score: r.cognitiveScore,
                                  stats: cogStats,
                                  isSi: isSi,
                                );
                                final emoCard = _buildWeeklyDomainReportCard(
                                  icon: LucideIcons.heartPulse,
                                  color: _emoColor,
                                  title: isSi ? 'මානසික සුවය' : 'Emotional',
                                  score: r.emotionalScore,
                                  stats: emoStats,
                                  isSi: isSi,
                                );
                                final metaCard = _buildWeeklyDomainReportCard(
                                  icon: LucideIcons.activity,
                                  color: _metaColor,
                                  title: isSi ? 'ශරීර සෞඛ්‍යය' : 'Metabolic',
                                  score: r.metabolicHealthScore,
                                  stats: metaStats,
                                  isSi: isSi,
                                  extraBottom: r.latestMetabolic != null
                                      ? Padding(
                                          padding: const EdgeInsets.only(top: 10),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: _buildMiniOutcomeBadge(
                                                  isSi ? 'දියවැඩියාව' : 'Diabetes',
                                                  dm,
                                                  isSi,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: _buildMiniOutcomeBadge(
                                                  isSi ? 'හෘද' : 'Heart',
                                                  cvd,
                                                  isSi,
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: _buildMiniOutcomeBadge(
                                                  isSi ? 'අක්මාව' : 'Liver',
                                                  fl,
                                                  isSi,
                                                ),
                                              ),
                                            ],
                                          ),
                                        )
                                      : null,
                                );

                                if (stack) {
                                  return Column(
                                    children: [
                                      cogCard,
                                      const SizedBox(height: 10),
                                      emoCard,
                                      const SizedBox(height: 10),
                                      metaCard,
                                    ],
                                  );
                                }
                                return IntrinsicHeight(
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(child: cogCard),
                                      const SizedBox(width: 12),
                                      Expanded(child: emoCard),
                                      const SizedBox(width: 12),
                                      Expanded(child: metaCard),
                                    ],
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 18),

                            // 3. Modern 7-Day Multi-Line Fluctuation Chart
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF4F46E5).withValues(alpha: 0.05),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    spacing: 10,
                                    runSpacing: 8,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            LucideIcons.trendingUp,
                                            size: 18,
                                            color: Color(0xFF4F46E5),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            isSi
                                                ? 'සතියේ දින 7 අඩු වැඩි වීම් ප්‍රස්තාරය'
                                                : '7-Day Weekly Fluctuation Chart',
                                            style: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF0F172A),
                                            ),
                                          ),
                                        ],
                                      ),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          _buildChartFilterChip(
                                            label: isSi ? '3ම (සියල්ල)' : 'All 3',
                                            color: const Color(0xFF0F172A),
                                            selected: chartFilter == 0,
                                            onTap: () => setModalState(() => chartFilter = 0),
                                          ),
                                          _buildChartFilterChip(
                                            label: isSi ? 'මතකය' : 'Cognitive',
                                            color: _cogColor,
                                            selected: chartFilter == 1,
                                            onTap: () => setModalState(() => chartFilter = 1),
                                          ),
                                          _buildChartFilterChip(
                                            label: isSi ? 'මානසික' : 'Emotional',
                                            color: _emoColor,
                                            selected: chartFilter == 2,
                                            onTap: () => setModalState(() => chartFilter = 2),
                                          ),
                                          _buildChartFilterChip(
                                            label: isSi ? 'ශරීර' : 'Metabolic',
                                            color: _metaColor,
                                            selected: chartFilter == 3,
                                            onTap: () => setModalState(() => chartFilter = 3),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  if (chartBars.isEmpty)
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 16),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(color: const Color(0xFFE2E8F0)),
                                      ),
                                      child: Column(
                                        children: [
                                          const Icon(
                                            LucideIcons.barChart2,
                                            size: 30,
                                            color: Color(0xFF94A3B8),
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            isSi
                                                ? 'තෝරාගත් අංශය සඳහා අවසන් දින 7 තුළ ප්‍රස්තාර දත්ත නොමැත.'
                                                : 'No checkups recorded in the last 7 days for this filter.',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF64748B),
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else
                                    SizedBox(
                                      height: 215,
                                      child: LineChart(
                                        LineChartData(
                                          minX: 0,
                                          maxX: 6,
                                          minY: 0,
                                          maxY: 100,
                                          lineTouchData: LineTouchData(
                                            enabled: true,
                                            touchTooltipData: LineTouchTooltipData(
                                              getTooltipColor: (_) => const Color(0xFF0F172A),
                                              getTooltipItems: (touchedSpots) {
                                                return touchedSpots.map((s) {
                                                  String dLabel;
                                                  if (s.bar.color == _cogColor) {
                                                    dLabel = isSi ? 'මතකය' : 'Cognitive';
                                                  } else if (s.bar.color == _emoColor) {
                                                    dLabel = isSi ? 'මානසික' : 'Emotional';
                                                  } else {
                                                    dLabel = isSi ? 'ශරීර' : 'Metabolic';
                                                  }
                                                  return LineTooltipItem(
                                                    '$dLabel: ${s.y.toStringAsFixed(1)}%',
                                                    const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 11.5,
                                                      fontWeight: FontWeight.w700,
                                                    ),
                                                  );
                                                }).toList();
                                              },
                                            ),
                                          ),
                                          gridData: FlGridData(
                                            show: true,
                                            drawVerticalLine: true,
                                            horizontalInterval: 25,
                                            verticalInterval: 1,
                                            getDrawingHorizontalLine: (_) => const FlLine(
                                              color: Color(0xFFE2E8F0),
                                              strokeWidth: 1,
                                              dashArray: [4, 4],
                                            ),
                                            getDrawingVerticalLine: (_) => const FlLine(
                                              color: Color(0xFFF1F5F9),
                                              strokeWidth: 1,
                                            ),
                                          ),
                                          titlesData: FlTitlesData(
                                            leftTitles: AxisTitles(
                                              sideTitles: SideTitles(
                                                showTitles: true,
                                                reservedSize: 38,
                                                interval: 25,
                                                getTitlesWidget: (v, _) => Text(
                                                  '${v.toInt()}%',
                                                  style: const TextStyle(
                                                    fontSize: 10.5,
                                                    color: Color(0xFF64748B),
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            bottomTitles: AxisTitles(
                                              sideTitles: SideTitles(
                                                showTitles: true,
                                                reservedSize: 28,
                                                interval: 1,
                                                getTitlesWidget: (v, _) {
                                                  final idx = v.toInt();
                                                  if (idx < 0 || idx > 6) {
                                                    return const SizedBox.shrink();
                                                  }
                                                  final d = weekStartDay.add(Duration(days: idx));
                                                  return Padding(
                                                    padding: const EdgeInsets.only(top: 6),
                                                    child: Text(
                                                      _shortDayLabel(d, isSi),
                                                      style: const TextStyle(
                                                        fontSize: 10.5,
                                                        color: Color(0xFF475569),
                                                        fontWeight: FontWeight.w700,
                                                      ),
                                                    ),
                                                  );
                                                },
                                              ),
                                            ),
                                            rightTitles: const AxisTitles(
                                              sideTitles: SideTitles(showTitles: false),
                                            ),
                                            topTitles: const AxisTitles(
                                              sideTitles: SideTitles(showTitles: false),
                                            ),
                                          ),
                                          borderData: FlBorderData(show: false),
                                          lineBarsData: chartBars,
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 14,
                                    runSpacing: 6,
                                    children: [
                                      _buildReportLegendDot(
                                        _cogColor,
                                        isSi
                                            ? 'මතක සෞඛ්‍යය (${cogSpots.length})'
                                            : 'Cognitive (${cogSpots.length})',
                                      ),
                                      _buildReportLegendDot(
                                        _emoColor,
                                        isSi
                                            ? 'මානසික සුවය (${emoSpots.length})'
                                            : 'Emotional (${emoSpots.length})',
                                      ),
                                      _buildReportLegendDot(
                                        _metaColor,
                                        isSi
                                            ? 'ශරීර සෞඛ්‍යය (${metaSpots.length})'
                                            : 'Metabolic (${metaSpots.length})',
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // 5. Sticky Bottom Actions
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
                      ),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.end,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(this.context);
                              final navigator = Navigator.of(ctx);
                              await Clipboard.setData(
                                ClipboardData(text: reportText.toString()),
                              );
                              if (ctx.mounted) {
                                navigator.pop();
                              }
                              if (mounted) {
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isSi
                                          ? 'වාර්තාව පිටපත් කරන ලදී!'
                                          : 'Clinical report copied to clipboard!',
                                    ),
                                    backgroundColor: _metaColor,
                                  ),
                                );
                              }
                            },
                            icon: const Icon(LucideIcons.copy, size: 15),
                            label: Text(isSi ? 'වාර්තාව පිටපත් කරන්න' : 'Copy Report'),
                          ),
                          ElevatedButton.icon(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              context.go('/dashboard/metabolic?residentId=${r.id}');
                            },
                            icon: const Icon(LucideIcons.activity, size: 15),
                            label: Text(isSi ? 'ශරීර පරීක්ෂාව' : 'Metabolic'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _metaColor,
                              foregroundColor: Colors.white,
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              context.go('/dashboard/care-plans?residentId=${r.id}');
                            },
                            icon: const Icon(LucideIcons.clipboardList, size: 15),
                            label: Text(isSi ? 'සත්කාර සැලැස්ම' : 'Care Plan'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _cogColor,
                              foregroundColor: Colors.white,
                            ),
                          ),
                          ElevatedButton.icon(
                            onPressed: () {
                              Navigator.of(ctx).pop();
                              context.go('/dashboard/recommendations?residentId=${r.id}');
                            },
                            icon: const Icon(LucideIcons.sparkles, size: 15),
                            label: Text(isSi ? 'නිර්දේශ' : 'Recommendations'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _emoColor,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildWeeklyDomainReportCard({
    required IconData icon,
    required Color color,
    required String title,
    required double? score,
    required ({double? delta, double? minVal, double? maxVal, int count}) stats,
    required bool isSi,
    Widget? extraBottom,
  }) {
    final delta = stats.delta;
    final bool isUp = delta != null && delta > 0.4;
    final bool isDown = delta != null && delta < -0.4;
    final Color deltaColor =
        isUp ? _lowColor : (isDown ? _highColor : const Color(0xFF0284C7));
    final String deltaText;
    if (stats.count == 0) {
      deltaText = isSi ? 'මෙම සතියේ දත්ත නැත' : 'No checks this week';
    } else if (delta == null) {
      deltaText = isSi ? 'සැසි 1ක් පමණි' : '1 check this week';
    } else if (isUp) {
      deltaText = '+${delta.toStringAsFixed(1)}% ↑ (${isSi ? 'වැඩි විය' : 'Up'})';
    } else if (isDown) {
      deltaText = '${delta.toStringAsFixed(1)}% ↓ (${isSi ? 'අඩු විය' : 'Down'})';
    } else {
      deltaText = isSi ? 'ස්ථාවරයි (0.0%)' : 'Stable (0.0%)';
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.28), width: 1.3),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 16, color: color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  isSi ? 'සැසි ${stats.count}' : '${stats.count}x',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            score != null ? '${score.toStringAsFixed(1)}%' : '--',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: score != null ? color : const Color(0xFF94A3B8),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: stats.count == 0
                  ? const Color(0xFFF1F5F9)
                  : deltaColor.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              deltaText,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: stats.count == 0 ? const Color(0xFF64748B) : deltaColor,
              ),
            ),
          ),
          if (stats.minVal != null && stats.maxVal != null) ...[
            const SizedBox(height: 6),
            Text(
              isSi
                  ? 'අවම: ${stats.minVal!.toStringAsFixed(0)}%  •  උපරිම: ${stats.maxVal!.toStringAsFixed(0)}%'
                  : 'Min: ${stats.minVal!.toStringAsFixed(0)}%  •  Max: ${stats.maxVal!.toStringAsFixed(0)}%',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF64748B),
              ),
            ),
          ],
          ?extraBottom,
        ],
      ),
    );
  }

  Widget _buildChartFilterChip({
    required String label,
    required Color color,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? color : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }

  Widget _buildReportLegendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF475569),
          ),
        ),
      ],
    );
  }

  Widget _buildMiniOutcomeBadge(String title, MetabolicOutcomeResult? outcome, bool isSi) {
    final t = (outcome?.riskTier ?? '').toLowerCase();
    final c = t == 'high'
        ? _highColor
        : (t == 'watch' || t == 'moderate' ? _modColor : (t == 'low' ? _lowColor : const Color(0xFF64748B)));
    final tierLabel = outcome == null
        ? '--'
        : (t == 'high'
            ? (isSi ? 'ඉහළ' : 'High')
            : (t == 'watch' ? (isSi ? 'අවධානය' : 'Watch') : (isSi ? 'අඩු' : 'Low')));
    final probStr = outcome?.probability != null ? '${(outcome!.probability! * 100).toStringAsFixed(0)}%' : '';

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: c.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Text(title, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF475569))),
          const SizedBox(height: 3),
          Text(tierLabel, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: c)),
          if (probStr.isNotEmpty)
            Text(probStr, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
        ],
      ),
    );
  }

  void _openFacilityReportDialog(String facilityName, bool isSi) {
    final text = _buildExecutiveSummaryText(isSi, facilityName);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(LucideIcons.fileText, color: _metaColor, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isSi ? 'මධ්‍යස්ථාන සාරාංශ වාර්තාව' : 'Facility Executive Summary',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: SelectableText(
              text,
              style: const TextStyle(fontSize: 12.5, height: 1.5, color: Color(0xFF1E293B)),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(isSi ? 'වසන්න' : 'Close'),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (ctx.mounted) {
                Navigator.of(ctx).pop();
              }
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      isSi ? 'සමස්ත වාර්තාව පිටපත් කරන ලදී!' : 'Facility report copied to clipboard!',
                    ),
                    backgroundColor: _metaColor,
                  ),
                );
              }
            },
            icon: const Icon(LucideIcons.copy, size: 15),
            label: Text(isSi ? 'පිටපත් කරන්න' : 'Copy Summary'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4F46E5),
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingState(bool isSi) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 64),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          const CircularProgressIndicator(color: _metaColor),
          const SizedBox(height: 16),
          Text(
            isSi
                ? 'මතක, මානසික සහ ශරීර සෞඛ්‍ය දත්ත සජීවීව විශ්ලේෂණය කරමින්...'
                : 'Aggregating live Cognitive, Emotional & Metabolic analytics...',
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard(bool isSi) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        children: [
          const Icon(LucideIcons.alertTriangle, color: _highColor, size: 24),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              _errorMessage ?? (isSi ? 'දත්ත ලබා ගැනීමට නොහැකි විය.' : 'Failed to load analytics.'),
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Color(0xFF991B1B)),
            ),
          ),
          ElevatedButton(
            onPressed: _fetchAllAnalytics,
            style: ElevatedButton.styleFrom(backgroundColor: _highColor, foregroundColor: Colors.white),
            child: Text(isSi ? 'නැවත උත්සාහ කරන්න' : 'Retry'),
          ),
        ],
      ),
    );
  }
}

/// Custom circular progress gauge for the Composite Facility Wellness Index.
class _RadialGaugePainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color trackColor;

  const _RadialGaugePainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 6;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7.5
      ..strokeCap = StrokeCap.round;

    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7.5
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);
    final sweep = 2 * math.pi * fraction.clamp(0.0, 1.0);
    if (sweep > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweep,
        false,
        arcPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RadialGaugePainter oldDelegate) =>
      oldDelegate.fraction != fraction || oldDelegate.color != color;
}

/// Bespoke animated analytics backdrop for Reports & Analytics:
/// Subtle clinical telemetry spline waves, constellation data nodes,
/// and soft rising mini bar-graph silhouettes in the outer gutters.
class _ReportsAnalyticsBackdrop extends StatefulWidget {
  const _ReportsAnalyticsBackdrop();

  @override
  State<_ReportsAnalyticsBackdrop> createState() => _ReportsAnalyticsBackdropState();
}

class _ReportsAnalyticsBackdropState extends State<_ReportsAnalyticsBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) => CustomPaint(
          painter: _ReportsAnalyticsBackdropPainter(t: _ctrl.value),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _ReportsAnalyticsBackdropPainter extends CustomPainter {
  final double t;

  const _ReportsAnalyticsBackdropPainter({required this.t});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final angle = t * 2 * math.pi;

    // 1. Soft executive corner aura washes (ocean-indigo, teal, coral)
    _drawGlow(
      canvas,
      Offset(size.width * 0.06 + math.sin(angle) * 20, size.height * 0.14),
      210,
      const Color(0xFF6366F1).withValues(alpha: 0.09),
    );
    _drawGlow(
      canvas,
      Offset(size.width * 0.94 + math.cos(angle) * 20, size.height * 0.24),
      220,
      const Color(0xFF0D9488).withValues(alpha: 0.09),
    );
    _drawGlow(
      canvas,
      Offset(size.width * 0.92, size.height * 0.85 + math.sin(angle * 0.8) * 18),
      220,
      const Color(0xFFEC4899).withValues(alpha: 0.075),
    );

    // 2. Flowing telemetry spline ribbons across top and bottom edges
    _drawTelemetryWave(
      canvas,
      size,
      baseY: size.height * 0.22,
      amplitude: 16,
      phase: angle,
      color: const Color(0xFF6366F1).withValues(alpha: 0.10),
    );
    _drawTelemetryWave(
      canvas,
      size,
      baseY: size.height * 0.78,
      amplitude: 18,
      phase: -angle * 0.85 + 1.2,
      color: const Color(0xFF0D9488).withValues(alpha: 0.10),
    );

    // 3. Constellation data nodes in left & right side margins
    final leftNodes = [
      Offset(18 + math.sin(angle) * 5, size.height * 0.34),
      Offset(42 + math.cos(angle * 1.1) * 6, size.height * 0.44),
      Offset(22 + math.sin(angle * 0.9) * 5, size.height * 0.56),
    ];
    final rightNodes = [
      Offset(size.width - 20 + math.cos(angle) * 5, size.height * 0.38),
      Offset(size.width - 44 + math.sin(angle * 1.1) * 6, size.height * 0.50),
      Offset(size.width - 24 + math.cos(angle * 0.8) * 5, size.height * 0.62),
    ];
    _drawConstellation(canvas, leftNodes, const Color(0xFF6366F1));
    _drawConstellation(canvas, rightNodes, const Color(0xFF0D9488));

    // 4. Subtle animated mini bar-chart equalizer clusters on far bottom corners
    _drawMiniBars(
      canvas,
      Offset(14, size.height * 0.88),
      angle,
      const Color(0xFF0D9488).withValues(alpha: 0.16),
    );
    _drawMiniBars(
      canvas,
      Offset(size.width - 52, size.height * 0.14),
      angle + 1.8,
      const Color(0xFFEC4899).withValues(alpha: 0.15),
    );
  }

  void _drawGlow(Canvas canvas, Offset c, double r, Color color) {
    final p = Paint()
      ..shader = RadialGradient(
        colors: [color, color.withValues(alpha: 0.0)],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, p);
  }

  void _drawTelemetryWave(
    Canvas canvas,
    Size size, {
    required double baseY,
    required double amplitude,
    required double phase,
    required Color color,
  }) {
    final path = Path();
    const steps = 48;
    for (int i = 0; i <= steps; i++) {
      final x = size.width * (i / steps);
      final y = baseY +
          math.sin((i / steps) * 4 * math.pi + phase) * amplitude +
          math.cos((i / steps) * 2 * math.pi - phase * 0.6) * (amplitude * 0.45);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  void _drawConstellation(Canvas canvas, List<Offset> pts, Color color) {
    final linePaint = Paint()
      ..color = color.withValues(alpha: 0.14)
      ..strokeWidth = 1.1;
    for (int i = 0; i < pts.length - 1; i++) {
      canvas.drawLine(pts[i], pts[i + 1], linePaint);
    }
    for (final pt in pts) {
      canvas.drawCircle(pt, 5.5, Paint()..color = color.withValues(alpha: 0.10));
      canvas.drawCircle(pt, 2.5, Paint()..color = color.withValues(alpha: 0.34));
    }
  }

  void _drawMiniBars(Canvas canvas, Offset origin, double phase, Color color) {
    final p = Paint()..color = color;
    for (int i = 0; i < 4; i++) {
      final h = 10.0 + 16.0 * (0.5 + 0.5 * math.sin(phase * 2.0 + i * 0.9));
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(origin.dx + i * 9.0, origin.dy - h, 5.5, h),
        const Radius.circular(3),
      );
      canvas.drawRRect(rect, p);
    }
  }

  @override
  bool shouldRepaint(covariant _ReportsAnalyticsBackdropPainter oldDelegate) =>
      oldDelegate.t != t;
}
