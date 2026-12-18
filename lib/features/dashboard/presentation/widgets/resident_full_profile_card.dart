import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/theme/app_colors.dart';

/// Auto-filled Doctor Prescribing record displayed inside the Resident
/// Medical Conditions & Health Dossier card.
class DoctorPrescriptionSummary {
  final String id;
  final String doctorName;
  final String medicineName;
  final String strength;
  final String form;
  final String doseAmount;
  final num morningDose;
  final num afternoonDose;
  final num eveningDose;
  final num nightDose;
  final String mealTiming;
  final DateTime? startDate;
  final DateTime? endDate;
  final int durationDays;
  final String instructions;
  final String status;
  final String? stopReason;
  final DateTime? createdAt;
  final String? enteredBy;

  const DoctorPrescriptionSummary({
    required this.id,
    required this.doctorName,
    required this.medicineName,
    this.strength = '',
    this.form = 'tablet',
    this.doseAmount = '',
    this.morningDose = 0,
    this.afternoonDose = 0,
    this.eveningDose = 0,
    this.nightDose = 0,
    this.mealTiming = 'afterMeal',
    this.startDate,
    this.endDate,
    this.durationDays = 7,
    this.instructions = '',
    this.status = 'active',
    this.stopReason,
    this.createdAt,
    this.enteredBy,
  });

  bool get isActive =>
      status.trim().isEmpty || status.trim().toLowerCase() == 'active';

  DateTime? get effectiveEndDate {
    if (endDate != null) return endDate;
    if (startDate != null && durationDays > 0) {
      return DateTime(startDate!.year, startDate!.month, startDate!.day)
          .add(Duration(days: durationDays - 1));
    }
    return null;
  }

  /// Calendar days remaining until the prescription period completes / next review.
  int? daysUntilNextReview([DateTime? referenceNow]) {
    final target = effectiveEndDate;
    if (target == null) return null;
    final now = referenceNow ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final endDay = DateTime(target.year, target.month, target.day);
    return endDay.difference(today).inDays;
  }

  static String formatDateOnly(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String formattedCheckedDateTime(bool isSi) {
    final dt = createdAt ?? startDate;
    if (dt == null) return isSi ? 'දිනය සඳහන් නැත' : 'Date not recorded';
    final datePart = formatDateOnly(dt);
    if (createdAt == null) return datePart;
    final hour24 = dt.hour;
    final minute = dt.minute.toString().padLeft(2, '0');
    final isPm = hour24 >= 12;
    final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    final period = isSi ? (isPm ? 'ප.ව.' : 'පෙ.ව.') : (isPm ? 'PM' : 'AM');
    return isSi
        ? '$datePart • $period $hour12:$minute'
        : '$datePart • $hour12:$minute $period';
  }

  String formattedFollowUp(bool isSi, [DateTime? referenceNow]) {
    final days = daysUntilNextReview(referenceNow);
    final target = effectiveEndDate;
    if (days == null || target == null) {
      return isSi
          ? 'දින $durationDays ක ප්‍රතිකාරය'
          : '$durationDays-day course';
    }
    final dateStr = formatDateOnly(target);
    if (days > 0) {
      return isSi
          ? 'තව දින $days කින් ($dateStr)'
          : 'In $days ${days == 1 ? 'day' : 'days'} ($dateStr)';
    }
    if (days == 0) {
      return isSi
          ? 'අද නැවත පරීක්ෂා කළ යුතුයි ($dateStr)'
          : 'Review due today ($dateStr)';
    }
    final over = days.abs();
    return isSi
        ? 'දින $over ක් ඉකුත් වී ඇත ($dateStr)'
        : '$over ${over == 1 ? 'day' : 'days'} overdue ($dateStr)';
  }

  String formattedMealTiming(bool isSi) {
    switch (mealTiming.trim().toLowerCase()) {
      case 'beforemeal':
        return isSi ? 'කෑමට පෙර' : 'Before Meal';
      case 'aftermeal':
        return isSi ? 'කෑමට පසු' : 'After Meal';
      case 'withmeal':
        return isSi ? 'කෑම සමඟ' : 'With Meal';
      case 'emptystomach':
        return isSi ? 'හිස් බඩ' : 'Empty Stomach';
      default:
        return isSi ? 'ඕනෑම වේලාවක' : 'Any Time';
    }
  }

  String formattedForm(bool isSi) {
    switch (form.trim().toLowerCase()) {
      case 'tablet':
        return isSi ? 'පෙති' : 'Tablet';
      case 'capsule':
        return isSi ? 'කැප්සියුල්' : 'Capsule';
      case 'syrup':
        return isSi ? 'සිරප්' : 'Syrup';
      case 'injection':
        return isSi ? 'එන්නත්' : 'Injection';
      case 'drops':
        return isSi ? 'බිංදු' : 'Drops';
      default:
        return form.trim().isEmpty ? (isSi ? 'ඖෂධ' : 'Medicine') : form.trim();
    }
  }

  String _fmtNum(num v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  String formattedSchedule(bool isSi) {
    final parts = <String>[];
    if (morningDose > 0) {
      parts.add(isSi ? 'උදේ ${_fmtNum(morningDose)}' : 'Morning ${_fmtNum(morningDose)}');
    }
    if (afternoonDose > 0) {
      parts.add(isSi ? 'දහවල් ${_fmtNum(afternoonDose)}' : 'Afternoon ${_fmtNum(afternoonDose)}');
    }
    if (eveningDose > 0) {
      parts.add(isSi ? 'සවස ${_fmtNum(eveningDose)}' : 'Evening ${_fmtNum(eveningDose)}');
    }
    if (nightDose > 0) {
      parts.add(isSi ? 'රාත්‍රී ${_fmtNum(nightDose)}' : 'Night ${_fmtNum(nightDose)}');
    }
    final meal = formattedMealTiming(isSi);
    if (parts.isEmpty) return meal;
    return '${parts.join(' • ')} • $meal';
  }

  factory DoctorPrescriptionSummary.fromBoardJson(Map<String, dynamic> m) {
    DateTime? parseDt(dynamic raw) {
      if (raw == null) return null;
      return DateTime.tryParse(raw.toString());
    }

    return DoctorPrescriptionSummary(
      id: (m['id'] ?? '').toString(),
      doctorName: (m['doctorName'] ?? m['doctorId'] ?? 'Attending Doctor')
          .toString()
          .trim(),
      medicineName: (m['medicineName'] ?? '').toString().trim(),
      strength: (m['strength'] ?? '').toString().trim(),
      form: (m['form'] ?? 'tablet').toString().trim(),
      doseAmount: (m['doseAmount'] ?? '').toString().trim(),
      morningDose: (m['morningDose'] as num?) ?? 0,
      afternoonDose: (m['afternoonDose'] as num?) ?? 0,
      eveningDose: (m['eveningDose'] as num?) ?? 0,
      nightDose: (m['nightDose'] as num?) ?? 0,
      mealTiming: (m['mealTiming'] ?? 'afterMeal').toString().trim(),
      startDate: parseDt(m['startDate']),
      endDate: parseDt(m['endDate']),
      durationDays: (m['durationDays'] as num?)?.toInt() ?? 7,
      instructions: (m['instructions'] ?? '').toString().trim(),
      status: (m['status'] ?? 'active').toString().trim(),
      stopReason: m['stopReason']?.toString().trim(),
      createdAt: parseDt(m['createdAt']),
      enteredBy: m['enteredBy']?.toString().trim(),
    );
  }
}

/// Immutable snapshot of all resident personal, family, emergency, medical,
/// caregiver, and occupational details displayed in the Resident Detail view.
class ResidentProfileDetails {
  final int residentId;
  final String fullName;
  final String localizedDisplayName;
  final int age;
  final String gender;
  final String localizedGender;
  final String roomNo;
  final String elderHomeName;
  final int? educationYears;
  final String? bloodGroup;
  final String? homeGuardianName;
  final String? homeGuardianRelationship;
  final String? homeGuardianPhone;
  final String? emergencyContactName;
  final String? emergencyContactPhone;
  final String? medicalConditions;
  final String? allergies;
  final String? assignedCaregiverName;
  final String? pastOccupation;
  final String? additionalNotes;
  final List<String> activeMedications;
  final List<DoctorPrescriptionSummary> doctorPrescriptions;
  final bool isLoadingDoctorPrescriptions;

  const ResidentProfileDetails({
    required this.residentId,
    required this.fullName,
    required this.localizedDisplayName,
    required this.age,
    required this.gender,
    required this.localizedGender,
    required this.roomNo,
    required this.elderHomeName,
    this.educationYears,
    this.bloodGroup,
    this.homeGuardianName,
    this.homeGuardianRelationship,
    this.homeGuardianPhone,
    this.emergencyContactName,
    this.emergencyContactPhone,
    this.medicalConditions,
    this.allergies,
    this.assignedCaregiverName,
    this.pastOccupation,
    this.additionalNotes,
    this.activeMedications = const [],
    this.doctorPrescriptions = const [],
    this.isLoadingDoctorPrescriptions = false,
  });

  List<String> get parsedConditions {
    final raw = medicalConditions?.trim() ?? '';
    if (raw.isEmpty) return const [];
    return raw
        .split(RegExp(r'[,;\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  /// Counts how many of the 7 core caregiver profile fields are populated.
  int get completedCoreFieldCount {
    int count = 0;
    if (fullName.trim().isNotEmpty) count++;
    if (age > 0) count++;
    if (_hasText(homeGuardianName)) count++;
    if (_hasText(emergencyContactName) || _hasText(emergencyContactPhone)) {
      count++;
    }
    if (parsedConditions.isNotEmpty) count++;
    if (_hasText(assignedCaregiverName) &&
        assignedCaregiverName!.trim().toLowerCase() != 'assigned care team') {
      count++;
    }
    if (_hasText(pastOccupation)) count++;
    return count;
  }

  static bool _hasText(String? v) => v != null && v.trim().isNotEmpty;
}

/// Editable payload submitted to `PUT /api/residents/{id}/profile`.
class ResidentProfileUpdatePayload {
  final String fullName;
  final int age;
  final String gender;
  final String roomNumber;
  final int? educationYears;
  final String? bloodGroup;
  final String? homeGuardianName;
  final String? homeGuardianRelationship;
  final String? homeGuardianPhone;
  final String? emergencyContactName;
  final String? emergencyContactPhone;
  final String? medicalConditions;
  final String? allergies;
  final String? assignedCaregiverName;
  final String? pastOccupation;
  final String? additionalNotes;

  const ResidentProfileUpdatePayload({
    required this.fullName,
    required this.age,
    required this.gender,
    required this.roomNumber,
    this.educationYears,
    this.bloodGroup,
    this.homeGuardianName,
    this.homeGuardianRelationship,
    this.homeGuardianPhone,
    this.emergencyContactName,
    this.emergencyContactPhone,
    this.medicalConditions,
    this.allergies,
    this.assignedCaregiverName,
    this.pastOccupation,
    this.additionalNotes,
  });

  Map<String, dynamic> toJson() => {
        'fullName': fullName,
        'age': age,
        'gender': gender,
        'roomNumber': roomNumber,
        if (educationYears != null) 'educationYears': educationYears,
        'bloodGroup': bloodGroup ?? '',
        'homeGuardianName': homeGuardianName ?? '',
        'homeGuardianRelationship': homeGuardianRelationship ?? '',
        'homeGuardianPhone': homeGuardianPhone ?? '',
        'emergencyContactName': emergencyContactName ?? '',
        'emergencyContactPhone': emergencyContactPhone ?? '',
        'medicalConditions': medicalConditions ?? '',
        'allergies': allergies ?? '',
        'assignedCaregiverName': assignedCaregiverName ?? '',
        'pastOccupation': pastOccupation ?? '',
        'additionalNotes': additionalNotes ?? '',
      };

  factory ResidentProfileUpdatePayload.fromJson(Map<String, dynamic> json) {
    return ResidentProfileUpdatePayload(
      fullName: (json['fullName'] as String?) ?? '',
      age: (json['age'] as num?)?.toInt() ?? 75,
      gender: (json['gender'] as String?) ?? 'Senior Resident',
      roomNumber: (json['roomNumber'] as String?) ?? 'Room',
      educationYears: (json['educationYears'] as num?)?.toInt(),
      bloodGroup: json['bloodGroup'] as String?,
      homeGuardianName: json['homeGuardianName'] as String?,
      homeGuardianRelationship: json['homeGuardianRelationship'] as String?,
      homeGuardianPhone: json['homeGuardianPhone'] as String?,
      emergencyContactName: json['emergencyContactName'] as String?,
      emergencyContactPhone: json['emergencyContactPhone'] as String?,
      medicalConditions: json['medicalConditions'] as String?,
      allergies: json['allergies'] as String?,
      assignedCaregiverName: json['assignedCaregiverName'] as String?,
      pastOccupation: json['pastOccupation'] as String?,
      additionalNotes: json['additionalNotes'] as String?,
    );
  }
}

/// Result returned after saving profile changes.
class ResidentProfileSaveResult {
  final bool success;
  final bool savedToServer;
  final String message;

  const ResidentProfileSaveResult({
    required this.success,
    required this.savedToServer,
    required this.message,
  });
}

/// Lightweight local persistence fallback so caregivers never lose entered
/// elder profile fields even if the backend has not yet been restarted.
class ResidentProfileLocalCache {
  static String _key(int residentId) =>
      'carevora_resident_profile_v1_$residentId';

  static Future<void> save(
    int residentId,
    ResidentProfileUpdatePayload payload,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(residentId), jsonEncode(payload.toJson()));
    } catch (_) {
      // Non-critical cache failure
    }
  }

  static Future<Map<String, dynamic>?> load(int residentId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key(residentId));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (_) {
      // Ignore corrupt cache entries
    }
    return null;
  }

  static Future<void> clear(int residentId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(residentId));
    } catch (_) {
      // Ignore
    }
  }
}

