import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/localization/app_language.dart';
import '../../../core/localization/sinhala_name_transliterator.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../assessment/application/cognitive_assessment_service.dart';
import '../../auth/application/auth_controller.dart';
import '../application/metabolic_risk_service.dart';

/// Metabolic Health: run a non-diagnostic risk screening for diabetes, cardiovascular disease
/// and fatty liver, and review a resident's screening history.
class MetabolicHealthPage extends ConsumerStatefulWidget {
  final int? initialResidentId;

  /// Open with an empty form for a new screening instead of showing the latest result.
  final bool startNew;

  /// Open with the screening history section expanded.
  final bool showHistory;

  const MetabolicHealthPage({super.key, this.initialResidentId, this.startNew = false, this.showHistory = false});

  @override
  ConsumerState<MetabolicHealthPage> createState() => _MetabolicHealthPageState();
}

class _NumField {
  final String key;
  final String label;
  final String unit;

  const _NumField(this.key, this.label, this.unit);
}

const _bodyFields = [
  _NumField('age', 'Age', 'years'),
  _NumField('heightCm', 'Height', 'cm'),
  _NumField('waistCm', 'Waist', 'cm'),
  _NumField('weightKg', 'Weight', 'kg'),
];
const _vitalFields = [
  _NumField('systolicBp', 'Systolic BP', 'mmHg'),
  _NumField('diastolicBp', 'Diastolic BP', 'mmHg'),
  _NumField('restingHr', 'Resting heart rate', 'bpm'),
];
const _lifestyleFields = [
  _NumField('drinksPerWeek', 'Alcoholic drinks', 'per week'),
  _NumField('vigorousMinWeek', 'Vigorous activity', 'min / week'),
  _NumField('moderateMinWeek', 'Moderate activity incl. walking', 'min / week'),
  _NumField('sedentaryHours', 'Time sitting', 'hours / day'),
];
const _clinicFields = [
  _NumField('fastingGlucose', 'Fasting glucose', 'mg/dL'),
  _NumField('hba1c', 'HbA1c', '%'),
  _NumField('hdl', 'HDL cholesterol', 'mg/dL'),
  _NumField('ldl', 'LDL cholesterol', 'mg/dL'),
  _NumField('triglycerides', 'Triglycerides', 'mg/dL'),
];
const _extendedFields = [
  _NumField('alt', 'ALT', 'U/L'),
  _NumField('ast', 'AST', 'U/L'),
  _NumField('ggt', 'GGT', 'U/L'),
  _NumField('creatinine', 'Creatinine', 'mg/dL'),
];

const _historyFlags = {
  'toldHypertension': 'High blood pressure diagnosis',
  'toldHighCholesterol': 'High cholesterol diagnosis',
  'toldDiabetes': 'Diabetes diagnosis',
};
const _medicationFlags = {
  'onBpMeds': 'Blood pressure medication',
  'onCholesterolMeds': 'Cholesterol medication',
  'onDiabetesMeds': 'Diabetes medication',
};

const _outcomeNames = {
  'diabetes': 'Diabetes',
  'cvd': 'Heart disease & stroke',
  'fatty_liver': 'Fatty liver',
};
const _outcomeIcons = {
  'diabetes': LucideIcons.activity,
  'cvd': LucideIcons.heartPulse,
  'fatty_liver': LucideIcons.leaf,
};

/// Friendly names for the AI service's snake_case input names.
const _inputNames = {
  'age': 'age', 'sex': 'sex', 'height_cm': 'height', 'waist_cm': 'waist', 'weight_kg': 'weight',
  'systolic_bp': 'systolic BP', 'diastolic_bp': 'diastolic BP', 'resting_hr': 'resting heart rate',
  'smoking_status': 'smoking status', 'drinks_per_week': 'alcohol per week',
  'vigorous_min_week': 'vigorous activity', 'moderate_min_week': 'moderate activity',
  'sedentary_hours': 'time sitting', 'on_bp_meds': 'BP medication',
  'on_cholesterol_meds': 'cholesterol medication', 'on_diabetes_meds': 'diabetes medication',
  'told_hypertension': 'high BP diagnosis', 'told_high_cholesterol': 'high cholesterol diagnosis',
  'told_diabetes': 'diabetes diagnosis', 'fasting_glucose': 'fasting glucose', 'hba1c': 'HbA1c',
  'hdl': 'HDL', 'ldl': 'LDL', 'triglycerides': 'triglycerides', 'alt': 'ALT', 'ast': 'AST',
  'ggt': 'GGT', 'creatinine': 'creatinine', 'steps_per_day': 'steps per day', 'sleep_hours': 'sleep hours',
};

String _friendly(String key) => _inputNames[key] ?? key.replaceAll('_', ' ');


class _MetabolicHealthPageState extends ConsumerState<MetabolicHealthPage> {
  final Map<String, TextEditingController> _num = {
    for (final f in [..._bodyFields, ..._vitalFields, ..._lifestyleFields, ..._clinicFields, ..._extendedFields])
      f.key: TextEditingController(),
  };
  final Map<String, bool> _flags = {
    for (final k in [..._historyFlags.keys, ..._medicationFlags.keys]) k: false,
  };
  String? _sex;
  String? _smoking;
  // Bumped whenever the app (not the user) refills or clears the form, so the lab sections
  // re-open when prefilled values arrive but stay put while the user types.
  int _formVersion = 0;

  List<CognitiveResidentProfile> _residents = [];
  int? _residentId;
  MetabolicAssessmentRecord? _shown;
  int _totalScreenings = 0;
  // Trend points per screening id (screenings up to and including it); they never change.
  final Map<int, List<MetabolicTrendPoint>> _trends = {};

  static const _historyPageSize = 5;
  late bool _showHistory = widget.showHistory;
  MetabolicHistoryPage? _historyPage;
  DateTimeRange? _historyRange;
  bool _loadingHistoryPage = false;
  String? _historyError;
  final ScrollController _scroll = ScrollController();
  final GlobalKey _historyKey = GlobalKey();

  bool _loadingResidents = true;
  bool _residentsRequested = false;
  ProviderSubscription<AuthNotifier>? _authSub;
  bool _loadingHistory = false;
  bool _submitting = false;
  String? _error;

  // Medical report chosen for auto-fill (see [_scanReport]).
  PlatformFile? _reportFile;
  int? _reportBytes;
  bool _scanningReport = false;
  MetabolicReportExtraction? _reportResult;
  String? _reportError;
  // Report warnings found by comparing it with the form (e.g. a different sex or age).
  List<String> _reportChecks = const [];
  // Fields last filled from the report; marked "From report" until the user edits them.
  final Set<String> _reportFilled = {};
  int _reportApplied = 0; // values the last scan put into the form

  // Facility-wide metabolic analytics snapshot (for the Analytics Dashboard section).
  final Map<int, MetabolicAssessmentRecord?> _facilityLatest = {};
  final Map<int, double?> _facilityHealthScores = {};
  bool _loadingDashboard = false;
  DateTime? _dashboardUpdatedAt;

  static const Color _metaTeal = Color(0xFF0D9488);
  static const Color _metaGood = Color(0xFF10B981);
  static const Color _metaWatch = Color(0xFFF59E0B);
  static const Color _metaHigh = Color(0xFFEF4444);
  static const Color _metaIndigo = Color(0xFF4F46E5);
  static const Color _metaViolet = Color(0xFF7C3AED);

  String? get _token => ref.read(authProvider).state.token;
  bool get _isElder => ref.read(authProvider).state.role == UserRole.elder;

