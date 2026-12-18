import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/theme/app_colors.dart';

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

/// Comprehensive bilingual elder profile card displayed in the caregiver's
/// Selected Resident Detail View without modifying existing wellness tabs.
class ResidentFullProfileCard extends StatelessWidget {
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

  bool _hasText(String? v) => v != null && v.trim().isNotEmpty;

  String _emptyLabel(String si, String en) => isSinhala ? si : en;

  void _copyPhone(BuildContext context, String phone) {
    Clipboard.setData(ClipboardData(text: phone.trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        backgroundColor: const Color(0xFF0F766E),
        content: Text(
          isSinhala
              ? 'දුරකථන අංකය පිටපත් කරන ලදී: $phone'
              : 'Telephone number copied: $phone',
        ),
      ),
    );
  }

  Future<void> _openEditor(BuildContext context) async {
    if (onSaveProfile == null) return;
    final result = await showDialog<ResidentProfileSaveResult>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => _ResidentProfileEditorDialog(
        profile: profile,
        isSinhala: isSinhala,
        loggedInCaregiverName: loggedInCaregiverName,
        onSaveProfile: onSaveProfile!,
      ),
    );

    if (result != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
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
    final bool isComplete = completedCount >= 7;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.18),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4F46E5).withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(21),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Accent Header Bar
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFF5F3FF), Color(0xFFF0FDFA)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border(
                  bottom: BorderSide(color: Color(0xFFE9E7F7)),
                ),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact = constraints.maxWidth < 580;

                  final titleBlock = Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF4F46E5), Color(0xFF0D9488)],
                          ),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: const Icon(
                          Icons.badge_outlined,
                          color: Colors.white,
                          size: 22,
                        ),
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
                                Text(
                                  isSinhala
                                      ? 'වැඩිහිටියාගේ සම්පූර්ණ විස්තර'
                                      : 'Resident Complete Profile',
                                  style: const TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.navy,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isComplete
                                        ? const Color(0xFFECFDF5)
                                        : const Color(0xFFFFFBEB),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: isComplete
                                          ? const Color(0xFFA7F3D0)
                                          : const Color(0xFFFDE68A),
                                    ),
                                  ),
                                  child: Text(
                                    isSinhala
                                        ? (isComplete
                                            ? 'සම්පූර්ණයි ✓'
                                            : '$completedCount/7 විස්තර ඇතුළත්')
                                        : (isComplete
                                            ? 'Complete ✓'
                                            : '$completedCount/7 Filled'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isComplete
                                          ? const Color(0xFF059669)
                                          : const Color(0xFFB45309),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              isSinhala
                                  ? 'පෞද්ගලික, ගෙදර භාරකරු, හදිසි ඇමතුම්, රෝගී තත්ත්ව, භාර Caregiver සහ රැකියා විස්තර'
                                  : 'Personal, family guardian, emergency contact, illnesses, assigned caregiver & career history',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.muted,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );

                  final editButton = canEdit && onSaveProfile != null
                      ? Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () => _openEditor(context),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [
                                    Color(0xFF4F46E5),
                                    Color(0xFF7C3AED),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF4F46E5)
                                        .withValues(alpha: 0.25),
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.edit_outlined,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    isSinhala
                                        ? 'විස්තර යාවත්කාලීන කරන්න'
                                        : 'Edit Elder Details',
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
                        )
                      : null;

                  if (isCompact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleBlock,
                        if (editButton != null) ...[
                          const SizedBox(height: 12),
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
                        const SizedBox(width: 12),
                        editButton,
                      ],
                    ],
                  );
                },
              ),
            ),

            // Body Content
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Emergency Contact Prominent Banner
                  _buildEmergencyContactBanner(context),
                  const SizedBox(height: 16),

                  // 2. Responsive 2-Column Grid: Personal, Home Guardian, Caregiver, Past Occupation
                  LayoutBuilder(
                    builder: (context, gridBox) {
                      final isTwoCol = gridBox.maxWidth >= 680;
                      final personalCard = _buildPersonalDetailsCard();
                      final homeGuardianCard = _buildHomeGuardianCard(context);
                      final caregiverCard = _buildAssignedCaregiverCard();
                      final occupationCard = _buildPastOccupationCard();

                      if (!isTwoCol) {
                        return Column(
                          children: [
                            personalCard,
                            const SizedBox(height: 14),
                            homeGuardianCard,
                            const SizedBox(height: 14),
                            caregiverCard,
                            const SizedBox(height: 14),
                            occupationCard,
                          ],
                        );
                      }

                      return Column(
                        children: [
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: personalCard),
                                const SizedBox(width: 14),
                                Expanded(child: homeGuardianCard),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: caregiverCard),
                                const SizedBox(width: 14),
                                Expanded(child: occupationCard),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 16),

                  // 3. Full-Width Medical Conditions, Allergies, Active Medications & Notes
                  _buildMedicalProfileCard(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmergencyContactBanner(BuildContext context) {
    final hasEmergencyName = _hasText(profile.emergencyContactName);
    final hasEmergencyPhone = _hasText(profile.emergencyContactPhone);
    final hasAny = hasEmergencyName || hasEmergencyPhone;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFFEF2F2), Color(0xFFFFF5F5)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFFCA5A5),
          width: 1.2,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final isNarrow = box.maxWidth < 520;

          final leftHeader = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.phone_in_talk_rounded,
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
                      isSinhala
                          ? 'හදිසි අවස්ථාවකදී ඇමතිය යුතු භාරකරු (Emergency Contact)'
                          : 'Emergency Contact Guardian',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF991B1B),
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (!hasAny)
                      Text(
                        isSinhala
                            ? 'හදිසි භාරකරුගේ නම සහ දුරකථන අංකය තවම ඇතුළත් කර නැත.'
                            : 'No emergency contact name or phone number recorded yet.',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFFB91C1C),
                          fontWeight: FontWeight.w500,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 14,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.person_outline_rounded,
                                size: 15,
                                color: Color(0xFF991B1B),
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  hasEmergencyName
                                      ? profile.emergencyContactName!.trim()
                                      : _emptyLabel(
                                          'භාරකරුගේ නම සඳහන් නැත',
                                          'Guardian name not set',
                                        ),
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF7F1D1D),
                                  ),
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

          final phoneChip = hasEmergencyPhone
              ? Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    onTap: () => _copyPhone(
                      context,
                      profile.emergencyContactPhone!.trim(),
                    ),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFFEF4444),
                          width: 1.2,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.call_rounded,
                            size: 16,
                            color: Color(0xFFDC2626),
                          ),
                          const SizedBox(width: 7),
                          SelectableText(
                            profile.emergencyContactPhone!.trim(),
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF991B1B),
                              letterSpacing: 0.3,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(
                            Icons.copy_rounded,
                            size: 14,
                            color: Color(0xFFDC2626),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : (canEdit && onSaveProfile != null
                  ? TextButton.icon(
                      onPressed: () => _openEditor(context),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        backgroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: const BorderSide(color: Color(0xFFFCA5A5)),
                        ),
                      ),
                      icon: const Icon(Icons.add_call, size: 15),
                      label: Text(
                        isSinhala ? 'අංකය එක් කරන්න' : 'Add Emergency Phone',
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
                leftHeader,
                if (hasEmergencyPhone || (canEdit && onSaveProfile != null)) ...[
                  const SizedBox(height: 10),
                  phoneChip,
                ],
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: leftHeader),
              const SizedBox(width: 12),
              phoneChip,
            ],
          );
        },
      ),
    );
  }

  Widget _buildPersonalDetailsCard() {
    final bool showOriginalSubName = profile.localizedDisplayName.trim() !=
        profile.fullName.trim();

    return _buildSectionBox(
      icon: Icons.person_outline_rounded,
      accentColor: const Color(0xFF4F46E5),
      bgColor: const Color(0xFFFAF9FF),
      borderColor: const Color(0xFFE0E7FF),
      title: isSinhala ? 'පෞද්ගලික තොරතුරු' : 'Personal Information',
      children: [
        _buildInfoRow(
          label: isSinhala ? 'සම්පූර්ණ නම' : 'Full Name',
          value: showOriginalSubName
              ? '${profile.localizedDisplayName} (${profile.fullName})'
              : profile.fullName,
          highlight: true,
        ),
        _buildInfoRow(
          label: isSinhala ? 'වයස' : 'Age',
          value: isSinhala ? 'වසර ${profile.age}' : '${profile.age} years',
        ),
        _buildInfoRow(
          label: isSinhala ? 'ස්ත්‍රී / පුරුෂ භාවය' : 'Gender',
          value: profile.localizedGender,
        ),
        _buildInfoRow(
          label: isSinhala ? 'කාමර අංකය' : 'Room Number',
          value: profile.roomNo,
        ),
        if (_hasText(profile.bloodGroup))
          _buildInfoRow(
            label: isSinhala ? 'රුධිර වර්ගය' : 'Blood Group',
            value: profile.bloodGroup!.trim(),
          ),
        if (profile.educationYears != null)
          _buildInfoRow(
            label: isSinhala ? 'අධ්‍යාපන කාලය' : 'Education',
            value: isSinhala
                ? 'වසර ${profile.educationYears}'
                : '${profile.educationYears} years',
          ),
      ],
    );
  }

  Widget _buildHomeGuardianCard(BuildContext context) {
    final hasName = _hasText(profile.homeGuardianName);
    final hasRelation = _hasText(profile.homeGuardianRelationship);
    final hasPhone = _hasText(profile.homeGuardianPhone);

    return _buildSectionBox(
      icon: Icons.family_restroom_rounded,
      accentColor: const Color(0xFF0D9488),
      bgColor: const Color(0xFFF0FDFA),
      borderColor: const Color(0xFFCCFBF1),
      title: isSinhala
          ? 'ගෙදර භාරකරුගේ විස්තර'
          : 'Home / Family Guardian',
      children: [
        _buildInfoRow(
          label: isSinhala ? 'ගෙදර භාරකරුගේ නම' : 'Guardian Name',
          value: hasName
              ? profile.homeGuardianName!.trim()
              : _emptyLabel('තවම ඇතුළත් කර නැත', 'Not recorded yet'),
          isMuted: !hasName,
          highlight: hasName,
        ),
        _buildInfoRow(
          label: isSinhala ? 'ඥාතිත්වය' : 'Relationship',
          value: hasRelation
              ? profile.homeGuardianRelationship!.trim()
              : _emptyLabel('සඳහන් කර නැත', 'Not specified'),
          isMuted: !hasRelation,
        ),
        if (hasPhone)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: InkWell(
              onTap: () => _copyPhone(context, profile.homeGuardianPhone!.trim()),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF99F6E4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.phone_outlined,
                      size: 14,
                      color: Color(0xFF0F766E),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      profile.homeGuardianPhone!.trim(),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F766E),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.copy_rounded,
                      size: 13,
                      color: Color(0xFF0F766E),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAssignedCaregiverCard() {
    final cgName = profile.assignedCaregiverName?.trim();
    final hasCaregiver = cgName != null && cgName.isNotEmpty;

    return _buildSectionBox(
      icon: Icons.volunteer_activism_outlined,
      accentColor: const Color(0xFF7C3AED),
      bgColor: const Color(0xFFF5F3FF),
      borderColor: const Color(0xFFDDD6FE),
      title: isSinhala ? 'වැඩිහිටියා භාර Caregiver' : 'Assigned Caregiver',
      children: [
        _buildInfoRow(
          label: isSinhala ? 'භාර Caregiver ගේ නම' : 'Caregiver Name',
          value: hasCaregiver
              ? cgName
              : _emptyLabel('භාර Caregiver සඳහන් නැත', 'Not assigned yet'),
          isMuted: !hasCaregiver,
          highlight: hasCaregiver,
        ),
        _buildInfoRow(
          label: isSinhala ? 'වැඩිහිටි නිවාසය' : 'Care Home / Facility',
          value: profile.elderHomeName,
        ),
      ],
    );
  }

  Widget _buildPastOccupationCard() {
    final hasOccupation = _hasText(profile.pastOccupation);

    return _buildSectionBox(
      icon: Icons.work_outline_rounded,
      accentColor: const Color(0xFFD97706),
      bgColor: const Color(0xFFFFFBEB),
      borderColor: const Color(0xFFFDE68A),
      title: isSinhala
          ? 'පෙර කළ රැකියාව සහ විස්තර'
          : 'Past Occupation & Work Background',
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: hasOccupation
                  ? const Color(0xFFFCD34D).withValues(alpha: 0.7)
                  : AppColors.border,
            ),
          ),
          child: Text(
            hasOccupation
                ? profile.pastOccupation!.trim()
                : _emptyLabel(
                    'වැඩිහිටියා කළ රැකියා විස්තර තවම ඇතුළත් කර නැත.',
                    'No past occupation or career details recorded yet.',
                  ),
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              fontWeight: hasOccupation ? FontWeight.w600 : FontWeight.w500,
              color: hasOccupation ? AppColors.navy : AppColors.muted,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMedicalProfileCard() {
    final conditions = profile.parsedConditions;
    final hasAllergies = _hasText(profile.allergies);
    final hasMeds = profile.activeMedications.isNotEmpty;
    final hasNotes = _hasText(profile.additionalNotes);

    return _buildSectionBox(
      icon: Icons.medical_information_outlined,
      accentColor: const Color(0xFFBE185D),
      bgColor: const Color(0xFFFDF2F8),
      borderColor: const Color(0xFFFBCFE8),
      title: isSinhala
          ? 'වැඩිහිටියාට තිබෙන සියලුම රෝග / ලෙඩරෝග සහ සෞඛ්‍ය සටහන්'
          : 'Medical Conditions, Allergies & Health Profile',
      children: [
        Text(
          isSinhala
              ? 'හඳුනාගත් රෝගී තත්ත්වයන් (Illnesses / Conditions):'
              : 'Recorded Medical Conditions / Illnesses:',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Color(0xFF9D174D),
          ),
        ),
        const SizedBox(height: 8),
        if (conditions.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFF9A8D4)),
            ),
            child: Text(
              isSinhala
                  ? 'රෝගී තත්ත්වයන් තවම ඇතුළත් කර නැත — ඇතුළත් කිරීමට ඉහත "විස්තර යාවත්කාලීන කරන්න" බොත්තම ඔබන්න.'
                  : 'No medical conditions recorded yet — click "Edit Elder Details" above to add them.',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.muted,
                fontWeight: FontWeight.w500,
              ),
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: conditions.map((cond) {
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFFF472B6)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFBE185D).withValues(alpha: 0.06),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.local_hospital_rounded,
                      size: 14,
                      color: Color(0xFFDB2777),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        cond,
                        style: const TextStyle(
                          fontSize: 12.5,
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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFCD34D)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: Color(0xFFD97706),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF92400E),
                        height: 1.4,
                      ),
                      children: [
                        TextSpan(
                          text: isSinhala ? 'අසාත්මිකතා (Allergies): ' : 'Allergies: ',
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
        if (hasMeds) ...[
          const SizedBox(height: 12),
          Text(
            isSinhala
                ? 'දැනට වෛද්‍යවරයා නියම කර ඇති ඖෂධ (Active Prescriptions):'
                : 'Active Prescribed Medications:',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F766E),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: profile.activeMedications.map((med) {
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDFA),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFF99F6E4)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.medication_outlined,
                      size: 14,
                      color: Color(0xFF0D9488),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        med,
                        style: const TextStyle(
                          fontSize: 12,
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
        ],
        if (hasNotes) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.notes_rounded,
                  size: 16,
                  color: AppColors.primaryDeep,
                ),
                const SizedBox(width: 8),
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
                          fontSize: 12.5,
                          color: AppColors.body,
                          height: 1.45,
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
    );
  }

  Widget _buildSectionBox({
    required IconData icon,
    required Color accentColor,
    required Color bgColor,
    required Color borderColor,
    required String title,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 17, color: accentColor),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: accentColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          ...children,
        ],
      ),
    );
  }

  Widget _buildInfoRow({
    required String label,
    required String value,
    bool isMuted = false,
    bool highlight = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.muted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: highlight ? 13.5 : 13,
                fontWeight: highlight
                    ? FontWeight.w800
                    : (isMuted ? FontWeight.w500 : FontWeight.w700),
                color: isMuted ? AppColors.muted : AppColors.navy,
              ),
            ),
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: dialogWidth,
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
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
                    colors: [Color(0xFF4F46E5), Color(0xFF0D9488)],
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.badge_outlined,
                      color: Colors.white,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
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
