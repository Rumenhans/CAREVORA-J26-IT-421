import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/theme/app_colors.dart';
import '../../application/emotional_assessment_service.dart';

/// Unified Governance Modal for:
/// 1. Persistent Opt-In Consent Management (ALL, QUESTIONNAIRE, FACIAL, VOCAL, SOCIAL_AUDIT, RESEARCH_EXPORT)
/// 2. External Clinical Validation Reference Entry (UCLA-3 Loneliness Scale [3-9] & GDS-15 [0-15])
/// 3. De-identified Longitudinal Research Dataset Export (carevora_real_longitudinal_v1)
class ConsentClinicalGovernanceDialog extends StatefulWidget {
  final int residentId;
  final String residentName;
  final String? token;
  final bool isSinhala;
  final int initialTabIndex;
  final VoidCallback? onConsentChanged;

  const ConsentClinicalGovernanceDialog({
    super.key,
    required this.residentId,
    required this.residentName,
    this.token,
    this.isSinhala = false,
    this.initialTabIndex = 0,
    this.onConsentChanged,
  });

  @override
  State<ConsentClinicalGovernanceDialog> createState() =>
      _ConsentClinicalGovernanceDialogState();
}

class _ConsentClinicalGovernanceDialogState
    extends State<ConsentClinicalGovernanceDialog>
    with SingleTickerProviderStateMixin {
  static const List<String> _scopes = [
    'ALL',
    'QUESTIONNAIRE',
    'FACIAL',
    'VOCAL',
    'SOCIAL_AUDIT',
    'RESEARCH_EXPORT',
  ];

  late final TabController _tabController;
  bool _loadingConsents = true;
  bool _loadingReferences = true;
  bool _submittingConsent = false;
  bool _submittingRef = false;
  bool _exportingData = false;

  final Map<String, Map<String, dynamic>> _scopeStatus = {};
  List<Map<String, dynamic>> _consentHistory = [];
  List<Map<String, dynamic>> _clinicalReferences = [];

  // Consent grant inputs
  String _selectedScope = 'ALL';
  String _authorizedBy = 'RESIDENT';
  final TextEditingController _guardianCtrl = TextEditingController();
  final TextEditingController _ercCtrl =
      TextEditingController(text: 'ERC-SLIIT-J26-IT421');

  // UCLA-3 / GDS-15 clinician reference inputs
  int? _ucla3Score = 5;
  int? _gds15Score = 4;
  bool _includeUcla3 = true;
  bool _includeGds15 = true;
  final TextEditingController _clinicalNotesCtrl = TextEditingController();
  String? _statusBanner;
  bool _bannerIsError = false;
  Map<String, dynamic>? _exportPreview;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    _loadConsents();
    _loadClinicalReferences();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _guardianCtrl.dispose();
    _ercCtrl.dispose();
    _clinicalNotesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadConsents() async {
    setState(() => _loadingConsents = true);
    final futures = _scopes.map((s) => EmotionalAssessmentService.fetchConsentStatus(
          residentId: widget.residentId,
          scope: s,
          token: widget.token,
        ));
    final statuses = await Future.wait(futures);
    final history = await EmotionalAssessmentService.fetchConsentHistory(
      residentId: widget.residentId,
      token: widget.token,
    );
    if (!mounted) return;
    setState(() {
      for (int i = 0; i < _scopes.length; i++) {
        _scopeStatus[_scopes[i]] = statuses[i];
      }
      _consentHistory = history;
      _loadingConsents = false;
    });
  }

  Future<void> _loadClinicalReferences() async {
    setState(() => _loadingReferences = true);
    final refs = await EmotionalAssessmentService.fetchClinicianReferences(
      residentId: widget.residentId,
      token: widget.token,
    );
    if (!mounted) return;
    setState(() {
      _clinicalReferences = refs;
      _loadingReferences = false;
    });
  }

  Future<void> _grantConsent() async {
    if (_authorizedBy != 'RESIDENT' && _guardianCtrl.text.trim().isEmpty) {
      setState(() {
        _statusBanner = widget.isSinhala
            ? 'භාරකරුගේ නම ඇතුළත් කරන්න.'
            : 'Please enter the guardian or representative full name.';
        _bannerIsError = true;
      });
      return;
    }
    setState(() {
      _submittingConsent = true;
      _statusBanner = null;
    });
    final ok = await EmotionalAssessmentService.recordResidentConsent(
      residentId: widget.residentId,
      consentVersion: 'v1.0',
      modalityScope: _selectedScope,
      authorizedBy: _authorizedBy,
      guardianName: _authorizedBy != 'RESIDENT' ? _guardianCtrl.text.trim() : null,
      ercProtocolId: _ercCtrl.text.trim().isNotEmpty ? _ercCtrl.text.trim() : null,
      token: widget.token,
    );
    if (!mounted) return;
    setState(() {
      _submittingConsent = false;
      _bannerIsError = !ok;
      _statusBanner = ok
          ? 'Opt-in consent granted for scope $_selectedScope (v1.0).'
          : 'Failed to record consent. Please verify authorization.';
    });
    if (ok) {
      await _loadConsents();
      widget.onConsentChanged?.call();
    }
  }

  Future<void> _withdrawConsent(int consentId, String scope) async {
    setState(() {
      _submittingConsent = true;
      _statusBanner = null;
    });
    final ok = await EmotionalAssessmentService.withdrawResidentConsent(
      residentId: widget.residentId,
      consentId: consentId,
      reason: 'Withdrawn via Governance Center for scope $scope',
      token: widget.token,
    );
    if (!mounted) return;
    setState(() {
      _submittingConsent = false;
      _bannerIsError = !ok;
      _statusBanner = ok
          ? 'Consent withdrawn for $scope. Local cached assessment summaries purged.'
          : 'Failed to withdraw consent.';
    });
    if (ok) {
      await _loadConsents();
      widget.onConsentChanged?.call();
    }
  }

  Future<void> _saveClinicalReference() async {
    if (!_includeUcla3 && !_includeGds15) {
      setState(() {
        _statusBanner = 'Select at least UCLA-3 or GDS-15 to record.';
        _bannerIsError = true;
      });
      return;
    }
    setState(() {
      _submittingRef = true;
      _statusBanner = null;
    });
    try {
      await EmotionalAssessmentService.recordClinicianReference(
        residentId: widget.residentId,
        ucla3Score: _includeUcla3 ? _ucla3Score : null,
        gds15Score: _includeGds15 ? _gds15Score : null,
        clinicalNotes: _clinicalNotesCtrl.text.trim(),
        token: widget.token,
      );
      _clinicalNotesCtrl.clear();
      if (!mounted) return;
      setState(() {
        _submittingRef = false;
        _bannerIsError = false;
        _statusBanner = 'External clinical reference score (UCLA-3 / GDS-15) recorded.';
      });
      await _loadClinicalReferences();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submittingRef = false;
        _bannerIsError = true;
        _statusBanner = e.toString();
      });
    }
  }

  Future<void> _runResearchExport() async {
    setState(() {
      _exportingData = true;
      _statusBanner = null;
    });
    try {
      final data = await EmotionalAssessmentService.exportDeidentifiedResearchDataset(
        residentId: widget.residentId,
        token: widget.token,
      );
      if (!mounted) return;
      setState(() {
        _exportingData = false;
        _exportPreview = data;
        _bannerIsError = false;
        _statusBanner =
            'Exported ${data['rowCount'] ?? 0} de-identified row(s) (${data['schemaVersion']}). Direct PII stripped.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _exportingData = false;
        _exportPreview = null;
        _bannerIsError = true;
        _statusBanner = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(LucideIcons.shieldCheck, color: AppColors.primary, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.isSinhala
                              ? 'අනුමැති පාලනය සහ සායනික වලංගුකරණය'
                              : 'Consent Governance & Clinical Validation',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.navy),
                        ),
                        Text(
                          'Resident: ${widget.residentName} (ID: ${widget.residentId})',
                          style: const TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TabBar(
                controller: _tabController,
                labelColor: AppColors.primary,
                unselectedLabelColor: AppColors.muted,
                indicatorColor: AppColors.primary,
                tabs: const [
                  Tab(text: 'Opt-In Consents'),
                  Tab(text: 'UCLA-3 / GDS-15'),
                  Tab(text: 'Research Export'),
                ],
              ),
              if (_statusBanner != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _bannerIsError ? const Color(0xFFFEF2F2) : const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _bannerIsError ? const Color(0xFFFCA5A5) : const Color(0xFF86EFAC),
                    ),
                  ),
                  child: Text(
                    _statusBanner!,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _bannerIsError ? const Color(0xFF991B1B) : const Color(0xFF166534),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildConsentsTab(),
                    _buildClinicalReferenceTab(),
                    _buildResearchExportTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConsentsTab() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loadingConsents)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _scopes.map((scope) {
                final st = _scopeStatus[scope] ?? {};
                final active = st['active'] == true;
                final stateStr = st['state']?.toString() ?? 'MISSING';
                final consentId = (st['consentId'] as num?)?.toInt();
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: active ? const Color(0xFFF0FDF4) : const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: active ? const Color(0xFF86EFAC) : const Color(0xFFFCD34D),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        active ? LucideIcons.checkCircle2 : LucideIcons.alertCircle,
                        size: 14,
                        color: active ? const Color(0xFF166534) : const Color(0xFFB45309),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '$scope: $stateStr',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.navy),
                      ),
                      if (active && consentId != null) ...[
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: _submittingConsent ? null : () => _withdrawConsent(consentId, scope),
                          child: const Text(
                            'Revoke',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.riskHigh,
                              fontWeight: FontWeight.bold,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }).toList(),
            ),
          const Divider(height: 24),
          const Text(
            'Grant Versioned Opt-In Consent (v1.0)',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.navy),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _selectedScope,
                  decoration: InputDecoration(
                    labelText: 'Modality Scope',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    isDense: true,
                  ),
                  items: _scopes
                      .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedScope = v);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _authorizedBy,
                  decoration: InputDecoration(
                    labelText: 'Authorized By',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'RESIDENT', child: Text('Resident')),
                    DropdownMenuItem(value: 'LEGAL_GUARDIAN', child: Text('Legal Guardian')),
                    DropdownMenuItem(value: 'POWER_OF_ATTORNEY', child: Text('Power of Attorney')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _authorizedBy = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (_authorizedBy != 'RESIDENT') ...[
                Expanded(
                  child: TextField(
                    controller: _guardianCtrl,
                    decoration: InputDecoration(
                      labelText: 'Guardian / POA Full Name',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: TextField(
                  controller: _ercCtrl,
                  decoration: InputDecoration(
                    labelText: 'ERC / IRB Protocol ID (Optional)',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton.icon(
              onPressed: _submittingConsent ? null : _grantConsent,
              icon: const Icon(LucideIcons.check, size: 15),
              label: Text(_submittingConsent ? 'Saving...' : 'Grant Versioned Consent'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
            ),
          ),
          if (_consentHistory.isNotEmpty) ...[
            const Divider(height: 24),
            const Text(
              'Immutable Consent Audit Trail',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.navy),
            ),
            const SizedBox(height: 8),
            ..._consentHistory.take(5).map((h) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    h['status'] == 'GRANTED' ? LucideIcons.fileCheck2 : LucideIcons.fileX2,
                    size: 16,
                    color: h['status'] == 'GRANTED' ? AppColors.riskLow : AppColors.riskHigh,
                  ),
                  title: Text(
                    '${h['modalityScope']} • ${h['status']} (${h['consentVersion']})',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'By ${h['authorizedBy']} • ${h['grantedAtUtc'] ?? ''}',
                    style: const TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                )),
          ],
        ],
      ),
    );
  }

  Widget _buildClinicalReferenceTab() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              'Non-Circular Validation Ground Truth: Record standardized clinician UCLA-3 (3–9) and GDS-15 (0–15) scores alongside CAREVORA assessments for empirical IEEE/clinical validation.',
              style: TextStyle(fontSize: 11.5, color: AppColors.navy),
            ),
          ),
          const SizedBox(height: 12),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('Include UCLA-3 Loneliness Score: ${_ucla3Score ?? 3} / 9'),
            subtitle: const Text('3 = Low loneliness, 6–9 = Elevated loneliness', style: TextStyle(fontSize: 11)),
            value: _includeUcla3,
            onChanged: (v) => setState(() => _includeUcla3 = v ?? false),
          ),
          if (_includeUcla3)
            Slider(
              value: (_ucla3Score ?? 5).toDouble(),
              min: 3,
              max: 9,
              divisions: 6,
              label: '${_ucla3Score ?? 5}',
              onChanged: (v) => setState(() => _ucla3Score = v.round()),
            ),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('Include GDS-15 Depression Screen: ${_gds15Score ?? 0} / 15'),
            subtitle: const Text('0–4 Normal, 5–8 Mild, 9–11 Moderate, 12–15 Severe', style: TextStyle(fontSize: 11)),
            value: _includeGds15,
            onChanged: (v) => setState(() => _includeGds15 = v ?? false),
          ),
          if (_includeGds15)
            Slider(
              value: (_gds15Score ?? 4).toDouble(),
              min: 0,
              max: 15,
              divisions: 15,
              label: '${_gds15Score ?? 4}',
              onChanged: (v) => setState(() => _gds15Score = v.round()),
            ),
          const SizedBox(height: 8),
          TextField(
            controller: _clinicalNotesCtrl,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: 'Clinician Observation Notes (excluded from de-identified export)',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: ElevatedButton.icon(
              onPressed: _submittingRef ? null : _saveClinicalReference,
              icon: const Icon(LucideIcons.clipboardCheck, size: 15),
              label: Text(_submittingRef ? 'Recording...' : 'Save Reference Score'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
            ),
          ),
          const Divider(height: 22),
          const Text(
            'Recorded Clinical Reference Scales',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.navy),
          ),
          const SizedBox(height: 6),
          if (_loadingReferences)
            const Center(child: CircularProgressIndicator())
          else if (_clinicalReferences.isEmpty)
            const Text('No clinician reference scales recorded yet.', style: TextStyle(fontSize: 12, color: AppColors.muted))
          else
            ..._clinicalReferences.take(6).map((r) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(LucideIcons.stethoscope, size: 16, color: AppColors.primary),
                  title: Text(
                    r['clinicalSeverityLabel']?.toString() ?? r['scaleType']?.toString() ?? 'Recorded',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'By ${r['recordedByName'] ?? 'Clinician'} (${r['recordedByRole'] ?? ''}) • ${r['assessedAtUtc'] ?? ''}',
                    style: const TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                )),
        ],
      ),
    );
  }

  Widget _buildResearchExportTab() {
    final csv = _exportPreview?['csv']?.toString() ?? '';
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: const Text(
              'Generates a pseudonymized research dataset matching schema `carevora_real_longitudinal_v1`. Requires active `RESEARCH_EXPORT` consent. Strips direct PII (name, DOB, room number, emergency contact, caregiver notes).',
              style: TextStyle(fontSize: 11.5, color: AppColors.body),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              ElevatedButton.icon(
                onPressed: _exportingData ? null : _runResearchExport,
                icon: const Icon(LucideIcons.database, size: 15),
                label: Text(_exportingData ? 'Exporting...' : 'Generate De-Identified Export'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
              ),
              if (csv.isNotEmpty) ...[
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: csv));
                    setState(() {
                      _bannerIsError = false;
                      _statusBanner = 'De-identified CSV copied to clipboard.';
                    });
                  },
                  icon: const Icon(LucideIcons.copy, size: 14),
                  label: const Text('Copy CSV'),
                ),
              ],
            ],
          ),
          if (_exportPreview != null) ...[
            const SizedBox(height: 12),
            Text(
              'Subject Pseudonym: ${_exportPreview!['researchSubjectId']} • Rows: ${_exportPreview!['rowCount']}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.navy),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                csv.isNotEmpty ? csv : 'No assessments recorded yet for this resident.',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: Color(0xFFE2E8F0)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