  @override
  void initState() {
    super.initState();
    // After a page reload the auth token is restored asynchronously; wait for it before
    // loading residents, otherwise the request goes out unauthenticated.
    if (_token != null) {
      _startLoading();
    } else {
      _authSub = ref.listenManual(authProvider, (_, next) {
        if (next.state.token != null) _startLoading();
      });
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) _startLoading();
      });
    }
  }

  void _startLoading() {
    if (_residentsRequested) return;
    _residentsRequested = true;
    _authSub?.close();
    _loadResidents();
  }

  @override
  void dispose() {
    _authSub?.close();
    _scroll.dispose();
    for (final c in _num.values) {
      c.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------------ data

  Future<void> _loadResidents() async {
    final auth = ref.read(authProvider).state;
    final residents = await CognitiveAssessmentService.fetchResidents(token: auth.token);
    if (!mounted) return;
    int? selected = widget.initialResidentId ?? (_isElder ? auth.residentId : null);
    if (selected == null || !residents.any((r) => r.id == selected)) {
      selected = residents.isNotEmpty ? residents.first.id : null;
    }
    setState(() {
      _residents = residents;
      _loadingResidents = false;
      if (residents.isEmpty) {
        _error = 'No residents are available for your account.';
      }
    });
    _loadFacilityDashboard();
    if (selected != null) {
      await _selectResident(selected, startNew: widget.startNew);
    }
  }

  static double? _scoreForRecord(MetabolicAssessmentRecord? rec) {
    if (rec == null) return null;
    final probs = rec.outcomes
        .where((o) => o.isOk && o.probability != null)
        .map((o) => o.probability!.clamp(0.0, 1.0))
        .toList();
    if (probs.isEmpty) return null;
    final avgRisk = probs.reduce((a, b) => a + b) / probs.length;
    return ((1.0 - avgRisk) * 100.0).clamp(0.0, 100.0);
  }

  static double? _sevenDayOrLatestScore(List<MetabolicAssessmentRecord> items) {
    if (items.isEmpty) return null;
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    final recentScores = <double>[];
    for (final rec in items) {
      final ts = rec.createdAt?.toLocal();
      final s = _scoreForRecord(rec);
      if (ts != null && s != null && !ts.isBefore(cutoff)) {
        recentScores.add(s);
      }
    }
    if (recentScores.isNotEmpty) {
      return recentScores.reduce((a, b) => a + b) / recentScores.length;
    }
    return _scoreForRecord(items.first);
  }

  static String? _worstTierForRecord(MetabolicAssessmentRecord? rec) {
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

  Future<void> _loadFacilityDashboard() async {
    if (_residents.isEmpty) return;
    if (mounted) setState(() => _loadingDashboard = true);
    final token = _token;
    final results = await Future.wait(
      _residents.map((r) async {
        try {
          final page = await MetabolicRiskService.fetchHistoryPage(
            residentId: r.id,
            page: 0,
            size: 20,
            token: token,
          );
          final latest = page.items.isNotEmpty ? page.items.first : null;
          final score = _sevenDayOrLatestScore(page.items);
          return (id: r.id, latest: latest, score: score);
        } catch (_) {
          return (id: r.id, latest: null, score: null);
        }
      }),
    );
    if (!mounted) return;
    setState(() {
      for (final item in results) {
        _facilityLatest[item.id] = item.latest;
        _facilityHealthScores[item.id] = item.score;
      }
      _loadingDashboard = false;
      _dashboardUpdatedAt = DateTime.now();
    });
  }

  Future<void> _selectResident(int id, {bool startNew = false}) async {
    setState(() {
      _residentId = id;
      _loadingHistory = true;
      _shown = null;
      _totalScreenings = 0;
      _historyPage = null;
      _historyRange = null;
      _historyError = null;
      _error = null;
      _resetReport();
    });
    _clearForm();
    final profile = _residents.where((r) => r.id == id).firstOrNull;
    if (profile?.age != null) {
      _num['age']!.text = profile!.age.toString();
    }
    final g = profile?.gender?.toLowerCase();
    if (g == 'male' || g == 'female') _sex = g;

    try {
      // The newest screening and the total count come from the first one-item page.
      final first = await MetabolicRiskService.fetchHistoryPage(residentId: id, size: 1, token: _token);
      if (!mounted || _residentId != id) return;
      final latest = first.items.isNotEmpty ? first.items.first : null;
      setState(() {
        _totalScreenings = first.totalItems;
        _shown = latest != null && !startNew ? latest : null;
      });
      if (_shown != null) _loadTrend(_shown!);
      if (_showHistory) _loadHistoryPage(0);
      if (latest != null) {
        final last = latest.inputs;
        // A new screening keeps only attributes that do not change between visits.
        _fillForm(startNew ? {for (final k in const ['sex', 'heightCm']) if (last[k] != null) k: last[k]} : last);
      }
    } on MetabolicApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  Future<void> _loadHistoryPage(int page) async {
    final id = _residentId;
    if (id == null) return;
    setState(() {
      _loadingHistoryPage = true;
      _historyError = null;
    });
    try {
      final range = _historyRange;
      final result = await MetabolicRiskService.fetchHistoryPage(
          residentId: id, page: page, size: _historyPageSize, from: range?.start, to: range?.end, token: _token);
      if (!mounted || _residentId != id || range != _historyRange) return;
      setState(() {
        _historyPage = result;
        if (range == null) _totalScreenings = result.totalItems;
      });
    } on MetabolicApiException catch (e) {
      if (mounted) setState(() => _historyError = e.message);
    } finally {
      if (mounted) setState(() => _loadingHistoryPage = false);
    }
  }

  Future<void> _pickHistoryRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _historyRange,
      helpText: 'Show screenings between',
      saveText: 'Apply',
      // Show as a centred dialog rather than a full-screen page on wide screens.
      builder: (context, child) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 620),
          child: ClipRRect(borderRadius: BorderRadius.circular(16), child: child),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _historyRange = picked);
    _loadHistoryPage(0);
  }

  void _clearHistoryRange() {
    setState(() => _historyRange = null);
    _loadHistoryPage(0);
  }

  void _toggleHistory() {
    setState(() => _showHistory = !_showHistory);
    if (_showHistory) {
      if (_historyPage == null) _loadHistoryPage(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _historyKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
        }
      });
    }
  }

  /// Show a past screening in the results panel (and its inputs in the form).
  void _viewRecord(MetabolicAssessmentRecord rec) {
    setState(() => _shown = rec);
    _loadTrend(rec);
    _fillForm(rec.inputs);
    _scroll.animateTo(0, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
  }

  Future<void> _loadTrend(MetabolicAssessmentRecord rec) async {
    if (_trends.containsKey(rec.id)) return;
    try {
      final points = await MetabolicRiskService.fetchTrend(
          residentId: rec.residentId, assessmentId: rec.id, token: _token);
      if (mounted) setState(() => _trends[rec.id] = points);
    } on MetabolicApiException {
      // The trend is supplementary; the result card still shows without it.
    }
  }

  void _clearForm() {
    for (final c in _num.values) {
      c.clear();
    }
    for (final k in _flags.keys) {
      _flags[k] = false;
    }
    _sex = null;
    _smoking = null;
    _reportFilled.clear();
    _formVersion++;
  }

  /// Pre-fill the form with the inputs of a previous screening.
  void _fillForm(Map<String, dynamic> inputs) {
    setState(() {
      inputs.forEach((key, value) {
        if (_num.containsKey(key) && value is num) {
          _num[key]!.text = value % 1 == 0 ? value.toInt().toString() : value.toString();
        } else if (_flags.containsKey(key) && value is bool) {
          _flags[key] = value;
        }
      });
      if (inputs['sex'] is String) _sex = inputs['sex'] as String;
      if (inputs['smokingStatus'] is String) _smoking = inputs['smokingStatus'] as String;
      _formVersion++;
    });
  }

  double? _value(String key) => double.tryParse(_num[key]!.text.trim());

  Future<void> _submit() async {
    final id = _residentId;
    if (id == null) return;
    if (_sex == null) {
      setState(() => _error = 'Please choose the resident\'s sex; the models need it.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final inputs = MetabolicInputs(
      age: _value('age'),
      sex: _sex,
      heightCm: _value('heightCm'),
      weightKg: _value('weightKg'),
      waistCm: _value('waistCm'),
      systolicBp: _value('systolicBp'),
      diastolicBp: _value('diastolicBp'),
      restingHr: _value('restingHr'),
      smokingStatus: _smoking,
      drinksPerWeek: _value('drinksPerWeek'),
      vigorousMinWeek: _value('vigorousMinWeek'),
      moderateMinWeek: _value('moderateMinWeek'),
      sedentaryHours: _value('sedentaryHours'),
      onBpMeds: _flags['onBpMeds'],
      onCholesterolMeds: _flags['onCholesterolMeds'],
      onDiabetesMeds: _flags['onDiabetesMeds'],
      toldHypertension: _flags['toldHypertension'],
      toldHighCholesterol: _flags['toldHighCholesterol'],
      toldDiabetes: _flags['toldDiabetes'],
      fastingGlucose: _value('fastingGlucose'),
      hba1c: _value('hba1c'),
      hdl: _value('hdl'),
      ldl: _value('ldl'),
      triglycerides: _value('triglycerides'),
      alt: _value('alt'),
      ast: _value('ast'),
      ggt: _value('ggt'),
      creatinine: _value('creatinine'),
    );
    try {
      final record = await MetabolicRiskService.submitAssessment(residentId: id, inputs: inputs, token: _token);
      if (!mounted) return;
      setState(() {
        _shown = record;
        _totalScreenings += 1;
        _facilityLatest[id] = record;
        _facilityHealthScores[id] ??= _scoreForRecord(record);
      });
      _loadTrend(record);
      _loadFacilityDashboard();
      if (_showHistory) _loadHistoryPage(0);
    } on MetabolicApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  // ------------------------------------------------------------------ layout

  @override
  Widget build(BuildContext context) {
    final isSi = ref.watch(languageProvider).isSinhala;
    return SingleChildScrollView(
      controller: _scroll,
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeroBanner(isSi),
          const SizedBox(height: 18),
          if (!_loadingResidents && _residents.isNotEmpty) ...[
            _buildMetabolicKpiRow(isSi),
            const SizedBox(height: 22),
            if (!_isElder) ...[
              _buildMetabolicChartsRow(isSi),
              const SizedBox(height: 24),
            ],
          ],
          _buildScreeningSectionHeader(isSi),
          const SizedBox(height: 14),
          _disclaimerBanner(),
          if (_error != null) ...[
            const SizedBox(height: 12),
            _messageBox(_error!, AppColors.riskHigh, AppColors.riskHighBg, LucideIcons.alertCircle),
          ],
          const SizedBox(height: 20),
          if (_loadingResidents)
            const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()))
          else if (_residentId != null)
            LayoutBuilder(builder: (context, constraints) {
              final form = _formCard();
              final results = _resultsPanel();
              if (constraints.maxWidth >= 1100) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: form),
                    const SizedBox(width: 24),
                    Expanded(flex: 6, child: results),
                  ],
                );
              }
              return Column(children: [form, const SizedBox(height: 20), results]);
            }),
          if (!_loadingResidents && _residentId != null) ...[
            const SizedBox(height: 24),
            _historySection(),
          ],
        ],
      ),
    );
  }

  String _residentDisplayName(CognitiveResidentProfile r, bool isSi) {
    final raw = r.name.trim().isEmpty ? 'Resident #${r.id}' : r.name.trim();
    if (!isSi) return raw;
    return SinhalaNameTransliterator.toSinhala(raw);
  }

  String _residentShortName(CognitiveResidentProfile r, bool isSi) {
    final name = _residentDisplayName(r, isSi);
    final first = name.split(RegExp(r'\s+')).first;
    return first.length > 10 ? '${first.substring(0, 9)}…' : first;
  }

  ({int low, int watch, int high, int checked, double? avgHealth}) _outcomeStats(String key) {
    int low = 0, watch = 0, high = 0, checked = 0;
    double probSum = 0;
    int probCount = 0;
    for (final r in _residents) {
      final rec = _facilityLatest[r.id];
      if (rec == null) continue;
      final o = rec.outcomes.where((x) => x.key == key && x.isOk).firstOrNull;
      if (o == null) continue;
      checked++;
      final tier = (o.riskTier ?? '').toLowerCase();
      if (tier == 'high') {
        high++;
      } else if (tier == 'watch' || tier == 'moderate') {
        watch++;
      } else {
        low++;
      }
      if (o.probability != null) {
        probSum += o.probability!.clamp(0.0, 1.0);
        probCount++;
      }
    }
    final avgHealth = probCount == 0
        ? null
        : ((1.0 - (probSum / probCount)) * 100.0).clamp(0.0, 100.0);
    return (low: low, watch: watch, high: high, checked: checked, avgHealth: avgHealth);
  }

  ({int low, int watch, int high, int unscreened}) _facilityRiskSummary() {
    int low = 0, watch = 0, high = 0, unscreened = 0;
    for (final r in _residents) {
      final tier = _worstTierForRecord(_facilityLatest[r.id]);
      if (tier == 'high') {
        high++;
      } else if (tier == 'watch') {
        watch++;
      } else if (tier == 'low') {
        low++;
      } else {
        unscreened++;
      }
    }
    return (low: low, watch: watch, high: high, unscreened: unscreened);
  }

  double? get _facilityAvgMetabolicHealth {
    final vals = _residents
        .map((r) => _facilityHealthScores[r.id])
        .whereType<double>()
        .toList();
    if (vals.isEmpty) return null;
    return vals.reduce((a, b) => a + b) / vals.length;
  }

  Widget _buildHeroBanner(bool isSi) {
    final updated = _dashboardUpdatedAt;
    final updatedLabel = updated == null
        ? '--:--'
        : '${updated.hour.toString().padLeft(2, '0')}:${updated.minute.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [_metaIndigo, _metaViolet, _metaTeal],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: _metaIndigo.withValues(alpha: 0.24),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 780;
          final badgeAndTitle = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.sparkles, size: 13, color: Colors.white),
                        const SizedBox(width: 5),
                        Text(
                          isSi
                              ? 'ශරීර සෞඛ්‍ය පුවරුව • Serene Valley'
                              : 'METABOLIC HEALTH • Serene Valley Senior Living',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: Color(0xFF5EEAD4),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          isSi ? 'යාවත්කාලීන $updatedLabel' : 'Updated $updatedLabel',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
                    ),
                    child: const Icon(LucideIcons.activity, size: 24, color: Colors.white),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSi ? 'ශරීර සෞඛ්‍ය විශ්ලේෂණ පුවරුව' : 'Metabolic Health Dashboard',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          isSi
                              ? 'නේවාසිකයින්ගේ දියවැඩියාව, හෘද රෝග සහ අක්මා සෞඛ්‍ය දත්ත හා පරීක්ෂණ එකම තැනකින් බලන්න.'
                              : 'Overview of Diabetes, Heart Disease & Fatty Liver risk scores and screenings for all residents.',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.88),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          );

          final actions = Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.users, size: 14, color: Colors.white),
                    const SizedBox(width: 6),
                    Text(
                      isSi ? 'නේවාසිකයින් ${_residents.length}' : '${_residents.length} Residents',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Material(
                color: Colors.white.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  onTap: _loadingDashboard ? null : _loadFacilityDashboard,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_loadingDashboard)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        else
                          const Icon(LucideIcons.refreshCw, size: 14, color: Colors.white),
                        const SizedBox(width: 6),
                        Text(
                          isSi ? 'නැවුම් කරන්න' : 'Refresh',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );

          if (isWide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: badgeAndTitle),
                const SizedBox(width: 16),
                actions,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              badgeAndTitle,
              const SizedBox(height: 14),
              actions,
            ],
          );
        },
      ),
    );
  }

  Widget _buildMetabolicKpiRow(bool isSi) {
    final dm = _outcomeStats('diabetes');
    final cvd = _outcomeStats('cvd');
    final fl = _outcomeStats('fatty_liver');

    final overallCard = _buildOverallMetabolicRingCard(isSi);
    final dmCard = _buildConditionKpiCard(
      isSi: isSi,
      title: isSi ? 'දියවැඩියා අවදානම' : 'Diabetes Health',
      icon: LucideIcons.activity,
      accent: _metaTeal,
      stats: dm,
    );
    final cvdCard = _buildConditionKpiCard(
      isSi: isSi,
      title: isSi ? 'හෘද සෞඛ්‍යය' : 'Heart Health',
      icon: LucideIcons.heartPulse,
      accent: _metaIndigo,
      stats: cvd,
    );
    final flCard = _buildConditionKpiCard(
      isSi: isSi,
      title: isSi ? 'අක්මා සෞඛ්‍යය' : 'Fatty Liver Health',
      icon: LucideIcons.leaf,
      accent: _metaGood,
      stats: fl,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 1040) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: overallCard),
                const SizedBox(width: 14),
                Expanded(child: dmCard),
                const SizedBox(width: 14),
                Expanded(child: cvdCard),
                const SizedBox(width: 14),
                Expanded(child: flCard),
              ],
            ),
          );
        }
        if (constraints.maxWidth >= 600) {
          return Column(
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: overallCard),
                    const SizedBox(width: 14),
                    Expanded(child: dmCard),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: cvdCard),
                    const SizedBox(width: 14),
                    Expanded(child: flCard),
                  ],
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            overallCard,
            const SizedBox(height: 12),
            dmCard,
            const SizedBox(height: 12),
            cvdCard,
            const SizedBox(height: 12),
            flCard,
          ],
        );
      },
    );
  }

  Widget _buildOverallMetabolicRingCard(bool isSi) {
    final avg = _facilityAvgMetabolicHealth;
    final checkedCount = _residents.where((r) => _facilityLatest[r.id] != null).length;
    final Color ringColor;
    final String statusText;
    final Color statusBg;

    if (avg == null) {
      ringColor = const Color(0xFF94A3B8);
      statusText = isSi ? 'දත්ත නැත' : 'No Data';
      statusBg = const Color(0xFFF1F5F9);
    } else if (avg >= 70) {
      ringColor = _metaTeal;
      statusText = isSi ? 'හොඳ තත්ත්වයකි' : 'Doing Well';
      statusBg = const Color(0xFFCCFBF1);
    } else if (avg >= 50) {
      ringColor = _metaWatch;
      statusText = isSi ? 'අවධානය යොමු කරන්න' : 'Needs Watch';
      statusBg = const Color(0xFFFEF3C7);
    } else {
      ringColor = _metaHigh;
      statusText = isSi ? 'ඉහළ අවදානම්' : 'High Risk';
      statusBg = const Color(0xFFFEE2E2);
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _metaTeal.withValues(alpha: 0.35), width: 1.3),
        boxShadow: [
          BoxShadow(
            color: _metaTeal.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 58,
            height: 58,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 58,
                  height: 58,
                  child: CircularProgressIndicator(
                    value: avg == null ? 0 : (avg / 100.0).clamp(0.0, 1.0),
                    strokeWidth: 6.5,
                    backgroundColor: const Color(0xFFE2E8F0),
                    valueColor: AlwaysStoppedAnimation<Color>(ringColor),
                  ),
                ),
                Text(
                  avg == null ? '--' : '${avg.round()}%',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: avg == null ? const Color(0xFF64748B) : const Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  isSi ? 'සමස්ත ශරීර සෞඛ්‍යය' : 'Overall Metabolic Score',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    statusText,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: ringColor,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isSi
                      ? 'පරීක්ෂා කළා: ${_residents.length} න් $checkedCount'
                      : 'Checked: $checkedCount of ${_residents.length}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConditionKpiCard({
    required bool isSi,
    required String title,
    required IconData icon,
    required Color accent,
    required ({int low, int watch, int high, int checked, double? avgHealth}) stats,
  }) {
    final score = stats.avgHealth;
    final barColor = score == null
        ? const Color(0xFFCBD5E1)
        : (score >= 70 ? accent : (score >= 50 ? _metaWatch : _metaHigh));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                    Text(
                      isSi
                          ? 'පරීක්ෂා: ${_residents.length} න් ${stats.checked}'
                          : 'Checked: ${stats.checked} of ${_residents.length}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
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
                    score == null ? '--' : '${score.toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: score == null ? const Color(0xFF94A3B8) : accent,
                    ),
                  ),
                  Text(
                    isSi ? 'සෞඛ්‍ය ලකුණු' : 'Health Score',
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
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: score == null ? 0 : (score / 100.0).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: const Color(0xFFE2E8F0),
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              _miniCountDot(isSi ? 'හොඳ' : 'Low', stats.low, _metaGood),
              _miniCountDot(isSi ? 'අවධාන' : 'Watch', stats.watch, _metaWatch),
              _miniCountDot(isSi ? 'ඉහළ' : 'High', stats.high, _metaHigh),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniCountDot(String label, int count, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          '$label: $count',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Color(0xFF475569),
          ),
        ),
      ],
    );
  }

  Widget _buildMetabolicChartsRow(bool isSi) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 6, child: _buildMetabolicBarChartCard(isSi)),
                const SizedBox(width: 16),
                Expanded(flex: 4, child: _buildMetabolicDonutCard(isSi)),
              ],
            ),
          );
        }
        return Column(
          children: [
            _buildMetabolicBarChartCard(isSi),
            const SizedBox(height: 16),
            _buildMetabolicDonutCard(isSi),
          ],
        );
      },
    );
  }

  Widget _buildMetabolicBarChartCard(bool isSi) {
    final chartRows = _residents;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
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
                    isSi
                        ? 'නේවාසිකයින්ගේ ශරීර සෞඛ්‍ය ලකුණු (%)'
                        : 'Metabolic Scores by Resident (%)',
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isSi
                        ? 'අවසන් දින 7 සාමාන්‍ය ශරීර සෞඛ්‍ය ලකුණු (තේරීමට තීරුවක් මත ක්ලික් කරන්න)'
                        : 'Last 7-day average metabolic health index (click a bar to inspect resident)',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              _miniCountDot(isSi ? 'ශරීර සෞඛ්‍යය' : 'Metabolic', _residents.where((r) => _facilityHealthScores[r.id] != null).length, _metaTeal),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            height: 250,
            child: chartRows.isEmpty
                ? Center(
                    child: Text(
                      isSi ? 'නේවාසික දත්ත නොමැත.' : 'No resident data available.',
                      style: const TextStyle(color: Color(0xFF64748B)),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, c) {
                      final minChartWidth = math.max(c.maxWidth, chartRows.length * 64.0);
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: minChartWidth,
                          height: 250,
                          child: BarChart(
                            BarChartData(
                              maxY: 100,
                              minY: 0,
                              alignment: BarChartAlignment.spaceAround,
                              groupsSpace: 14,
                              barTouchData: BarTouchData(
                                enabled: true,
                                touchCallback: (event, response) {
                                  if (event is FlTapUpEvent && response?.spot != null) {
                                    final idx = response!.spot!.touchedBarGroupIndex;
                                    if (idx >= 0 && idx < chartRows.length) {
                                      final tappedId = chartRows[idx].id;
                                      if (tappedId != _residentId && !_submitting) {
                                        _selectResident(tappedId);
                                      }
                                    }
                                  }
                                },
                                touchTooltipData: BarTouchTooltipData(
                                  getTooltipColor: (_) => const Color(0xFF0F172A),
                                  tooltipBorderRadius: BorderRadius.circular(10),
                                  getTooltipItem: (group, groupIndex, rod, rodIndex) {
                                    final r = chartRows[group.x.toInt()];
                                    final score = _facilityHealthScores[r.id];
                                    final tier = _worstTierForRecord(_facilityLatest[r.id]);
                                    final tierLabel = tier == 'high'
                                        ? (isSi ? 'ඉහළ අවදානම්' : 'High Risk')
                                        : tier == 'watch'
                                            ? (isSi ? 'අවධානය' : 'Watch')
                                            : tier == 'low'
                                                ? (isSi ? 'හොඳයි' : 'Low Risk')
                                                : (isSi ? 'පරීක්ෂා නැත' : 'Not Checked');
                                    return BarTooltipItem(
                                      '${_residentDisplayName(r, isSi)}\n'
                                      '${isSi ? 'ශරීර සෞඛ්‍යය' : 'Metabolic'}: '
                                      '${score != null ? '${score.toStringAsFixed(0)}%' : '--'} ($tierLabel)',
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
                                      final isSelected = chartRows[idx].id == _residentId;
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: Text(
                                          _residentShortName(chartRows[idx], isSi),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w700,
                                            color: isSelected ? _metaIndigo : const Color(0xFF334155),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              barGroups: List.generate(chartRows.length, (i) {
                                final r = chartRows[i];
                                final score = _facilityHealthScores[r.id];
                                final rodColor = score == null
                                    ? const Color(0xFFCBD5E1)
                                    : (score >= 70
                                        ? _metaTeal
                                        : (score >= 50 ? _metaWatch : _metaHigh));
                                return BarChartGroupData(
                                  x: i,
                                  barRods: [
                                    BarChartRodData(
                                      toY: score ?? 0,
                                      color: rodColor,
                                      width: 22,
                                      borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
                                      backDrawRodData: BackgroundBarChartRodData(
                                        show: true,
                                        toY: 100,
                                        color: _metaTeal.withValues(alpha: 0.08),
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

  Widget _buildMetabolicDonutCard(bool isSi) {
    final stats = _facilityRiskSummary();
    final total = _residents.length;
    final hasAny = total > 0;

    final sections = <PieChartSectionData>[
      if (stats.low > 0)
        PieChartSectionData(
          value: stats.low.toDouble(),
          color: _metaGood,
          radius: 22,
          title: '${stats.low}',
          titleStyle: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
        ),
      if (stats.watch > 0)
        PieChartSectionData(
          value: stats.watch.toDouble(),
          color: _metaWatch,
          radius: 22,
          title: '${stats.watch}',
          titleStyle: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
        ),
      if (stats.high > 0)
        PieChartSectionData(
          value: stats.high.toDouble(),
          color: _metaHigh,
          radius: 22,
          title: '${stats.high}',
          titleStyle: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
        ),
      if (stats.unscreened > 0 || !hasAny)
        PieChartSectionData(
          value: hasAny ? stats.unscreened.toDouble() : 1,
          color: const Color(0xFFCBD5E1),
          radius: 20,
          title: hasAny ? '${stats.unscreened}' : '0',
          titleStyle: const TextStyle(color: Color(0xFF334155), fontSize: 11, fontWeight: FontWeight.w800),
        ),
    ];

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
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
            isSi ? 'ශරීර සෞඛ්‍ය අවදානම් සාරාංශය' : 'Metabolic Risk Summary',
            style: const TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            isSi
                ? 'හොඳ තත්ත්වයේ සහ අවධානය අවශ්‍ය නේවාසිකයින් ගණන'
                : 'How many residents are doing well or need extra care',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 18),
          Center(
            child: SizedBox(
              height: 150,
              width: 150,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  PieChart(
                    PieChartData(
                      sectionsSpace: 3,
                      centerSpaceRadius: 42,
                      sections: sections,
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
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildDonutStatChip(isSi ? 'හොඳ තත්ත්වයේ' : 'Doing Well', stats.low, _metaGood),
              _buildDonutStatChip(isSi ? 'අවධානය අවශ්‍ය' : 'Needs Watch', stats.watch, _metaWatch),
              _buildDonutStatChip(isSi ? 'ඉහළ අවදානම්' : 'High Risk', stats.high, _metaHigh),
              _buildDonutStatChip(isSi ? 'පරීක්ෂා නැත' : 'Not Checked', stats.unscreened, const Color(0xFF64748B)),
            ],
          ),
        ],
      ),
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

  Widget _buildScreeningSectionHeader(bool isSi) {
    return Wrap(
      spacing: 16,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(LucideIcons.stethoscope, color: AppColors.primary, size: 20),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isSi ? 'නේවාසික ශරීර සෞඛ්‍ය පරීක්ෂාව' : 'Resident Screening & History',
                  style: AppTextStyles.h3,
                ),
                const SizedBox(height: 2),
                Text(
                  isSi
                      ? 'දියවැඩියාව, හෘද රෝග හා අක්මා අවදානම් පරීක්ෂාව සිදු කරන්න'
                      : 'Diabetes, heart disease and fatty liver risk screening',
                  style: AppTextStyles.caption,
                ),
              ],
            ),
          ],
        ),
        if (!_isElder && _residents.length > 1) _residentPicker(),
      ],
    );
  }

  Widget _residentPicker() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: _residentId,
          icon: const Icon(LucideIcons.chevronDown, size: 14, color: AppColors.primary),
          style: const TextStyle(fontSize: 13, color: AppColors.navy, fontWeight: FontWeight.w600),
          items: [
            for (final r in _residents)
              DropdownMenuItem(
                value: r.id,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(LucideIcons.user, size: 13, color: AppColors.primary),
                  const SizedBox(width: 6),
                  Text('${r.name.trim().isEmpty ? 'Resident #${r.id}' : r.name.trim()} · ${r.roomNumber}'),
                ]),
              ),
          ],
          onChanged: _submitting ? null : (id) => id != null ? _selectResident(id) : null,
        ),
      ),
    );
  }

  Widget _disclaimerBanner() {
    return _messageBox(
      'Screening estimates from models trained on US survey data (NHANES 2013-2018, adults 40+). '
      'They describe how common a condition is among people with similar measurements. '
      'They are not a diagnosis and do not replace a doctor\'s assessment.',
      AppColors.primary,
      AppColors.primarySoft,
      LucideIcons.info,
    );
  }

  Widget _messageBox(String text, Color fg, Color bg, IconData icon) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: fg),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: AppTextStyles.bodySmall.copyWith(color: AppColors.navy))),
      ]),
    );
  }

  BoxDecoration get _cardDecoration => BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      );

  // ------------------------------------------------------------------ form

  Widget _formCard() {
    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Screening inputs', style: AppTextStyles.h3),
          const SizedBox(height: 4),
          Text('Home measurements are enough for an estimate. Adding blood tests makes it more precise.',
              style: AppTextStyles.caption),
          const SizedBox(height: 18),
          _reportUploadCard(),
          const SizedBox(height: 18),
          _sectionTitle('About the resident'),
          _choiceRow('Sex', const {'female': 'Female', 'male': 'Male'}, _sex, (v) => setState(() => _sex = v)),
          const SizedBox(height: 12),
          _fieldWrap(_bodyFields),
          const SizedBox(height: 18),
          _sectionTitle('Blood pressure & heart rate'),
          _fieldWrap(_vitalFields),
          const SizedBox(height: 18),
          _sectionTitle('Lifestyle'),
          _choiceRow('Smoking', const {'never': 'Never', 'former': 'Former', 'current': 'Current'}, _smoking,
              (v) => setState(() => _smoking = v)),
          const SizedBox(height: 12),
          _fieldWrap(_lifestyleFields),
          const SizedBox(height: 18),
          _sectionTitle('Medical history (ever told by a doctor)'),
          _flagWrap(_historyFlags),
          const SizedBox(height: 14),
          _sectionTitle('Currently taking'),
          _flagWrap(_medicationFlags),
          const SizedBox(height: 10),
          _labSection('Clinic blood tests (fasting)', 'Unlocks the clinic model', _clinicFields),
          _labSection('Extended blood tests', 'Liver enzymes and kidney function', _extendedFields),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _submitting || _loadingHistory ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: _submitting
                    ? const SizedBox(
                        width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(LucideIcons.stethoscope, size: 18),
                label: Text(_submitting ? 'Running screening...' : 'Run screening'),
              ),
            ),
            const SizedBox(width: 12),
            TextButton.icon(
              onPressed: _submitting ? null : () => setState(_clearForm),
              icon: const Icon(LucideIcons.rotateCcw, size: 16),
              label: const Text('Clear'),
            ),
          ]),
        ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ report OCR

  static const _reportExtensions = ['pdf', 'png', 'jpg', 'jpeg'];

  Future<void> _pickReport() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: _reportExtensions);
    if (picked.isEmpty || !mounted) return;
    final file = picked.first;
    final size = await file.length();
    if (!mounted) return;
    setState(() {
      _resetReport();
      _reportFile = file;
      _reportBytes = size;
      if (size != null && size > _maxReportBytes) {
        _reportError = 'This file is larger than 10 MB. Please choose a smaller file.';
      }
    });
  }

  static const _maxReportBytes = 10 * 1024 * 1024;

  void _resetReport() {
    _reportFile = null;
    _reportBytes = null;
    _reportResult = null;
    _reportError = null;
    _reportChecks = const [];
    _reportFilled.clear();
    _reportApplied = 0;
  }

  void _removeReport() => setState(_resetReport);

  /// Sends the report to the server, which reads it (PDF text or OCR) and returns the values it
  /// recognised; those are filled into the form for the user to check before running the screening.
  Future<void> _scanReport() async {
    final file = _reportFile;
    final residentId = _residentId;
    if (file == null || residentId == null) return;
    setState(() {
      _scanningReport = true;
      _reportError = null;
      _reportResult = null;
      _reportChecks = const [];
    });
    try {
      final bytes = await file.readAsBytes();
      final result = await MetabolicRiskService.extractReport(
          residentId: residentId, bytes: bytes, filename: file.name, token: _token);
      if (!mounted || _reportFile != file || _residentId != residentId) return;
      _applyReport(result);
    } on MetabolicApiException catch (e) {
      if (mounted) setState(() => _reportError = e.message);
    } catch (e) {
      if (mounted) setState(() => _reportError = 'The report could not be read: $e');
    } finally {
      if (mounted) setState(() => _scanningReport = false);
    }
  }

  /// Fills the form with a report's values. Sex and age are cross-checked rather than overwritten
  /// when the form already has them: a mismatch usually means the report is another person's.
  void _applyReport(MetabolicReportExtraction result) {
    final values = Map<String, dynamic>.of(result.values);
    final checks = <String>[];
    final reportSex = values.remove('sex');
    if (reportSex is String) {
      if (_sex == null) {
        values['sex'] = reportSex;
      } else if (_sex != reportSex) {
        checks.add('The report says the patient is $reportSex, but the form has $_sex. '
            'Make sure this is the right resident\'s report.');
      }
    }
    final reportAge = values['age'];
    final formAge = _value('age');
    if (reportAge is num && formAge != null) {
      values.remove('age');
      if ((reportAge - formAge).abs() > 2) {
        checks.add('The report gives age ${reportAge.toInt()}, but the resident\'s age is ${formAge.toInt()}. '
            'The resident\'s age was kept.');
      }
    }
    _fillForm(values);
    setState(() {
      _reportResult = result;
      _reportChecks = checks;
      _reportApplied = values.length;
      _reportFilled
        ..clear()
        ..addAll(values.keys.where(_num.containsKey));
    });
  }

  String _formatBytes(int? bytes) {
    if (bytes == null) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Widget _reportUploadCard() {
    final file = _reportFile;
    final busy = _submitting || _scanningReport;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.lavenderBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.lilac),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(10)),
            child: const Icon(LucideIcons.scanText, size: 18, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Auto-fill from a medical report', style: AppTextStyles.h4.copyWith(fontSize: 14)),
              const SizedBox(height: 2),
              Text('Upload a lab or check-up report (PDF, JPG or PNG) to fill the form automatically.',
                  style: AppTextStyles.caption),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        if (file == null)
          Material(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: busy ? null : _pickReport,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.35), width: 1.2),
                ),
                child: Column(children: [
                  const Icon(LucideIcons.upload, size: 22, color: AppColors.primary),
                  const SizedBox(height: 8),
                  Text('Choose a report file',
                      style: AppTextStyles.bodySmall.copyWith(color: AppColors.primary, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text('PDF, JPG or PNG', style: AppTextStyles.caption),
                ]),
              ),
            ),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(children: [
              Icon(file.extension?.toLowerCase() == 'pdf' ? LucideIcons.fileText : LucideIcons.image,
                  size: 20, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(file.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodySmall.copyWith(color: AppColors.navy, fontWeight: FontWeight.w600)),
                  Text(_formatBytes(_reportBytes), style: AppTextStyles.caption),
                ]),
              ),
              IconButton(
                tooltip: 'Remove',
                onPressed: busy ? null : _removeReport,
                icon: const Icon(LucideIcons.x, size: 16, color: AppColors.muted),
              ),
              const SizedBox(width: 4),
              ElevatedButton.icon(
                onPressed: busy || _residentId == null || (_reportBytes ?? 0) > _maxReportBytes
                    ? null
                    : _scanReport,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: _scanningReport
                    ? const SizedBox(
                        width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(LucideIcons.scanLine, size: 16),
                label: Text(_scanningReport ? 'Scanning...' : 'Scan & fill'),
              ),
            ]),
          ),
        if (_scanningReport) ...[
          const SizedBox(height: 10),
          Text('Reading the report. Scanned pages and photos can take up to a minute.',
              style: AppTextStyles.caption),
        ],
        if (_reportError != null) ...[
          const SizedBox(height: 12),
          _reportNotice(LucideIcons.circleAlert, _reportError!, AppColors.riskHigh, AppColors.riskHighBg),
        ],
        if (_reportResult != null) ...[
          const SizedBox(height: 12),
          _reportSummary(_reportResult!),
        ],
      ]),
    );
  }

  Widget _reportNotice(IconData icon, String text, Color color, Color background) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(10)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: AppTextStyles.bodySmall.copyWith(color: AppColors.navy))),
        ]),
      );

  String _formatValue(double v) => v % 1 == 0 ? v.toInt().toString() : v.toString();

  Widget _reportSummary(MetabolicReportExtraction result) {
    final sex = result.values['sex'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (result.isEmpty)
        _reportNotice(
            LucideIcons.info,
            'No screening values were recognised in this report. Please enter them manually, '
            'or try a clearer photo or the original PDF.',
            AppColors.riskModerate,
            AppColors.riskModerateBg)
      else ...[
        _reportNotice(
            LucideIcons.circleCheck,
            'Read ${result.values.length} value${result.values.length == 1 ? '' : 's'} from the report and '
            'filled $_reportApplied into the form. Please check each one against the report before '
            'running the screening.',
            AppColors.riskLow,
            AppColors.riskLowBg),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (sex is String) _reportChip('Sex', sex == 'male' ? 'Male' : 'Female', null),
          for (final f in result.fields)
            _reportChip(
              f.label,
              '${_formatValue(f.value)} ${f.unit}',
              [
                if (f.wasConverted && f.originalValue != null)
                  'Converted from ${_formatValue(f.originalValue!)} ${f.originalUnit}',
                if (f.sourceText.isNotEmpty) 'Report line: "${f.sourceText}"',
              ].join('\n'),
            ),
        ]),
      ],
      for (final w in [..._reportChecks, ...result.warnings]) ...[
        const SizedBox(height: 8),
        _reportNotice(LucideIcons.triangleAlert, w, AppColors.riskModerate, AppColors.riskModerateBg),
      ],
    ]);
  }

  Widget _reportChip(String label, String value, String? tooltip) {
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Text.rich(TextSpan(children: [
        TextSpan(text: '$label  ', style: AppTextStyles.caption),
        TextSpan(
            text: value,
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.navy, fontWeight: FontWeight.w600)),
      ])),
    );
    return tooltip == null || tooltip.isEmpty ? chip : Tooltip(message: tooltip, child: chip);
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(text, style: AppTextStyles.h4.copyWith(fontSize: 14)),
      );

  Widget _fieldWrap(List<_NumField> fields) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final f in fields)
          SizedBox(
            width: 190,
            child: TextField(
              key: ValueKey('metabolic-${f.key}'),
              controller: _num[f.key],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
              onChanged: (_) {
                if (_reportFilled.contains(f.key)) setState(() => _reportFilled.remove(f.key));
              },
              decoration: InputDecoration(
                labelText: f.label,
                suffixText: f.unit,
                helperText: _reportFilled.contains(f.key) ? 'From report' : null,
                helperStyle: const TextStyle(color: AppColors.primary, fontSize: 11),
                isDense: true,
                filled: true,
                fillColor: AppColors.surfaceSecondary,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _choiceRow(String label, Map<String, String> options, String? value, ValueChanged<String?> onChanged) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(width: 70, child: Text(label, style: AppTextStyles.bodySmall)),
        for (final e in options.entries)
          ChoiceChip(
            label: Text(e.value),
            selected: value == e.key,
            selectedColor: AppColors.primarySoft,
            labelStyle: TextStyle(
              color: value == e.key ? AppColors.primaryDeep : AppColors.body,
              fontWeight: value == e.key ? FontWeight.w600 : FontWeight.w400,
            ),
            onSelected: (sel) => onChanged(sel ? e.key : null),
          ),
      ],
    );
  }

  Widget _flagWrap(Map<String, String> flags) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final e in flags.entries)
          FilterChip(
            label: Text(e.value),
            selected: _flags[e.key]!,
            selectedColor: AppColors.primarySoft,
            checkmarkColor: AppColors.primaryDeep,
            onSelected: (sel) => setState(() => _flags[e.key] = sel),
          ),
      ],
    );
  }

  Widget _labSection(String title, String subtitle, List<_NumField> fields) {
    final hasValues = fields.any((f) => _num[f.key]!.text.isNotEmpty);
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          // A plain key: a PageStorageKey here is shared with the TextFields' scroll state
          // inside the tile and makes them read the tile's bool as a scroll offset.
          key: ValueKey('lab-$title-$_residentId-$_formVersion'),
          initiallyExpanded: hasValues,
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          title: Text(title, style: AppTextStyles.h4.copyWith(fontSize: 14)),
          subtitle: Text(subtitle, style: AppTextStyles.caption),
          // Top padding keeps the first row's floating labels inside the tile's clip area.
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(alignment: Alignment.centerLeft, child: _fieldWrap(fields)),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ results

  Widget _resultsPanel() {
    if (_loadingHistory) {
      return Container(
        padding: const EdgeInsets.all(40),
        decoration: _cardDecoration,
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    final record = _shown;
    if (record == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(28),
        decoration: _cardDecoration,
        child: Column(children: [
          const Icon(LucideIcons.clipboardList, size: 32, color: AppColors.muted),
          const SizedBox(height: 10),
          Text(_totalScreenings == 0 ? 'No screening yet for this resident' : 'New screening', style: AppTextStyles.h4),
          const SizedBox(height: 4),
          Text(
              _totalScreenings == 0
                  ? 'Fill in the inputs and run a screening to see risk tiers and reasons.'
                  : 'Enter today\'s measurements and run the screening. Use "See history" below for earlier results.',
              style: AppTextStyles.caption,
              textAlign: TextAlign.center),
        ]),
      );
    }
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text('Screening result', style: AppTextStyles.h3)),
            Text(_formatDate(record.createdAt), style: AppTextStyles.caption),
          ]),
          if (record.assessedBy != null) ...[
            const SizedBox(height: 2),
            Text('By ${record.assessedBy}', style: AppTextStyles.caption),
          ],
          if (record.inputWarnings.isNotEmpty) ...[
            const SizedBox(height: 12),
            _messageBox(record.inputWarnings.join('\n'), AppColors.riskModerate, AppColors.riskModerateBg,
                LucideIcons.alertTriangle),
          ],
          const SizedBox(height: 16),
          for (final o in record.outcomes) ...[_outcomeCard(o), const SizedBox(height: 14)],
          if (record.inputsNotUsed.isNotEmpty)
            Text('Recorded but not used by the current models: ${record.inputsNotUsed.map(_friendly).join(', ')}.',
                style: AppTextStyles.caption),
        ],
      ),
    );
  }

  (Color, Color, String) _tierStyle(String? tier) {
    switch (tier) {
      case 'high':
        return (AppColors.riskHigh, AppColors.riskHighBg, 'High');
      case 'watch':
        return (AppColors.riskModerate, AppColors.riskModerateBg, 'Watch');
      case 'low':
        return (AppColors.riskLow, AppColors.riskLowBg, 'Low');
      default:
        return (AppColors.muted, AppColors.surfaceSecondary, '—');
    }
  }

  Widget _tierPill(String? tier, {bool small = false}) {
    final (fg, bg, label) = _tierStyle(tier);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 8 : 12, vertical: small ? 3 : 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(label,
          style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: small ? 11 : 12.5)),
    );
  }

  Widget _outcomeCard(MetabolicOutcomeResult o) {
    final name = _outcomeNames[o.key] ?? o.title ?? o.key;
    final (accent, _, _) = _tierStyle(o.riskTier);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceSecondary,
        borderRadius: BorderRadius.circular(14),
        border: Border(left: BorderSide(color: o.isOk ? accent : AppColors.border, width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(_outcomeIcons[o.key] ?? LucideIcons.activity, size: 18, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(name, style: AppTextStyles.h4)),
            if (o.isOk) _tierPill(o.riskTier),
          ]),
          const SizedBox(height: 8),
          if (o.status == 'insufficient_information' && o.missingInputs.isNotEmpty)
            Text('Not enough information for an estimate. Please add: ${o.missingInputs.map(_friendly).join(', ')}.',
                style: AppTextStyles.bodySmall)
          else if (o.status == 'not_applicable' || o.status == 'insufficient_information')
            Text(o.message ?? 'No estimate available.', style: AppTextStyles.bodySmall)
          else ...[
            Text(_capitalize(o.riskRange ?? ''),
                style: AppTextStyles.bodyMedium.copyWith(color: AppColors.navy, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('${o.tierText ?? ''}  Based on ${o.modelTier ?? 'home'} inputs.', style: AppTextStyles.caption),
            _trendStrip(o),
            if (o.topReasons.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Main reasons', style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              for (final r in o.topReasons)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(LucideIcons.arrowUpRight, size: 15, color: AppColors.body),
                    const SizedBox(width: 6),
                    Expanded(child: Text(r.reason, style: AppTextStyles.bodySmall)),
                  ]),
                ),
            ],
            if (o.suggestions.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Suggested next steps', style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              for (final s in o.suggestions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(LucideIcons.lightbulb, size: 15, color: AppColors.accentTeal),
                    const SizedBox(width: 6),
                    Expanded(child: Text(s, style: AppTextStyles.bodySmall)),
                  ]),
                ),
            ],
            if (o.note != null) ...[
              const SizedBox(height: 8),
              Text('${o.note} Estimated: ${o.estimatedInputs.map(_friendly).join(', ')}.',
                  style: AppTextStyles.caption.copyWith(color: AppColors.riskModerate)),
            ],
            if (o.inputsToImprove.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('For a more precise estimate, add: ${o.inputsToImprove.map(_friendly).join(', ')}.',
                  style: AppTextStyles.caption),
            ],
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ history (full width, paginated)

  // ------------------------------------------------------------------ trend in each result card

  Widget _trendStrip(MetabolicOutcomeResult o) {
    final points = _shown == null ? null : _trends[_shown!.id];
    if (points == null) return const SizedBox.shrink();
    final series = [
      for (final p in points)
        if (p.outcomes[o.key]?.probability != null) (p, p.outcomes[o.key]!),
    ];
    if (series.length < 2) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text('First screening for this outcome. A trend appears after the next one.',
            style: AppTextStyles.caption),
      );
    }
    final current = series.last.$2.probability!;
    final previous = series[series.length - 2];
    final diff = ((current - previous.$2.probability!) * 100).round();
    // Show the time too when several screenings share a date, so each point is identifiable.
    final days = series.map((s) => _formatShortDate(s.$1.createdAt)).toList();
    final withTime = days.toSet().length < days.length;
    final since = _formatShortDate(previous.$1.createdAt, withTime: withTime);
    final (Color changeColor, String changeText) = diff > 0
        ? (const Color(0xFFB91C1C), '▲ $diff from $since')
        : diff < 0
            ? (const Color(0xFF15803D), '▼ ${-diff} from $since')
            : (AppColors.body, 'No change from $since');
    final tooltip = series
        .map((s) => '${_formatShortDate(s.$1.createdAt, withTime: withTime)}: ${(s.$2.probability! * 100).round()} in 100'
            '${s.$2.riskTier != null ? ' (${_tierStyle(s.$2.riskTier).$3})' : ''}')
        .join('\n');
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        Tooltip(
          message: tooltip,
          child: Semantics(
            label: 'Trend over the last ${series.length} screenings: $tooltip',
            child: SizedBox(
              width: 150,
              height: 40,
              child: CustomPaint(
                painter: _SparklinePainter(
                  values: [for (final s in series) s.$2.probability!],
                  lineColor: AppColors.primary,
                  lastColor: _tierStyle(o.riskTier).$1,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Last ${series.length} screenings', style: AppTextStyles.caption),
            const SizedBox(height: 2),
            Text(changeText,
                style: AppTextStyles.bodySmall.copyWith(color: changeColor, fontWeight: FontWeight.w600)),
          ]),
        ),
      ]),
    );
  }

  Widget _historySection() {
    final page = _historyPage;
    return Container(
      key: _historyKey,
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(LucideIcons.history, size: 18, color: AppColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Screening history${_totalScreenings > 0 ? ' ($_totalScreenings)' : ''}',
                style: AppTextStyles.h4,
              ),
            ),
            OutlinedButton.icon(
              key: const ValueKey('metabolic-see-history'),
              onPressed: _totalScreenings == 0 && !_showHistory ? null : _toggleHistory,
              icon: Icon(_showHistory ? LucideIcons.eyeOff : LucideIcons.history, size: 15),
              label: Text(_showHistory ? 'Hide history' : 'See history'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.primary),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ]),
          if (!_showHistory && _totalScreenings == 0) ...[
            const SizedBox(height: 8),
            Text('No previous screenings for this resident.', style: AppTextStyles.caption),
          ],
          if (_showHistory) ...[
            const SizedBox(height: 14),
            _historyFilterBar(),
            const SizedBox(height: 14),
            if (_historyError != null)
              _messageBox(_historyError!, AppColors.riskHigh, AppColors.riskHighBg, LucideIcons.alertCircle)
            else if (page == null)
              const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
            else if (page.items.isEmpty)
              Text(
                _historyRange == null
                    ? 'No previous screenings for this resident.'
                    : 'No screenings between ${_formatDay(_historyRange!.start)} and ${_formatDay(_historyRange!.end)}.',
                style: AppTextStyles.caption,
              )
            else ...[
              AnimatedOpacity(
                opacity: _loadingHistoryPage ? 0.45 : 1,
                duration: const Duration(milliseconds: 150),
                child: LayoutBuilder(builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 900;
                  return Column(children: [
                    if (wide) _historyHeaderRow(),
                    for (final rec in page.items) wide ? _historyRowWide(rec) : _historyRowCompact(rec),
                  ]);
                }),
              ),
              const SizedBox(height: 14),
              _paginationBar(page),
            ],
          ],
        ],
      ),
    );
  }

  Widget _historyFilterBar() {
    final range = _historyRange;
    final label = range == null
        ? 'All dates'
        : range.start == range.end
            ? _formatDay(range.start)
            : '${_formatDay(range.start)} – ${_formatDay(range.end)}';
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Date', style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w600)),
        OutlinedButton.icon(
          key: const ValueKey('metabolic-history-date-filter'),
          onPressed: _pickHistoryRange,
          icon: const Icon(LucideIcons.calendar, size: 15),
          label: Text(label),
          style: OutlinedButton.styleFrom(
            foregroundColor: range == null ? AppColors.body : AppColors.primaryDeep,
            backgroundColor: range == null ? Colors.transparent : AppColors.primarySoft,
            side: BorderSide(color: range == null ? AppColors.border : AppColors.primary),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        if (range != null)
          IconButton(
            tooltip: 'Clear date filter',
            onPressed: _clearHistoryRange,
            icon: const Icon(LucideIcons.x, size: 16, color: AppColors.muted),
          ),
      ],
    );
  }

  static const _historyFlex = [3, 4, 3, 3, 3, 2];

  Widget _historyHeaderRow() {
    const labels = ['Date', 'Screened by', 'Diabetes', 'Heart disease & stroke', 'Fatty liver', ''];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: AppColors.surfaceSecondary, borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            flex: _historyFlex[i],
            child: Text(labels[i], style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w600)),
          ),
      ]),
    );
  }

  MetabolicOutcomeResult? _outcome(MetabolicAssessmentRecord rec, String key) =>
      rec.outcomes.where((o) => o.key == key).firstOrNull;

  Widget _historyTierCell(MetabolicOutcomeResult? o) {
    final ok = o != null && o.isOk;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      _tierPill(ok ? o.riskTier : null, small: true),
      if (ok && o.probability != null) ...[
        const SizedBox(width: 6),
        Text('${(o.probability! * 100).round()} in 100', style: AppTextStyles.caption),
      ],
    ]);
  }

  Widget _viewButton(MetabolicAssessmentRecord rec) {
    final selected = _shown?.id == rec.id;
    return TextButton(
      onPressed: selected ? null : () => _viewRecord(rec),
      child: Text(selected ? 'Showing' : 'View'),
    );
  }

  Widget _historyRowWide(MetabolicAssessmentRecord rec) {
    final selected = _shown?.id == rec.id;
    final cells = <Widget>[
      Text(_formatDate(rec.createdAt), style: AppTextStyles.bodySmall.copyWith(color: AppColors.navy)),
      Text(rec.assessedBy ?? '-', style: AppTextStyles.bodySmall, overflow: TextOverflow.ellipsis),
      _historyTierCell(_outcome(rec, 'diabetes')),
      _historyTierCell(_outcome(rec, 'cvd')),
      _historyTierCell(_outcome(rec, 'fatty_liver')),
      Align(alignment: Alignment.centerRight, child: _viewButton(rec)),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? AppColors.primarySoft : Colors.transparent,
        border: const Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(children: [
        for (var i = 0; i < cells.length; i++)
          Expanded(flex: _historyFlex[i], child: Align(alignment: Alignment.centerLeft, child: cells[i])),
      ]),
    );
  }

  Widget _historyRowCompact(MetabolicAssessmentRecord rec) {
    final selected = _shown?.id == rec.id;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: selected ? AppColors.primarySoft : AppColors.surfaceSecondary,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(_formatDate(rec.createdAt), style: AppTextStyles.bodySmall.copyWith(color: AppColors.navy))),
          _viewButton(rec),
        ]),
        Text(rec.assessedBy ?? '', style: AppTextStyles.caption),
        const SizedBox(height: 6),
        Wrap(spacing: 14, runSpacing: 6, children: [
          for (final key in MetabolicAssessmentRecord.outcomeOrder)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text('${_outcomeNames[key]} ', style: AppTextStyles.caption),
              _historyTierCell(_outcome(rec, key)),
            ]),
        ]),
      ]),
    );
  }

  Widget _paginationBar(MetabolicHistoryPage page) {
    final from = page.page * page.size + 1;
    final to = from + page.items.length - 1;
    final last = page.totalPages - 1;
    // Show up to 5 page numbers around the current page.
    final start = (page.page - 2).clamp(0, (last - 4).clamp(0, last));
    final end = (start + 4).clamp(0, last);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 8,
      spacing: 12,
      children: [
        Text(
          'Showing $from–$to of ${page.totalItems}${_historyRange != null ? ' in the selected dates' : ''}',
          style: AppTextStyles.caption,
        ),
        Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            tooltip: 'Previous page',
            onPressed: page.page > 0 && !_loadingHistoryPage ? () => _loadHistoryPage(page.page - 1) : null,
            icon: const Icon(LucideIcons.chevronLeft, size: 18),
          ),
          for (var i = start; i <= end; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: SizedBox(
                width: 34,
                height: 34,
                child: TextButton(
                  onPressed: i == page.page || _loadingHistoryPage ? null : () => _loadHistoryPage(i),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    backgroundColor: i == page.page ? AppColors.primary : Colors.transparent,
                    disabledForegroundColor: i == page.page ? Colors.white : AppColors.muted,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: Text('${i + 1}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          IconButton(
            tooltip: 'Next page',
            onPressed: page.page < last && !_loadingHistoryPage ? () => _loadHistoryPage(page.page + 1) : null,
            icon: const Icon(LucideIcons.chevronRight, size: 18),
          ),
        ]),
      ],
    );
  }

  static String _formatDay(DateTime d) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  static String _formatShortDate(DateTime? d, {bool withTime = false}) {
    if (d == null) return 'the previous screening';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final day = '${d.day} ${months[d.month - 1]}';
    if (!withTime) return day;
    return '$day, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  static String _capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  static String _formatDate(DateTime? d) {
    if (d == null) return '';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '${d.day} ${months[d.month - 1]} ${d.year}, $hh:$mm';
  }
}