/// Modern, interactive Bento-style bilingual Elder Dossier card displayed in
/// the Caregiver's Selected Resident Detail View.
class ResidentFullProfileCard extends StatefulWidget {
  final ResidentProfileDetails profile;
  final bool isSinhala;
  final bool canEdit;
  final String? loggedInCaregiverName;
  final Future<ResidentProfileSaveResult> Function(
    ResidentProfileUpdatePayload payload,
  )? onSaveProfile;

  const ResidentFullProfileCard({
    super.key,
    required this.profile,
    required this.isSinhala,
    required this.canEdit,
    this.loggedInCaregiverName,
    this.onSaveProfile,
  });

  @override
  State<ResidentFullProfileCard> createState() =>
      _ResidentFullProfileCardState();
}

class _ResidentFullProfileCardState extends State<ResidentFullProfileCard> {
  /// 0 = All Details, 1 = Emergency & Family, 2 = Medical & Health, 3 = Caregiver & Career
  int _activeFilterTab = 0;
  String? _copiedPhoneKey;

  ResidentProfileDetails get profile => widget.profile;
  bool get isSinhala => widget.isSinhala;
  bool get canEdit => widget.canEdit;

  bool _hasText(String? v) => v != null && v.trim().isNotEmpty;

  String _emptyLabel(String si, String en) => isSinhala ? si : en;

