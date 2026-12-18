import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/localization/app_language.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/mock/mock_carevora_data.dart';
import '../../../data/models/carevora_models.dart';
import '../../../shared/widgets/carevora_avatar.dart';
import '../../auth/application/auth_controller.dart';
import '../application/cognitive_assessment_service.dart';
import '../application/elder_reason_recommendation_service.dart';
import '../application/emotional_assessment_service.dart';

class _ElderOption {
  final String key;
  final String residentId;
  final String name;
  final String roomNo;
  final String? avatarUrl;

  const _ElderOption({
    required this.key,
    required this.residentId,
    required this.name,
    required this.roomNo,
    this.avatarUrl,
  });
}

/// Caregiver Dashboard page for searching an elder by name and viewing
/// actionable recommendations generated from the elder's marked reasons.
class CaregiverRecommendationsPage extends ConsumerStatefulWidget {
  final String? initialResidentId;

  const CaregiverRecommendationsPage({super.key, this.initialResidentId});

  @override
  ConsumerState<CaregiverRecommendationsPage> createState() =>
      _CaregiverRecommendationsPageState();
}

class _CaregiverRecommendationsPageState
    extends ConsumerState<CaregiverRecommendationsPage> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedElderKey;
  bool _onlyWithReasons = false;
  bool _isLoading = true;

  List<Resident> _residents = <Resident>[];
  Set<String> _completedRecKeys = <String>{};
  Map<String, RecommendationActivityLog> _activityLogs =
      <String, RecommendationActivityLog>{};

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    if (mounted) setState(() => _isLoading = true);

    await EmotionalAssessmentService.loadElderAssessmentSummaries();
    final logs = await ElderReasonRecommendationService.loadActivityLogs();
    final completed = await ElderReasonRecommendationService.loadCompletedKeys();

    final token = ref.read(authProvider).state.token;
    List<Resident> fetchedResidents = List<Resident>.from(_residents);
    try {
      final liveList =
          await CognitiveAssessmentService.fetchResidents(token: token);
      if (liveList.isNotEmpty) {
        fetchedResidents = liveList
            .map(
              (p) => Resident(
                id: p.id.toString(),
                name: p.name,
                age: p.age ?? 75,
                gender: p.gender ?? 'Senior Resident',
                roomNo: p.roomNumber
                    .replaceAll('Room No: ', '')
                    .replaceAll('Room ', '')
                    .trim(),
                lastAssessmentDate: 'Recent',
                cognitiveScore: 0.75,
                cognitiveTrend: 0.0,
                emotionalScore: 0.75,
                emotionalTrend: 0.0,
                metabolicScore: 0.75,
                metabolicTrend: 0.0,
                overallIndex: 0.75,
                overallTrend: 0.0,
                socialScore: 0.75,
                avatarUrl: p.avatarUrl,
              ),
            )
            .toList();
      }
    } catch (_) {}

    final Map<int, String> residentNamesMap = {
      for (final r in fetchedResidents)
        if (int.tryParse(r.id) != null) int.parse(r.id): r.name,
    };
    await EmotionalAssessmentService.syncRecentBackendElderSummaries(
      token: token,
      fallbackResidents: residentNamesMap,
    );

    if (!mounted) return;
    setState(() {
      _residents = fetchedResidents;
      _activityLogs = logs;
      _completedRecKeys = completed;
      if (widget.initialResidentId != null &&
          widget.initialResidentId!.trim().isNotEmpty) {
        _selectedElderKey = 'id:${widget.initialResidentId!.trim()}';
      }
      _isLoading = false;
    });
  }

  String _normalizeKey(Map<String, dynamic> summary) {
    final id = summary['residentId']?.toString().trim() ?? '';
    final name = summary['residentName']?.toString().trim() ?? '';
    if (id.isNotEmpty && id != '-') return 'id:$id';
    return 'name:${name.toLowerCase()}';
  }

  DateTime? _parseTs(String? iso) {
    if (iso == null || iso.trim().isEmpty) return null;
    return DateTime.tryParse(iso.trim())?.toLocal();
  }

  String _formatDateTime(String? iso, bool isSinhala) {
    final dt = _parseTs(iso);
    if (dt == null) return isSinhala ? 'මෑතකදී' : 'Recent';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final hh = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final mm = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '${dt.day} ${months[dt.month - 1]} ${dt.year} • $hh:$mm $ampm';
  }

  List<_ElderOption> _collectElders(List<Map<String, dynamic>> allSummaries) {
    final Map<String, _ElderOption> map = {};

    for (final r in _residents) {
      final key = 'id:${r.id}';
      map[key] = _ElderOption(
        key: key,
        residentId: r.id,
        name: r.name,
        roomNo: r.roomNo,
        avatarUrl: r.avatarUrl,
      );
    }

    for (final s in allSummaries) {
      final key = _normalizeKey(s);
      final rId = s['residentId']?.toString().trim() ?? '-';
      final rName = (s['residentName']?.toString() ?? 'Elder').trim();
      final existing = map[key];
      if (existing == null) {
        map[key] = _ElderOption(
          key: key,
          residentId: rId,
          name: rName.isNotEmpty ? rName : 'Elder $rId',
          roomNo: '',
        );
      } else if (rName.isNotEmpty && existing.name.isEmpty) {
        map[key] = _ElderOption(
          key: key,
          residentId: existing.residentId,
          name: rName,
          roomNo: existing.roomNo,
          avatarUrl: existing.avatarUrl,
        );
      }
    }

    if (map.isEmpty) {
      const fb = MockCarevoraData.defaultResident;
      map['id:${fb.id}'] = _ElderOption(
        key: 'id:${fb.id}',
        residentId: fb.id,
        name: fb.name,
        roomNo: fb.roomNo,
        avatarUrl: fb.avatarUrl,
      );
    }

    final list = map.values.toList();
    list.sort((a, b) {
      final aHasReasons = _latestSummaryFor(allSummaries, a) != null &&
          _extractReasons(_latestSummaryFor(allSummaries, a)!).isNotEmpty;
      final bHasReasons = _latestSummaryFor(allSummaries, b) != null &&
          _extractReasons(_latestSummaryFor(allSummaries, b)!).isNotEmpty;
      if (aHasReasons != bHasReasons) return aHasReasons ? -1 : 1;

      final aHasSum = _latestSummaryFor(allSummaries, a) != null;
      final bHasSum = _latestSummaryFor(allSummaries, b) != null;
      if (aHasSum != bHasSum) return aHasSum ? -1 : 1;

      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  Map<String, dynamic>? _latestSummaryFor(
    List<Map<String, dynamic>> allSummaries,
    _ElderOption elder,
  ) {
    final matches = allSummaries.where((s) {
      final key = _normalizeKey(s);
      if (key == elder.key) return true;
      final sName = (s['residentName']?.toString() ?? '').trim().toLowerCase();
      return sName.isNotEmpty && sName == elder.name.trim().toLowerCase();
    }).toList();
    if (matches.isEmpty) return null;

    // Prefer the most recent summary that actually contains marked reasons if
    // the latest timestamp matches or is closely tied; otherwise latest overall.
    matches.sort((a, b) {
      final ta = _parseTs(a['timestamp']?.toString()) ?? DateTime(2000);
      final tb = _parseTs(b['timestamp']?.toString()) ?? DateTime(2000);
      return tb.compareTo(ta);
    });
    return matches.first;
  }

  Map<String, dynamic> _extractReasons(
    Map<String, dynamic> summary, {
    bool isSinhala = true,
  }) {
    return ElderReasonRecommendationService.extractEffectiveReasons(
      summary,
      isSinhala: isSinhala,
    );
  }

  bool _matchesSearch(
    _ElderOption elder,
    Map<String, dynamic>? summary,
    String query,
  ) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (elder.name.toLowerCase().contains(q)) return true;
    if (elder.residentId.toLowerCase().contains(q)) return true;
    if (elder.roomNo.toLowerCase().contains(q)) return true;
    if (summary != null) {
      final reasonsText =
          _extractReasons(summary).values.join(' ').toLowerCase();
      if (reasonsText.contains(q)) return true;
    }
    return false;
  }

  IconData _iconForKey(String key) {
    switch (key) {
      case 'medical':
        return LucideIcons.stethoscope;
      case 'family_call':
        return LucideIcons.phoneCall;
      case 'companion':
        return LucideIcons.users;
      case 'music':
        return LucideIcons.music;
      case 'calm':
        return LucideIcons.wind;
      case 'hearing':
        return LucideIcons.ear;
      case 'peace':
        return LucideIcons.bookOpen;
      case 'garden':
        return LucideIcons.trees;
      default:
        return LucideIcons.heartHandshake;
    }
  }

  Future<void> _toggleCompleted(String summaryKey, String recId) async {
    final composite = '$summaryKey::$recId';
    final updated =
        await ElderReasonRecommendationService.toggleCompletedKey(composite);
    final updatedLogs = await ElderReasonRecommendationService.loadActivityLogs();
    if (!mounted) return;
    setState(() {
      _completedRecKeys = updated;
      _activityLogs = updatedLogs;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isSinhala = ref.watch(languageProvider).isSinhala;

    return ValueListenableBuilder<List<Map<String, dynamic>>>(
      valueListenable: EmotionalAssessmentService.liveElderSummariesNotifier,
      builder: (context, rawSummaries, _) {
        final allSummaries = rawSummaries
            .map((e) => EmotionalAssessmentService.applyFixedMultimodalFormula(e))
            .toList();

        final allElders = _collectElders(allSummaries);
        final int eldersWithReasonsCount = allElders.where((e) {
          final s = _latestSummaryFor(allSummaries, e);
          return s != null && _extractReasons(s).isNotEmpty;
        }).length;

        final filteredElders = allElders.where((elder) {
          final summary = _latestSummaryFor(allSummaries, elder);
          if (_onlyWithReasons &&
              (summary == null || _extractReasons(summary).isEmpty)) {
            return false;
          }
          return _matchesSearch(elder, summary, _searchQuery);
        }).toList();

        _ElderOption? selectedElder;
        if (filteredElders.isNotEmpty) {
          if (_selectedElderKey != null) {
            final idx =
                filteredElders.indexWhere((e) => e.key == _selectedElderKey);
            selectedElder = idx >= 0 ? filteredElders[idx] : filteredElders.first;
          } else {
            selectedElder = filteredElders.first;
          }
        }

        final Map<String, dynamic>? selectedSummary = selectedElder != null
            ? _latestSummaryFor(allSummaries, selectedElder)
            : null;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(isSinhala, eldersWithReasonsCount),
              const SizedBox(height: 18),
              _buildSearchAndFilterCard(
                isSinhala: isSinhala,
                filteredElders: filteredElders,
                allSummaries: allSummaries,
                selectedElder: selectedElder,
              ),
              const SizedBox(height: 20),
              if (_isLoading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (selectedElder == null)
                _buildNoSearchMatchesCard(isSinhala)
              else ...[
                _buildSelectedElderHeaderCard(
                  elder: selectedElder,
                  summary: selectedSummary,
                  isSinhala: isSinhala,
                ),
                const SizedBox(height: 18),
                _buildElderMarkedReasonsSection(
                  elder: selectedElder,
                  summary: selectedSummary,
                  isSinhala: isSinhala,
                ),
                const SizedBox(height: 18),
                _buildRecommendationsSection(
                  elder: selectedElder,
                  summary: selectedSummary,
                  isSinhala: isSinhala,
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(bool isSinhala, int eldersWithReasonsCount) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF5B21B6), Color(0xFF6C3FC5), Color(0xFF0D9488)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.18),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 14,
        runSpacing: 12,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  LucideIcons.sparkles,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isSinhala
                          ? 'භාරකරු නිර්දේශ (Recommendations)'
                          : 'Caregiver Recommendations',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isSinhala
                          ? 'වැඩිහිටියාගේ නම සොයා, ඔවුන් තෝරාගත් හේතු අනුව සත්කාර නිර්දේශ බලන්න'
                          : 'Search an elder by name to view personalized caregiver actions from their marked reasons',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  isSinhala
                      ? 'හේතු සටහන් කළ වැඩිහිටියන්: $eldersWithReasonsCount'
                      : '$eldersWithReasonsCount with noted reasons',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton(
                tooltip: isSinhala ? 'නැවුම් කරන්න' : 'Refresh',
                onPressed: _loadInitialData,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.2),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(LucideIcons.refreshCw, size: 18),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilterCard({
    required bool isSinhala,
    required List<_ElderOption> filteredElders,
    required List<Map<String, dynamic>> allSummaries,
    required _ElderOption? selectedElder,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 680;
              final searchBox = TextField(
                controller: _searchController,
                onChanged: (value) {
                  setState(() {
                    _searchQuery = value;
                  });
                },
                decoration: InputDecoration(
                  hintText: isSinhala
                      ? 'වැඩිහිටියාගේ නම හෝ කාමර අංකය search කරන්න (උදා: Kumara)...'
                      : 'Search elder by name, room number, or reason...',
                  hintStyle: const TextStyle(
                    fontSize: 13,
                    color: AppColors.muted,
                  ),
                  prefixIcon: const Icon(
                    LucideIcons.search,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(
                            LucideIcons.x,
                            size: 16,
                            color: AppColors.muted,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: AppColors.surfaceSecondary,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide:
                        const BorderSide(color: AppColors.primary, width: 1.5),
                  ),
                ),
              );

              final filterChip = FilterChip(
                selected: _onlyWithReasons,
                onSelected: (val) => setState(() => _onlyWithReasons = val),
                avatar: Icon(
                  LucideIcons.listFilter,
                  size: 15,
                  color: _onlyWithReasons ? Colors.white : AppColors.primary,
                ),
                label: Text(
                  isSinhala
                      ? 'හේතු තෝරාගත් අය පමණක්'
                      : 'Only with Marked Reasons',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _onlyWithReasons ? Colors.white : AppColors.navy,
                  ),
                ),
                selectedColor: AppColors.primary,
                backgroundColor: AppColors.lavenderBg,
                checkmarkColor: Colors.white,
                side: BorderSide(
                  color: _onlyWithReasons
                      ? AppColors.primary
                      : AppColors.border,
                ),
              );

              if (isNarrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    searchBox,
                    const SizedBox(height: 10),
                    filterChip,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: searchBox),
                  const SizedBox(width: 12),
                  filterChip,
                ],
              );
            },
          ),
          if (filteredElders.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              isSinhala
                  ? 'වැඩිහිටියා තෝරන්න (${filteredElders.length}):'
                  : 'Select Elder (${filteredElders.length}):',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.muted,
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: filteredElders.map((elder) {
                  final isSelected = selectedElder?.key == elder.key;
                  final summary = _latestSummaryFor(allSummaries, elder);
                  final reasonCount = summary != null
                      ? _extractReasons(summary).length
                      : 0;
                  return Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          _selectedElderKey = elder.key;
                        });
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.surfaceSecondary,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.border,
                            width: isSelected ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CarevoraAvatar(
                              avatarUrl: elder.avatarUrl,
                              radius: 15,
                              initials: elder.name.isNotEmpty
                                  ? elder.name[0].toUpperCase()
                                  : 'E',
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  elder.name,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: isSelected
                                        ? Colors.white
                                        : AppColors.navy,
                                  ),
                                ),
                                if (elder.roomNo.isNotEmpty)
                                  Text(
                                    isSinhala
                                        ? 'කාමරය ${elder.roomNo}'
                                        : 'Room ${elder.roomNo}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: isSelected
                                          ? Colors.white.withValues(alpha: 0.85)
                                          : AppColors.muted,
                                    ),
                                  ),
                              ],
                            ),
                            if (reasonCount > 0) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? Colors.white.withValues(alpha: 0.22)
                                      : const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  isSinhala
                                      ? 'හේතු $reasonCount'
                                      : '$reasonCount',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: isSelected
                                        ? Colors.white
                                        : const Color(0xFFB45309),
                                  ),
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
          ],
        ],
      ),
    );
  }

  Widget _buildNoSearchMatchesCard(bool isSinhala) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          const Icon(LucideIcons.searchX, size: 36, color: AppColors.muted),
          const SizedBox(height: 10),
          Text(
            isSinhala
                ? 'සොයන නමට ගැළපෙන වැඩිහිටියෙකු හමු නොවීය'
                : 'No elder matched your search',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isSinhala
                ? 'වෙනත් නමක් හෝ කාමර අංකයක් උත්සාහ කරන්න, නැතිනම් filter ඉවත් කරන්න.'
                : 'Try searching another elder name or clear the active filter.',
            style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedElderHeaderCard({
    required _ElderOption elder,
    required Map<String, dynamic>? summary,
    required bool isSinhala,
  }) {
    final double? wellness = (summary?['wellnessScore'] as num?)?.toDouble();
    final double? risk = (summary?['lonelinessRisk'] as num?)?.toDouble();
    final bool isHighRisk = (risk ?? 0) >= 65.0;
    final bool isModRisk = !isHighRisk && (risk ?? 0) >= 40.0;
    final Color riskColor = summary == null
        ? AppColors.muted
        : (isHighRisk
            ? AppColors.riskHigh
            : (isModRisk ? AppColors.riskModerate : AppColors.riskLow));
    final String riskText = summary == null
        ? (isSinhala ? 'තවම පරීක්ෂා නැත' : 'No Session Yet')
        : (isHighRisk
            ? (isSinhala ? 'ඉහළ අවදානම' : 'High Risk')
            : (isModRisk
                ? (isSinhala ? 'මධ්‍යම අවදානම' : 'Moderate Risk')
                : (isSinhala ? 'ස්ථාවරයි' : 'Low Risk')));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isHighRisk
              ? const Color(0xFFFCA5A5)
              : AppColors.primary.withValues(alpha: 0.2),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 12,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CarevoraAvatar(
                avatarUrl: elder.avatarUrl,
                radius: 26,
                initials: elder.name.isNotEmpty
                    ? elder.name[0].toUpperCase()
                    : 'E',
              ),
              const SizedBox(width: 14),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      elder.name,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (elder.residentId.isNotEmpty && elder.residentId != '-')
                          'ID #${elder.residentId}',
                        if (elder.roomNo.isNotEmpty)
                          isSinhala
                              ? 'කාමරය ${elder.roomNo}'
                              : 'Room ${elder.roomNo}',
                        if (summary != null)
                          _formatDateTime(
                            summary['timestamp']?.toString(),
                            isSinhala,
                          ),
                      ].join('  •  '),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              if (wellness != null)
                _buildMetricBadge(
                  label: isSinhala ? 'සුවතා ලකුණු' : 'Wellness',
                  value: '${wellness.toStringAsFixed(0)}%',
                  color: AppColors.primary,
                  bg: AppColors.lavenderBg,
                ),
              _buildMetricBadge(
                label: isSinhala ? 'තත්ත්වය' : 'Status',
                value: riskText,
                color: riskColor,
                bg: riskColor.withValues(alpha: 0.12),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricBadge({
    required String label,
    required String value,
    required Color color,
    required Color bg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildElderMarkedReasonsSection({
    required _ElderOption elder,
    required Map<String, dynamic>? summary,
    required bool isSinhala,
  }) {
    final reasonsMap = summary != null
        ? _extractReasons(summary, isSinhala: isSinhala)
        : <String, dynamic>{};

    final sortedEntries = reasonsMap.entries.toList()
      ..sort((a, b) {
        final qA = int.tryParse(a.key.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999;
        final qB = int.tryParse(b.key.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999;
        return qA.compareTo(qB);
      });

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFFFBEB), Color(0xFFFEF3C7)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFDE68A), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.messageSquareHeart,
                size: 18,
                color: Color(0xFFB45309),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isSinhala
                      ? '${elder.name} තෝරාගත් / සටහන් කළ හේතු'
                      : 'Reasons Marked by ${elder.name}',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF78350F),
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  isSinhala
                      ? 'ප්‍රශ්න ${sortedEntries.length}ක්'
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
          const SizedBox(height: 12),
          if (sortedEntries.isEmpty)
            Text(
              summary == null
                  ? (isSinhala
                      ? 'මෙම වැඩිහිටියාගේ මෑත මානසික සුවතා ඇගයීමක් තවම සටහන් වී නොමැත.'
                      : 'No recent emotional wellness assessment is recorded for this elder yet.')
                  : (isSinhala
                      ? 'මෙම සැසියේදී වැඩිහිටියා අහිතකර හේතු කිසිවක් තෝරා නොමැත — සුබවාදී ප්‍රතිචාර ලබා දී ඇත.'
                      : 'No distress or negative reasons were marked by this elder in the latest session.'),
              style: const TextStyle(
                fontSize: 12.5,
                color: Color(0xFF78350F),
                fontWeight: FontWeight.w600,
              ),
            )
          else
            Column(
              children: sortedEntries.map((entry) {
                final cleanId = entry.key.replaceAll(RegExp(r'[^0-9]'), '');
                final qId = int.tryParse(cleanId);
                AssessmentQuestion? matchedQ;
                if (qId != null) {
                  for (final q in MockCarevoraData.emotionalQuestions) {
                    if (q.id == qId) {
                      matchedQ = q;
                      break;
                    }
                  }
                }
                final chips = ElderReasonRecommendationService.parseReasonLines(
                  entry.value.toString(),
                );
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Q${entry.key}: ${matchedQ != null ? (isSinhala ? (matchedQ.promptSi ?? matchedQ.prompt) : matchedQ.prompt) : ''}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.navy,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: chips
                            .map(
                              (c) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDCFCE7),
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: const Color(0xFF86EFAC),
                                  ),
                                ),
                                child: Text(
                                  c,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF14532D),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildRecommendationsSection({
    required _ElderOption elder,
    required Map<String, dynamic>? summary,
    required bool isSinhala,
  }) {
    final List<CaregiverReasonRecommendation> recs = summary != null
        ? ElderReasonRecommendationService.generateFromSummary(summary)
        : const <CaregiverReasonRecommendation>[];
    final String summaryKey =
        summary?['summaryKey']?.toString() ?? 'elder_${elder.residentId}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.05),
            blurRadius: 14,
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
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.lavenderBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  LucideIcons.clipboardCheck,
                  size: 18,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isSinhala
                          ? '${elder.name} සඳහා භාරකරු නිර්දේශ'
                          : 'Tailored Caregiver Recommendations for ${elder.name}',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    Text(
                      isSinhala
                          ? 'වැඩිහිටියා තෝරාගත් හේතු සහ මානසික තත්ත්වය මත පදනම්ව සකස් කරන ලදී'
                          : 'Generated directly from the elder’s selected reason chips and multimodal affect cues',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (recs.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.riskLowBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.riskLow.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.smile,
                    size: 24,
                    color: AppColors.riskLow,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      summary == null
                          ? (isSinhala
                              ? 'මෙම වැඩිහිටියාගේ මානසික සුවතා ඇගයීම සම්පූර්ණ වූ පසු, තෝරාගන්නා හේතු අනුව මෙහි නිර්දේශ ස්වයංක්‍රීයව පෙන්වනු ඇත.'
                              : 'Once this elder completes an emotional wellness check-in, personalized recommendations from their marked reasons will appear here automatically.')
                          : (isSinhala
                              ? 'විශේෂ ගැටලුකාරී හේතු සටහන් කර නොමැත. නිතිපතා සුහද කතාබහ, ප්‍රියතම සංගීතය සහ දෛනික සුවතා ක්‍රියාකාරකම් දිගටම පවත්වා ගන්න.'
                              : 'No specific distress reasons marked. Continue regular warm companionship, favorite music, and daily community routines.'),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF14532D),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              children: recs.map((rec) {
                final compositeKey = '$summaryKey::${rec.id}';
                final activityLog =
                    ElderReasonRecommendationService.activityLogsNotifier
                            .value[compositeKey] ??
                        _activityLogs[compositeKey];
                final isDone = (activityLog?.isCompleted == true) ||
                    _completedRecKeys.contains(compositeKey);
                final startedAt = activityLog?.startedAt;
                final completedAt = activityLog?.completedAt;
                final isInProgress = activityLog?.isInProgress == true;
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDone
                        ? const Color(0xFFF8FAFC)
                        : rec.softBackground,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isDone
                          ? const Color(0xFFCBD5E1)
                          : rec.accentColor.withValues(alpha: 0.35),
                      width: 1.3,
                    ),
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
                              Container(
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: rec.accentColor.withValues(
                                      alpha: 0.25,
                                    ),
                                  ),
                                ),
                                child: Icon(
                                  _iconForKey(rec.iconKey),
                                  size: 18,
                                  color: rec.accentColor,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isSinhala
                                          ? rec.categorySi
                                          : rec.categoryEn,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: rec.accentColor,
                                      ),
                                    ),
                                    Text(
                                      isSinhala ? rec.titleSi : rec.titleEn,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.navy,
                                        decoration: isDone
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: rec.accentColor.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  rec.priorityLabel(isSinhala),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: rec.accentColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _toggleCompleted(summaryKey, rec.id),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: isDone
                                      ? AppColors.riskLow
                                      : Colors.white,
                                  foregroundColor: isDone
                                      ? Colors.white
                                      : AppColors.navy,
                                  side: BorderSide(
                                    color: isDone
                                        ? AppColors.riskLow
                                        : AppColors.border,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                icon: Icon(
                                  isDone
                                      ? LucideIcons.circleCheck
                                      : LucideIcons.circle,
                                  size: 14,
                                ),
                                label: Text(
                                  isDone
                                      ? (isSinhala ? 'සම්පූර්ණයි ✓' : 'Done ✓')
                                      : (isSinhala ? 'සිදු කළා' : 'Mark Done'),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isSinhala ? rec.actionSi : rec.actionEn,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.body,
                          height: 1.45,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isInProgress
                                ? const Color(0xFF93C5FD)
                                : (completedAt != null
                                    ? const Color(0xFF86EFAC)
                                    : AppColors.border),
                          ),
                        ),
                        child: Wrap(
                          spacing: 14,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.play,
                                  size: 14,
                                  color: startedAt != null
                                      ? const Color(0xFF2563EB)
                                      : AppColors.muted,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  isSinhala
                                      ? 'ආරම්භ කළ වේලාව: ${startedAt != null ? ElderReasonRecommendationService.formatActivityTime(startedAt, true) : 'තවම ආරම්භ කර නැත'}'
                                      : 'Started: ${startedAt != null ? ElderReasonRecommendationService.formatActivityTime(startedAt, false) : 'Not started yet'}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: startedAt != null
                                        ? const Color(0xFF1E3A8A)
                                        : AppColors.muted,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isInProgress
                                      ? LucideIcons.clock
                                      : LucideIcons.circleCheck,
                                  size: 14,
                                  color: completedAt != null
                                      ? const Color(0xFF15803D)
                                      : (isInProgress
                                          ? const Color(0xFFD97706)
                                          : AppColors.muted),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  completedAt != null
                                      ? (isSinhala
                                          ? 'අවසන් කළ වේලාව: ${ElderReasonRecommendationService.formatActivityTime(completedAt, true)}'
                                          : 'Finished: ${ElderReasonRecommendationService.formatActivityTime(completedAt, false)}')
                                      : (isInProgress
                                          ? (isSinhala
                                              ? 'දැන් සිදු කරමින් පවතී...'
                                              : 'In progress...')
                                          : (isSinhala
                                              ? 'අවසන් කළ වේලාව: --'
                                              : 'Finished: --')),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: completedAt != null
                                        ? const Color(0xFF14532D)
                                        : (isInProgress
                                            ? const Color(0xFFB45309)
                                            : AppColors.muted),
                                  ),
                                ),
                              ],
                            ),
                            if (startedAt != null && completedAt != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDCFCE7),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  isSinhala
                                      ? 'කාලය: ${ElderReasonRecommendationService.formatActivityDuration(startedAt, completedAt, true)}'
                                      : 'Duration: ${ElderReasonRecommendationService.formatActivityDuration(startedAt, completedAt, false)}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF166534),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (rec.matchedReasons.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              isSinhala
                                  ? 'අදාළ හේතුව${rec.questionIds.isNotEmpty ? ' (${rec.questionIds.map((q) => 'Q$q').join(', ')})' : ''}:'
                                  : 'Triggered by${rec.questionIds.isNotEmpty ? ' (${rec.questionIds.map((q) => 'Q$q').join(', ')})' : ''}:',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.muted,
                              ),
                            ),
                            ...rec.matchedReasons.map(
                              (m) => Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: rec.accentColor.withValues(
                                      alpha: 0.25,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  m,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.navy,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }
}