/// Small line of one outcome's probability across screenings; the last point is coloured by tier.
class _SparklinePainter extends CustomPainter {
  final List<double> values;
  final Color lineColor;
  final Color lastColor;

  _SparklinePainter({required this.values, required this.lineColor, required this.lastColor});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    const pad = 6.0;
    var lo = values.reduce((a, b) => a < b ? a : b);
    var hi = values.reduce((a, b) => a > b ? a : b);
    // Keep at least 10 points of range so small wobbles do not look like big swings.
    if (hi - lo < 0.10) {
      final mid = (hi + lo) / 2;
      lo = mid - 0.05;
      hi = mid + 0.05;
    }
    final dx = (size.width - 2 * pad) / (values.length - 1);
    Offset at(int i) => Offset(
          pad + i * dx,
          pad + (1 - (values[i] - lo) / (hi - lo)) * (size.height - 2 * pad),
        );

    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    final dot = Paint()..color = lineColor;
    for (var i = 0; i < values.length - 1; i++) {
      canvas.drawCircle(at(i), 2.5, dot);
    }
    final last = at(values.length - 1);
    canvas.drawCircle(last, 5.5, Paint()..color = Colors.white);
    canvas.drawCircle(last, 4, Paint()..color = lastColor);
  }

  @override
  bool shouldRepaint(_SparklinePainter old) =>
      old.lineColor != lineColor || old.lastColor != lastColor || !_sameValues(old.values, values);

  static bool _sameValues(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