  String _initialsFromName(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Future<void> _copyPhone(BuildContext context, String phone, String key) async {
    await Clipboard.setData(ClipboardData(text: phone.trim()));
    if (!mounted) return;
    setState(() => _copiedPhoneKey = key);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          backgroundColor: const Color(0xFF0F766E),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isSinhala
                      ? 'දුරකථන අංකය පිටපත් කරන ලදී: $phone'
                      : 'Telephone number copied: $phone',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      );
    }
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _copiedPhoneKey == key) {
        setState(() => _copiedPhoneKey = null);
      }
    });
  }

  Future<void> _openEditor(BuildContext context) async {
    if (widget.onSaveProfile == null) return;
    final result = await showDialog<ResidentProfileSaveResult>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => _ResidentProfileEditorDialog(
        profile: profile,
        isSinhala: isSinhala,
        loggedInCaregiverName: widget.loggedInCaregiverName,
        onSaveProfile: widget.onSaveProfile!,
      ),
    );

    if (result != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          backgroundColor: result.success
              ? (result.savedToServer
                  ? const Color(0xFF059669)
                  : const Color(0xFFD97706))
              : const Color(0xFFDC2626),
          content: Text(result.message),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final completedCount = profile.completedCoreFieldCount;
    final double progress = (completedCount / 7).clamp(0.0, 1.0);
    final bool isComplete = completedCount >= 7;

    final bool showEmergency = _activeFilterTab == 0 || _activeFilterTab == 1;
    final bool showPersonal = _activeFilterTab == 0 || _activeFilterTab == 3;
    final bool showHomeGuardian = _activeFilterTab == 0 || _activeFilterTab == 1;
    final bool showCaregiver = _activeFilterTab == 0 || _activeFilterTab == 3;
    final bool showOccupation = _activeFilterTab == 0 || _activeFilterTab == 3;
    final bool showMedical = _activeFilterTab == 0 || _activeFilterTab == 2;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: const Color(0xFF4F46E5).withValues(alpha: 0.16),
          width: 1.25,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF312E81).withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: const Color(0xFF0D9488).withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(23),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Premium Brand Gradient Header Banner
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xFF312E81),
                    Color(0xFF4F46E5),
                    Color(0xFF0F766E),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact = constraints.maxWidth < 620;

                  final titleBlock = Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.30),
                          ),
                        ),
                        child: const Icon(
                          Icons.badge_outlined,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  isSinhala
                                      ? 'වැඩිහිටියාගේ සම්පූර්ණ විස්තර'
                                      : 'Resident Complete Profile',
                                  style: const TextStyle(
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isComplete
                                        ? const Color(0xFF10B981).withValues(alpha: 0.24)
                                        : Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: isComplete
                                          ? const Color(0xFF6EE7B7)
                                          : Colors.white.withValues(alpha: 0.32),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        isComplete
                                            ? Icons.verified_rounded
                                            : Icons.donut_large_rounded,
                                        size: 13,
                                        color: isComplete
                                            ? const Color(0xFFA7F3D0)
                                            : Colors.white,
                                      ),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          isSinhala
                                              ? (isComplete
                                                  ? 'සියලු විස්තර සම්පූර්ණයි'
                                                  : 'විස්තර $completedCount / 7 ඇතුළත්')
                                              : (isComplete
                                                  ? 'Profile Complete'
                                                  : '$completedCount / 7 Completed'),
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              isSinhala
                                  ? 'පෞද්ගලික, ගෙදර භාරකරු, හදිසි ඇමතුම්, සියලු රෝග, භාර Caregiver සහ රැකියා පසුබිම'
                                  : 'Personal identity, family guardian, SOS contact, medical conditions, assigned caregiver & career',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.white.withValues(alpha: 0.88),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 9),
                            // Visual Completeness Bar
                            Row(
                              children: [
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: LinearProgressIndicator(
                                      value: progress,
                                      minHeight: 5,
                                      backgroundColor:
                                          Colors.white.withValues(alpha: 0.2),
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        isComplete
                                            ? const Color(0xFF34D399)
                                            : const Color(0xFFFDE68A),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  '${(progress * 100).round()}%',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white.withValues(alpha: 0.92),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  );

                  final editButton = canEdit && widget.onSaveProfile != null
                      ? Material(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            onTap: () => _openEditor(context),
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 15,
                                vertical: 11,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.14),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.edit_note_rounded,
                                    size: 18,
                                    color: Color(0xFF4F46E5),
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      isSinhala
                                          ? 'විස්තර යාවත්කාලීන කරන්න'
                                          : 'Edit Elder Details',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF1E1B4B),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      : null;

                  if (isCompact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleBlock,
                        if (editButton != null) ...[
                          const SizedBox(height: 14),
                          editButton,
                        ],
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: titleBlock),
                      if (editButton != null) ...[
                        const SizedBox(width: 16),
                        editButton,
                      ],
                    ],
                  );
                },
              ),
            ),

            // Quick Section Navigation Bar (1-Tap Caregiver Focus Pills)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: const BoxDecoration(
                color: Color(0xFFF8F9FE),
                border: Border(
                  bottom: BorderSide(color: Color(0xFFECEAF8)),
                ),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildFilterPill(
                    index: 0,
                    icon: Icons.dashboard_customize_outlined,
                    label: isSinhala ? 'සියලු විස්තර' : 'All Details',
                    activeColor: const Color(0xFF4F46E5),
                  ),
                  _buildFilterPill(
                    index: 1,
                    icon: Icons.phone_in_talk_rounded,
                    label: isSinhala ? 'හදිසි හා පවුලේ' : 'Emergency & Family',
                    activeColor: const Color(0xFFDC2626),
                  ),
                  _buildFilterPill(
                    index: 2,
                    icon: Icons.medical_information_outlined,
                    label: isSinhala
                        ? 'රෝග සහ සෞඛ්‍ය (${profile.parsedConditions.length})'
                        : 'Medical (${profile.parsedConditions.length})',
                    activeColor: const Color(0xFFBE185D),
                  ),
                  _buildFilterPill(
                    index: 3,
                    icon: Icons.badge_outlined,
                    label: isSinhala ? 'පෞද්ගලික හා රැකියා' : 'Identity & Career',
                    activeColor: const Color(0xFF0F766E),
                  ),
                ],
              ),
            ),

            // Modern Bento Body
            Padding(
              padding: const EdgeInsets.all(20),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Column(
                  key: ValueKey<int>(_activeFilterTab),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. SOS Emergency Contact Hero Strip
                    if (showEmergency) ...[
                      _buildEmergencyContactBanner(context),
                      const SizedBox(height: 16),
                    ],

                    // 2. Bento 2-Column Responsive Cards
                    if (showPersonal || showHomeGuardian || showCaregiver || showOccupation)
                      LayoutBuilder(
                        builder: (context, gridBox) {
                          final isTwoCol = gridBox.maxWidth >= 680;
                          final cards = <Widget>[
                            if (showPersonal) _buildPersonalDetailsCard(),
                            if (showHomeGuardian) _buildHomeGuardianCard(context),
                            if (showCaregiver) _buildAssignedCaregiverCard(),
                            if (showOccupation) _buildPastOccupationCard(),
                          ];

                          if (!isTwoCol || cards.length == 1) {
                            return Column(
                              children: [
                                for (int i = 0; i < cards.length; i++) ...[
                                  if (i > 0) const SizedBox(height: 14),
                                  cards[i],
                                ],
                              ],
                            );
                          }

                          final rows = <Widget>[];
                          for (int i = 0; i < cards.length; i += 2) {
                            if (i > 0) rows.add(const SizedBox(height: 14));
                            if (i + 1 < cards.length) {
                              rows.add(
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: cards[i]),
                                    const SizedBox(width: 14),
                                    Expanded(child: cards[i + 1]),
                                  ],
                                ),
                              );
                            } else {
                              rows.add(cards[i]);
                            }
                          }
                          return Column(children: rows);
                        },
                      ),

                    // 3. Full-Width Medical & Health Dossier
                    if (showMedical) ...[
                      if (showEmergency ||
                          showPersonal ||
                          showHomeGuardian ||
                          showCaregiver ||
                          showOccupation)
                        const SizedBox(height: 16),
                      _buildMedicalProfileCard(),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterPill({
    required int index,
    required IconData icon,
    required String label,
    required Color activeColor,
  }) {
    final isSelected = _activeFilterTab == index;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: () => setState(() => _activeFilterTab = index),
        borderRadius: BorderRadius.circular(24),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7.5),
          decoration: BoxDecoration(
            color: isSelected ? activeColor : Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isSelected ? activeColor : const Color(0xFFE2E8F0),
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: activeColor.withValues(alpha: 0.24),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14.5,
                color: isSelected ? Colors.white : activeColor,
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
      ),
    );
  }

  Widget _buildEmergencyContactBanner(BuildContext context) {
    final hasEmergencyName = _hasText(profile.emergencyContactName);
    final hasEmergencyPhone = _hasText(profile.emergencyContactPhone);
    final hasAny = hasEmergencyName || hasEmergencyPhone;
    final isCopied = _copiedPhoneKey == 'emergency';

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFEF2F2), Color(0xFFFFF7F7), Color(0xFFFFF1F2)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFCA5A5), width: 1.3),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFDC2626).withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 4,
              width: double.infinity,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFDC2626), Color(0xFFF97316)],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: LayoutBuilder(
                builder: (context, box) {
                      final isNarrow = box.maxWidth < 520;

                      final leftContent = Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFFEF4444), Color(0xFFDC2626)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFFDC2626)
                                      .withValues(alpha: 0.28),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.phone_in_talk_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 7,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFDC2626),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'SOS',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.white,
                                          letterSpacing: 0.6,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      isSinhala
                                          ? 'හදිසි අවස්ථාවකදී ඇමතිය යුතු භාරකරු'
                                          : 'Emergency Contact Guardian',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF991B1B),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                if (!hasAny)
                                  Text(
                                    isSinhala
                                        ? 'හදිසි භාරකරුගේ නම සහ දුරකථන අංකය තවම ඇතුළත් කර නැත.'
                                        : 'No emergency guardian name or phone recorded yet.',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: Color(0xFFB91C1C),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  )
                                else
                                  Text(
                                    hasEmergencyName
                                        ? profile.emergencyContactName!.trim()
                                        : _emptyLabel(
                                            'භාරකරුගේ නම සඳහන් කර නැත',
                                            'Emergency guardian name not set',
                                          ),
                                    style: const TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF7F1D1D),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      );

                      final phoneAction = hasEmergencyPhone
                          ? Material(
                              color: isCopied
                                  ? const Color(0xFFECFDF5)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              child: InkWell(
                                onTap: () => _copyPhone(
                                  context,
                                  profile.emergencyContactPhone!.trim(),
                                  'emergency',
                                ),
                                borderRadius: BorderRadius.circular(14),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isCopied
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFFEF4444),
                                      width: 1.3,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: (isCopied
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFFDC2626))
                                            .withValues(alpha: 0.12),
                                        blurRadius: 8,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        isCopied
                                            ? Icons.check_circle_rounded
                                            : Icons.call_rounded,
                                        size: 17,
                                        color: isCopied
                                            ? const Color(0xFF059669)
                                            : const Color(0xFFDC2626),
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          profile.emergencyContactPhone!.trim(),
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                            color: isCopied
                                                ? const Color(0xFF065F46)
                                                : const Color(0xFF991B1B),
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isCopied
                                              ? const Color(0xFFD1FAE5)
                                              : const Color(0xFFFEE2E2),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          isCopied
                                              ? (isSinhala ? 'පිටපත් විය' : 'Copied')
                                              : (isSinhala ? 'Copy' : 'Copy'),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: isCopied
                                                ? const Color(0xFF047857)
                                                : const Color(0xFFB91C1C),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : (canEdit && widget.onSaveProfile != null
                              ? ElevatedButton.icon(
                                  onPressed: () => _openEditor(context),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFDC2626),
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  icon: const Icon(Icons.add_call, size: 16),
                                  label: Text(
                                    isSinhala
                                        ? 'හදිසි අංකය එක් කරන්න'
                                        : 'Add Emergency Phone',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink());

                      if (isNarrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            leftContent,
                            if (hasEmergencyPhone ||
                                (canEdit && widget.onSaveProfile != null)) ...[
                              const SizedBox(height: 12),
                              phoneAction,
                            ],
                          ],
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(child: leftContent),
                          const SizedBox(width: 14),
                          phoneAction,
                        ],
                      );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPersonalDetailsCard() {
    final bool showOriginalSubName =
        profile.localizedDisplayName.trim() != profile.fullName.trim();

    return _buildBentoCard(
      icon: Icons.person_outline_rounded,
      accentColor: const Color(0xFF4F46E5),
      softBg: const Color(0xFFFAF9FF),
      borderColor: const Color(0xFFE0E7FF),
      title: isSinhala ? 'පෞද්ගලික තොරතුරු' : 'Personal Identity',
      subtitle: isSinhala ? 'වැඩිහිටියාගේ මූලික විස්තර' : 'Core resident details',
      minHeight: 205,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Full Name Highlight Tile
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: const Color(0xFFE0E7FF)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isSinhala ? 'සම්පූර්ණ නම (Full Name)' : 'Full Name',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  showOriginalSubName
                      ? '${profile.localizedDisplayName} (${profile.fullName})'
                      : profile.fullName,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.navy,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Clean Mini-Attribute Tiles
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildMiniStatTile(
                icon: Icons.cake_outlined,
                color: const Color(0xFF0F766E),
                bg: const Color(0xFFF0FDFA),
                label: isSinhala ? 'වයස' : 'Age',
                value: isSinhala ? 'වසර ${profile.age}' : '${profile.age} yrs',
              ),
              _buildMiniStatTile(
                icon: Icons.wc_rounded,
                color: const Color(0xFF4338CA),
                bg: const Color(0xFFEEF2FF),
                label: isSinhala ? 'ස්ත්‍රී / පුරුෂ' : 'Gender',
                value: profile.localizedGender,
              ),
              _buildMiniStatTile(
                icon: Icons.meeting_room_outlined,
                color: const Color(0xFF6D28D9),
                bg: const Color(0xFFF5F3FF),
                label: isSinhala ? 'කාමරය' : 'Room',
                value: profile.roomNo,
              ),
              if (_hasText(profile.bloodGroup))
                _buildMiniStatTile(
                  icon: Icons.bloodtype_outlined,
                  color: const Color(0xFFDC2626),
                  bg: const Color(0xFFFEF2F2),
                  label: isSinhala ? 'රුධිර වර්ගය' : 'Blood',
                  value: profile.bloodGroup!.trim(),
                ),
              if (profile.educationYears != null)
                _buildMiniStatTile(
                  icon: Icons.school_outlined,
                  color: const Color(0xFFB45309),
                  bg: const Color(0xFFFFFBEB),
                  label: isSinhala ? 'අධ්‍යාපනය' : 'Education',
                  value: isSinhala
                      ? 'වසර ${profile.educationYears}'
                      : '${profile.educationYears} yrs',
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHomeGuardianCard(BuildContext context) {
    final hasName = _hasText(profile.homeGuardianName);
    final hasRelation = _hasText(profile.homeGuardianRelationship);
    final hasPhone = _hasText(profile.homeGuardianPhone);
    final isCopied = _copiedPhoneKey == 'home_guardian';

    return _buildBentoCard(
      icon: Icons.family_restroom_rounded,
      accentColor: const Color(0xFF0D9488),
      softBg: const Color(0xFFF0FDFA),
      borderColor: const Color(0xFFCCFBF1),
      title: isSinhala ? 'ගෙදර භාරකරු' : 'Home / Family Guardian',
      subtitle: isSinhala ? 'පවුලේ ප්‍රධාන භාරකරු' : 'Primary family representative',
      minHeight: 205,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFCCFBF1)),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: hasName
                          ? const [Color(0xFF0D9488), Color(0xFF14B8A6)]
                          : const [Color(0xFFCBD5E1), Color(0xFF94A3B8)],
                    ),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    hasName
                        ? _initialsFromName(profile.homeGuardianName!)
                        : '?',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasName
                            ? profile.homeGuardianName!.trim()
                            : _emptyLabel(
                                'ගෙදර භාරකරු ඇතුළත් කර නැත',
                                'Home guardian not recorded',
                              ),
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight:
                              hasName ? FontWeight.w800 : FontWeight.w600,
                          color: hasName ? AppColors.navy : AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDFA),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFF99F6E4)),
                        ),
                        child: Text(
                          hasRelation
                              ? (isSinhala
                                  ? 'ඥාතිත්වය: ${profile.homeGuardianRelationship!.trim()}'
                                  : profile.homeGuardianRelationship!.trim())
                              : _emptyLabel(
                                  'ඥාතිත්වය සඳහන් නැත',
                                  'Relationship not specified',
                                ),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F766E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (hasPhone) ...[
            const SizedBox(height: 10),
            InkWell(
              onTap: () => _copyPhone(
                context,
                profile.homeGuardianPhone!.trim(),
                'home_guardian',
              ),
              borderRadius: BorderRadius.circular(11),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: isCopied ? const Color(0xFFECFDF5) : Colors.white,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: isCopied
                        ? const Color(0xFF10B981)
                        : const Color(0xFF5EEAD4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isCopied
                          ? Icons.check_circle_rounded
                          : Icons.phone_outlined,
                      size: 15,
                      color: const Color(0xFF0F766E),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        profile.homeGuardianPhone!.trim(),
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Icon(
                      isCopied ? Icons.done_all_rounded : Icons.copy_rounded,
                      size: 13.5,
                      color: const Color(0xFF0F766E),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAssignedCaregiverCard() {
    final cgName = profile.assignedCaregiverName?.trim();
    final hasCaregiver = cgName != null &&
        cgName.isNotEmpty &&
        cgName.toLowerCase() != 'assigned care team';

    return _buildBentoCard(
      icon: Icons.volunteer_activism_outlined,
      accentColor: const Color(0xFF7C3AED),
      softBg: const Color(0xFFF5F3FF),
      borderColor: const Color(0xFFDDD6FE),
      title: isSinhala ? 'වැඩිහිටියා භාර Caregiver' : 'Assigned Caregiver',
      subtitle: isSinhala ? 'දෛනික රැකවරණය භාර නිලධාරියා' : 'Dedicated care specialist',
      minHeight: 162,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFDDD6FE)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: hasCaregiver
                      ? const [Color(0xFF6D28D9), Color(0xFF4F46E5)]
                      : const [Color(0xFFCBD5E1), Color(0xFF94A3B8)],
                ),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                hasCaregiver ? _initialsFromName(cgName) : 'CG',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasCaregiver
                        ? cgName
                        : _emptyLabel(
                            'භාර Caregiver සඳහන් නැත',
                            'Not specifically assigned',
                          ),
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight:
                          hasCaregiver ? FontWeight.w800 : FontWeight.w600,
                      color: hasCaregiver ? AppColors.navy : AppColors.muted,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      const Icon(
                        Icons.home_work_outlined,
                        size: 13,
                        color: Color(0xFF7C3AED),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          profile.elderHomeName,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF6D28D9),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPastOccupationCard() {
    final hasOccupation = _hasText(profile.pastOccupation);

    return _buildBentoCard(
      icon: Icons.work_history_outlined,
      accentColor: const Color(0xFFD97706),
      softBg: const Color(0xFFFFFBEB),
      borderColor: const Color(0xFFFDE68A),
      title: isSinhala
          ? 'පෙර කළ රැකියාව සහ පසුබිම'
          : 'Past Occupation & Life Work',
      subtitle: isSinhala
          ? 'වැඩිහිටියාගේ වෘත්තීය අත්දැකීම්'
          : 'Career & occupational heritage',
      minHeight: 162,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasOccupation
                ? const Color(0xFFFCD34D).withValues(alpha: 0.85)
                : AppColors.border,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 3.5,
                width: double.infinity,
                color: hasOccupation
                    ? const Color(0xFFF59E0B)
                    : const Color(0xFFCBD5E1),
              ),
              Padding(
                padding: const EdgeInsets.all(13),
                child: Text(
                  hasOccupation
                      ? profile.pastOccupation!.trim()
                      : _emptyLabel(
                          'වැඩිහිටියා කළ රැකියා විස්තර තවම ඇතුළත් කර නැත.',
                          'No past occupation or career details recorded yet.',
                        ),
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    fontWeight:
                        hasOccupation ? FontWeight.w700 : FontWeight.w500,
                    color: hasOccupation ? AppColors.navy : AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMedicalProfileCard() {
    final conditions = profile.parsedConditions;
    final hasAllergies = _hasText(profile.allergies);
    final hasMeds = profile.activeMedications.isNotEmpty;
    final hasNotes = _hasText(profile.additionalNotes);

    return _buildBentoCard(
      icon: Icons.medical_information_outlined,
      accentColor: const Color(0xFFBE185D),
      softBg: const Color(0xFFFDF2F8),
      borderColor: const Color(0xFFFBCFE8),
      title: isSinhala
          ? 'වැඩිහිටියාට තිබෙන සියලුම රෝග / ලෙඩරෝග සහ සෞඛ්‍ය සටහන්'
          : 'Medical Conditions, Allergies & Health Dossier',
      subtitle: isSinhala
          ? 'හඳුනාගත් රෝගී තත්ත්ව, අසාත්මිකතා, ඖෂධ සහ සත්කාර උපදෙස්'
          : 'Diagnosed illnesses, allergies, active prescriptions & care notes',
      trailingBadge: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFF472B6)),
        ),
        child: Text(
          isSinhala
              ? 'රෝග ${conditions.length}'
              : '${conditions.length} ${conditions.length == 1 ? 'Condition' : 'Conditions'}',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Color(0xFFBE185D),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (conditions.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: const Color(0xFFF9A8D4)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: Color(0xFFDB2777),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      isSinhala
                          ? 'රෝගී තත්ත්වයන් තවම ඇතුළත් කර නැත — ඇතුළත් කිරීමට ඉහත "විස්තර යාවත්කාලීන කරන්න" ඔබන්න.'
                          : 'No medical conditions recorded yet — click "Edit Elder Details" above to add them.',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Wrap(
              spacing: 9,
              runSpacing: 9,
              children: conditions.map((cond) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFF472B6)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFBE185D).withValues(alpha: 0.07),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFCE7F3),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.local_hospital_rounded,
                          size: 13,
                          color: Color(0xFFDB2777),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          cond,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF831843),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          if (hasAllergies) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: const Color(0xFFFCD34D)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: Color(0xFFD97706),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: const TextStyle(
                          fontSize: 13,
                          color: Color(0xFF92400E),
                          height: 1.45,
                        ),
                        children: [
                          TextSpan(
                            text: isSinhala
                                ? 'අසාත්මිකතා (Allergies): '
                                : 'Allergies: ',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          TextSpan(
                            text: profile.allergies!.trim(),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          // Auto-Filled Doctor Prescribing Details (Doctor, Prescribed Medicines,
          // Last Check Date & Time, Days Until Next Review, Doctor Recommendations)
          const SizedBox(height: 16),
          _buildAutoFilledDoctorPrescribingSection(hasLegacyMeds: hasMeds),
          if (hasNotes) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: const Color(0xFFE0E7FF)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(
                      Icons.notes_rounded,
                      size: 16,
                      color: AppColors.primaryDeep,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isSinhala ? 'විශේෂ සත්කාර සටහන්' : 'Special Care Notes',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primaryDeep,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          profile.additionalNotes!.trim(),
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.body,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAutoFilledDoctorPrescribingSection({
    required bool hasLegacyMeds,
  }) {
    final rxList = profile.doctorPrescriptions;
    final activeRx = rxList.where((r) => r.isActive).toList();
    final sortedRx = [
      ...activeRx,
      ...rxList.where((r) => !r.isActive),
    ];

    // Attending doctor(s) from prescriptions (latest first)
    final uniqueDoctors = <String>[];
    for (final rx in rxList) {
      final doc = rx.doctorName.trim();
      if (doc.isNotEmpty && !uniqueDoctors.contains(doc)) {
        uniqueDoctors.add(doc);
      }
    }

    // Latest doctor check timestamp (newest createdAt / startDate)
    DoctorPrescriptionSummary? latestRx;
    for (final rx in rxList) {
      final rxDt = rx.createdAt ?? rx.startDate;
      final curDt = latestRx?.createdAt ?? latestRx?.startDate;
      if (latestRx == null ||
          (rxDt != null && (curDt == null || rxDt.isAfter(curDt)))) {
        latestRx = rx;
      }
    }

    // Next follow-up review date from active prescriptions (nearest upcoming, else earliest overdue)
    DoctorPrescriptionSummary? nextReviewRx;
    final reviewPool = activeRx.isNotEmpty ? activeRx : rxList;
    for (final rx in reviewPool) {
      final days = rx.daysUntilNextReview();
      if (days == null) continue;
      if (nextReviewRx == null) {
        nextReviewRx = rx;
      } else {
        final curDays = nextReviewRx.daysUntilNextReview() ?? 99999;
        if (days >= 0 && curDays >= 0) {
          if (days < curDays) nextReviewRx = rx;
        } else if (days >= 0 && curDays < 0) {
          nextReviewRx = rx;
        } else if (days < 0 && curDays < 0) {
          if (days > curDays) nextReviewRx = rx;
        }
      }
    }

    final int? nextDays = nextReviewRx?.daysUntilNextReview();
    final Color reviewColor = nextDays == null
        ? const Color(0xFF0F766E)
        : (nextDays < 0
            ? const Color(0xFFDC2626)
            : (nextDays <= 2
                ? const Color(0xFFD97706)
                : const Color(0xFF059669)));
    final Color reviewBg = nextDays == null
        ? const Color(0xFFF0FDFA)
        : (nextDays < 0
            ? const Color(0xFFFEF2F2)
            : (nextDays <= 2
                ? const Color(0xFFFFFBEB)
                : const Color(0xFFECFDF5)));

    // Collect doctor recommendations / instructions across all prescriptions
    final recommendations = <Map<String, String>>[];
    for (final rx in sortedRx) {
      if (rx.instructions.trim().isNotEmpty) {
        recommendations.add({
          'doctor': rx.doctorName,
          'medicine': rx.strength.isNotEmpty
              ? '${rx.medicineName} ${rx.strength}'
              : rx.medicineName,
          'text': rx.instructions.trim(),
          'type': 'instruction',
        });
      }
      if (!rx.isActive &&
          rx.stopReason != null &&
          rx.stopReason!.trim().isNotEmpty) {
        recommendations.add({
          'doctor': rx.doctorName,
          'medicine': rx.medicineName,
          'text': isSinhala
              ? 'ඖෂධය නතර කිරීමේ හේතුව: ${rx.stopReason!.trim()}'
              : 'Stop reason: ${rx.stopReason!.trim()}',
          'type': 'stopped',
        });
      }
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF0D9488).withValues(alpha: 0.28),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F766E).withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF0D9488), Color(0xFF4F46E5)],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.medical_services_outlined,
                  size: 17,
                  color: Colors.white,
                ),
              ),
              Text(
                isSinhala
                    ? 'වෛද්‍ය පරීක්ෂණ, නියම කළ ඖෂධ සහ වෛද්‍ය නිර්දේශ'
                    : 'Doctor Prescriptions, Last Review & Clinical Instructions',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F766E),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDFA),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF99F6E4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.sync_rounded,
                      size: 12,
                      color: Color(0xFF0F766E),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        isSinhala
                            ? 'වෛද්‍ය බෙහෙත් පිටුවෙන් ස්වයංක්‍රීයව'
                            : 'Auto-Filled from Doctor Prescribing',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F766E),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),

          if (profile.isLoadingDoctorPrescriptions && rxList.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF0D9488),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isSinhala
                          ? 'වෛද්‍ය බෙහෙත් පිටුවෙන් තොරතුරු ලබාගනිමින්...'
                          : 'Syncing doctor prescribing records...',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else if (rxList.isNotEmpty) ...[
            // 1. 3 Key Clinical Summary Tiles: Doctor, Last Checked Date/Time, Next Review Countdown
            LayoutBuilder(
              builder: (context, summaryBox) {
                final doctorTile = _buildDoctorClinicalTile(
                  icon: Icons.person_search_rounded,
                  color: const Color(0xFF4F46E5),
                  bg: const Color(0xFFEEF2FF),
                  label: isSinhala
                      ? 'පරීක්ෂා කළ වෛද්‍යවරයා'
                      : 'Attending Doctor',
                  value: uniqueDoctors.isNotEmpty
                      ? uniqueDoctors.join(', ')
                      : (isSinhala ? 'වෛද්‍යවරයා' : 'Doctor'),
                );
                final lastCheckTile = _buildDoctorClinicalTile(
                  icon: Icons.event_available_rounded,
                  color: const Color(0xFF0284C7),
                  bg: const Color(0xFFF0F9FF),
                  label: isSinhala
                      ? 'අවසන් වරට පරීක්ෂා කළ දිනය හා වේලාව'
                      : 'Last Checked Date & Time',
                  value: latestRx != null
                      ? latestRx.formattedCheckedDateTime(isSinhala)
                      : (isSinhala ? 'සඳහන් නැත' : 'Not recorded'),
                );
                final followUpTile = _buildDoctorClinicalTile(
                  icon: Icons.calendar_month_rounded,
                  color: reviewColor,
                  bg: reviewBg,
                  label: isSinhala
                      ? 'නැවත වෛද්‍යවරයාට පෙන්විය යුත්තේ'
                      : 'Next Doctor Follow-Up',
                  value: nextReviewRx != null
                      ? nextReviewRx.formattedFollowUp(isSinhala)
                      : (isSinhala ? 'සඳහන් නැත' : 'Not scheduled'),
                );

                if (summaryBox.maxWidth < 640) {
                  return Column(
                    children: [
                      doctorTile,
                      const SizedBox(height: 8),
                      lastCheckTile,
                      const SizedBox(height: 8),
                      followUpTile,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: doctorTile),
                    const SizedBox(width: 10),
                    Expanded(child: lastCheckTile),
                    const SizedBox(width: 10),
                    Expanded(child: followUpTile),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),

            // 2. Doctor Prescribed Medicines Detailed List
            Text(
              isSinhala
                  ? 'වෛද්‍යවරයා නියම කළ ඖෂධ (${sortedRx.length}):'
                  : 'Prescribed Medicines (${sortedRx.length}):',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F766E),
              ),
            ),
            const SizedBox(height: 8),
            Column(
              children: sortedRx.map((rx) {
                final isAct = rx.isActive;
                final startStr = rx.startDate != null
                    ? DoctorPrescriptionSummary.formatDateOnly(rx.startDate!)
                    : '';
                final endStr = rx.effectiveEndDate != null
                    ? DoctorPrescriptionSummary.formatDateOnly(rx.effectiveEndDate!)
                    : '';
                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isAct
                        ? const Color(0xFFF0FDFA)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: isAct
                          ? const Color(0xFF99F6E4)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Icon(
                            Icons.medication_rounded,
                            size: 17,
                            color: isAct
                                ? const Color(0xFF0D9488)
                                : AppColors.muted,
                          ),
                          Text(
                            rx.strength.isNotEmpty
                                ? '${rx.medicineName} ${rx.strength}'
                                : rx.medicineName,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: isAct
                                  ? const Color(0xFF115E59)
                                  : AppColors.muted,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isAct
                                    ? const Color(0xFF5EEAD4)
                                    : const Color(0xFFCBD5E1),
                              ),
                            ),
                            child: Text(
                              rx.doseAmount.isNotEmpty
                                  ? '${rx.doseAmount} • ${rx.formattedForm(isSinhala)}'
                                  : rx.formattedForm(isSinhala),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.navy,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: isAct
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              isAct
                                  ? (isSinhala ? 'සක්‍රීයයි' : 'Active')
                                  : (isSinhala ? 'නතර කළා' : rx.status),
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: isAct
                                    ? const Color(0xFF15803D)
                                    : AppColors.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 12,
                        runSpacing: 5,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.schedule_rounded,
                                size: 13.5,
                                color: Color(0xFF0F766E),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  rx.formattedSchedule(isSinhala),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.navy,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.date_range_rounded,
                                size: 13.5,
                                color: Color(0xFF4F46E5),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  startStr.isNotEmpty && endStr.isNotEmpty
                                      ? (isSinhala
                                          ? 'දින ${rx.durationDays} ($startStr → $endStr) • ${rx.formattedFollowUp(isSinhala)}'
                                          : '${rx.durationDays} days ($startStr → $endStr) • ${rx.formattedFollowUp(isSinhala)}')
                                      : rx.formattedFollowUp(isSinhala),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF4338CA),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        isSinhala
                            ? 'වෛද්‍ය: ${rx.doctorName} • පරීක්ෂා කළේ: ${rx.formattedCheckedDateTime(true)}'
                            : 'Doctor: ${rx.doctorName} • Checked: ${rx.formattedCheckedDateTime(false)}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),

            // 3. Doctor Recommendations & Clinical Instructions Box
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: const Color(0xFFF5F3FF),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: const Color(0xFFDDD6FE)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.assignment_turned_in_outlined,
                        size: 16,
                        color: Color(0xFF6D28D9),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          isSinhala
                              ? 'වෛද්‍යවරයාගේ නිර්දේශ සහ උපදෙස් (Doctor Recommendations)'
                              : "Doctor's Recommendations & Instructions",
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF5B21B6),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (recommendations.isEmpty)
                    Text(
                      isSinhala
                          ? 'අමතර විශේෂ උපදෙස් සටහන් කර නැත — නියම කළ මාත්‍රාව සහ ආහාර වේලාවට අනුව ඖෂධ ලබා දෙන්න.'
                          : 'No extra written notes — follow the prescribed dose schedule and meal timing above.',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.body,
                        fontWeight: FontWeight.w500,
                      ),
                    )
                  else
                    Column(
                      children: recommendations.map((rec) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 5),
                                child: Icon(
                                  Icons.circle,
                                  size: 6,
                                  color: Color(0xFF7C3AED),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: RichText(
                                  text: TextSpan(
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.navy,
                                      height: 1.45,
                                    ),
                                    children: [
                                      TextSpan(
                                        text: '${rec['medicine']} (${rec['doctor']}): ',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF4C1D95),
                                        ),
                                      ),
                                      TextSpan(
                                        text: rec['text'],
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),
          ] else if (hasLegacyMeds) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: profile.activeMedications.map((med) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDFA),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF99F6E4)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.medication_outlined,
                        size: 15,
                        color: Color(0xFF0D9488),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          med,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF115E59),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ] else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(
                isSinhala
                    ? 'වෛද්‍ය බෙහෙත් (Doctor Prescribing) පිටුවේ මෙම වැඩිහිටියාට ඖෂධ නියම කළ විගස, පරීක්ෂා කළ වෛද්‍යවරයා, ඖෂධ, අවසන් පරීක්ෂණ දිනය/වේලාව, නැවත පරීක්ෂා කළ යුතු දින ගණන සහ වෛද්‍ය නිර්දේශ මෙහි ස්වයංක්‍රීයව දිස්වේ.'
                    : 'Once medicines are prescribed on the Doctor Prescribing page for this resident, the attending doctor, prescribed medicines, check date/time, follow-up countdown, and doctor instructions will auto-fill here.',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.muted,
                  height: 1.45,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDoctorClinicalTile({
    required IconData icon,
    required Color color,
    required Color bg,
    required String label,
    required String value,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: color.withValues(alpha: 0.85),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: color,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBentoCard({
    required IconData icon,
    required Color accentColor,
    required Color softBg,
    required Color borderColor,
    required String title,
    required String subtitle,
    Widget? trailingBadge,
    double? minHeight,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      constraints: minHeight != null ? BoxConstraints(minHeight: minHeight) : null,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: softBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: accentColor.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: accentColor.withValues(alpha: 0.22)),
                ),
                child: Icon(icon, size: 19, color: accentColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: accentColor,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: AppColors.muted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (trailingBadge != null) ...[
                const SizedBox(width: 8),
                trailingBadge,
              ],
            ],
          ),
          const SizedBox(height: 13),
          child,
        ],
      ),
    );
  }

  Widget _buildMiniStatTile({
    required IconData icon,
    required Color color,
    required Color bg,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 7),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: color.withValues(alpha: 0.8),
                ),
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Modal dialog allowing Caregivers / Doctors / Admins to add or update all
/// personal, family guardian, emergency contact, illness, caregiver, and career
/// information for the selected resident.
class _ResidentProfileEditorDialog extends StatefulWidget {
  final ResidentProfileDetails profile;
  final bool isSinhala;
  final String? loggedInCaregiverName;
  final Future<ResidentProfileSaveResult> Function(
    ResidentProfileUpdatePayload payload,
  ) onSaveProfile;

  const _ResidentProfileEditorDialog({
    required this.profile,
    required this.isSinhala,
    required this.loggedInCaregiverName,
    required this.onSaveProfile,
  });

  @override
  State<_ResidentProfileEditorDialog> createState() =>
      _ResidentProfileEditorDialogState();
}

class _ResidentProfileEditorDialogState
    extends State<_ResidentProfileEditorDialog> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _fullNameCtrl;
  late final TextEditingController _ageCtrl;
  late final TextEditingController _roomCtrl;
  late final TextEditingController _eduCtrl;
  late final TextEditingController _homeGuardianNameCtrl;
  late final TextEditingController _homeGuardianRelCtrl;
  late final TextEditingController _homeGuardianPhoneCtrl;
  late final TextEditingController _emergencyNameCtrl;
  late final TextEditingController _emergencyPhoneCtrl;
  late final TextEditingController _conditionsCtrl;
  late final TextEditingController _allergiesCtrl;
  late final TextEditingController _caregiverCtrl;
  late final TextEditingController _occupationCtrl;
  late final TextEditingController _notesCtrl;

  late String _selectedGender;
  late String _selectedBloodGroup;
  bool _isSaving = false;

  static const List<Map<String, String>> _commonIllnesses = [
    {'si': 'දියවැඩියාව (Diabetes)', 'en': 'Diabetes'},
    {'si': 'අධි රුධිර පීඩනය (Hypertension)', 'en': 'Hypertension'},
    {'si': 'කොලෙස්ටරෝල් (High Cholesterol)', 'en': 'High Cholesterol'},
    {'si': 'හෘද රෝග (Heart Disease)', 'en': 'Heart Disease'},
    {'si': 'ඇදුම (Asthma)', 'en': 'Asthma'},
    {'si': 'සන්ධි වේදනා (Arthritis)', 'en': 'Arthritis'},
    {'si': 'තයිරොයිඩ් (Thyroid)', 'en': 'Thyroid Disorder'},
    {'si': 'පෙනීමේ දුර්වලතා (Vision Impairment)', 'en': 'Vision Impairment'},
    {'si': 'ශ්‍රවණ දුර්වලතා (Hearing Loss)', 'en': 'Hearing Impairment'},
    {'si': 'අමතක වීමේ තත්ත්වය (Memory Loss)', 'en': 'Memory Impairment'},
  ];

  static const List<String> _bloodGroups = [
    '',
    'O+',
    'O-',
    'A+',
    'A-',
    'B+',
    'B-',
    'AB+',
    'AB-',
  ];

  @override
  void initState() {
    super.initState();
    final p = widget.profile;
    _fullNameCtrl = TextEditingController(text: p.fullName);
    _ageCtrl = TextEditingController(text: p.age.toString());
    _roomCtrl = TextEditingController(text: p.roomNo);
    _eduCtrl = TextEditingController(
      text: p.educationYears != null ? p.educationYears.toString() : '',
    );
    _homeGuardianNameCtrl =
        TextEditingController(text: p.homeGuardianName ?? '');
    _homeGuardianRelCtrl =
        TextEditingController(text: p.homeGuardianRelationship ?? '');
    _homeGuardianPhoneCtrl =
        TextEditingController(text: p.homeGuardianPhone ?? '');
    _emergencyNameCtrl =
        TextEditingController(text: p.emergencyContactName ?? '');
    _emergencyPhoneCtrl =
        TextEditingController(text: p.emergencyContactPhone ?? '');
    _conditionsCtrl = TextEditingController(text: p.medicalConditions ?? '');
    _allergiesCtrl = TextEditingController(text: p.allergies ?? '');
    final initialCaregiver =
        (p.assignedCaregiverName != null &&
                p.assignedCaregiverName!.trim().isNotEmpty &&
                p.assignedCaregiverName!.trim().toLowerCase() !=
                    'assigned care team')
            ? p.assignedCaregiverName!.trim()
            : (widget.loggedInCaregiverName ?? '');
    _caregiverCtrl = TextEditingController(text: initialCaregiver);
    _occupationCtrl = TextEditingController(text: p.pastOccupation ?? '');
    _notesCtrl = TextEditingController(text: p.additionalNotes ?? '');

    final rawGender = p.gender.trim().toLowerCase();
    if (rawGender == 'female' || rawGender == 'f') {
      _selectedGender = 'Female';
    } else if (rawGender == 'male' || rawGender == 'm') {
      _selectedGender = 'Male';
    } else {
      _selectedGender = 'Senior Resident';
    }

    final rawBlood = (p.bloodGroup ?? '').trim().toUpperCase();
    _selectedBloodGroup = _bloodGroups.contains(rawBlood) ? rawBlood : '';
  }

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _ageCtrl.dispose();
    _roomCtrl.dispose();
    _eduCtrl.dispose();
    _homeGuardianNameCtrl.dispose();
    _homeGuardianRelCtrl.dispose();
    _homeGuardianPhoneCtrl.dispose();
    _emergencyNameCtrl.dispose();
    _emergencyPhoneCtrl.dispose();
    _conditionsCtrl.dispose();
    _allergiesCtrl.dispose();
    _caregiverCtrl.dispose();
    _occupationCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _toggleIllnessChip(String label) {
    final current = _conditionsCtrl.text
        .split(RegExp(r'[,;\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final idx = current.indexWhere(
      (item) => item.toLowerCase() == label.toLowerCase(),
    );
    if (idx >= 0) {
      current.removeAt(idx);
    } else {
      current.add(label);
    }
    setState(() {
      _conditionsCtrl.text = current.join(', ');
    });
  }

  bool _containsIllness(String label) {
    final lower = _conditionsCtrl.text.toLowerCase();
    return lower.contains(label.toLowerCase());
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);
    final parsedAge =
        int.tryParse(_ageCtrl.text.trim()) ?? widget.profile.age;
    final parsedEdu = int.tryParse(_eduCtrl.text.trim());

    final payload = ResidentProfileUpdatePayload(
      fullName: _fullNameCtrl.text.trim(),
      age: parsedAge,
      gender: _selectedGender,
      roomNumber: _roomCtrl.text.trim().isNotEmpty
          ? _roomCtrl.text.trim()
          : widget.profile.roomNo,
      educationYears: parsedEdu,
      bloodGroup: _selectedBloodGroup.isEmpty ? '' : _selectedBloodGroup,
      homeGuardianName: _homeGuardianNameCtrl.text.trim(),
      homeGuardianRelationship: _homeGuardianRelCtrl.text.trim(),
      homeGuardianPhone: _homeGuardianPhoneCtrl.text.trim(),
      emergencyContactName: _emergencyNameCtrl.text.trim(),
      emergencyContactPhone: _emergencyPhoneCtrl.text.trim(),
      medicalConditions: _conditionsCtrl.text.trim(),
      allergies: _allergiesCtrl.text.trim(),
      assignedCaregiverName: _caregiverCtrl.text.trim(),
      pastOccupation: _occupationCtrl.text.trim(),
      additionalNotes: _notesCtrl.text.trim(),
    );

    final result = await widget.onSaveProfile(payload);
    if (!mounted) return;
    setState(() => _isSaving = false);
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final isSi = widget.isSinhala;
    final screenWidth = MediaQuery.of(context).size.width;
    final dialogWidth = screenWidth > 720 ? 660.0 : screenWidth * 0.94;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: dialogWidth,
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF312E81), Color(0xFF4F46E5), Color(0xFF0D9488)],
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.badge_outlined,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isSi
                                ? 'වැඩිහිටියාගේ සම්පූර්ණ විස්තර යාවත්කාලීන කරන්න'
                                : 'Update Resident Full Profile',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${widget.profile.localizedDisplayName} • #${widget.profile.residentId}',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.9),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed:
                          _isSaving ? null : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                    ),
                  ],
                ),
              ),

              // Scrollable Form
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 1. Personal Info
                        _sectionTitle(
                          Icons.person_outline_rounded,
                          const Color(0xFF4F46E5),
                          isSi
                              ? '1. වැඩිහිටියාගේ පෞද්ගලික විස්තර'
                              : '1. Personal Information',
                        ),
                        const SizedBox(height: 10),
                        _textField(
                          controller: _fullNameCtrl,
                          label: isSi
                              ? 'වැඩිහිටියාගේ සම්පූර්ණ නම *'
                              : 'Elder Full Name *',
                          hint: isSi
                              ? 'උදා: කුමාර බණ්ඩාර / Sarah Jenkins'
                              : 'e.g. Sarah Jenkins',
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return isSi
                                  ? 'කරුණාකර සම්පූර්ණ නම ඇතුළත් කරන්න'
                                  : 'Please enter the full name';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        LayoutBuilder(
                          builder: (context, rowBox) {
                            final isSmall = rowBox.maxWidth < 460;
                            final ageField = _textField(
                              controller: _ageCtrl,
                              label: isSi ? 'වයස *' : 'Age *',
                              hint: '75',
                              keyboardType: TextInputType.number,
                              validator: (v) {
                                final n = int.tryParse((v ?? '').trim());
                                if (n == null || n < 1 || n > 130) {
                                  return isSi
                                      ? 'වලංගු වයසක් ඇතුළත් කරන්න'
                                      : 'Enter a valid age';
                                }
                                return null;
                              },
                            );
                            final genderField = DropdownButtonFormField<String>(
                              initialValue: _selectedGender,
                              isExpanded: true,
                              decoration: _inputDecoration(
                                isSi ? 'ස්ත්‍රී / පුරුෂ භාවය' : 'Gender',
                              ),
                              items: [
                                DropdownMenuItem(
                                  value: 'Female',
                                  child: Text(isSi ? 'ස්ත්‍රී (Female)' : 'Female'),
                                ),
                                DropdownMenuItem(
                                  value: 'Male',
                                  child: Text(isSi ? 'පුරුෂ (Male)' : 'Male'),
                                ),
                                DropdownMenuItem(
                                  value: 'Senior Resident',
                                  child: Text(
                                    isSi ? 'වෙනත් / සඳහන් නැත' : 'Unspecified',
                                  ),
                                ),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedGender = v);
                                }
                              },
                            );
                            final roomField = _textField(
                              controller: _roomCtrl,
                              label: isSi ? 'කාමර අංකය' : 'Room No',
                              hint: '101',
                            );
                            final bloodField = DropdownButtonFormField<String>(
                              initialValue: _selectedBloodGroup,
                              isExpanded: true,
                              decoration: _inputDecoration(
                                isSi ? 'රුධිර වර්ගය' : 'Blood Group',
                              ),
                              items: _bloodGroups.map((bg) {
                                return DropdownMenuItem(
                                  value: bg,
                                  child: Text(
                                    bg.isEmpty
                                        ? (isSi ? 'සඳහන් නැත' : 'Not set')
                                        : bg,
                                  ),
                                );
                              }).toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedBloodGroup = v);
                                }
                              },
                            );

                            if (isSmall) {
                              return Column(
                                children: [
                                  ageField,
                                  const SizedBox(height: 10),
                                  genderField,
                                  const SizedBox(height: 10),
                                  roomField,
                                  const SizedBox(height: 10),
                                  bloodField,
                                ],
                              );
                            }

                            return Column(
                              children: [
                                Row(
                                  children: [
                                    Expanded(child: ageField),
                                    const SizedBox(width: 12),
                                    Expanded(child: genderField),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(child: roomField),
                                    const SizedBox(width: 12),
                                    Expanded(child: bloodField),
                                  ],
                                ),
                              ],
                            );
                          },
                        ),

                        const SizedBox(height: 20),

                        // 2. Home / Family Guardian
                        _sectionTitle(
                          Icons.family_restroom_rounded,
                          const Color(0xFF0D9488),
                          isSi
                              ? '2. ගෙදර භාරකරුගේ විස්තර (Home Guardian)'
                              : '2. Home / Family Guardian Details',
                        ),
                        const SizedBox(height: 10),
                        _textField(
                          controller: _homeGuardianNameCtrl,
                          label: isSi
                              ? 'ගෙදර භාරකරුගේ නම'
                              : 'Home Guardian Full Name',
                          hint: isSi
                              ? 'උදා: නිමල් පෙරේරා / Emily Jenkins'
                              : 'e.g. Emily Jenkins',
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _textField(
                                controller: _homeGuardianRelCtrl,
                                label: isSi ? 'ඥාතිත්වය' : 'Relationship',
                                hint: isSi
                                    ? 'උදා: පුතා / දුව / බිරිඳ'
                                    : 'e.g. Son / Daughter',
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _textField(
                                controller: _homeGuardianPhoneCtrl,
                                label: isSi
                                    ? 'ගෙදර භාරකරුගේ දුරකථන අංකය'
                                    : 'Home Guardian Phone',
                                hint: '+94 77 123 4567',
                                keyboardType: TextInputType.phone,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 20),

                        // 3. Emergency Contact (Red Highlight)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFFCA5A5)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.phone_in_talk_rounded,
                                    size: 18,
                                    color: Color(0xFFDC2626),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      isSi
                                          ? '3. හදිසියකදී ඇමතිය යුතු භාරකරු (Emergency Contact)'
                                          : '3. Emergency Contact Person & Phone',
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF991B1B),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: () {
                                    setState(() {
                                      if (_homeGuardianNameCtrl.text
                                          .trim()
                                          .isNotEmpty) {
                                        _emergencyNameCtrl.text =
                                            _homeGuardianNameCtrl.text.trim();
                                      }
                                      if (_homeGuardianPhoneCtrl.text
                                          .trim()
                                          .isNotEmpty) {
                                        _emergencyPhoneCtrl.text =
                                            _homeGuardianPhoneCtrl.text.trim();
                                      }
                                    });
                                  },
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    foregroundColor: const Color(0xFFB91C1C),
                                    backgroundColor: Colors.white,
                                  ),
                                  icon: const Icon(
                                    Icons.content_copy_rounded,
                                    size: 14,
                                  ),
                                  label: Text(
                                    isSi
                                        ? 'ගෙදර භාරකරුගේ විස්තර මෙහි යොදන්න'
                                        : 'Copy from Home Guardian',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              _textField(
                                controller: _emergencyNameCtrl,
                                label: isSi
                                    ? 'හදිසි අවස්ථාවක ඇමතිය යුතු භාරකරුගේ නම'
                                    : 'Emergency Contact Guardian Name',
                                hint: isSi
                                    ? 'උදා: කමල් පෙරේරා (පුතා)'
                                    : 'e.g. Emily Jenkins (Daughter)',
                              ),
                              const SizedBox(height: 10),
                              _textField(
                                controller: _emergencyPhoneCtrl,
                                label: isSi
                                    ? 'හදිසි දුරකථන අංකය (Telephone Number)'
                                    : 'Emergency Telephone Number',
                                hint: '+94 77 123 4567',
                                keyboardType: TextInputType.phone,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        // 4. Medical Conditions / Illnesses
                        _sectionTitle(
                          Icons.medical_information_outlined,
                          const Color(0xFFBE185D),
                          isSi
                              ? '4. වැඩිහිටියාට තිබෙන රෝග / ලෙඩරෝග ඔක්කොම'
                              : '4. All Medical Conditions / Illnesses',
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isSi
                              ? 'පොදු රෝග තේරීමට පහත බොත්තම් ඔබන්න, නැතහොත් කොමාවකින් වෙන් කර ඕනෑම රෝගයක් ටයිප් කරන්න:'
                              : 'Tap common conditions below or type any medical condition separated by commas:',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _commonIllnesses.map((item) {
                            final chipLabel =
                                isSi ? item['si']! : item['en']!;
                            final selected = _containsIllness(chipLabel);
                            return FilterChip(
                              selected: selected,
                              label: Text(
                                chipLabel,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: selected
                                      ? const Color(0xFF9D174D)
                                      : AppColors.navy,
                                ),
                              ),
                              selectedColor: const Color(0xFFFCE7F3),
                              backgroundColor: const Color(0xFFF8FAFC),
                              checkmarkColor: const Color(0xFFBE185D),
                              side: BorderSide(
                                color: selected
                                    ? const Color(0xFFF472B6)
                                    : AppColors.border,
                              ),
                              onSelected: (_) => _toggleIllnessChip(chipLabel),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                        _textField(
                          controller: _conditionsCtrl,
                          label: isSi
                              ? 'සියලුම රෝගී තත්ත්වයන් (කොමා වලින් වෙන් කරන්න)'
                              : 'All Illnesses / Medical Conditions (comma-separated)',
                          hint: isSi
                              ? 'උදා: දියවැඩියාව, අධි රුධිර පීඩනය, සන්ධි වේදනා'
                              : 'e.g. Diabetes, Hypertension, Osteoarthritis',
                          maxLines: 3,
                        ),
                        const SizedBox(height: 10),
                        _textField(
                          controller: _allergiesCtrl,
                          label: isSi
                              ? 'අසාත්මිකතා (Allergies - තිබේ නම්)'
                              : 'Allergies (if any)',
                          hint: isSi
                              ? 'උදා: Penicillin, දූවිලි, හෝ නොමැත'
                              : 'e.g. Penicillin, Dust, or None known',
                        ),

                        const SizedBox(height: 20),

                        // 5. Assigned Caregiver & Past Occupation
                        _sectionTitle(
                          Icons.volunteer_activism_outlined,
                          const Color(0xFF7C3AED),
                          isSi
                              ? '5. භාර Caregiver සහ පෙර රැකියා විස්තර'
                              : '5. Assigned Caregiver & Past Occupation',
                        ),
                        const SizedBox(height: 10),
                        _textField(
                          controller: _caregiverCtrl,
                          label: isSi
                              ? 'වැඩිහිටියා භාර Caregiver ගේ නම'
                              : 'Assigned Caregiver Name',
                          hint: isSi
                              ? 'උදා: කුමාරි / Eleanor Vance'
                              : 'e.g. Eleanor Vance',
                        ),
                        if (widget.loggedInCaregiverName != null &&
                            widget.loggedInCaregiverName!.trim().isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: ActionChip(
                              avatar: const Icon(
                                Icons.person_pin_circle_outlined,
                                size: 15,
                                color: Color(0xFF6D28D9),
                              ),
                              label: Text(
                                isSi
                                    ? 'මගේ නම යොදන්න (${widget.loggedInCaregiverName})'
                                    : 'Use my name (${widget.loggedInCaregiverName})',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF6D28D9),
                                ),
                              ),
                              backgroundColor: const Color(0xFFF5F3FF),
                              side: const BorderSide(color: Color(0xFFDDD6FE)),
                              onPressed: () {
                                setState(() {
                                  _caregiverCtrl.text =
                                      widget.loggedInCaregiverName!.trim();
                                });
                              },
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        _textField(
                          controller: _occupationCtrl,
                          label: isSi
                              ? 'වැඩිහිටියා රැකියාවක් කළා නම් ඒ විස්තර (Past Occupation)'
                              : 'Past Occupation / Career Background',
                          hint: isSi
                              ? 'උදා: විශ්‍රාමික පාසල් ගුරුතුමියක් (වසර 30 සේවය), රාජ්‍ය සේවක, ගොවි මහතා...'
                              : 'e.g. Retired Secondary School Teacher (30 years)',
                          maxLines: 2,
                        ),
                        const SizedBox(height: 10),
                        _textField(
                          controller: _notesCtrl,
                          label: isSi
                              ? 'වෙනත් විශේෂ සත්කාර සටහන් (අත්‍යවශ්‍ය නොවේ)'
                              : 'Additional Special Care Notes (optional)',
                          hint: isSi
                              ? 'උදා: උදෑසන ඇවිදීමට කැමතියි, ඇස් කණ්ණාඩි පළඳී...'
                              : 'e.g. Prefers morning walks, wears reading glasses...',
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Footer Actions
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: const BoxDecoration(
                  color: Color(0xFFF8FAFC),
                  border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed:
                          _isSaving ? null : () => Navigator.of(context).pop(),
                      child: Text(
                        isSi ? 'අවලංගු කරන්න' : 'Cancel',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      onPressed: _isSaving ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: _isSaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.save_outlined, size: 18),
                      label: Text(
                        _isSaving
                            ? (isSi ? 'සුරකිමින්...' : 'Saving...')
                            : (isSi ? 'විස්තර සුරකින්න' : 'Save Details'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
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

  Widget _sectionTitle(IconData icon, Color color, String title) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  InputDecoration _inputDecoration(String label, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF4F46E5), width: 1.5),
      ),
    );
  }

  Widget _textField({
    required TextEditingController controller,
    required String label,
    String? hint,
    int maxLines = 1,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboardType,
      validator: validator,
      style: const TextStyle(fontSize: 13.5, color: AppColors.navy),
      decoration: _inputDecoration(label, hint: hint),
    );
  }
}
