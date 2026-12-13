import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/theme/app_colors.dart';
import '../../application/social_audit_service.dart';

/// Displays an Elder's auto-tracked activities up to the current date
/// (grouped by date and Morning / Afternoon / Night) without manual caregiver
/// form inputs when Re-Audit / Record Audit is clicked.
class ElderActivityHistoryDialog extends StatefulWidget {
  final int residentId;
  final String residentName;
  final String roomNumber;
  final String caregiverName;
  final String? authToken;
  final bool isSinhala;

  const ElderActivityHistoryDialog({
    super.key,
    required this.residentId,
    required this.residentName,
    required this.roomNumber,
    required this.caregiverName,
    this.authToken,
    this.isSinhala = false,
  });

  @override
  State<ElderActivityHistoryDialog> createState() =>
      _ElderActivityHistoryDialogState();
}

class _ElderActivityHistoryDialogState
    extends State<ElderActivityHistoryDialog> {
  bool _isSyncing = true;
  List<ElderDailyActivityReport> _history = const [];

  @override
  void initState() {
    super.initState();
    _loadInitialAndSync();
  }

  Future<void> _loadInitialAndSync() async {
    await ElderActivityTelemetryService.loadFromStorage(force: true);
    if (mounted) {
      setState(() {
        _history = ElderActivityTelemetryService.getHistoryForResidentSync(
          residentId: widget.residentId,
          residentName: widget.residentName,
        );
      });
    }
    await _syncFromBackend();
  }

  Future<void> _syncFromBackend() async {
    if (mounted && !_isSyncing) {
      setState(() => _isSyncing = true);
    }
    try {
      final synced =
          await ElderActivityTelemetryService.syncResidentActivityHistoryFromBackend(
        residentId: widget.residentId,
        residentName: widget.residentName,
        token: widget.authToken,
      );
      if (mounted) {
        setState(() {
          _history = synced;
          _isSyncing = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isSyncing = false);
      }
    }
  }

  String _formatDateLabel(String dateKey) {
    final parsed = DateTime.tryParse(dateKey);
    if (parsed == null) return dateKey;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final dayOnly = DateTime(parsed.year, parsed.month, parsed.day);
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
    final formatted = '${parsed.day} ${months[parsed.month - 1]} ${parsed.year}';
    if (dayOnly == today) {
      return widget.isSinhala ? 'අද • $formatted' : 'Today • $formatted';
    }
    if (dayOnly == yesterday) {
      return widget.isSinhala ? 'ඊයේ • $formatted' : 'Yesterday • $formatted';
    }
    return formatted;
  }

  @override
  Widget build(BuildContext context) {
    final bool isSi = widget.isSinhala;
    final todayFormatted = _formatDateLabel(
      ElderActivityTelemetryService.dateKeyFor(DateTime.now()),
    );

    final int totalActivities = _history.fold<int>(
      0,
      (sum, d) => sum + d.totalPeriodActivitiesCount,
    );
    final double? latestScore = _history.isNotEmpty
        ? ElderActivityTelemetryService.computeAutoSocialScore(_history.first)
        : null;

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      LucideIcons.calendarCheck2,
                      color: AppColors.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSi
                              ? 'වැඩිහිටි දෛනික ක්‍රියාකාරකම් වාර්තාව'
                              : 'Elder Activities Up To Today',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isSi
                              ? 'අද දක්වා ($todayFormatted) ස්වයංක්‍රීයව සටහන් වූ ක්‍රියාකාරකම්'
                              : 'Auto-tracked Morning, Afternoon & Night activities up to $todayFormatted',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, color: AppColors.muted),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Resident & Caregiver strip
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSecondary,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.userCheck,
                      size: 16,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Resident: ${widget.residentName} (Room ${widget.roomNumber})',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.navy,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Staff: ${widget.caregiverName}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF166534),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Compact Summary Row
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildSummaryPill(
                    icon: LucideIcons.calendarDays,
                    label: isSi
                        ? 'සක්‍රීය දින: ${_history.length}'
                        : 'Active Days: ${_history.length}',
                    color: AppColors.primary,
                    bgColor: AppColors.primarySoft,
                  ),
                  _buildSummaryPill(
                    icon: LucideIcons.checkCircle2,
                    label: isSi
                        ? 'මුළු ක්‍රියාකාරකම්: $totalActivities'
                        : 'Total Activities: $totalActivities',
                    color: const Color(0xFF047857),
                    bgColor: const Color(0xFFDCFCE7),
                  ),
                  if (latestScore != null)
                    _buildSummaryPill(
                      icon: LucideIcons.sparkles,
                      label: isSi
                          ? 'නවතම ලකුණු: ${latestScore.toStringAsFixed(1)}%'
                          : 'Latest Auto Score: ${latestScore.toStringAsFixed(1)}%',
                      color: const Color(0xFF1D4ED8),
                      bgColor: const Color(0xFFDBEAFE),
                    ),
                ],
              ),
              if (_isSyncing) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(
                  minHeight: 2.5,
                  color: AppColors.primary,
                  backgroundColor: AppColors.primarySoft,
                ),
              ],
              const SizedBox(height: 12),

              // Chronological Day-by-Day Activity History
              Flexible(
                child: _history.isEmpty && !_isSyncing
                    ? _buildEmptyState(isSi)
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: _history.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: 12),
                        itemBuilder: (context, index) =>
                            _buildDayCard(_history[index], isSi),
                      ),
              ),
              const SizedBox(height: 16),

              // Footer
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isSyncing ? null : _syncFromBackend,
                    icon: const Icon(LucideIcons.refreshCw, size: 15),
                    label: Text(isSi ? 'නැවුම් කරන්න' : 'Refresh'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.lilac),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(isSi ? 'වසන්න' : 'Close'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryPill({
    required IconData icon,
    required String label,
    required Color color,
    required Color bgColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(bool isSi) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
      decoration: BoxDecoration(
        color: AppColors.surfaceSecondary,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            LucideIcons.calendarClock,
            size: 36,
            color: AppColors.muted,
          ),
          const SizedBox(height: 10),
          Text(
            isSi
                ? 'මෙතෙක් සටහන් වූ වැඩිහිටි ක්‍රියාකාරකම් නොමැත'
                : 'No Elder activities recorded up to today yet',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isSi
                ? 'වැඩිහිටියා උදේ, දහවල් හෝ රාත්‍රී ක්‍රියාකාරකම් සිදු කළ විට මෙහි ස්වයංක්‍රීයව දිස්වේ.'
                : 'Activities completed by the Elder across Morning, Afternoon, or Night will appear here automatically.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildDayCard(ElderDailyActivityReport report, bool isSi) {
    final autoScore = ElderActivityTelemetryService.computeAutoSocialScore(report);
    final autoPeer = ElderActivityTelemetryService.computeAutoPeerLabel(report);
    final morning = report.activitiesForPeriod('morning');
    final afternoon = report.activitiesForPeriod('afternoon');
    final night = report.activitiesForPeriod('night');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF8FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE9D5FF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.calendar,
                size: 15,
                color: AppColors.primary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  _formatDateLabel(report.dateKey),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
              ),
              if (autoScore != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${autoScore.toStringAsFixed(1)}%${autoPeer != null ? ' • $autoPeer' : ''}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF166534),
                    ),
                  ),
                ),
            ],
          ),
          if (report.callsCount > 0 || report.mealCompany != null) ...[
            const SizedBox(height: 6),
            Text(
              [
                if (report.callsCount > 0)
                  isSi
                      ? 'ඇමතුම්: ${report.callsCount}'
                      : 'Calls: ${report.callsCount}',
                if (report.mealCompany != null)
                  isSi
                      ? 'ආහාර: ${report.mealCompany == 'friends' ? 'මිතුරන් සමඟ' : 'තනිව'}'
                      : 'Meals: ${report.mealCompany == 'friends' ? 'With Friends' : 'Alone'}',
              ].join(' • '),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Color(0xFF475569),
              ),
            ),
          ],
          const SizedBox(height: 10),
          _buildPeriodRow(
            emoji: '🌅',
            label: isSi ? 'උදේ' : 'Morning',
            items: morning,
            isSi: isSi,
          ),
          const SizedBox(height: 6),
          _buildPeriodRow(
            emoji: '☀️',
            label: isSi ? 'දහවල්' : 'Afternoon',
            items: afternoon,
            isSi: isSi,
          ),
          const SizedBox(height: 6),
          _buildPeriodRow(
            emoji: '🌙',
            label: isSi ? 'රාත්‍රී' : 'Night',
            items: night,
            isSi: isSi,
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodRow({
    required String emoji,
    required String label,
    required List<ElderPeriodActivityRecord> items,
    required bool isSi,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 82,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: items.isNotEmpty
                ? const Color(0xFFDCFCE7)
                : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '$emoji $label',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color:
                  items.isNotEmpty ? const Color(0xFF166534) : AppColors.muted,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    isSi ? 'තවම සටහන් නැත' : 'None recorded',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                )
              : Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: items.map((entry) {
                    final durText = entry.durationSeconds > 0
                        ? ' (${ElderActivityTelemetryService.formatDurationCompact(entry.durationSeconds)})'
                        : '';
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: entry.completed
                            ? const Color(0xFFECFDF5)
                            : const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: entry.completed
                              ? const Color(0xFFA7F3D0)
                              : const Color(0xFFFDE68A),
                        ),
                      ),
                      child: Text(
                        '${entry.emoji} ${entry.label(isSinhala: isSi)}$durText',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: entry.completed
                              ? const Color(0xFF065F46)
                              : const Color(0xFF92400E),
                        ),
                      ),
                    );
                  }).toList(),
                ),
        ),
      ],
    );
  }
}
