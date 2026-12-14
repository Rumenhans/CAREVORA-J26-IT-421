import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../data/mock/mock_carevora_data.dart';
import '../../../../data/models/carevora_models.dart';
import '../../../../shared/widgets/carevora_avatar.dart';
import '../../application/emotional_assessment_service.dart';
import '../../application/social_audit_service.dart';
import 'caregiver_social_audit_dialog.dart';
import 'consent_clinical_governance_dialog.dart';

/// Unique, data-driven Caregiver Weekly Emotional Wellness view
/// presenting a 7-day trend chart, interactive daily overview strip,
/// modality insights, caregiver attention notes, and detailed session records.
class CaregiverWeeklyEmotionalWellnessView extends StatefulWidget {
  final List<Resident> residents;
  final Resident fallbackResident;
  final String facilityName;
  final bool isSinhala;
  final VoidCallback onBackToResidents;
  final String Function(String? iso) formatTimestamp;
  final String? authToken;
  final String? caregiverName;
  final void Function(int residentId, SocialAuditRecord record)? onSocialAuditSaved;
  final Widget Function({
    required double questionnaireWellness,
    required double effWeightQ,
    required int favorableCount,
    required int skippedCount,
    required bool hasFacialActivity,
    required double effWeightF,
    required double facialScore,
    required String dominantFaceEmotion,
    required double facialConf,
    required bool hasVoiceSession,
    required double effWeightV,
    required double voiceScore,
    required String voiceEmotion,
    required double voiceConf,
  }) buildMultimodalBreakdownBox;

  const CaregiverWeeklyEmotionalWellnessView({
    super.key,
    required this.residents,
    required this.fallbackResident,
    required this.facilityName,
    required this.isSinhala,
    required this.onBackToResidents,
    required this.formatTimestamp,
    this.authToken,
    this.caregiverName,
    this.onSocialAuditSaved,
    required this.buildMultimodalBreakdownBox,
  });

  @override
  State<CaregiverWeeklyEmotionalWellnessView> createState() =>
      _CaregiverWeeklyEmotionalWellnessViewState();
}

class _CaregiverWeeklyEmotionalWellnessViewState
    extends State<CaregiverWeeklyEmotionalWellnessView> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedResidentKey;
  int _weekOffset = 0; // 0 = current week (Mon..Sun), -1 = last week, etc.
  int? _selectedDayIndex; // 0..6 within active week
  bool _showAllWeekSessions = false;
  int? _selectedSlotFilter; // null = show all sessions for selected day, 0..2 = focus slot 1..3

  Future<void> _handleMarkSocialParticipation({
    required Map<String, dynamic> item,
    required _ResidentOption activeResident,
  }) async {
    final bool isSinhala = widget.isSinhala;
    final int backendResidentId = (item['residentId'] as num?)?.toInt() ??
        int.tryParse(activeResident.residentId) ??
        int.tryParse(widget.fallbackResident.id) ??
        1;

    Resident targetResident = widget.fallbackResident;
    for (final r in widget.residents) {
      if (int.tryParse(r.id) == backendResidentId ||
          r.name.trim().toLowerCase() == activeResident.name.trim().toLowerCase()) {
        targetResident = r;
        break;
      }
    }

    // Check Phase 4D Strict Opt-In Consent for SOCIAL_AUDIT before opening form
    final consentStatus = await EmotionalAssessmentService.fetchConsentStatus(
      residentId: backendResidentId,
      scope: 'SOCIAL_AUDIT',
      token: widget.authToken,
    );

    if (!mounted) return;
    if (consentStatus['active'] != true) {
      final stateStr = consentStatus['state']?.toString() ?? 'MISSING';
      if (stateStr == 'UNREACHABLE' || stateStr == 'UNAVAILABLE') {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                isSinhala
                    ? 'අනුමැතිය පරීක්ෂා කළ නොහැක (HTTP ${consentStatus['statusCode'] ?? 'N/A'})'
                    : 'Could not verify resident consent status (HTTP ${consentStatus['statusCode'] ?? 'N/A'}).',
              ),
              backgroundColor: AppColors.riskHigh,
              behavior: SnackBarBehavior.floating,
            ),
          );
        return;
      }

      String selectedAuthBy = 'RESIDENT';
      final guardianCtrl = TextEditingController();
      final bool? granted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (consentCtx) => StatefulBuilder(
          builder: (cCtx, setConsentState) {
            final isGuardian = selectedAuthBy != 'RESIDENT';
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: Row(
                children: [
                  const Icon(LucideIcons.shieldCheck, color: AppColors.primary, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isSinhala
                          ? 'සමාජ විගණන අනුමැතිය අවශ්‍යයි'
                          : 'Social Audit Opt-In Consent Required',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isSinhala
                        ? '${activeResident.name} සඳහා සමාජීය සහභාගීත්ව දත්ත සටහන් කිරීමට සක්‍රීය අනුමැතියක් (Consent: $stateStr) අවශ්‍යයි.'
                        : 'Active consent ($stateStr) is required before recording a caregiver social audit for ${activeResident.name}.',
                    style: const TextStyle(fontSize: 13, color: AppColors.body),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: selectedAuthBy,
                    decoration: InputDecoration(
                      labelText: isSinhala ? 'අනුමැතිය දුන්නේ' : 'Authorized By',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'RESIDENT', child: Text('Resident')),
                      DropdownMenuItem(value: 'LEGAL_GUARDIAN', child: Text('Legal Guardian')),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setConsentState(() => selectedAuthBy = v);
                      }
                    },
                  ),
                  if (isGuardian) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: guardianCtrl,
                      decoration: InputDecoration(
                        labelText: isSinhala ? 'භාරකරුගේ නම' : 'Guardian Full Name',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        isDense: true,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(consentCtx, false),
                  child: Text(isSinhala ? 'අවලංගු කරන්න' : 'Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    if (isGuardian && guardianCtrl.text.trim().isEmpty) return;
                    Navigator.pop(consentCtx, true);
                  },
                  child: Text(isSinhala ? 'අනුමැතිය දී ඉදිරියට' : 'Grant Consent & Continue'),
                ),
              ],
            );
          },
        ),
      );
      final guardianNameVal = guardianCtrl.text.trim();
      guardianCtrl.dispose();

      if (granted != true || !mounted) return;
      final bool okConsent = await EmotionalAssessmentService.recordResidentConsent(
        residentId: backendResidentId,
        consentVersion: 'v1.0',
        modalityScope: 'ALL',
        authorizedBy: selectedAuthBy,
        guardianName: selectedAuthBy != 'RESIDENT' ? guardianNameVal : null,
        token: widget.authToken,
      );
      if (!mounted) return;
      if (!okConsent) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                isSinhala ? 'අනුමැතිය සුරැකීම අසාර්ථක විය.' : 'Failed to save resident consent.',
              ),
              backgroundColor: AppColors.riskHigh,
              behavior: SnackBarBehavior.floating,
            ),
          );
        return;
      }
    }

    if (!mounted) return;
    await showDialog<SocialAuditRecord>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CaregiverSocialAuditDialog(
        resident: targetResident,
        backendResidentId: backendResidentId,
        caregiverName: (widget.caregiverName != null && widget.caregiverName!.trim().isNotEmpty)
            ? widget.caregiverName!.trim()
            : 'Caregiver Staff',
        authToken: widget.authToken,
        onAuditSaved: (record) {
          _applyCompletedSocialAuditToSession(
            item: item,
            residentId: backendResidentId,
            record: record,
          );
        },
      ),
    );
  }

  Future<void> _applyCompletedSocialAuditToSession({
    required Map<String, dynamic> item,
    required int residentId,
    required SocialAuditRecord record,
  }) async {
    final bool isSinhala = widget.isSinhala;
    final double qScore = (item['questionnaireWellness'] as num?)?.toDouble() ?? 0.0;
    final int answeredCount = (item['answeredCount'] as num?)?.toInt() ?? 0;
    final int totalQuestions = (item['totalQuestions'] as num?)?.toInt() ?? 10;
    final bool hasFacialActivity = item['hasFacialActivity'] == true;
    final double? facialScore = hasFacialActivity
        ? (item['facialScore'] as num?)?.toDouble()
        : null;
    final bool hasVoiceSession = item['hasVoiceSession'] == true;
    final double? voiceScore = hasVoiceSession
        ? (item['voiceScore'] as num?)?.toDouble()
        : null;

    final fusion = EmotionalAssessmentService.computeMultimodalFusion(
      questionnaireScore: qScore,
      socialScore: record.socialScore,
      facialScore: facialScore,
      vocalScore: voiceScore,
    );

    final bool hasSocial = record.socialScore != null;
    final bool all4Complete = (answeredCount >= totalQuestions) &&
        hasSocial &&
        hasFacialActivity &&
        hasVoiceSession;

    final updatedItem = Map<String, dynamic>.from(item);
    updatedItem['hasSocialAudit'] = hasSocial;
    if (record.socialScore != null) {
      updatedItem['socialScore'] = record.socialScore;
    }
    updatedItem['socialAuditId'] = record.id;
    updatedItem['wellnessScore'] = fusion.wellnessScore;
    updatedItem['lonelinessRisk'] = fusion.lonelinessRisk;
    updatedItem['riskTier'] = fusion.riskTier;
    updatedItem['isHighRisk'] = fusion.lonelinessRisk >= 65.0;
    updatedItem['effWeightQ'] = fusion.effWeightQ;
    updatedItem['effWeightS'] = fusion.effWeightS;
    updatedItem['effWeightF'] = fusion.effWeightF;
    updatedItem['effWeightV'] = fusion.effWeightV;
    updatedItem['activeModalityCount'] = fusion.activeModalityCount;
    updatedItem['all4ModalitiesComplete'] = all4Complete;
    updatedItem['formulaSummary'] = fusion.formulaSummary;
    updatedItem['submitted'] = true;

    await EmotionalAssessmentService.recordLiveElderAssessmentSummary(updatedItem);
    widget.onSocialAuditSaved?.call(residentId, record);

    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            isSinhala
                ? (all4Complete
                    ? '✅ සමාජීය සහභාගීත්වය (${record.socialScore?.toStringAsFixed(1) ?? "0.0"}%) සුරැකුණා • ක්‍රම 4ම සම්පූර්ණයි — අවසන් ලකුණු: ${fusion.wellnessScore.toStringAsFixed(1)}%'
                    : '✅ සමාජීය සහභාගීත්වය (${record.socialScore?.toStringAsFixed(1) ?? "0.0"}%) සුරැකුණා!')
                : (all4Complete
                    ? '✅ Social Audit (${record.socialScore?.toStringAsFixed(1) ?? "0.0"}%) saved • All 4 modalities complete — Final Wellness Score: ${fusion.wellnessScore.toStringAsFixed(1)}%'
                    : '✅ Social Audit (${record.socialScore?.toStringAsFixed(1) ?? "0.0"}%) saved!'),
          ),
          backgroundColor: AppColors.riskLow,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  DateTime _startOfWeek(DateTime date) {
    final normalized = DateTime(date.year, date.month, date.day);
    return normalized.subtract(Duration(days: normalized.weekday - 1));
  }

  DateTime? _parseTs(String? iso) {
    if (iso == null || iso.trim().isEmpty) return null;
    return DateTime.tryParse(iso.trim())?.toLocal();
  }

  String _monthShort(int m) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return (m >= 1 && m <= 12) ? months[m - 1] : '';
  }

  String _dayShort(int weekday) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return (weekday >= 1 && weekday <= 7) ? days[weekday - 1] : '';
  }

  String _formatWeekRange(DateTime mon, DateTime sun) {
    if (mon.month == sun.month && mon.year == sun.year) {
      return '${mon.day} – ${sun.day} ${_monthShort(sun.month)} ${sun.year}';
    }
    return '${mon.day} ${_monthShort(mon.month)} – ${sun.day} ${_monthShort(sun.month)} ${sun.year}';
  }

  String _normalizeKey(Map<String, dynamic> s) {
    final id = s['residentId']?.toString().trim() ?? '';
    final name = s['residentName']?.toString().trim() ?? '';
    if (id.isNotEmpty && id != '-') return 'id:$id';
    return 'name:${name.toLowerCase()}';
  }

  List<_ResidentOption> _collectResidentOptions(
    List<Map<String, dynamic>> allSummaries,
  ) {
    final Map<String, _ResidentOption> map = {};

    for (final r in widget.residents) {
      final key = 'id:${r.id}';
      map[key] = _ResidentOption(
        key: key,
        residentId: r.id,
        name: r.name,
        avatarUrl: r.avatarUrl,
        roomNo: r.roomNo,
      );
    }

    for (final s in allSummaries) {
      final key = _normalizeKey(s);
      final rId = s['residentId']?.toString() ?? '-';
      final rName = (s['residentName']?.toString() ?? 'Resident').trim();
      final existing = map[key];
      if (existing == null) {
        map[key] = _ResidentOption(
          key: key,
          residentId: rId,
          name: rName,
          avatarUrl: null,
          roomNo: '',
        );
      } else if (rName.isNotEmpty && existing.name.isEmpty) {
        map[key] = _ResidentOption(
          key: key,
          residentId: existing.residentId,
          name: rName,
          avatarUrl: existing.avatarUrl,
          roomNo: existing.roomNo,
        );
      }
    }

    if (map.isEmpty) {
      final fb = widget.fallbackResident;
      map['id:${fb.id}'] = _ResidentOption(
        key: 'id:${fb.id}',
        residentId: fb.id,
        name: fb.name,
        avatarUrl: fb.avatarUrl,
        roomNo: fb.roomNo,
      );
    }

    // Prioritize residents who actually have recent assessment summaries
    final list = map.values.toList();
    list.sort((a, b) {
      final aHas = allSummaries.any((s) => _normalizeKey(s) == a.key);
      final bHas = allSummaries.any((s) => _normalizeKey(s) == b.key);
      if (aHas != bHas) return aHas ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  _ResidentOption _resolveActiveResident(
    List<_ResidentOption> options,
    List<Map<String, dynamic>> allSummaries,
  ) {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = q.isEmpty
        ? options
        : options
            .where((o) =>
                o.name.toLowerCase().contains(q) ||
                o.residentId.toLowerCase().contains(q))
            .toList();

    final pool = filtered.isNotEmpty ? filtered : options;
    if (_selectedResidentKey != null) {
      final match = pool.where((o) => o.key == _selectedResidentKey).toList();
      if (match.isNotEmpty) return match.first;
    }

    // Default to resident of most recent summary if available
    if (q.isEmpty && allSummaries.isNotEmpty) {
      final latestKey = _normalizeKey(allSummaries.first);
      final match = pool.where((o) => o.key == latestKey).toList();
      if (match.isNotEmpty) return match.first;
    }

    return pool.first;
  }

  _MoodDescriptor _moodForScore(double score, bool isSinhala) {
    if (score >= 82.0) {
      return _MoodDescriptor(
        label: isSinhala ? 'ඉතා සතුටින්' : 'Very Happy',
        emoji: '😄',
        color: AppColors.riskLow,
        bgColor: AppColors.riskLowBg,
      );
    } else if (score >= 70.0) {
      return _MoodDescriptor(
        label: isSinhala ? 'සතුටින්' : 'Happy',
        emoji: '😊',
        color: AppColors.riskLow,
        bgColor: AppColors.riskLowBg,
      );
    } else if (score >= 58.0) {
      return _MoodDescriptor(
        label: isSinhala ? 'සන්සුන්' : 'Calm',
        emoji: '😌',
        color: const Color(0xFF0D9488),
        bgColor: const Color(0xFFCCFBF1),
      );
    } else if (score >= 45.0) {
      return _MoodDescriptor(
        label: isSinhala ? 'සාමාන්‍ය' : 'Neutral',
        emoji: '😐',
        color: AppColors.riskModerate,
        bgColor: AppColors.riskModerateBg,
      );
    } else {
      return _MoodDescriptor(
        label: isSinhala ? 'දුකින් / අවදානම්' : 'Sad / Needs Care',
        emoji: '😟',
        color: AppColors.riskHigh,
        bgColor: AppColors.riskHighBg,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Map<String, dynamic>>>(
      valueListenable: EmotionalAssessmentService.liveElderSummariesNotifier,
      builder: (context, allSummaries, _) {
        final residentOptions = _collectResidentOptions(allSummaries);
        final activeResident = _resolveActiveResident(residentOptions, allSummaries);

        // All records belonging to active resident
        final residentSummaries = allSummaries.where((s) {
          return _normalizeKey(s) == activeResident.key ||
              s['residentName']?.toString().trim().toLowerCase() ==
                  activeResident.name.trim().toLowerCase();
        }).toList();

        // Active 7-day calendar window (Mon .. Sun)
        final now = DateTime.now();
        final activeMonday = _startOfWeek(now).add(Duration(days: _weekOffset * 7));
        final activeSunday = activeMonday.add(const Duration(days: 6));

        // Bucket summaries into 7 daily slots (0 = Mon .. 6 = Sun)
        final List<List<Map<String, dynamic>>> dayBuckets = List.generate(7, (_) => []);
        final List<Map<String, dynamic>> weekSummaries = [];
        for (final s in residentSummaries) {
          final ts = _parseTs(s['timestamp']?.toString());
          if (ts == null) continue;
          final dayStart = DateTime(ts.year, ts.month, ts.day);
          final diff = dayStart.difference(activeMonday).inDays;
          if (diff >= 0 && diff < 7) {
            dayBuckets[diff].add(s);
            weekSummaries.add(s);
          }
        }

        // Compute daily aggregate scores (average of sessions recorded on that day)
        final List<double?> dailyScores = List.generate(7, (idx) {
          final bucket = dayBuckets[idx];
          if (bucket.isEmpty) return null;
          final sum = bucket.fold<double>(
            0.0,
            (acc, item) => acc + ((item['wellnessScore'] as num?)?.toDouble() ?? 0.0),
          );
          return double.parse((sum / bucket.length).toStringAsFixed(1));
        });

        // KPI calculations strictly from real recorded days in the week
        final List<int> assessedDayIndices = [
          for (int i = 0; i < 7; i++)
            if (dailyScores[i] != null) i,
        ];
        final int daysCompleted = assessedDayIndices.length;

        double? avgWellness;
        int? bestDayIdx;
        int? lowestDayIdx;
        double? deltaVsEarlier;

        if (assessedDayIndices.isNotEmpty) {
          final totalScore = assessedDayIndices.fold<double>(
            0.0,
            (acc, i) => acc + dailyScores[i]!,
          );
          avgWellness = totalScore / assessedDayIndices.length;

          bestDayIdx = assessedDayIndices.first;
          lowestDayIdx = assessedDayIndices.first;
          for (final i in assessedDayIndices) {
            if (dailyScores[i]! > dailyScores[bestDayIdx!]!) bestDayIdx = i;
            if (dailyScores[i]! < dailyScores[lowestDayIdx!]!) lowestDayIdx = i;
          }

          if (assessedDayIndices.length >= 2) {
            final firstScore = dailyScores[assessedDayIndices.first]!;
            final lastScore = dailyScores[assessedDayIndices.last]!;
            deltaVsEarlier = lastScore - firstScore;
          } else if (weekSummaries.length >= 2) {
            // Multiple sessions on the same single day: compare newest vs oldest today
            final newest = (weekSummaries.first['wellnessScore'] as num?)?.toDouble() ?? 0.0;
            final oldest = (weekSummaries.last['wellnessScore'] as num?)?.toDouble() ?? 0.0;
            deltaVsEarlier = newest - oldest;
          }
        }

        // Default selected day: latest assessed day in week, else today's weekday
        final int fallbackDay = assessedDayIndices.isNotEmpty
            ? assessedDayIndices.last
            : (now.weekday - 1).clamp(0, 6);
        final int selectedDay = (_selectedDayIndex ?? fallbackDay).clamp(0, 6);

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeroHeader(residentOptions, activeResident)
                  .animate()
                  .fadeIn(duration: 320.ms)
                  .slideY(begin: -0.04, end: 0),
              const SizedBox(height: 16),

              _buildResidentSpotlightCard(
                activeResident: activeResident,
                residentOptions: residentOptions,
                weekRangeLabel: _formatWeekRange(activeMonday, activeSunday),
              ).animate().fadeIn(delay: 60.ms, duration: 320.ms),
              const SizedBox(height: 16),

              _buildKpiRow(
                avgWellness: avgWellness,
                deltaVsEarlier: deltaVsEarlier,
                bestDayIdx: bestDayIdx,
                lowestDayIdx: lowestDayIdx,
                dailyScores: dailyScores,
                activeMonday: activeMonday,
                daysCompleted: daysCompleted,
                totalSessions: weekSummaries.length,
              ).animate().fadeIn(delay: 110.ms, duration: 340.ms),
              const SizedBox(height: 18),

              _buildTrendChartCard(
                dailyScores: dailyScores,
                activeMonday: activeMonday,
                selectedDay: selectedDay,
                deltaVsEarlier: deltaVsEarlier,
                bestDayIdx: bestDayIdx,
                onSelectDay: (idx) {
                  setState(() {
                    _selectedDayIndex = idx;
                    _showAllWeekSessions = false;
                    _selectedSlotFilter = null;
                  });
                },
              ).animate().fadeIn(delay: 160.ms, duration: 350.ms),
              const SizedBox(height: 18),

              _buildWeeklyOverviewStrip(
                dailyScores: dailyScores,
                dayBuckets: dayBuckets,
                activeMonday: activeMonday,
                bestDayIdx: bestDayIdx,
                lowestDayIdx: lowestDayIdx,
                selectedDay: selectedDay,
                onSelectDay: (idx) {
                  setState(() {
                    _selectedDayIndex = idx;
                    _showAllWeekSessions = false;
                    _selectedSlotFilter = null;
                  });
                },
              ).animate().fadeIn(delay: 200.ms, duration: 360.ms),
              const SizedBox(height: 20),

              _buildSelectedDaySessionsSection(
                activeResident: activeResident,
                dayBuckets: dayBuckets,
                weekSummaries: weekSummaries,
                activeMonday: activeMonday,
                selectedDay: selectedDay,
              ).animate().fadeIn(delay: 320.ms, duration: 360.ms),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeroHeader(
    List<_ResidentOption> residentOptions,
    _ResidentOption activeResident,
  ) {
    final isSinhala = widget.isSinhala;

    final String badgeText = isSinhala
        ? 'සත්කාරක ප්‍රවේශය • ${widget.facilityName}'
        : 'CAREGIVER ACCESS • ${widget.facilityName}';
    final String titleText =
        isSinhala ? 'සතිපතා මානසික සුවතාවය' : 'Weekly Emotional Wellness';
    final String subtitleText = isSinhala
        ? 'සෑම නේවාසිකයෙකුගේම සතිපතා මානසික සුවතාවයේ පැහැදිලි දැක්ම ඉක්මනින් බලන්න.'
        : "A clear picture of each resident's emotional wellbeing across the week.";

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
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
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF4F46E5).withValues(alpha: 0.22),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 720;

              final leftSection = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.26),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.shieldCheck, size: 13, color: Colors.white),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            badgeText,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              letterSpacing: 0.2,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.25),
                          ),
                        ),
                        child: const Icon(
                          LucideIcons.calendarCheck,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          titleText,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subtitleText,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white.withValues(alpha: 0.88),
                      height: 1.45,
                    ),
                  ),
                ],
              );

              final rightActions = Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Material(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      onTap: () {
                        final parsedId = int.tryParse(activeResident.residentId);
                        if (parsedId == null) return;
                        showDialog(
                          context: context,
                          builder: (_) => ConsentClinicalGovernanceDialog(
                            residentId: parsedId,
                            residentName: activeResident.name,
                            token: widget.authToken,
                            isSinhala: isSinhala,
                            onConsentChanged: () async {
                              await EmotionalAssessmentService.loadElderAssessmentSummaries();
                              if (mounted) setState(() {});
                            },
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.34),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              LucideIcons.shieldCheck,
                              size: 15,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isSinhala ? 'අනුමැති / UCLA-3' : 'Consent & UCLA-3',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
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
                        const Icon(
                          Icons.people_alt_rounded,
                          size: 16,
                          color: Color(0xFF4F46E5),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isSinhala
                              ? 'නේවාසිකයින් ${residentOptions.length}'
                              : '${residentOptions.length} Residents',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E1B4B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Material(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      onTap: widget.onBackToResidents,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.34),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              LucideIcons.arrowLeft,
                              size: 15,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isSinhala ? 'නේවාසික ලැයිස්තුව' : 'Resident Directory',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );

              if (isCompact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    leftSection,
                    const SizedBox(height: 14),
                    rightActions,
                  ],
                );
              }

              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: leftSection),
                  const SizedBox(width: 16),
                  rightActions,
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 14),

        // Search Elder Pill Bar
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: const Color(0xFFDDD2FB), width: 1.3),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                const SizedBox(width: 14),
                const Icon(LucideIcons.search, size: 18, color: AppColors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onChanged: (val) {
                      setState(() {
                        _searchQuery = val;
                      });
                    },
                    decoration: InputDecoration(
                      hintText: isSinhala
                          ? 'නේවාසිකයාගේ නමින් හෝ ID එකෙන් සොයන්න...'
                          : 'Search elder by name...',
                      hintStyle: const TextStyle(fontSize: 13.5, color: AppColors.muted),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    style: const TextStyle(fontSize: 13.5, color: AppColors.navy),
                  ),
                ),
                if (_searchQuery.isNotEmpty)
                  IconButton(
                    onPressed: () {
                      _searchController.clear();
                      setState(() {
                        _searchQuery = '';
                      });
                    },
                    icon: const Icon(LucideIcons.x, size: 16, color: AppColors.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ElevatedButton.icon(
                  onPressed: () {
                    setState(() {
                      _searchQuery = _searchController.text;
                    });
                  },
                  icon: const Icon(LucideIcons.search, size: 15),
                  label: Text(
                    isSinhala ? 'සොයන්න' : 'Search',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildResidentSpotlightCard({
    required _ResidentOption activeResident,
    required List<_ResidentOption> residentOptions,
    required String weekRangeLabel,
  }) {
    final isSinhala = widget.isSinhala;
    final initials = activeResident.name.trim().isNotEmpty
        ? activeResident.name.trim().substring(0, math.min(2, activeResident.name.trim().length)).toUpperCase()
        : 'EL';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFF9F6FF), Color(0xFFF2ECFF)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE3D7FC), width: 1.2),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 760;

          final residentInfo = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.35), width: 2),
                ),
                child: CarevoraAvatar(
                  avatarUrl: activeResident.avatarUrl,
                  initials: initials,
                  radius: 26,
                  backgroundColor: AppColors.primarySoft,
                  foregroundColor: AppColors.primaryDeep,
                ),
              ),
              const SizedBox(width: 14),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          activeResident.name,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE9E0FF),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            'Resident ID: ${activeResident.residentId}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryDeep,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.home, size: 13, color: AppColors.primary),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            widget.facilityName,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.body,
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

          final weekSwitcher = Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: const Color(0xFFE0D5FC)),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.06),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: () {
                    setState(() {
                      _weekOffset -= 1;
                      _selectedDayIndex = null;
                    });
                  },
                  icon: const Icon(LucideIcons.chevronLeft, size: 16, color: AppColors.primary),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  tooltip: isSinhala ? 'පෙර සතිය' : 'Previous week',
                ),
                InkWell(
                  onTap: _weekOffset == 0
                      ? null
                      : () {
                          setState(() {
                            _weekOffset = 0;
                            _selectedDayIndex = null;
                          });
                        },
                  borderRadius: BorderRadius.circular(99),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.calendar, size: 14, color: AppColors.primary),
                        const SizedBox(width: 7),
                        Text(
                          weekRangeLabel,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _weekOffset >= 0
                      ? null
                      : () {
                          setState(() {
                            _weekOffset += 1;
                            _selectedDayIndex = null;
                          });
                        },
                  icon: Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: _weekOffset >= 0 ? AppColors.muted.withValues(alpha: 0.4) : AppColors.primary,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  tooltip: isSinhala ? 'ඊළඟ සතිය' : 'Next week',
                ),
              ],
            ),
          );

          final quoteWidget = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isSinhala
                    ? 'සන්සුන් මනසක්,\nසුවදායී හෙට දවසක්...'
                    : 'A peaceful mind,\na healthier tomorrow...',
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 13,
                  fontStyle: FontStyle.italic,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primaryDeep,
                  height: 1.3,
                ),
              ),
              const SizedBox(width: 8),
              const Icon(LucideIcons.heartHandshake, size: 22, color: AppColors.primary),
            ],
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                residentInfo,
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [weekSwitcher, quoteWidget],
                ),
              ],
            );
          }

          return Row(
            children: [
              Expanded(flex: 4, child: residentInfo),
              const SizedBox(width: 12),
              weekSwitcher,
              const SizedBox(width: 16),
              Expanded(
                flex: 3,
                child: Align(alignment: Alignment.centerRight, child: quoteWidget),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildKpiRow({
    required double? avgWellness,
    required double? deltaVsEarlier,
    required int? bestDayIdx,
    required int? lowestDayIdx,
    required List<double?> dailyScores,
    required DateTime activeMonday,
    required int daysCompleted,
    required int totalSessions,
  }) {
    final isSinhala = widget.isSinhala;
    final avgText = avgWellness != null ? '${avgWellness.round()}%' : '—';

    String deltaLabel = isSinhala ? 'මූලික අගය' : 'Baseline';
    Color deltaColor = AppColors.primary;
    Color deltaBg = const Color(0xFFEDE9FE);
    if (deltaVsEarlier != null) {
      final rounded = deltaVsEarlier.round();
      if (rounded > 0) {
        deltaLabel = '↑ +$rounded%';
        deltaColor = const Color(0xFF15803D);
        deltaBg = const Color(0xFFDCFCE7);
      } else if (rounded < 0) {
        deltaLabel = '↓ $rounded%';
        deltaColor = AppColors.riskHigh;
        deltaBg = AppColors.riskHighBg;
      } else {
        deltaLabel = '→ 0%';
        deltaColor = const Color(0xFF0D9488);
        deltaBg = const Color(0xFFCCFBF1);
      }
    }

    final bestDayScore = bestDayIdx != null ? dailyScores[bestDayIdx] : null;
    final bestDayName = bestDayIdx != null
        ? _dayShort(activeMonday.add(Duration(days: bestDayIdx)).weekday)
        : '';
    final lowestDayScore = lowestDayIdx != null ? dailyScores[lowestDayIdx] : null;
    final lowestDayName = lowestDayIdx != null
        ? _dayShort(activeMonday.add(Duration(days: lowestDayIdx)).weekday)
        : '';

    final cards = [
      _KpiCardItem(
        title: isSinhala ? 'සාමාන්‍ය සුවතා අගය' : 'Average Wellness Score',
        mainValue: avgText,
        subValue: '',
        badgeText: deltaLabel,
        badgeColor: deltaColor,
        badgeBg: deltaBg,
        icon: LucideIcons.trophy,
        iconColor: const Color(0xFFD97706),
        iconBg: const Color(0xFFFEF3C7),
        gradientColors: const [Color(0xFFFFFFFF), Color(0xFFF3EEFF)],
        borderColor: const Color(0xFFE3D7FC),
      ),
      _KpiCardItem(
        title: isSinhala ? 'හොඳම දිනය' : 'Best Day',
        mainValue: bestDayScore != null ? '${bestDayScore.round()}%' : '—',
        subValue: bestDayName.isNotEmpty ? '($bestDayName)' : (isSinhala ? 'දත්ත නැත' : 'No data'),
        icon: LucideIcons.award,
        iconColor: const Color(0xFF16A34A),
        iconBg: const Color(0xFFDCFCE7),
        gradientColors: const [Color(0xFFFFFFFF), Color(0xFFE9FBF0)],
        borderColor: const Color(0xFFC6F2D7),
      ),
      _KpiCardItem(
        title: isSinhala ? 'අවම දිනය' : 'Lowest Day',
        mainValue: lowestDayScore != null ? '${lowestDayScore.round()}%' : '—',
        subValue: lowestDayName.isNotEmpty ? '($lowestDayName)' : (isSinhala ? 'දත්ත නැත' : 'No data'),
        icon: LucideIcons.frown,
        iconColor: const Color(0xFFDC2626),
        iconBg: const Color(0xFFFEE2E2),
        gradientColors: const [Color(0xFFFFFFFF), Color(0xFFFFECEF)],
        borderColor: const Color(0xFFFCCFD6),
      ),
      _KpiCardItem(
        title: isSinhala ? 'සම්පූර්ණ කළ ඇගයීම්' : 'Assessments Completed',
        mainValue: '$daysCompleted / 7',
        subValue: isSinhala ? '$totalSessions සැසි' : '$totalSessions sessions',
        icon: LucideIcons.clipboardCheck,
        iconColor: AppColors.primary,
        iconBg: const Color(0xFFEDE9FE),
        gradientColors: const [Color(0xFFFFFFFF), Color(0xFFF3EEFF)],
        borderColor: const Color(0xFFE3D7FC),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 760) {
          final halfWidth = math.max(0.0, (constraints.maxWidth - 14) / 2);
          return Wrap(
            spacing: 14,
            runSpacing: 14,
            children: cards
                .map((c) => SizedBox(width: halfWidth, child: _buildSingleKpiCard(c)))
                .toList(),
          );
        }
        return Row(
          children: [
            for (int i = 0; i < cards.length; i++) ...[
              Expanded(child: _buildSingleKpiCard(cards[i])),
              if (i < cards.length - 1) const SizedBox(width: 14),
            ],
          ],
        );
      },
    );
  }

  Widget _buildSingleKpiCard(_KpiCardItem item) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: item.gradientColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: item.borderColor, width: 1.3),
        boxShadow: [
          BoxShadow(
            color: item.borderColor.withValues(alpha: 0.3),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: item.iconBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(item.icon, size: 22, color: item.iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 7,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      item.mainValue,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                        height: 1.0,
                      ),
                    ),
                    if (item.subValue.isNotEmpty)
                      Text(
                        item.subValue,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.body,
                        ),
                      ),
                    if (item.badgeText != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: item.badgeBg,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          item.badgeText!,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: item.badgeColor,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrendChartCard({
    required List<double?> dailyScores,
    required DateTime activeMonday,
    required int selectedDay,
    required double? deltaVsEarlier,
    required int? bestDayIdx,
    required ValueChanged<int> onSelectDay,
  }) {
    final isSinhala = widget.isSinhala;
    final assessedCount = dailyScores.where((s) => s != null).length;

    String statusText;
    Color statusColor;
    Color statusBg;
    IconData statusIcon;

    if (assessedCount == 0) {
      statusText = isSinhala ? 'තවම දත්ත නැත' : 'No sessions this week';
      statusColor = AppColors.muted;
      statusBg = AppColors.surfaceSecondary;
      statusIcon = LucideIcons.clock;
    } else if (deltaVsEarlier != null && deltaVsEarlier >= 3.0) {
      statusText = isSinhala ? 'සුළු දියුණුවක්' : 'Slight improvement';
      statusColor = const Color(0xFF15803D);
      statusBg = const Color(0xFFDCFCE7);
      statusIcon = LucideIcons.trendingUp;
    } else if (deltaVsEarlier != null && deltaVsEarlier <= -5.0) {
      statusText = isSinhala ? 'අවධානය අවශ්‍යයි' : 'Needs attention';
      statusColor = AppColors.riskHigh;
      statusBg = AppColors.riskHighBg;
      statusIcon = LucideIcons.alertTriangle;
    } else {
      statusText = isSinhala ? 'ස්ථාවර මට්ටම' : 'Steady wellbeing';
      statusColor = AppColors.primary;
      statusBg = AppColors.primarySoft;
      statusIcon = LucideIcons.activity;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE8E1FA), width: 1.3),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 4),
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
                  color: AppColors.lavenderBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(LucideIcons.barChart2, size: 17, color: AppColors.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isSinhala ? 'දෛනික සුවතා ප්‍රවණතාව' : 'Daily Wellness Trend',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, size: 13.5, color: statusColor),
                    const SizedBox(width: 6),
                    Text(
                      statusText,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Custom Trend Chart with permanent percentage tags and tap selection
          SizedBox(
            height: 195,
            child: Row(
              children: [
                // Y-axis ticks
                SizedBox(
                  width: 42,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: const [
                      Text('100%', style: TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w600)),
                      Text('75%', style: TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w600)),
                      Text('50%', style: TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w600)),
                      Text('25%', style: TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w600)),
                      Text('0%', style: TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w600)),
                      SizedBox(height: 22),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            return Stack(
                              children: [
                                Positioned.fill(
                                  child: CustomPaint(
                                    painter: _WeeklyTrendPainter(
                                      scores: dailyScores,
                                      selectedIndex: selectedDay,
                                      bestIndex: bestDayIdx,
                                    ),
                                  ),
                                ),
                                // Interactive day column tap targets
                                Positioned.fill(
                                  child: Row(
                                    children: List.generate(7, (idx) {
                                      return Expanded(
                                        child: InkWell(
                                          onTap: () => onSelectDay(idx),
                                          borderRadius: BorderRadius.circular(10),
                                          hoverColor: AppColors.primary.withValues(alpha: 0.04),
                                          child: const SizedBox.expand(),
                                        ),
                                      );
                                    }),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: List.generate(7, (idx) {
                          final dayDate = activeMonday.add(Duration(days: idx));
                          final isSelected = idx == selectedDay;
                          return Expanded(
                            child: InkWell(
                              onTap: () => onSelectDay(idx),
                              borderRadius: BorderRadius.circular(6),
                              child: Center(
                                child: Text(
                                  _dayShort(dayDate.weekday),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                    color: isSelected ? AppColors.primary : AppColors.navy,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeeklyOverviewStrip({
    required List<double?> dailyScores,
    required List<List<Map<String, dynamic>>> dayBuckets,
    required DateTime activeMonday,
    required int? bestDayIdx,
    required int? lowestDayIdx,
    required int selectedDay,
    required ValueChanged<int> onSelectDay,
  }) {
    final isSinhala = widget.isSinhala;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE8E1FA), width: 1.3),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 4),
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
                  color: AppColors.lavenderBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(LucideIcons.calendarDays, size: 17, color: AppColors.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      isSinhala ? 'සතිපතා දින සාරාංශය' : 'Weekly Overview',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    Builder(
                      builder: (context) {
                        final activeSunday = activeMonday.add(const Duration(days: 6));
                        final weekLabel =
                            '${activeMonday.day} ${_monthShort(activeMonday.month)} – ${activeSunday.day} ${_monthShort(activeSunday.month)} ${activeSunday.year}';
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3EEFF),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(color: const Color(0xFFDDD2FB)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(LucideIcons.calendar, size: 12.5, color: AppColors.primary),
                              const SizedBox(width: 5),
                              Text(
                                isSinhala ? '$weekLabel දක්වා' : weekLabel,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryDeep,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                isSinhala
                    ? 'විස්තර බැලීමට දිනයක් තෝරන්න'
                    : 'Click any day to inspect full details',
                style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
              ),
            ],
          ),
          const SizedBox(height: 14),

          LayoutBuilder(
            builder: (context, constraints) {
              final bool scrollHorizontally = constraints.maxWidth < 860;
              final dayCards = List.generate(7, (idx) {
                final date = activeMonday.add(Duration(days: idx));
                final score = dailyScores[idx];
                final sessions = dayBuckets[idx];
                final isBest = bestDayIdx == idx && score != null;
                final isSelected = selectedDay == idx;
                final mood = score != null ? _moodForScore(score, isSinhala) : null;

                // Uniform Nov-28 style card tokens applied across all 7 day boxes
                const List<Color> cardGradient = [
                  Color(0xFF6D28D9),
                  Color(0xFFF3EEFF),
                  Color(0xFFFAF7FF),
                ];
                final Color cardBorder = isSelected ? AppColors.primaryDeep : AppColors.primary;
                const Color pillBg = Color(0xFFE9E0FF);
                const Color pillText = AppColors.primaryDeep;
                final Color scoreTextColor = score != null ? AppColors.navy : AppColors.muted;

                final card = InkWell(
                  onTap: () => onSelectDay(idx),
                  borderRadius: BorderRadius.circular(18),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: double.infinity,
                    height: 152,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: cardGradient,
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.30, 1.0],
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: cardBorder,
                        width: isSelected ? 2.4 : 1.3,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: isSelected ? 0.24 : 0.10),
                          blurRadius: isSelected ? 16 : 10,
                          offset: Offset(0, isSelected ? 6 : 3),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        // Top header strip matching Nov 28 style across all 7 boxes
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Color(0xFF5B21B6), Color(0xFF7C3AED)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  '${_dayShort(date.weekday)} • ${date.day} ${_monthShort(date.month)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              if (isBest) ...[
                                const SizedBox(width: 4),
                                Container(
                                  padding: const EdgeInsets.all(2.5),
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFFEF3C7),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    LucideIcons.award,
                                    size: 11,
                                    color: Color(0xFFD97706),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                        // Center score & mood
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  score != null ? '${score.round()}%' : '—',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w900,
                                    color: scoreTextColor,
                                    height: 1.05,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                if (mood != null)
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(mood.emoji, style: const TextStyle(fontSize: 13)),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          mood.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.navy,
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                else
                                  Text(
                                    isSinhala ? 'වාර්තා නැත' : 'No data',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.muted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),

                        // Bottom uniform pill (shows session count or Pending)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10, left: 8, right: 8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: pillBg,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              sessions.isNotEmpty
                                  ? (sessions.length == 1
                                      ? (isSinhala ? 'සැසි 1' : '1 session')
                                      : (isSinhala
                                          ? 'සැසි ${sessions.length}'
                                          : '${sessions.length} sessions'))
                                  : (isSinhala ? 'හිස්' : 'Pending'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: pillText,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );

                return scrollHorizontally
                    ? Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: SizedBox(width: 136, child: card),
                      )
                    : Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: idx < 6 ? 10 : 0),
                          child: card,
                        ),
                      );
              });

              if (scrollHorizontally) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(children: dayCards),
                );
              }
              return Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: dayCards),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedDaySessionsSection({
    required _ResidentOption activeResident,
    required List<List<Map<String, dynamic>>> dayBuckets,
    required List<Map<String, dynamic>> weekSummaries,
    required DateTime activeMonday,
    required int selectedDay,
  }) {
    final isSinhala = widget.isSinhala;
    final selectedDate = activeMonday.add(Duration(days: selectedDay));
    final selectedDayLabel =
        '${_dayShort(selectedDate.weekday)}, ${selectedDate.day} ${_monthShort(selectedDate.month)} ${selectedDate.year}';

    // Chronological order (earliest -> latest) so daily sessions map cleanly to Session 1, 2, 3
    final List<Map<String, dynamic>> daySessionsChronological =
        List<Map<String, dynamic>>.from(dayBuckets[selectedDay])
          ..sort((a, b) {
            final dtA = _parseTs(a['timestamp']?.toString()) ?? DateTime.fromMillisecondsSinceEpoch(0);
            final dtB = _parseTs(b['timestamp']?.toString()) ?? DateTime.fromMillisecondsSinceEpoch(0);
            return dtA.compareTo(dtB);
          });

    final List<Map<String, dynamic>> sessionsToDisplay;
    if (_showAllWeekSessions) {
      sessionsToDisplay = weekSummaries;
    } else if (_selectedSlotFilter != null &&
        _selectedSlotFilter! >= 0 &&
        _selectedSlotFilter! < daySessionsChronological.length) {
      sessionsToDisplay = [daySessionsChronological[_selectedSlotFilter!]];
    } else {
      sessionsToDisplay = daySessionsChronological;
    }

    final int dayDoneCount = math.min(daySessionsChronological.length, 3);
    final double? dayAvgScore = daySessionsChronological.isEmpty
        ? null
        : daySessionsChronological.fold<double>(
              0.0,
              (acc, s) => acc + ((s['wellnessScore'] as num?)?.toDouble() ?? 0.0),
            ) /
            daySessionsChronological.length;
    final Color dayAvgColor = dayAvgScore == null
        ? AppColors.muted
        : (dayAvgScore >= 60.0
            ? const Color(0xFF16A34A)
            : (dayAvgScore >= 40.0 ? const Color(0xFFD97706) : AppColors.riskHigh));
    final Color dayAvgBg = dayAvgScore == null
        ? const Color(0xFFF1F5F9)
        : (dayAvgScore >= 60.0
            ? const Color(0xFFDCFCE7)
            : (dayAvgScore >= 40.0 ? const Color(0xFFFEF3C7) : const Color(0xFFFEE2E2)));
    final String initials = activeResident.name.trim().isNotEmpty
        ? activeResident.name
            .trim()
            .substring(0, math.min(2, activeResident.name.trim().length))
            .toUpperCase()
        : 'EL';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE5DCFA), width: 1.4),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Attractive soft-lavender header banner with 3-dot progress meter & segmented switcher
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFF7F3FF), Color(0xFFEEE7FF), Color(0xFFFAF6FF)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFDFD3FC), width: 1.2),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final bool isCompact = constraints.maxWidth < 760;

                final headerLeft = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: AppColors.primaryGradient,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.22),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: CarevoraAvatar(
                        avatarUrl: activeResident.avatarUrl,
                        initials: initials,
                        radius: 22,
                        backgroundColor: AppColors.primarySoft,
                        foregroundColor: AppColors.primaryDeep,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                _showAllWeekSessions
                                    ? (isSinhala
                                        ? '${activeResident.name} • සතිපතා ඇගයීම්'
                                        : '${activeResident.name} • Weekly Sessions')
                                    : '${activeResident.name} • $selectedDayLabel',
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.navy,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              if (!_showAllWeekSessions && dayAvgScore != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: dayAvgBg,
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(color: dayAvgColor.withValues(alpha: 0.35)),
                                  ),
                                  child: Text(
                                    isSinhala
                                        ? 'දෛනික සාමාන්‍යය: ${dayAvgScore.toStringAsFixed(1)}%'
                                        : 'Daily Avg: ${dayAvgScore.toStringAsFixed(1)}%',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: dayAvgColor,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (_showAllWeekSessions)
                            Text(
                              isSinhala
                                  ? 'මෙම සතියේ සම්පූර්ණ ඇගයීම් ${weekSummaries.length} ක සවිස්තරාත්මක සාරාංශ'
                                  : 'All ${weekSummaries.length} recorded assessment summaries from this week',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.body),
                            )
                          else
                            Wrap(
                              spacing: 10,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                // Sleek 3-pill daily progress meter
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: List.generate(3, (dotIdx) {
                                    final bool filled = dotIdx < dayDoneCount;
                                    return AnimatedContainer(
                                      duration: const Duration(milliseconds: 220),
                                      width: filled ? 22 : 16,
                                      height: 7,
                                      margin: const EdgeInsets.only(right: 4),
                                      decoration: BoxDecoration(
                                        gradient: filled ? AppColors.primaryGradient : null,
                                        color: filled ? null : const Color(0xFFE0D5FC),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                    );
                                  }),
                                ),
                                Text(
                                  isSinhala
                                      ? 'දෛනික වාර $dayDoneCount / 3 සිදු කර ඇත'
                                      : '$dayDoneCount / 3 Daily Check-ins Completed',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primaryDeep,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                );

                final segmentedToggle = Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: const Color(0xFFDDD2FB), width: 1.2),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.06),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildSegmentedTabPill(
                        icon: LucideIcons.calendar,
                        label: selectedDayLabel,
                        isSelected: !_showAllWeekSessions,
                        onTap: () => setState(() {
                          _showAllWeekSessions = false;
                          _selectedSlotFilter = null;
                        }),
                      ),
                      const SizedBox(width: 4),
                      _buildSegmentedTabPill(
                        icon: LucideIcons.calendarDays,
                        label: isSinhala
                            ? 'සතියේ සියල්ල (${weekSummaries.length})'
                            : 'All This Week (${weekSummaries.length})',
                        isSelected: _showAllWeekSessions,
                        onTap: () => setState(() {
                          _showAllWeekSessions = true;
                          _selectedSlotFilter = null;
                        }),
                      ),
                    ],
                  ),
                );

                if (isCompact) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      headerLeft,
                      const SizedBox(height: 12),
                      segmentedToggle,
                    ],
                  );
                }

                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: headerLeft),
                    const SizedBox(width: 14),
                    segmentedToggle,
                  ],
                );
              },
            ),
          ),

          if (!_showAllWeekSessions) ...[
            const SizedBox(height: 22),
            _buildDailyThreeSlotsStrip(
              daySessions: daySessionsChronological,
              isSinhala: isSinhala,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 22),
              child: Container(
                height: 1.5,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      AppColors.primary.withValues(alpha: 0.20),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ] else
            const SizedBox(height: 24),
          if (sessionsToDisplay.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.surfaceSecondary,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                isSinhala
                    ? '$selectedDayLabel දින සඳහා වාර්තාගත ඇගයීමක් නොමැත. ඉහත දින කාඩ්පතකින් වෙනත් දිනයක් හෝ "සතියේ සියල්ල" තෝරන්න.'
                    : 'No assessment summary recorded on $selectedDayLabel. Select another day above or switch to "All This Week".',
                style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
              ),
            )
          else
            for (int i = 0; i < sessionsToDisplay.length; i++) ...[
              if (!_showAllWeekSessions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(
                    children: [
                      Builder(
                        builder: (context) {
                          final period = _resolveSessionPeriodInfo(
                            sessionsToDisplay[i]['timestamp']?.toString(),
                            isSinhala,
                          );
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                            decoration: BoxDecoration(
                              gradient: AppColors.primaryGradient,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              isSinhala
                                  ? 'දෛනික සැසිය ${(_selectedSlotFilter ?? i) + 1} / 3 • ${period.label}'
                                  : 'Session ${(_selectedSlotFilter ?? i) + 1} of 3 • ${period.label}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 10),
                      Text(
                        widget.formatTimestamp(sessionsToDisplay[i]['timestamp']?.toString()),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                    ],
                  ),
                ),
              _buildDetailedSessionCard(sessionsToDisplay[i], activeResident),
              if (i < sessionsToDisplay.length - 1)
                Builder(
                  builder: (context) {
                    final nextSession = sessionsToDisplay[i + 1];
                    final nextTime = widget.formatTimestamp(nextSession['timestamp']?.toString());
                    final nextScore = (nextSession['wellnessScore'] as num?)?.toDouble() ?? 0.0;
                    final nextRisk = nextSession['riskTier']?.toString() ?? '';
                    final bool nextIsHigh = nextSession['isHighRisk'] == true || nextRisk.toLowerCase().contains('high');
                    final bool nextIsMod = !nextIsHigh && nextRisk.toLowerCase().contains('moderate');
                    final Color nextDotColor = nextIsHigh
                        ? AppColors.riskHigh
                        : (nextIsMod ? const Color(0xFFF59E0B) : const Color(0xFF16A34A));

                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Row(
                        children: [
                          Expanded(
                            child: Container(
                              height: 2.5,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(99),
                                gradient: LinearGradient(
                                  colors: [
                                    Colors.transparent,
                                    AppColors.primary.withValues(alpha: 0.45),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Flexible(
                            flex: 0,
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 14),
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFFF5F0FF), Color(0xFFFFFFFF), Color(0xFFEDE7FE)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: AppColors.primary.withValues(alpha: 0.35),
                                  width: 1.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withValues(alpha: 0.12),
                                    blurRadius: 12,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: Wrap(
                                spacing: 10,
                                runSpacing: 4,
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 24,
                                        height: 24,
                                        alignment: Alignment.center,
                                        decoration: const BoxDecoration(
                                          gradient: AppColors.primaryGradient,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Text(
                                          '${i + 2}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w900,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 9),
                                      Text(
                                        isSinhala
                                            ? 'ඊළඟ ඇගයීම (${i + 2} / ${sessionsToDisplay.length})'
                                            : 'Next Assessment (${i + 2} of ${sessionsToDisplay.length})',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.navy,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 1,
                                        height: 14,
                                        color: const Color(0xFFD6C7FC),
                                      ),
                                      const SizedBox(width: 10),
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: nextDotColor,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        '$nextTime • ${nextScore.toStringAsFixed(0)}%',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.primaryDeep,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: Container(
                              height: 2.5,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(99),
                                gradient: LinearGradient(
                                  colors: [
                                    AppColors.primary.withValues(alpha: 0.45),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
        ],
      ),
    );
  }

  ({String label, IconData icon, Color color}) _resolveSessionPeriodInfo(
    String? iso,
    bool isSinhala,
  ) {
    final dt = _parseTs(iso);
    if (dt == null) {
      return (
        label: isSinhala ? 'වාරය' : 'Session',
        icon: LucideIcons.clock,
        color: AppColors.primary,
      );
    }
    final h = dt.hour;
    if (h < 12) {
      return (
        label: isSinhala ? 'උදෑසන සැසිය' : 'Morning',
        icon: Icons.wb_sunny_rounded,
        color: const Color(0xFFF59E0B),
      );
    } else if (h < 16) {
      return (
        label: isSinhala ? 'දහවල් සැසිය' : 'Afternoon',
        icon: Icons.wb_twilight_rounded,
        color: const Color(0xFF7C3AED),
      );
    } else if (h < 19) {
      return (
        label: isSinhala ? 'සවස සැසිය' : 'Evening',
        icon: Icons.wb_twilight_rounded,
        color: const Color(0xFF6D28D9),
      );
    } else {
      return (
        label: isSinhala ? 'රාත්‍රී සැසිය' : 'Night',
        icon: Icons.nights_stay_rounded,
        color: const Color(0xFF312E81),
      );
    }
  }

  Widget _buildSegmentedTabPill({
    required IconData icon,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          gradient: isSelected ? AppColors.primaryGradient : null,
          color: isSelected ? null : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.24),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13.5,
              color: isSelected ? Colors.white : AppColors.primary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: isSelected ? Colors.white : AppColors.navy,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDailyThreeSlotsStrip({
    required List<Map<String, dynamic>> daySessions,
    required bool isSinhala,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_selectedSlotFilter != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () => setState(() => _selectedSlotFilter = null),
                  icon: const Icon(LucideIcons.x, size: 13),
                  label: Text(
                    isSinhala ? 'වාර 3ම පෙන්වන්න' : 'Show all 3 slots',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        LayoutBuilder(
          builder: (context, constraints) {
            final bool isCompact = constraints.maxWidth < 720;
            final slotWidgets = List.generate(3, (slotIdx) {
              final bool hasSession = slotIdx < daySessions.length;
              final session = hasSession ? daySessions[slotIdx] : null;
              final bool isSelected = _selectedSlotFilter == slotIdx;

              final double score = hasSession
                  ? ((session!['wellnessScore'] as num?)?.toDouble() ?? 0.0)
                  : 0.0;
              final String timeStr = hasSession
                  ? widget.formatTimestamp(session!['timestamp']?.toString())
                  : (isSinhala ? 'තවම සිදු කර නැත' : 'Not recorded yet');
              final period = hasSession
                  ? _resolveSessionPeriodInfo(session!['timestamp']?.toString(), isSinhala)
                  : (
                      label: isSinhala ? 'හිස්' : 'Empty',
                      icon: LucideIcons.clock,
                      color: AppColors.muted,
                    );
              final String slotTitle = isSinhala
                  ? '${slotIdx + 1} වන වාරය (${period.label})'
                  : 'Session ${slotIdx + 1} • ${period.label}';

              final int answered = hasSession ? ((session!['answeredCount'] as num?)?.toInt() ?? 0) : 0;
              final int totalQ = hasSession ? ((session!['totalQuestions'] as num?)?.toInt() ?? 10) : 10;
              final bool hasF = hasSession && session!['hasFacialActivity'] == true;
              final bool hasV = hasSession && session!['hasVoiceSession'] == true;
              final bool isSub = hasSession && session!['submitted'] == true;
              final bool isFull3 = isSub && answered >= totalQ && hasF && hasV;

              final Color accent = !hasSession
                  ? AppColors.muted
                  : (score >= 60.0
                      ? const Color(0xFF16A34A)
                      : (score >= 40.0 ? const Color(0xFFD97706) : AppColors.riskHigh));

              return InkWell(
                onTap: !hasSession
                    ? null
                    : () {
                        setState(() {
                          _selectedSlotFilter = isSelected ? null : slotIdx;
                        });
                      },
                borderRadius: BorderRadius.circular(16),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: hasSession
                        ? LinearGradient(
                            colors: isSelected
                                ? const [Color(0xFFEDE9FE), Color(0xFFE0D5FC)]
                                : const [Color(0xFFFAF8FF), Color(0xFFF3EEFF)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          )
                        : null,
                    color: hasSession ? null : AppColors.surfaceSecondary,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isSelected
                          ? AppColors.primary
                          : (hasSession ? const Color(0xFFDCD0FC) : AppColors.border),
                      width: isSelected ? 2.0 : 1.2,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Icon(
                              period.icon,
                              size: 16,
                              color: hasSession ? period.color : AppColors.muted,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              slotTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: hasSession ? AppColors.navy : AppColors.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            hasSession ? '${score.toStringAsFixed(1)}%' : '—',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: hasSession ? accent : AppColors.muted,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: !hasSession
                                  ? const Color(0xFFF1F5F9)
                                  : (isFull3
                                      ? const Color(0xFFDCFCE7)
                                      : const Color(0xFFFEF3C7)),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              !hasSession
                                  ? (isSinhala ? 'හිස්' : 'Pending')
                                  : (isFull3
                                      ? (isSinhala ? 'සම්පූර්ණයි (3/3)' : 'Completed')
                                      : (isSinhala ? 'සම්පූර්ණ නැත' : 'Not Complete Yet')),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: !hasSession
                                    ? AppColors.muted
                                    : (isFull3
                                        ? const Color(0xFF166534)
                                        : const Color(0xFF92400E)),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        timeStr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.body,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            });

            if (isCompact) {
              return Column(
                children: slotWidgets
                    .map((w) => Padding(padding: const EdgeInsets.only(bottom: 10), child: w))
                    .toList(),
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (int i = 0; i < slotWidgets.length; i++) ...[
                  Expanded(child: slotWidgets[i]),
                  if (i < slotWidgets.length - 1) const SizedBox(width: 12),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildDetailedSessionCard(
    Map<String, dynamic> item,
    _ResidentOption activeResident,
  ) {
    final isSinhala = widget.isSinhala;
    final String residentName = (item['residentName']?.toString() ?? activeResident.name).trim();
    final String residentIdStr = item['residentId']?.toString() ?? activeResident.residentId;
    final String backendIdStr = item['backendAssessmentId']?.toString() ?? '';
    final String assessmentDisplayId = backendIdStr.isNotEmpty ? backendIdStr : residentIdStr;
    final String formattedTime = widget.formatTimestamp(item['timestamp']?.toString());
    final double wellnessScore = (item['wellnessScore'] as num?)?.toDouble() ?? 0.0;
    final double lonelinessRisk = (item['lonelinessRisk'] as num?)?.toDouble() ?? 0.0;
    final String riskTier = item['riskTier']?.toString() ?? 'Moderate Risk';
    final bool isHighRisk = item['isHighRisk'] == true || riskTier.toLowerCase().contains('high');
    final bool isModerateRisk = !isHighRisk && riskTier.toLowerCase().contains('moderate');

    final Color statusColor = isHighRisk
        ? AppColors.riskHigh
        : (isModerateRisk ? const Color(0xFFD97706) : const Color(0xFF16A34A));
    final Color statusBg = isHighRisk
        ? const Color(0xFFFEE2E2)
        : (isModerateRisk ? const Color(0xFFFEF3C7) : const Color(0xFFDCFCE7));
    final Color arcStartColor = isHighRisk
        ? const Color(0xFFEF4444)
        : (isModerateRisk ? const Color(0xFFF59E0B) : AppColors.primary);
    final Color arcEndColor = isHighRisk
        ? const Color(0xFFF97316)
        : (isModerateRisk ? const Color(0xFFFBBF24) : const Color(0xFFA855F7));

    final double qScore = (item['questionnaireWellness'] as num?)?.toDouble() ?? 0.0;
    final int favorableCount = (item['favorableCount'] as num?)?.toInt() ?? 0;
    final int skippedCount = (item['skippedCount'] as num?)?.toInt() ?? 0;
    final int answeredCount = (item['answeredCount'] as num?)?.toInt() ?? 0;
    final int totalQuestions = (item['totalQuestions'] as num?)?.toInt() ?? 10;

    final bool hasFacialActivity = item['hasFacialActivity'] == true;
    final double facialScore = (item['facialScore'] as num?)?.toDouble() ?? 0.0;
    final String dominantFaceEmotion = item['dominantFaceEmotion']?.toString() ?? 'Not Recorded';
    final double facialConf = (item['facialConf'] as num?)?.toDouble() ?? 0.0;

    final bool hasVoiceSession = item['hasVoiceSession'] == true;
    final double voiceScore = (item['voiceScore'] as num?)?.toDouble() ?? 0.0;
    final String voiceEmotion = item['voiceEmotion']?.toString() ?? 'Not Recorded';
    final double voiceConf = (item['voiceConf'] as num?)?.toDouble() ?? 0.0;

    final double effWeightQ = (item['effWeightQ'] as num?)?.toDouble() ?? EmotionalAssessmentService.weightQuestionnaire;
    final double effWeightS = (item['effWeightS'] as num?)?.toDouble() ?? 0.0;
    final double effWeightF = (item['effWeightF'] as num?)?.toDouble() ?? 0.0;
    final double effWeightV = (item['effWeightV'] as num?)?.toDouble() ?? 0.0;
    final bool hasSocialAudit = item['hasSocialAudit'] == true && item['socialScore'] != null;
    final double socialScore = (item['socialScore'] as num?)?.toDouble() ?? 0.0;
    final String formulaSummary = item['formulaSummary']?.toString() ?? '';
    final bool isSubmitted = item['submitted'] == true;

    final Map<String, dynamic> rawReasons = item['negativeReasons'] is Map
        ? Map<String, dynamic>.from(item['negativeReasons'] as Map)
        : <String, dynamic>{};

    final String initials = residentName.isNotEmpty
        ? residentName.substring(0, math.min(2, residentName.length)).toUpperCase()
        : 'EL';

    final List<String> missingActivities = [
      if (answeredCount < totalQuestions)
        (isSinhala ? 'ප්‍රශ්නාවලිය (10/10)' : 'Questionnaire'),
      if (!hasSocialAudit)
        (isSinhala ? 'සමාජීය සහභාගීත්වය' : 'Social Audit'),
      if (!hasFacialActivity)
        (isSinhala ? 'මුහුණේ ඉරියව්' : 'Facial'),
      if (!hasVoiceSession)
        (isSinhala ? 'හඬේ ස්වරය' : 'Voice'),
    ];
    final int doneActivities = 4 - missingActivities.length;
    final bool all4ModalitiesDone = missingActivities.isEmpty;
    final bool isAssessmentComplete = isSubmitted && all4ModalitiesDone;

    final Color effectiveStatusColor = !all4ModalitiesDone
        ? const Color(0xFFD97706)
        : statusColor;
    final Color effectiveStatusBg = !all4ModalitiesDone
        ? const Color(0xFFFEF3C7)
        : statusBg;
    final Color effectiveArcStart = !all4ModalitiesDone
        ? const Color(0xFFF59E0B)
        : arcStartColor;
    final Color effectiveArcEnd = !all4ModalitiesDone
        ? const Color(0xFFFBBF24)
        : arcEndColor;

    // Dynamic status label & supportive tagline
    final String statusHeadline = !all4ModalitiesDone
        ? (isSinhala ? 'සම්පූර්ණ නැත' : 'Incomplete')
        : (isHighRisk
            ? (isSinhala ? 'අවධානය අවශ්‍යයි' : 'High Risk')
            : (isModerateRisk
                ? (isSinhala ? 'මධ්‍යම අවදානම' : 'Moderate')
                : (isSinhala ? 'ස්ථාවරයි' : 'Stable')));
    final String statusSubline = !all4ModalitiesDone
        ? (isSinhala
            ? 'අවසන් ලකුණු සඳහා ක්‍රම 4ම අවශ්‍යයි ($doneActivities/4)'
            : 'Complete all 4 modalities for final score ($doneActivities/4)')
        : (isHighRisk
            ? (isSinhala ? 'වහාම භාරකරුගේ අවධානය යොමු කරන්න' : 'Immediate check-in recommended')
            : (isModerateRisk
                ? (isSinhala ? 'සුහද කතාබහ හා සහය ලබා දෙන්න' : 'Offer extra companionship today')
                : (isSinhala ? 'මෙම සැලකිලිමත් සත්කාරය දිගටම පවත්වන්න!' : 'Keep up the good care!')));

    // Dynamic Key Insights from real session metrics
    final String insightCopy;
    if (!all4ModalitiesDone) {
      insightCopy = isSinhala
          ? 'දැනට ක්‍රම $doneActivities/4 ක් පමණක් සම්පූර්ණ කර ඇත.\nඅවසන් ලකුණු ගණනය කිරීමට අඩු ක්‍රම (${missingActivities.join(', ')}) සම්පූර්ණ කරන්න.'
          : 'Only $doneActivities/4 modalities completed so far.\nComplete the missing modalities (${missingActivities.join(', ')}) to unlock the final 4-modality wellness score.';
    } else if (isHighRisk) {
      insightCopy = isSinhala
          ? 'හුදකලා බව හෝ දුක්බර හැඟීම් ඉහළ මට්ටමක පවතී (අවදානම ${lonelinessRisk.toStringAsFixed(0)}%).\nසුහද සංවාදයක් හා සන්සුන් ක්‍රියාකාරකම් සඳහා යොමු කරන්න.'
          : "Elevated loneliness/adverse risk detected (${lonelinessRisk.toStringAsFixed(0)}%).\nPrioritize warm conversation and supportive care.";
    } else if (isModerateRisk) {
      insightCopy = isSinhala
          ? 'මධ්‍යස්ථ මානසික සුවතාවක් පෙන්නුම් කරයි (ලකුණු ${wellnessScore.toStringAsFixed(1)}%).\nනිතිපතා කතාබහ හා කණ්ඩායම් ක්‍රියාකාරකම් දිරිමත් කරන්න.'
          : "Moderate emotional & social wellness range (${wellnessScore.toStringAsFixed(1)}%).\nEncourage social engagement and calming routines.";
    } else {
      insightCopy = isSinhala
          ? 'වැඩිහිටියාගේ මානසික සහ සමාජීය සුවතාවය ස්ථාවර හා සුබවාදී මට්ටමක පවතී.\nනිතිපතා සම්බන්ධතාවය හා සහයෝගය දිගටම පවත්වා ගන්න.'
          : "The elder's emotional and social wellness is in a stable range.\nContinue regular engagement and support.";
    }

    final String moodAsset;
    final String moodEmoji;
    if (wellnessScore >= 75.0) {
      moodAsset = 'assets/images/landing/senior_happy_face.jpg';
      moodEmoji = '😊';
    } else if (wellnessScore >= 55.0) {
      moodAsset = 'assets/images/landing/senior_neutral_calm_face.jpg';
      moodEmoji = '😌';
    } else if (wellnessScore >= 40.0) {
      moodAsset = 'assets/images/landing/senior_confused_face.jpg';
      moodEmoji = '😕';
    } else {
      moodAsset = 'assets/images/landing/senior_sad_face.jpg';
      moodEmoji = '😟';
    }

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.all(3.5),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [arcStartColor, arcEndColor],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(25),
        boxShadow: [
          BoxShadow(
            color: (isHighRisk
                    ? AppColors.riskHigh
                    : (isModerateRisk ? const Color(0xFFF59E0B) : AppColors.primary))
                .withValues(alpha: 0.14),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isHighRisk
                ? const [Color(0xFFFFFAFA), Color(0xFFFFF0F3), Color(0xFFFDF5FF)]
                : (isModerateRisk
                    ? const [Color(0xFFFFFDF8), Color(0xFFFFF8E8), Color(0xFFF7F2FF)]
                    : const [Color(0xFFFFFFFF), Color(0xFFF6F1FF), Color(0xFFEDE6FF)]),
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(21.5),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(21.5),
          child: Stack(
          children: [
            // Soft floral botanical corner accents
            Positioned(
              top: -6,
              right: -6,
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.22,
                  child: Image.asset(
                    'assets/images/banner_flowers_fade.png',
                    width: 120,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),

            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. HEADER STRIP: Portrait + Title/Name + Timestamp/ID + Completion Badge + Tagline
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final bool isCompact = constraints.maxWidth < 760;

                          final identityBlock = Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: LinearGradient(
                                        colors: [arcStartColor, arcEndColor],
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: arcStartColor.withValues(alpha: 0.24),
                                          blurRadius: 12,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: CarevoraAvatar(
                                      avatarUrl: activeResident.key == _normalizeKey(item)
                                          ? activeResident.avatarUrl
                                          : null,
                                      initials: initials,
                                      radius: 28,
                                      backgroundColor: const Color(0xFFEDE9FE),
                                      foregroundColor: AppColors.primaryDeep,
                                    ),
                                  ),
                                  Positioned(
                                    top: -4,
                                    left: -4,
                                    child: Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: const BoxDecoration(
                                        color: Colors.white,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(LucideIcons.heart, size: 13, color: Color(0xFFEC4899)),
                                    )
                                        .animate(onPlay: (c) => c.repeat(reverse: true))
                                        .scale(
                                          begin: const Offset(1.0, 1.0),
                                          end: const Offset(1.16, 1.16),
                                          duration: 1200.ms,
                                        ),
                                  ),
                                  Positioned(
                                    bottom: -2,
                                    right: -4,
                                    child: Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                                      ),
                                      child: Text(moodEmoji, style: const TextStyle(fontSize: 12)),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(width: 14),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isSinhala ? 'වැඩිහිටි ඇගයීම් සාරාංශය' : 'Elder Assessment Summary',
                                      style: const TextStyle(
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.navy,
                                        height: 1.15,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      residentName,
                                      style: const TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.primary,
                                        height: 1.15,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 4,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(LucideIcons.calendar, size: 13, color: AppColors.primary),
                                            const SizedBox(width: 5),
                                            Text(
                                              formattedTime,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.navy,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const Text('|', style: TextStyle(color: Color(0xFFCBD5E1))),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(LucideIcons.barChart2, size: 13, color: AppColors.primary),
                                            const SizedBox(width: 5),
                                            Text(
                                              backendIdStr.isNotEmpty
                                                  ? 'Assessment ID: $assessmentDisplayId • Resident: $residentIdStr'
                                                  : 'Resident ID: $residentIdStr',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.body,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );

                          final completionPill = Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: isAssessmentComplete
                                    ? const [Color(0xFFDCFCE7), Color(0xFFBBF7D0)]
                                    : const [Color(0xFFFEF3C7), Color(0xFFFDE68A)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isAssessmentComplete ? const Color(0xFF86EFAC) : const Color(0xFFFCD34D),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: (isAssessmentComplete ? const Color(0xFF22C55E) : const Color(0xFFF59E0B))
                                      .withValues(alpha: 0.16),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(5),
                                  decoration: BoxDecoration(
                                    color: isAssessmentComplete ? const Color(0xFF16A34A) : const Color(0xFFD97706),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    isAssessmentComplete ? LucideIcons.check : LucideIcons.clock,
                                    size: 13,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      isAssessmentComplete
                                          ? (isSinhala ? 'ඇගයීම සම්පූර්ණයි (Completed)' : 'Assessment Completed')
                                          : (isSinhala ? 'තවම සම්පූර්ණ නැත (Not Complete Yet)' : 'Not Complete Yet'),
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: isAssessmentComplete ? const Color(0xFF14532D) : const Color(0xFF78350F),
                                      ),
                                    ),
                                    Text(
                                      isAssessmentComplete
                                          ? (isSinhala
                                              ? 'ක්‍රියාකාරකම් 4ම සම්පූර්ණයි (4/4)'
                                              : 'All 4 modalities completed (4/4)')
                                          : (isSinhala
                                              ? '$doneActivities/4 සම්පූර්ණයි${missingActivities.isNotEmpty ? " • අඩු: ${missingActivities.join(', ')}" : " • සුරැක නැත"}'
                                              : '$doneActivities/4 done${missingActivities.isNotEmpty ? " • Missing: ${missingActivities.join(', ')}" : " • Not submitted"}'),
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: isAssessmentComplete ? const Color(0xFF166534) : const Color(0xFF92400E),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );

                          final quoteBadge = Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                isSinhala
                                    ? 'අද සෙනෙහසින් රැකබලාගමු...\nසුන්දර හෙට දවසක් වෙනුවෙන්...'
                                    : 'Caring today...\nfor a better tomorrow...',
                                textAlign: TextAlign.right,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontStyle: FontStyle.italic,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryDeep,
                                  height: 1.3,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Text('💜', style: TextStyle(fontSize: 16)),
                            ],
                          );

                          if (isCompact) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                identityBlock,
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [completionPill, quoteBadge],
                                ),
                              ],
                            );
                          }

                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(flex: 5, child: identityBlock),
                              const SizedBox(width: 12),
                              completionPill,
                              const SizedBox(width: 16),
                              quoteBadge,
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 16),

                      // 2. MIDDLE SPOTLIGHT HERO CARD: Animated Arc Score Gauge | Wellness Status Pill | Visual Key Insights
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.96),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFE7DEFC), width: 1.3),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.06),
                              blurRadius: 14,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final bool isNarrow = constraints.maxWidth < 740;

                            final double gaugeTargetProgress = all4ModalitiesDone
                                ? (wellnessScore / 100.0).clamp(0.0, 1.0)
                                : (doneActivities / 4.0).clamp(0.0, 1.0);
                            final gaugeWidget = TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0.0, end: gaugeTargetProgress),
                              duration: const Duration(milliseconds: 900),
                              curve: Curves.easeOutCubic,
                              builder: (context, animVal, _) {
                                final animPercent = (animVal * 100.0).toStringAsFixed(1);
                                return SizedBox(
                                  width: 154,
                                  height: 122,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      CustomPaint(
                                        size: const Size(144, 118),
                                        painter: _ScoreArcPainter(
                                          progress: animVal,
                                          startColor: effectiveArcStart,
                                          endColor: effectiveArcEnd,
                                          trackColor: const Color(0xFFEDE9FE),
                                        ),
                                      ),
                                      Positioned(
                                        top: 23,
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              !all4ModalitiesDone
                                                  ? '⏳'
                                                  : (isHighRisk ? '🚨' : (isModerateRisk ? '🌤️' : '🏆')),
                                              style: const TextStyle(fontSize: 18),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              all4ModalitiesDone ? '$animPercent%' : '$doneActivities/4',
                                              style: const TextStyle(
                                                fontSize: 22,
                                                fontWeight: FontWeight.w900,
                                                color: AppColors.navy,
                                                height: 1.0,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              !all4ModalitiesDone
                                                  ? (isSinhala ? 'ක්‍රම 4ම අවශ්‍යයි' : 'Pending 4/4')
                                                  : (isSinhala ? 'අවසන් ලකුණු' : 'Final Score'),
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.muted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            );

                            final statusWidget = Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  isSinhala ? 'සුවතා තත්ත්වය' : 'Wellness Status',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [effectiveStatusBg, effectiveStatusBg.withValues(alpha: 0.72)],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(color: effectiveStatusColor.withValues(alpha: 0.38), width: 1.4),
                                    boxShadow: [
                                      BoxShadow(
                                        color: effectiveStatusColor.withValues(alpha: 0.16),
                                        blurRadius: 12,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(!all4ModalitiesDone ? '⏳' : moodEmoji, style: const TextStyle(fontSize: 18)),
                                          const SizedBox(width: 6),
                                          Icon(
                                            !all4ModalitiesDone
                                                ? LucideIcons.clock
                                                : (isHighRisk
                                                    ? LucideIcons.alertTriangle
                                                    : (isModerateRisk ? LucideIcons.sparkles : LucideIcons.leaf)),
                                            size: 18,
                                            color: effectiveStatusColor,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            statusHeadline,
                                            style: TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.w800,
                                              color: effectiveStatusColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        statusSubline,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.navy,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                                    .animate()
                                    .fadeIn(delay: 140.ms, duration: 360.ms)
                                    .scale(begin: const Offset(0.95, 0.95), end: const Offset(1.0, 1.0)),
                                if (!all4ModalitiesDone || formulaSummary.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: !all4ModalitiesDone ? const Color(0xFFFFFBEB) : const Color(0xFFF5F3FF),
                                      borderRadius: BorderRadius.circular(99),
                                      border: Border.all(
                                        color: !all4ModalitiesDone ? const Color(0xFFFCD34D) : const Color(0xFFE4DAFC),
                                      ),
                                    ),
                                    child: Text(
                                      !all4ModalitiesDone
                                          ? (isSinhala
                                              ? 'සම්පූර්ණ: $doneActivities/4 • අඩු: ${missingActivities.join(', ')}'
                                              : 'Completed: $doneActivities/4 • Missing: ${missingActivities.join(', ')}')
                                          : formulaSummary,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: !all4ModalitiesDone ? const Color(0xFF92400E) : AppColors.primaryDeep,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            );

                            final insightsCard = Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFFF6F2FF), Color(0xFFEDE6FE)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: const Color(0xFFDDD2FB)),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          children: [
                                            const Text('💡', style: TextStyle(fontSize: 15)),
                                            const SizedBox(width: 6),
                                            Text(
                                              isSinhala ? 'ප්‍රධාන නිරීක්ෂණ' : 'Key Insights',
                                              style: const TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w800,
                                                color: AppColors.primaryDeep,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          insightCopy,
                                          style: const TextStyle(
                                            fontSize: 11.8,
                                            color: AppColors.navy,
                                            height: 1.4,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  // Visual senior mood portrait badge giving immediate emotional context
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(2.5),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          border: Border.all(color: statusColor.withValues(alpha: 0.65), width: 2.2),
                                          boxShadow: [
                                            BoxShadow(
                                              color: statusColor.withValues(alpha: 0.2),
                                              blurRadius: 10,
                                            ),
                                          ],
                                        ),
                                        child: ClipOval(
                                          child: Image.asset(
                                            moodAsset,
                                            width: 54,
                                            height: 54,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) => const CircleAvatar(
                                              radius: 27,
                                              backgroundColor: Colors.white,
                                              child: Icon(LucideIcons.heartHandshake, size: 24, color: AppColors.primary),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        bottom: -3,
                                        right: -3,
                                        child: Container(
                                          padding: const EdgeInsets.all(3),
                                          decoration: const BoxDecoration(
                                            color: Colors.white,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Text(moodEmoji, style: const TextStyle(fontSize: 13)),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );

                            if (isNarrow) {
                              return Column(
                                children: [
                                  Wrap(
                                    spacing: 16,
                                    runSpacing: 14,
                                    alignment: WrapAlignment.center,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [gaugeWidget, statusWidget],
                                  ),
                                  const SizedBox(height: 14),
                                  insightsCard,
                                ],
                              );
                            }

                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                gaugeWidget,
                                Container(
                                  height: 86,
                                  width: 1,
                                  margin: const EdgeInsets.symmetric(horizontal: 14),
                                  color: const Color(0xFFEDE9FE),
                                ),
                                Expanded(flex: 4, child: Center(child: statusWidget)),
                                const SizedBox(width: 14),
                                Expanded(flex: 5, child: insightsCard),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 3. MODALITY ROWS CARD: Questionnaire, Facial FER, Voice Prosody (with animated bars)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.96),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0xFFE7DEFC), width: 1.2),
                        ),
                        child: Column(
                          children: [
                            _buildSessionModalityListRow(
                              icon: LucideIcons.userCheck,
                              iconColor: AppColors.primary,
                              iconBg: const Color(0xFFEDE9FE),
                              emoji: '📝',
                              title: isSinhala ? 'ප්‍රශ්නාවලි ප්‍රතිචාර' : 'Questionnaire Response',
                              tag: all4ModalitiesDone ? '${(effWeightQ * 100).round()}% Weight' : '40% Weight',
                              subtitle:
                                  '$favorableCount Favorable (${qScore.toStringAsFixed(1)}%) • $skippedCount Skipped • $answeredCount/$totalQuestions Answered',
                              isRecorded: answeredCount >= totalQuestions,
                              scoreValue: qScore,
                              isSinhala: isSinhala,
                            ),
                            const Divider(height: 1, color: Color(0xFFF1ECFD)),
                            _buildSessionModalityListRow(
                              icon: LucideIcons.users,
                              iconColor: const Color(0xFFD97706),
                              iconBg: const Color(0xFFFEF3C7),
                              emoji: '🤝',
                              title: isSinhala ? 'සමාජීය සහභාගීත්වය' : 'Social-Behavioral Audit',
                              tag: hasSocialAudit ? '${(effWeightS * 100).round()}% Weight' : (isSinhala ? 'අවශ්‍යයි (25%)' : 'Required (25%)'),
                              subtitle: hasSocialAudit
                                  ? (isSinhala ? 'භාරකරු සමාජ විගණන ලකුණු' : 'Verified caregiver observational social audit')
                                  : (isSinhala ? 'සමාජ විගණනය තවම සිදු කර නොමැත' : 'Social audit pending caregiver record'),
                              isRecorded: hasSocialAudit,
                              scoreValue: socialScore,
                              isSinhala: isSinhala,
                              actionLabel: !hasSocialAudit
                                  ? (isSinhala
                                      ? 'සමාජීය සහභාගීත්වය සටහන් කරන්න'
                                      : 'Mark Social Participation')
                                  : null,
                              onActionTap: !hasSocialAudit
                                  ? () => _handleMarkSocialParticipation(
                                        item: item,
                                        activeResident: activeResident,
                                      )
                                  : null,
                            ),
                            const Divider(height: 1, color: Color(0xFFF1ECFD)),
                            _buildSessionModalityListRow(
                              icon: LucideIcons.smile,
                              iconColor: const Color(0xFF2563EB),
                              iconBg: const Color(0xFFDBEAFE),
                              emoji: '📷',
                              title: isSinhala ? 'මුහුණේ හැඟීම් (FER)' : 'Real-Time Facial Affect (FER)',
                              tag: hasFacialActivity ? '${(effWeightF * 100).round()}% Weight' : (isSinhala ? 'අවශ්‍යයි (20%)' : 'Required (20%)'),
                              subtitle: hasFacialActivity
                                  ? 'Dominant: $dominantFaceEmotion (${(facialConf * 100).round()}% conf)'
                                  : (isSinhala ? 'කැමරා පරීක්ෂාව තවම සිදු කර නොමැත' : 'Facial camera activity pending'),
                              isRecorded: hasFacialActivity,
                              scoreValue: facialScore,
                              isSinhala: isSinhala,
                            ),
                            const Divider(height: 1, color: Color(0xFFF1ECFD)),
                            _buildSessionModalityListRow(
                              icon: LucideIcons.mic,
                              iconColor: const Color(0xFF16A34A),
                              iconBg: const Color(0xFFDCFCE7),
                              emoji: '🎙️',
                              title: isSinhala ? 'හඬ ස්වර විශ්ලේෂණය' : 'Real-Time Voice Prosody & Emotion',
                              tag: hasVoiceSession ? '${(effWeightV * 100).round()}% Weight' : (isSinhala ? 'අවශ්‍යයි (15%)' : 'Required (15%)'),
                              subtitle: hasVoiceSession
                                  ? 'Acoustic Tone: $voiceEmotion (${(voiceConf * 100).round()}% conf)'
                                  : (isSinhala ? 'හඬ පරීක්ෂාව තවම සිදු කර නොමැත' : 'Voice recording activity pending'),
                              isRecorded: hasVoiceSession,
                              scoreValue: voiceScore,
                              isSinhala: isSinhala,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 4. BOTTOM ELDER NOTED REASONS & CARE QUOTE BANNER
                      _buildElderNotedReasonsBanner(
                        rawReasons: rawReasons,
                        isSinhala: isSinhala,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  )
        .animate()
        .fadeIn(duration: 380.ms)
        .slideY(begin: 0.03, end: 0, curve: Curves.easeOutCubic);
  }

  Widget _buildElderNotedReasonsBanner({
    required Map<String, dynamic> rawReasons,
    required bool isSinhala,
  }) {
    final sortedEntries = rawReasons.entries.toList()
      ..sort((a, b) {
        final qA = int.tryParse(a.key.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999;
        final qB = int.tryParse(b.key.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999;
        return qA.compareTo(qB);
      });

    final bottomQuote = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          isSinhala
              ? 'නිරෝගී සහ සතුටින් පිරි\nවැඩිහිටි දිවියක් වෙනුවෙන්...'
              : 'Together for a healthier\nand happier elder life...',
          textAlign: TextAlign.right,
          style: const TextStyle(
            fontSize: 13,
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.w700,
            color: AppColors.primaryDeep,
            height: 1.3,
          ),
        ),
        const SizedBox(width: 8),
        const Text('🌸', style: TextStyle(fontSize: 16)),
      ],
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFF9E6), Color(0xFFFEF3C7), Color(0xFFF9F1FF)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          stops: [0.0, 0.55, 1.0],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFDE68A), width: 1.2),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bool isNarrow = constraints.maxWidth < 700;

          if (sortedEntries.isEmpty) {
            final emptyBlock = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('💬', style: TextStyle(fontSize: 15)),
                    const SizedBox(width: 7),
                    Text(
                      isSinhala
                          ? 'වැඩිහිටියා සටහන් කළ හේතු (Elder Noted Reasons)'
                          : 'Elder Noted Reasons & Details',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF78350F),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(LucideIcons.checkCircle2, size: 14, color: Color(0xFFD97706)),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        isSinhala
                            ? 'අහිතකර හේතු කිසිවක් සටහන් කර නොමැත — සුබවාදී ප්‍රතිචාර ලබා දී ඇත.'
                            : 'No negative or distress reasons noted during this assessment.',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF78350F)),
                      ),
                    ),
                  ],
                ),
              ],
            );

            if (isNarrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  emptyBlock,
                  const SizedBox(height: 10),
                  Align(alignment: Alignment.centerRight, child: bottomQuote),
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: emptyBlock),
                const SizedBox(width: 18),
                bottomQuote,
              ],
            );
          }

          return Column(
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
                      const Text('💬', style: TextStyle(fontSize: 15)),
                      const SizedBox(width: 7),
                      Text(
                        isSinhala
                            ? 'වැඩිහිටියා සටහන් කළ හේතු (Elder Noted Reasons)'
                            : 'Elder Noted Reasons & Details',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF78350F),
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      isSinhala
                          ? 'ප්‍රශ්න ${sortedEntries.length} කට හේතු'
                          : '${sortedEntries.length} noted',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFB45309),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ...sortedEntries.map((entry) => _buildElderNotedReasonQaCard(entry, isSinhala)),
              const SizedBox(height: 6),
              Align(alignment: Alignment.centerRight, child: bottomQuote),
            ],
          );
        },
      ),
    );
  }

  Widget _buildElderNotedReasonQaCard(
    MapEntry<String, dynamic> entry,
    bool isSinhala,
  ) {
    final cleanKey = entry.key.replaceAll(RegExp(r'[^0-9]'), '');
    final int? qId = int.tryParse(cleanKey);
    AssessmentQuestion? matchedQuestion;
    if (qId != null) {
      for (final q in MockCarevoraData.emotionalQuestions) {
        if (q.id == qId) {
          matchedQuestion = q;
          break;
        }
      }
    }

    final String questionBadge = qId != null ? 'Q$qId' : 'Q${entry.key}';
    final String questionText = matchedQuestion != null
        ? (isSinhala
            ? (matchedQuestion.promptSi ?? matchedQuestion.prompt)
            : matchedQuestion.prompt)
        : (isSinhala ? 'ඇගයීම් ප්‍රශ්නය $questionBadge' : 'Assessment Question $questionBadge');

    final List<String> reasonParts = entry.value
        .toString()
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFDE68A), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFD97706).withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Question row with prominent Q# badge
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF7C3AED), Color(0xFF6D28D9)],
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  questionBadge,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  questionText,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                    height: 1.38,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Elder's given reason box
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFCD34D).withValues(alpha: 0.7)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(LucideIcons.messageSquareHeart, size: 13, color: Color(0xFFD97706)),
                    const SizedBox(width: 6),
                    Text(
                      isSinhala ? 'වැඩිහිටියා දුන් හේතුව:' : "Elder's Noted Reason:",
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFB45309),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                if (reasonParts.isEmpty)
                  Text(
                    entry.value.toString(),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF78350F),
                      height: 1.35,
                    ),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: reasonParts.map((part) {
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: Text(
                          part,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF78350F),
                            height: 1.35,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionModalityListRow({
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String emoji,
    required String title,
    required String tag,
    required String subtitle,
    required bool isRecorded,
    required double scoreValue,
    required bool isSinhala,
    String? actionLabel,
    VoidCallback? onActionTap,
  }) {
    final bool isStrong = scoreValue >= 60.0;
    final Color pillColor = isRecorded
        ? (isStrong ? const Color(0xFF16A34A) : const Color(0xFFD97706))
        : const Color(0xFF64748B);
    final Color pillBg = isRecorded
        ? (isStrong ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7))
        : const Color(0xFFF1F5F9);
    final double barTarget = isRecorded ? (scoreValue / 100.0).clamp(0.0, 1.0) : 0.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: iconBg,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(emoji, style: const TextStyle(fontSize: 13.5)),
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3EFFE),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        tag,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDeep,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 11.8, color: AppColors.body),
                ),
                if (actionLabel != null && onActionTap != null) ...[
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    onPressed: onActionTap,
                    icon: const Icon(LucideIcons.clipboardCheck, size: 15),
                    label: Text(
                      actionLabel,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      elevation: 0,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0.0, end: barTarget),
                  duration: const Duration(milliseconds: 750),
                  curve: Curves.easeOutCubic,
                  builder: (context, animRatio, _) {
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: SizedBox(
                        height: 6,
                        child: LinearProgressIndicator(
                          value: animRatio,
                          backgroundColor: const Color(0xFFF1ECF9),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            isRecorded ? pillColor : const Color(0xFFCBD5E1),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: pillBg,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isRecorded ? LucideIcons.checkCircle2 : LucideIcons.info,
                  size: 13.5,
                  color: pillColor,
                ),
                const SizedBox(width: 5),
                Text(
                  isRecorded
                      ? '${scoreValue.toStringAsFixed(1)}% • ${isSinhala ? "සම්පූර්ණයි" : "Completed"}'
                      : (isSinhala ? 'සටහන් නැත' : 'Not Recorded'),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: pillColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScoreArcPainter extends CustomPainter {
  final double progress;
  final Color startColor;
  final Color endColor;
  final Color trackColor;

  _ScoreArcPainter({
    required this.progress,
    required this.startColor,
    required this.endColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.56);
    final radius = math.min(size.width, size.height) * 0.44;
    final rect = Rect.fromCircle(center: center, radius: radius);

    const double startAngle = math.pi * 0.78;
    const double sweepTotal = math.pi * 1.44;

    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = 11
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, startAngle, sweepTotal, false, trackPaint);

    if (progress > 0) {
      final activePaint = Paint()
        ..shader = LinearGradient(
          colors: [startColor, endColor],
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
        ).createShader(rect)
        ..strokeWidth = 11
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(
        rect,
        startAngle,
        sweepTotal * progress.clamp(0.02, 1.0),
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ScoreArcPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.startColor != startColor ||
        oldDelegate.endColor != endColor;
  }
}

class _WeeklyTrendPainter extends CustomPainter {
  final List<double?> scores;
  final int selectedIndex;
  final int? bestIndex;

  _WeeklyTrendPainter({
    required this.scores,
    required this.selectedIndex,
    required this.bestIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const double topPad = 24;
    const double bottomPad = 10;
    final double chartHeight = (size.height - topPad - bottomPad).clamp(20.0, size.height);
    final double colWidth = size.width / 7;

    // 1. Horizontal grid lines at 0%, 25%, 50%, 75%, 100%
    final gridPaint = Paint()
      ..color = const Color(0xFFEAE4F9)
      ..strokeWidth = 1;
    for (int step = 0; step <= 4; step++) {
      final y = topPad + (chartHeight * (step / 4));
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Highlight selected column gently
    final selectedCenterX = colWidth * selectedIndex + colWidth / 2;
    final colHighlight = Paint()
      ..color = AppColors.primary.withValues(alpha: 0.04);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(colWidth * selectedIndex + 6, topPad - 6, colWidth - 12, chartHeight + 12),
        const Radius.circular(10),
      ),
      colHighlight,
    );

    // 2. Collect assessed points
    final List<MapEntry<int, Offset>> points = [];
    for (int i = 0; i < 7; i++) {
      final val = scores[i];
      if (val == null) continue;
      final clamped = val.clamp(0.0, 100.0);
      final x = colWidth * i + colWidth / 2;
      final y = topPad + chartHeight * (1.0 - clamped / 100.0);
      points.add(MapEntry(i, Offset(x, y)));
    }

    if (points.isEmpty) {
      // Subtle baseline guide when no assessments exist yet
      final dashedPaint = Paint()
        ..color = AppColors.primary.withValues(alpha: 0.22)
        ..strokeWidth = 1.5;
      final yMid = topPad + chartHeight * 0.5;
      canvas.drawLine(Offset(16, yMid), Offset(size.width - 16, yMid), dashedPaint);
      return;
    }

    // 3. Draw area fill & line when >= 2 assessed days
    if (points.length >= 2) {
      final linePath = Path()..moveTo(points.first.value.dx, points.first.value.dy);
      for (int i = 1; i < points.length; i++) {
        linePath.lineTo(points[i].value.dx, points[i].value.dy);
      }

      final fillPath = Path.from(linePath)
        ..lineTo(points.last.value.dx, topPad + chartHeight)
        ..lineTo(points.first.value.dx, topPad + chartHeight)
        ..close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          colors: [
            AppColors.primary.withValues(alpha: 0.22),
            AppColors.primary.withValues(alpha: 0.01),
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ).createShader(Rect.fromLTWH(0, topPad, size.width, chartHeight));
      canvas.drawPath(fillPath, fillPaint);

      final strokePaint = Paint()
        ..color = AppColors.primary
        ..strokeWidth = 2.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(linePath, strokePaint);
    } else {
      // Single point vertical guide line
      final guidePaint = Paint()
        ..color = AppColors.primary.withValues(alpha: 0.2)
        ..strokeWidth = 1.5;
      canvas.drawLine(
        points.first.value,
        Offset(points.first.value.dx, topPad + chartHeight),
        guidePaint,
      );
    }

    // 4. Draw dots and crisp percentage labels above every assessed point
    for (final entry in points) {
      final idx = entry.key;
      final pos = entry.value;
      final val = scores[idx]!.round();
      final bool isSel = idx == selectedIndex;
      final bool isBest = idx == bestIndex;

      if (isSel) {
        canvas.drawCircle(
          pos,
          10,
          Paint()..color = AppColors.primary.withValues(alpha: 0.16),
        );
      }

      canvas.drawCircle(pos, isSel ? 6 : 5, Paint()..color = Colors.white);
      canvas.drawCircle(
        pos,
        isSel ? 6 : 5,
        Paint()
          ..color = isBest ? AppColors.primaryDeep : AppColors.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8,
      );

      final textPainter = TextPainter(
        text: TextSpan(
          text: '$val%',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: isSel ? AppColors.primaryDeep : AppColors.navy,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final labelOffset = Offset(
        pos.dx - textPainter.width / 2,
        math.max(0.0, pos.dy - textPainter.height - 9),
      );
      textPainter.paint(canvas, labelOffset);
    }

    // Draw tiny selection marker at bottom of selected empty column
    if (scores[selectedIndex] == null) {
      canvas.drawCircle(
        Offset(selectedCenterX, topPad + chartHeight),
        3.5,
        Paint()..color = AppColors.primary.withValues(alpha: 0.45),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WeeklyTrendPainter oldDelegate) {
    return oldDelegate.scores != scores ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.bestIndex != bestIndex;
  }
}

class _ResidentOption {
  final String key;
  final String residentId;
  final String name;
  final String? avatarUrl;
  final String roomNo;

  const _ResidentOption({
    required this.key,
    required this.residentId,
    required this.name,
    this.avatarUrl,
    required this.roomNo,
  });
}

class _MoodDescriptor {
  final String label;
  final String emoji;
  final Color color;
  final Color bgColor;

  const _MoodDescriptor({
    required this.label,
    required this.emoji,
    required this.color,
    required this.bgColor,
  });
}

class _KpiCardItem {
  final String title;
  final String mainValue;
  final String subValue;
  final String? badgeText;
  final Color? badgeColor;
  final Color? badgeBg;
  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final List<Color> gradientColors;
  final Color borderColor;

  const _KpiCardItem({
    required this.title,
    required this.mainValue,
    required this.subValue,
    this.badgeText,
    this.badgeColor,
    this.badgeBg,
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.gradientColors,
    required this.borderColor,
  });
}
