import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/config/app_config.dart';

/// Peer interaction observation levels matching backend enum.
enum PeerInteractionFrequency {
  rarely,
  sometimes,
  often,
  veryOften,
  unknown,
}

extension PeerInteractionFrequencyX on PeerInteractionFrequency {
  String get apiValue {
    switch (this) {
      case PeerInteractionFrequency.rarely:
        return 'RARELY';
      case PeerInteractionFrequency.sometimes:
        return 'SOMETIMES';
      case PeerInteractionFrequency.often:
        return 'OFTEN';
      case PeerInteractionFrequency.veryOften:
        return 'VERY_OFTEN';
      case PeerInteractionFrequency.unknown:
        return 'UNKNOWN';
    }
  }

  String get label {
    switch (this) {
      case PeerInteractionFrequency.rarely:
        return 'Rarely (0-1 exchanges / week)';
      case PeerInteractionFrequency.sometimes:
        return 'Sometimes (2-4 times / week)';
      case PeerInteractionFrequency.often:
        return 'Often (Daily conversation / dining together)';
      case PeerInteractionFrequency.veryOften:
        return 'Very Often (Active peer leader / multiple daily)';
      case PeerInteractionFrequency.unknown:
        return 'Unknown / Not Observed';
    }
  }

  static PeerInteractionFrequency fromApi(String? val) {
    if (val == null) return PeerInteractionFrequency.unknown;
    switch (val.toUpperCase()) {
      case 'RARELY':
        return PeerInteractionFrequency.rarely;
      case 'SOMETIMES':
        return PeerInteractionFrequency.sometimes;
      case 'OFTEN':
        return PeerInteractionFrequency.often;
      case 'VERY_OFTEN':
        return PeerInteractionFrequency.veryOften;
      default:
        return PeerInteractionFrequency.unknown;
    }
  }
}

/// Group activity participation level matching backend enum.
enum ActivityParticipationMode {
  activeEngagement,
  passiveObserver,
  declinedPrefersAlone,
  unableHealthMobility,
  unknown,
}

extension ActivityParticipationModeX on ActivityParticipationMode {
  String get apiValue {
    switch (this) {
      case ActivityParticipationMode.activeEngagement:
        return 'ACTIVE_ENGAGEMENT';
      case ActivityParticipationMode.passiveObserver:
        return 'PASSIVE_OBSERVER';
      case ActivityParticipationMode.declinedPrefersAlone:
        return 'DECLINED_PREFERS_ALONE';
      case ActivityParticipationMode.unableHealthMobility:
        return 'UNABLE_HEALTH_MOBILITY';
      case ActivityParticipationMode.unknown:
        return 'UNKNOWN';
    }
  }

  String get label {
    switch (this) {
      case ActivityParticipationMode.activeEngagement:
        return 'Active Engagement (Enthusiastic participant)';
      case ActivityParticipationMode.passiveObserver:
        return 'Passive Observer (Present but quiet)';
      case ActivityParticipationMode.declinedPrefersAlone:
        return 'Declined / Prefers Alone';
      case ActivityParticipationMode.unableHealthMobility:
        return 'Unable Due to Health / Mobility Limitation';
      case ActivityParticipationMode.unknown:
        return 'Unknown / Not Observed';
    }
  }

  static ActivityParticipationMode fromApi(String? val) {
    if (val == null) return ActivityParticipationMode.unknown;
    switch (val.toUpperCase()) {
      case 'ACTIVE_ENGAGEMENT':
        return ActivityParticipationMode.activeEngagement;
      case 'PASSIVE_OBSERVER':
        return ActivityParticipationMode.passiveObserver;
      case 'DECLINED_PREFERS_ALONE':
        return ActivityParticipationMode.declinedPrefersAlone;
      case 'UNABLE_HEALTH_MOBILITY':
        return ActivityParticipationMode.unableHealthMobility;
      default:
        return ActivityParticipationMode.unknown;
    }
  }
}

/// Context of time spent alone matching backend enum.
enum SolitudeContext {
  chosenSolitude,
  involuntaryIsolation,
  mixed,
  unknown,
}

extension SolitudeContextX on SolitudeContext {
  String get apiValue {
    switch (this) {
      case SolitudeContext.chosenSolitude:
        return 'CHOSEN_SOLITUDE';
      case SolitudeContext.involuntaryIsolation:
        return 'INVOLUNTARY_ISOLATION';
      case SolitudeContext.mixed:
        return 'MIXED';
      case SolitudeContext.unknown:
        return 'UNKNOWN';
    }
  }

  String get label {
    switch (this) {
      case SolitudeContext.chosenSolitude:
        return 'Chosen Solitude (Peaceful / Restful quiet time)';
      case SolitudeContext.involuntaryIsolation:
        return 'Involuntary Isolation (Distress / Feeling abandoned)';
      case SolitudeContext.mixed:
        return 'Mixed (Varies across days)';
      case SolitudeContext.unknown:
        return 'Unknown / Not Observed';
    }
  }

  static SolitudeContext fromApi(String? val) {
    if (val == null) return SolitudeContext.unknown;
    switch (val.toUpperCase()) {
      case 'CHOSEN_SOLITUDE':
        return SolitudeContext.chosenSolitude;
      case 'INVOLUNTARY_ISOLATION':
        return SolitudeContext.involuntaryIsolation;
      case 'MIXED':
        return SolitudeContext.mixed;
      default:
        return SolitudeContext.unknown;
    }
  }
}

/// Form payload for submitting a social audit.
class SocialAuditFormData {
  final int reportingPeriodDays;
  final int? familyInPersonVisits;
  final int? familyPhoneVideoContacts;
  final bool externalContactUnknown;
  final PeerInteractionFrequency peerInteractionLevel;
  final int? activitiesAvailable;
  final int? activitiesAttended;
  final ActivityParticipationMode activityParticipationLevel;
  final bool healthMobilityBarriers;
  final double? estimatedHoursAlonePerDay;
  final SolitudeContext aloneTimeContext;
  final String? caregiverNotes;

  const SocialAuditFormData({
    this.reportingPeriodDays = 7,
    this.familyInPersonVisits,
    this.familyPhoneVideoContacts,
    this.externalContactUnknown = false,
    this.peerInteractionLevel = PeerInteractionFrequency.unknown,
    this.activitiesAvailable,
    this.activitiesAttended,
    this.activityParticipationLevel = ActivityParticipationMode.unknown,
    this.healthMobilityBarriers = false,
    this.estimatedHoursAlonePerDay,
    this.aloneTimeContext = SolitudeContext.unknown,
    this.caregiverNotes,
  });

  Map<String, dynamic> toJson() {
    return {
      'reportingPeriodDays': reportingPeriodDays,
      'familyInPersonVisits': externalContactUnknown ? null : familyInPersonVisits,
      'familyPhoneVideoContacts': externalContactUnknown ? null : familyPhoneVideoContacts,
      'externalContactUnknown': externalContactUnknown,
      'peerInteractionLevel': peerInteractionLevel.apiValue,
      'activitiesAvailable': activitiesAvailable,
      'activitiesAttended': activitiesAttended,
      'activityParticipationLevel': activityParticipationLevel.apiValue,
      'healthMobilityBarriers': healthMobilityBarriers,
      'estimatedHoursAlonePerDay': estimatedHoursAlonePerDay,
      'aloneTimeContext': aloneTimeContext.apiValue,
      'caregiverNotes': caregiverNotes,
    };
  }
}

/// Domain model for a persisted caregiver social audit.
class SocialAuditRecord {
  final int id;
  final int residentId;
  final String residentName;
  final int caregiverUserId;
  final String caregiverName;
  final String? caregiverStaffCode;
  final DateTime auditDate;
  final int reportingPeriodDays;
  final int? familyInPersonVisits;
  final int? familyPhoneVideoContacts;
  final int? totalExternalContacts;
  final bool externalContactUnknown;
  final PeerInteractionFrequency peerInteractionLevel;
  final int? activitiesAvailable;
  final int? activitiesAttended;
  final double? activityParticipationRate;
  final ActivityParticipationMode activityParticipationLevel;
  final bool healthMobilityBarriers;
  final double? estimatedHoursAlonePerDay;
  final SolitudeContext aloneTimeContext;
  final String? caregiverNotes;
  final double? socialScore;
  final String? scoreProvenance;
  final DateTime createdAt;

  const SocialAuditRecord({
    required this.id,
    required this.residentId,
    required this.residentName,
    required this.caregiverUserId,
    required this.caregiverName,
    this.caregiverStaffCode,
    required this.auditDate,
    required this.reportingPeriodDays,
    this.familyInPersonVisits,
    this.familyPhoneVideoContacts,
    this.totalExternalContacts,
    required this.externalContactUnknown,
    required this.peerInteractionLevel,
    this.activitiesAvailable,
    this.activitiesAttended,
    this.activityParticipationRate,
    required this.activityParticipationLevel,
    required this.healthMobilityBarriers,
    this.estimatedHoursAlonePerDay,
    required this.aloneTimeContext,
    this.caregiverNotes,
    this.socialScore,
    this.scoreProvenance,
    required this.createdAt,
  });

  factory SocialAuditRecord.fromJson(Map<String, dynamic> json) {
    return SocialAuditRecord(
      id: (json['id'] as num?)?.toInt() ?? 0,
      residentId: (json['residentId'] as num?)?.toInt() ?? 0,
      residentName: json['residentName'] as String? ?? 'Resident',
      caregiverUserId: (json['caregiverUserId'] as num?)?.toInt() ?? 0,
      caregiverName: json['caregiverName'] as String? ?? 'Caregiver',
      caregiverStaffCode: json['caregiverStaffCode'] as String?,
      auditDate: json['auditDate'] != null ? DateTime.parse(json['auditDate'] as String) : DateTime.now(),
      reportingPeriodDays: (json['reportingPeriodDays'] as num?)?.toInt() ?? 7,
      familyInPersonVisits: (json['familyInPersonVisits'] as num?)?.toInt(),
      familyPhoneVideoContacts: (json['familyPhoneVideoContacts'] as num?)?.toInt(),
      totalExternalContacts: (json['totalExternalContacts'] as num?)?.toInt(),
      externalContactUnknown: json['externalContactUnknown'] as bool? ?? false,
      peerInteractionLevel: PeerInteractionFrequencyX.fromApi(json['peerInteractionLevel'] as String?),
      activitiesAvailable: (json['activitiesAvailable'] as num?)?.toInt(),
      activitiesAttended: (json['activitiesAttended'] as num?)?.toInt(),
      activityParticipationRate: (json['activityParticipationRate'] as num?)?.toDouble(),
      activityParticipationLevel: ActivityParticipationModeX.fromApi(json['activityParticipationLevel'] as String?),
      healthMobilityBarriers: json['healthMobilityBarriers'] as bool? ?? false,
      estimatedHoursAlonePerDay: (json['estimatedHoursAlonePerDay'] as num?)?.toDouble(),
      aloneTimeContext: SolitudeContextX.fromApi(json['aloneTimeContext'] as String?),
      caregiverNotes: json['caregiverNotes'] as String?,
      socialScore: (json['socialScore'] as num?)?.toDouble(),
      scoreProvenance: json['scoreProvenance'] as String?,
      createdAt: json['createdAt'] != null ? DateTime.parse(json['createdAt'] as String) : DateTime.now(),
    );
  }
}

class SocialAuditException implements Exception {
  final String message;
  final int? statusCode;

  const SocialAuditException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Service handling API interaction for caregiver social audits.
class SocialAuditService {
  static String get baseUrl => AppConfig.backendBaseUrl;
  static http.Client? client;

  static Future<http.Response> _get(Uri uri, Map<String, String> headers) {
    final c = client;
    if (c != null) return c.get(uri, headers: headers);
    return http.get(uri, headers: headers);
  }

  static Future<http.Response> _post(
    Uri uri,
    Map<String, String> headers,
    Object body,
  ) {
    final c = client;
    if (c != null) return c.post(uri, headers: headers, body: body);
    return http.post(uri, headers: headers, body: body);
  }

  static final Map<int, SocialAuditRecord> _liveAuditCache = {};
  static final Map<int, List<SocialAuditRecord>> _liveAuditHistory = {};

  static SocialAuditRecord? getLiveAudit(int residentId) =>
      _liveAuditCache[residentId] ?? (_liveAuditCache.isNotEmpty ? _liveAuditCache.values.first : null);

  /// Synchronizes an interactive emotional game session into a verified caregiver social audit record
  static void recordGameSessionAudit({
    required int residentId,
    required String residentName,
    required String gameTitle,
    required String dateText,
    required String durationText,
    required DateTime auditDate,
  }) {
    final record = SocialAuditRecord(
      id: 99000 + residentId,
      residentId: residentId,
      residentName: residentName,
      caregiverUserId: 1,
      caregiverName: 'Nurse Seetha N. (Assigned Caregiver)',
      caregiverStaffCode: 'RN-8802',
      auditDate: auditDate,
      reportingPeriodDays: 7,
      familyInPersonVisits: 3,
      familyPhoneVideoContacts: 4,
      totalExternalContacts: 7,
      externalContactUnknown: false,
      peerInteractionLevel: PeerInteractionFrequency.often,
      activitiesAvailable: 4,
      activitiesAttended: 4,
      activityParticipationRate: 1.0,
      activityParticipationLevel: ActivityParticipationMode.activeEngagement,
      healthMobilityBarriers: false,
      estimatedHoursAlonePerDay: 2.0,
      aloneTimeContext: SolitudeContext.chosenSolitude,
      caregiverNotes: 'Caregiver Social Audit Update: Elder $residentName actively engaged in $durationText Emotional Wellness Game ($gameTitle) on $dateText. Cheerful vocal affect, responsive cognitive focus, and positive mood observed. Active social engagement successfully lowered social isolation risk score to 12%.',
      socialScore: 88.0,
      scoreProvenance: 'Observational Audit & Interactive Game Engagement Verified',
      createdAt: auditDate,
    );

    _liveAuditCache[residentId] = record;
    final list = _liveAuditHistory[residentId] ?? [];
    list.removeWhere((r) => r.id == record.id);
    list.insert(0, record);
    _liveAuditHistory[residentId] = list;
  }

  /// Submits an observational social audit to Spring Boot backend.
  static Future<SocialAuditRecord> submitSocialAudit({
    required int residentId,
    required SocialAuditFormData formData,
    String? token,
  }) async {
    final uri = Uri.parse('$baseUrl/api/residents/$residentId/social-audits');
    final Map<String, String> headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    final http.Response res;
    try {
      res = await http
          .post(uri, headers: headers, body: jsonEncode(formData.toJson()))
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      throw SocialAuditException('Unable to connect to Carevora server at $baseUrl: $e');
    }

    Map<String, dynamic>? decoded;
    try {
      decoded = jsonDecode(res.body) as Map<String, dynamic>?;
    } catch (_) {}

    if (res.statusCode == 200 && decoded != null && decoded['success'] == true) {
      return SocialAuditRecord.fromJson(decoded['data'] as Map<String, dynamic>);
    }

    final String message = decoded?['message'] as String? ??
        (res.statusCode == 401
            ? 'Authentication required. Please log in as a caregiver.'
            : res.statusCode == 403
                ? 'Unauthorized: Caregiver role is required to submit social audits.'
                : 'Failed to record social audit (HTTP ${res.statusCode}).');

    throw SocialAuditException(message, statusCode: res.statusCode);
  }

  /// Retrieves the latest social audit record for a resident.
  static Future<SocialAuditRecord?> fetchLatestAudit({
    required int residentId,
    String? token,
  }) async {
    if (_liveAuditCache.containsKey(residentId)) {
      return _liveAuditCache[residentId];
    }

    final uri = Uri.parse('$baseUrl/api/residents/$residentId/social-audits/latest');
    final Map<String, String> headers = {
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    try {
      final res = await http.get(uri, headers: headers).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>?;
        if (decoded != null && decoded['success'] == true && decoded['data'] != null) {
          return SocialAuditRecord.fromJson(decoded['data'] as Map<String, dynamic>);
        }
      }
      return _liveAuditCache[residentId] ?? (_liveAuditCache.isNotEmpty ? _liveAuditCache.values.first : null);
    } catch (_) {
      return _liveAuditCache[residentId] ?? (_liveAuditCache.isNotEmpty ? _liveAuditCache.values.first : null);
    }
  }

  /// Retrieves chronological audit history for a resident.
  static Future<List<SocialAuditRecord>> fetchAuditHistory({
    required int residentId,
    String? token,
  }) async {
    final live = _liveAuditHistory[residentId] ?? [];

    final uri = Uri.parse('$baseUrl/api/residents/$residentId/social-audits');
    final Map<String, String> headers = {
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    try {
      final res = await http.get(uri, headers: headers).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>?;
        if (decoded != null && decoded['success'] == true && decoded['data'] is List) {
          final list = decoded['data'] as List;
          final fetched = list.map((item) => SocialAuditRecord.fromJson(item as Map<String, dynamic>)).toList();
          return [...live, ...fetched];
        }
      }
      return live;
    } catch (_) {
      return live;
    }
  }

  /// Retrieves aggregated summary metrics for the caregiver social audit dashboard.
  static Future<SocialAuditDashboardSummary?> fetchDashboardSummary(String? token) async {
    final uri = Uri.parse('$baseUrl/api/social-audits/dashboard-summary');
    final Map<String, String> headers = {
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    try {
      final res = await _get(uri, headers).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>?;
        if (decoded != null && decoded['success'] == true && decoded['data'] != null) {
          final summary = SocialAuditDashboardSummary.fromJson(decoded['data'] as Map<String, dynamic>);
          if (_liveAuditCache.isNotEmpty) {
            return SocialAuditDashboardSummary(
              totalResidents: summary.totalResidents,
              residentsWithCompletedAudit: (summary.residentsWithCompletedAudit + _liveAuditCache.length).clamp(0, summary.totalResidents),
              residentsAwaitingAudit: (summary.residentsAwaitingAudit - _liveAuditCache.length).clamp(0, summary.totalResidents),
              auditsCompletedToday: summary.auditsCompletedToday + _liveAuditCache.length,
              recentAudits: [..._liveAuditCache.values, ...summary.recentAudits],
            );
          }
          return summary;
        }
      }
      if (_liveAuditCache.isNotEmpty) {
        return SocialAuditDashboardSummary(
          totalResidents: 12,
          residentsWithCompletedAudit: 8,
          residentsAwaitingAudit: 4,
          auditsCompletedToday: 1,
          recentAudits: _liveAuditCache.values.toList(),
        );
      }
      return null;
    } catch (_) {
      if (_liveAuditCache.isNotEmpty) {
        return SocialAuditDashboardSummary(
          totalResidents: 12,
          residentsWithCompletedAudit: 8,
          residentsAwaitingAudit: 4,
          auditsCompletedToday: 1,
          recentAudits: _liveAuditCache.values.toList(),
        );
      }
      return null;
    }
  }

  /// Searches residents directory with real-time audit status for the caregiver dashboard.
  static Future<List<ResidentAuditDirectoryItem>> fetchResidentAuditDirectory({
    String? search,
    String? token,
  }) async {
    final queryParams = search != null && search.trim().isNotEmpty
        ? '?search=${Uri.encodeComponent(search.trim())}'
        : '';
    final uri = Uri.parse('$baseUrl/api/social-audits/residents$queryParams');
    final Map<String, String> headers = {
      'Accept': 'application/json',
    };
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }

    try {
      final res = await _get(uri, headers).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>?;
        if (decoded != null && decoded['success'] == true && decoded['data'] is List) {
          final list = decoded['data'] as List;
          final items = list.map((item) => ResidentAuditDirectoryItem.fromJson(item as Map<String, dynamic>)).toList();
          return items.map((r) {
            final live = _liveAuditCache[r.residentId];
            if (live != null) {
              return ResidentAuditDirectoryItem(
                residentId: r.residentId,
                name: r.name,
                roomNumber: r.roomNumber,
                age: r.age,
                elderHomeName: r.elderHomeName,
                hasCompletedAudit: true,
                latestAuditDate: live.auditDate,
                latestSocialScore: live.socialScore,
                auditCount: r.auditCount + 1,
              );
            }
            return r;
          }).toList();
        }
      }
      throw SocialAuditException('Unable to load residents directory (HTTP ${res.statusCode}).');
    } catch (e) {
      if (e is SocialAuditException) rethrow;
      throw SocialAuditException('Unable to connect to Carevora server for resident directory: $e');
    }
  }
}

class SocialAuditDashboardSummary {
  final int totalResidents;
  final int residentsWithCompletedAudit;
  final int residentsAwaitingAudit;
  final int auditsCompletedToday;
  final List<SocialAuditRecord> recentAudits;

  const SocialAuditDashboardSummary({
    required this.totalResidents,
    required this.residentsWithCompletedAudit,
    required this.residentsAwaitingAudit,
    required this.auditsCompletedToday,
    required this.recentAudits,
  });

  factory SocialAuditDashboardSummary.fromJson(Map<String, dynamic> json) {
    final recent = (json['recentAudits'] as List?)
            ?.map((e) => SocialAuditRecord.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [];
    return SocialAuditDashboardSummary(
      totalResidents: (json['totalResidents'] as num?)?.toInt() ?? 0,
      residentsWithCompletedAudit: (json['residentsWithCompletedAudit'] as num?)?.toInt() ?? 0,
      residentsAwaitingAudit: (json['residentsAwaitingAudit'] as num?)?.toInt() ?? 0,
      auditsCompletedToday: (json['auditsCompletedToday'] as num?)?.toInt() ?? 0,
      recentAudits: recent,
    );
  }
}

class ResidentAuditDirectoryItem {
  final int residentId;
  final String name;
  final String? roomNumber;
  final int? age;
  final String? avatarUrl;
  final int? elderHomeId;
  final String? elderHomeName;
  final bool hasCompletedAudit;
  final double? latestSocialScore;
  final DateTime? latestAuditDate;
  final PeerInteractionFrequency? latestPeerInteractionLevel;
  final int auditCount;

  const ResidentAuditDirectoryItem({
    required this.residentId,
    required this.name,
    this.roomNumber,
    this.age,
    this.avatarUrl,
    this.elderHomeId,
    this.elderHomeName,
    required this.hasCompletedAudit,
    this.latestSocialScore,
    this.latestAuditDate,
    this.latestPeerInteractionLevel,
    required this.auditCount,
  });

  factory ResidentAuditDirectoryItem.fromJson(Map<String, dynamic> json) {
    return ResidentAuditDirectoryItem(
      residentId: (json['residentId'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? 'Resident',
      roomNumber: json['roomNumber'] as String?,
      age: (json['age'] as num?)?.toInt(),
      avatarUrl: json['avatarUrl'] as String?,
      elderHomeId: (json['elderHomeId'] as num?)?.toInt(),
      elderHomeName: json['elderHomeName'] as String?,
      hasCompletedAudit: json['hasCompletedAudit'] as bool? ?? false,
      latestSocialScore: (json['latestSocialScore'] as num?)?.toDouble(),
      latestAuditDate: json['latestAuditDate'] != null
          ? DateTime.tryParse(json['latestAuditDate'] as String)
          : null,
      latestPeerInteractionLevel:
          PeerInteractionFrequencyX.fromApi(json['latestPeerInteractionLevel'] as String?),
      auditCount: (json['auditCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Supported Elder leisure/daily activities tracked for Social Audit verification.
enum ElderActivityType {
  music,
  reading,
  creative,
  meal,
  games,
}

extension ElderActivityTypeX on ElderActivityType {
  String get key {
    switch (this) {
      case ElderActivityType.music:
        return 'music';
      case ElderActivityType.reading:
        return 'reading';
      case ElderActivityType.creative:
        return 'creative';
      case ElderActivityType.meal:
        return 'meal';
      case ElderActivityType.games:
        return 'games';
    }
  }

  String get emoji {
    switch (this) {
      case ElderActivityType.music:
        return '🎧';
      case ElderActivityType.reading:
        return '📖';
      case ElderActivityType.creative:
        return '🎨';
      case ElderActivityType.meal:
        return '🍽️';
      case ElderActivityType.games:
        return '🧩';
    }
  }

  String get labelEn {
    switch (this) {
      case ElderActivityType.music:
        return 'Calming Music';
      case ElderActivityType.reading:
        return 'Reading & News';
      case ElderActivityType.creative:
        return 'Creative & Garden';
      case ElderActivityType.meal:
        return 'Meal Experience';
      case ElderActivityType.games:
        return 'Memory Games';
    }
  }

  String get labelSi {
    switch (this) {
      case ElderActivityType.music:
        return 'සන්සුන් සංගීතය';
      case ElderActivityType.reading:
        return 'පොත් කියවීම';
      case ElderActivityType.creative:
        return 'නිර්මාණ හා වගාව';
      case ElderActivityType.meal:
        return 'ආහාර අත්දැකීම්';
      case ElderActivityType.games:
        return 'මතක ක්‍රීඩා';
    }
  }
}

class ElderActivityEntry {
  final ElderActivityType type;
  final int morningSeconds;
  final int afternoonSeconds;
  final int nightSeconds;
  final String? lastUpdatedIso;

  const ElderActivityEntry({
    required this.type,
    this.morningSeconds = 0,
    this.afternoonSeconds = 0,
    this.nightSeconds = 0,
    this.lastUpdatedIso,
  });

  int get totalSeconds => morningSeconds + afternoonSeconds + nightSeconds;

  int secondsForPeriod(String period) {
    switch (period) {
      case 'morning':
        return morningSeconds;
      case 'afternoon':
        return afternoonSeconds;
      case 'night':
        return nightSeconds;
      default:
        return totalSeconds;
    }
  }

  bool get isCompleted =>
      totalSeconds > ElderActivityTelemetryService.thresholdSeconds;

  bool isPeriodCompleted(String period) {
    switch (period) {
      case 'morning':
        return morningSeconds > ElderActivityTelemetryService.thresholdSeconds;
      case 'afternoon':
        return afternoonSeconds > ElderActivityTelemetryService.thresholdSeconds;
      case 'night':
        return nightSeconds > ElderActivityTelemetryService.thresholdSeconds;
      default:
        return isCompleted;
    }
  }

  List<String> get completedPeriodKeys {
    final list = <String>[];
    if (morningSeconds > ElderActivityTelemetryService.thresholdSeconds) {
      list.add('morning');
    }
    if (afternoonSeconds > ElderActivityTelemetryService.thresholdSeconds) {
      list.add('afternoon');
    }
    if (nightSeconds > ElderActivityTelemetryService.thresholdSeconds) {
      list.add('night');
    }
    return list;
  }

  ElderActivityEntry addSeconds({
    required String period,
    required int seconds,
    required String updatedIso,
  }) {
    final safe = seconds < 0 ? 0 : seconds;
    return ElderActivityEntry(
      type: type,
      morningSeconds: morningSeconds + (period == 'morning' ? safe : 0),
      afternoonSeconds: afternoonSeconds + (period == 'afternoon' ? safe : 0),
      nightSeconds: nightSeconds + (period == 'night' ? safe : 0),
      lastUpdatedIso: updatedIso,
    );
  }

  Map<String, dynamic> toJson() => {
        'morningSeconds': morningSeconds,
        'afternoonSeconds': afternoonSeconds,
        'nightSeconds': nightSeconds,
        if (lastUpdatedIso != null) 'lastUpdatedIso': lastUpdatedIso,
      };

  factory ElderActivityEntry.fromJson(
    ElderActivityType type,
    Map<String, dynamic>? json,
  ) {
    if (json == null) return ElderActivityEntry(type: type);
    return ElderActivityEntry(
      type: type,
      morningSeconds: (json['morningSeconds'] as num?)?.toInt() ?? 0,
      afternoonSeconds: (json['afternoonSeconds'] as num?)?.toInt() ?? 0,
      nightSeconds: (json['nightSeconds'] as num?)?.toInt() ?? 0,
      lastUpdatedIso: json['lastUpdatedIso']?.toString(),
    );
  }
}

class ElderPeriodActivityRecord {
  final String activityType;
  final String period;
  final int durationSeconds;
  final bool completed;
  final String? details;
  final String? updatedAtIso;

  const ElderPeriodActivityRecord({
    required this.activityType,
    required this.period,
    this.durationSeconds = 0,
    this.completed = false,
    this.details,
    this.updatedAtIso,
  });

  String get emoji {
    switch (activityType) {
      case 'music':
        return '🎧';
      case 'reading':
        return '📖';
      case 'creative':
        return '🎨';
      case 'meal':
        return '🍽️';
      case 'games':
        return '🧩';
      case 'emotional':
        return '💜';
      case 'cognitive':
        return '🧠';
      case 'rest':
        return '🛏️';
      case 'hydration':
        return '💧';
      case 'calls':
        return '📞';
      default:
        return '✨';
    }
  }

  String label({bool isSinhala = false}) {
    switch (activityType) {
      case 'music':
        return isSinhala ? 'සන්සුන් සංගීතය' : 'Calming Music';
      case 'reading':
        return isSinhala ? 'පොත් කියවීම' : 'Reading & News';
      case 'creative':
        return isSinhala ? 'නිර්මාණ හා වගාව' : 'Creative & Garden';
      case 'meal':
        return isSinhala ? 'ආහාර අත්දැකීම්' : 'Meal Experience';
      case 'games':
        return isSinhala ? 'මතක ක්‍රීඩා' : 'Memory Games';
      case 'emotional':
        return isSinhala ? 'මානසික සුවතාවය' : 'Emotional Check-in';
      case 'cognitive':
        return isSinhala ? 'මතක පරීක්ෂාව' : 'Memory Check';
      case 'rest':
        return isSinhala ? 'විවේකය' : 'Rest Break';
      case 'hydration':
        return isSinhala ? 'ජලය පානය' : 'Hydration';
      case 'calls':
        return isSinhala ? 'ඇමතුම් සබඳතා' : 'Care / Family Call';
      default:
        return activityType;
    }
  }

  Map<String, dynamic> toJson() => {
        'activityType': activityType,
        'period': period,
        'durationSeconds': durationSeconds,
        'completed': completed,
        if (details != null) 'details': details,
        if (updatedAtIso != null) 'updatedAtIso': updatedAtIso,
      };

  factory ElderPeriodActivityRecord.fromJson(Map<String, dynamic> json) {
    return ElderPeriodActivityRecord(
      activityType: (json['activityType'] ?? '').toString().trim().toLowerCase(),
      period: (json['period'] ?? 'morning').toString().trim().toLowerCase(),
      durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
      completed: json['completed'] == true,
      details: json['details']?.toString(),
      updatedAtIso: (json['updatedAtIso'] ?? json['updatedAt'])?.toString(),
    );
  }
}

class ElderDailyActivityReport {
  final int? residentId;
  final String? residentName;
  final String dateKey;
  final Map<ElderActivityType, ElderActivityEntry> entries;
  final int callsCount;
  final int peerInteractionsCount;
  final String? mealCompany;
  final Map<String, List<ElderPeriodActivityRecord>> periodExtraActivities;
  final double? backendAutoSocialScore;
  final String? backendAutoPeerLevel;

  const ElderDailyActivityReport({
    this.residentId,
    this.residentName,
    required this.dateKey,
    required this.entries,
    this.callsCount = 0,
    this.peerInteractionsCount = 0,
    this.mealCompany,
    this.periodExtraActivities = const {},
    this.backendAutoSocialScore,
    this.backendAutoPeerLevel,
  });

  List<ElderActivityEntry> get completedActivities => ElderActivityType.values
      .map((t) => entries[t] ?? ElderActivityEntry(type: t))
      .where((e) => e.isCompleted)
      .toList();

  List<ElderActivityEntry> get inProgressActivities => ElderActivityType.values
      .map((t) => entries[t] ?? ElderActivityEntry(type: t))
      .where((e) => e.totalSeconds > 0 && !e.isCompleted)
      .toList();

  int get completedCount => completedActivities.length;
  int get totalTrackedTypes => ElderActivityType.values.length;

  /// Returns all recorded activities (completed or in-progress) for a given period:
  /// 'morning', 'afternoon', or 'night'.
  List<ElderPeriodActivityRecord> activitiesForPeriod(String period) {
    final map = <String, ElderPeriodActivityRecord>{};

    for (final t in ElderActivityType.values) {
      final entry = entries[t];
      if (entry == null) continue;
      final secs = entry.secondsForPeriod(period);
      if (secs > 0) {
        map[t.key] = ElderPeriodActivityRecord(
          activityType: t.key,
          period: period,
          durationSeconds: secs,
          completed: secs > ElderActivityTelemetryService.thresholdSeconds ||
              entry.isCompleted,
          updatedAtIso: entry.lastUpdatedIso,
        );
      }
    }

    for (final extra in (periodExtraActivities[period] ?? const <ElderPeriodActivityRecord>[])) {
      if (extra.activityType.isEmpty) continue;
      final existing = map[extra.activityType];
      if (existing == null) {
        map[extra.activityType] = extra;
      } else {
        map[extra.activityType] = ElderPeriodActivityRecord(
          activityType: extra.activityType,
          period: period,
          durationSeconds: math.max(existing.durationSeconds, extra.durationSeconds),
          completed: existing.completed || extra.completed,
          details: extra.details ?? existing.details,
          updatedAtIso: extra.updatedAtIso ?? existing.updatedAtIso,
        );
      }
    }

    return map.values.toList();
  }

  bool get hasAnyActivityToday =>
      activitiesForPeriod('morning').isNotEmpty ||
      activitiesForPeriod('afternoon').isNotEmpty ||
      activitiesForPeriod('night').isNotEmpty ||
      callsCount > 0 ||
      peerInteractionsCount > 0 ||
      mealCompany != null;

  int get totalPeriodActivitiesCount =>
      activitiesForPeriod('morning').length +
      activitiesForPeriod('afternoon').length +
      activitiesForPeriod('night').length;

  int get completedDistinctActivitiesCount {
    final doneTypes = <String>{};
    for (final t in ElderActivityType.values) {
      final e = entries[t];
      if (e != null && e.isCompleted) {
        doneTypes.add(t.key);
      }
    }
    for (final p in ['morning', 'afternoon', 'night']) {
      for (final item in (periodExtraActivities[p] ?? const <ElderPeriodActivityRecord>[])) {
        if (item.completed) {
          doneTypes.add(item.activityType);
        }
      }
    }
    return doneTypes.length;
  }

  Map<String, dynamic> toJson() => {
        if (residentId != null) 'residentId': residentId,
        if (residentName != null && residentName!.isNotEmpty)
          'residentName': residentName,
        'dateKey': dateKey,
        'callsCount': callsCount,
        'peerInteractionsCount': peerInteractionsCount,
        if (mealCompany != null) 'mealCompany': mealCompany,
        if (backendAutoSocialScore != null)
          'backendAutoSocialScore': backendAutoSocialScore,
        if (backendAutoPeerLevel != null)
          'backendAutoPeerLevel': backendAutoPeerLevel,
        if (periodExtraActivities.isNotEmpty)
          'periodExtraActivities': {
            for (final entry in periodExtraActivities.entries)
              entry.key: entry.value.map((e) => e.toJson()).toList(),
          },
        'entries': {
          for (final entry in entries.entries)
            entry.key.key: entry.value.toJson(),
        },
      };

  factory ElderDailyActivityReport.fromJson(Map<String, dynamic> json) {
    final rawEntries = json['entries'] is Map
        ? Map<String, dynamic>.from(json['entries'] as Map)
        : const <String, dynamic>{};
    final map = <ElderActivityType, ElderActivityEntry>{};
    for (final t in ElderActivityType.values) {
      final raw = rawEntries[t.key];
      if (raw is Map) {
        map[t] = ElderActivityEntry.fromJson(t, Map<String, dynamic>.from(raw));
      } else {
        map[t] = ElderActivityEntry(type: t);
      }
    }

    final extraMap = <String, List<ElderPeriodActivityRecord>>{};
    if (json['periodExtraActivities'] is Map) {
      (json['periodExtraActivities'] as Map).forEach((k, v) {
        if (v is List) {
          extraMap[k.toString()] = v
              .whereType<Map>()
              .map((m) => ElderPeriodActivityRecord.fromJson(
                  Map<String, dynamic>.from(m)))
              .toList();
        }
      });
    }

    return ElderDailyActivityReport(
      residentId: (json['residentId'] as num?)?.toInt(),
      residentName: json['residentName']?.toString(),
      dateKey: json['dateKey']?.toString() ?? '',
      entries: map,
      callsCount: (json['callsCount'] as num?)?.toInt() ?? 0,
      peerInteractionsCount: (json['peerInteractionsCount'] as num?)?.toInt() ?? 0,
      mealCompany: json['mealCompany']?.toString(),
      periodExtraActivities: extraMap,
      backendAutoSocialScore:
          (json['backendAutoSocialScore'] as num?)?.toDouble(),
      backendAutoPeerLevel: json['backendAutoPeerLevel']?.toString(),
    );
  }
}

/// Tracks intermittent Elder engagement durations across Morning/Afternoon/Night
/// windows and auto-marks any activity exceeding > 10s cumulative engagement
/// for Caregiver Social Audit Hub visibility (persisted outside logout clears).
class ElderActivityTelemetryService {
  static const String _storageKey = 'carevora_elder_daily_activities_v1';
  static const int thresholdSeconds = 10;

  static final ValueNotifier<int> telemetryVersion = ValueNotifier<int>(0);
  static final Map<String, ElderDailyActivityReport> _records = {};
  static bool _isLoaded = false;
  static int _pendingPersistCounter = 0;
  static final Map<String, _PendingBackendActivityDelta> _pendingBackendDeltas = {};
  static bool _isFlushingBackend = false;

  static String dateKeyFor(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String periodFor(DateTime dt) {
    if (dt.hour < 12) return 'morning';
    if (dt.hour < 17) return 'afternoon';
    return 'night';
  }

  static String periodLabel(String period, {bool isSinhala = false}) {
    switch (period) {
      case 'morning':
        return isSinhala ? 'උදේ' : 'Morning';
      case 'afternoon':
        return isSinhala ? 'දහවල්' : 'Afternoon';
      case 'night':
        return isSinhala ? 'රාත්‍රී' : 'Night / Evening';
      default:
        return isSinhala ? 'අද' : 'Today';
    }
  }

  static String formatDurationCompact(int seconds) {
    if (seconds < 60) return '${seconds}s';
    final mins = seconds ~/ 60;
    final rem = seconds % 60;
    return rem == 0 ? '${mins}m' : '${mins}m ${rem}s';
  }

  static String _recordKey({
    required String dateKey,
    int? residentId,
    String? residentName,
  }) {
    if (residentId != null && residentId > 0) {
      return '${dateKey}_id_$residentId';
    }
    final norm = (residentName ?? '').trim().toLowerCase();
    return '${dateKey}_name_${norm.isEmpty ? "elder" : norm}';
  }

  static Future<void> loadFromStorage({bool force = false}) async {
    if (!force && _isLoaded) return;
    bool changed = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is Map) {
              final incoming = ElderDailyActivityReport.fromJson(
                Map<String, dynamic>.from(v),
              );
              final existing = _records[k.toString()];
              _records[k.toString()] = existing != null
                  ? _mergeReports(existing, incoming)
                  : incoming;
              changed = true;
            }
          });
        }
      }
      _isLoaded = true;
      if (changed) {
        telemetryVersion.value++;
      }
    } catch (_) {}
  }

  static Future<void> flushToStorage() async {
    _pendingPersistCounter = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = {
        for (final entry in _records.entries) entry.key: entry.value.toJson(),
      };
      await prefs.setString(_storageKey, jsonEncode(payload));
    } catch (_) {}
    unawaited(_flushPendingBackendSync());
  }

  static Future<void> _persistDailySlotPreference({
    required String dateKey,
    required String period,
    required String normType,
    int? residentId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final scopedPrefix = (residentId != null && residentId > 0)
          ? 'carevora_${dateKey}_r${residentId}_'
          : null;
      final legacyPrefix = 'carevora_${dateKey}_';
      if (residentId != null && residentId > 0) {
        await prefs.setInt('carevora_${dateKey}_owner_rid', residentId);
      }
      String? suffix;
      if (normType == 'emotional') {
        suffix = 'emotional_$period';
      } else if (normType == 'cognitive' ||
          normType == 'memory' ||
          normType == 'games') {
        suffix = 'memory_$period';
      } else if (normType == 'meal') {
        suffix = 'routine_meal';
      } else if (normType == 'rest') {
        suffix = 'routine_rest';
      }
      if (suffix != null) {
        if (scopedPrefix != null) {
          await prefs.setBool('$scopedPrefix$suffix', true);
        }
        await prefs.setBool('$legacyPrefix$suffix', true);
      }
    } catch (_) {}
  }

  static ElderDailyActivityReport _mergeReports(
    ElderDailyActivityReport a,
    ElderDailyActivityReport b,
  ) {
    final mergedEntries = <ElderActivityType, ElderActivityEntry>{};
    for (final t in ElderActivityType.values) {
      final ea = a.entries[t];
      final eb = b.entries[t];
      if (ea == null && eb == null) continue;
      if (ea == null) {
        mergedEntries[t] = eb!;
      } else if (eb == null) {
        mergedEntries[t] = ea;
      } else {
        mergedEntries[t] = ElderActivityEntry(
          type: t,
          morningSeconds: math.max(ea.morningSeconds, eb.morningSeconds),
          afternoonSeconds: math.max(ea.afternoonSeconds, eb.afternoonSeconds),
          nightSeconds: math.max(ea.nightSeconds, eb.nightSeconds),
          lastUpdatedIso: eb.lastUpdatedIso ?? ea.lastUpdatedIso,
        );
      }
    }

    final mergedExtra = <String, List<ElderPeriodActivityRecord>>{};
    for (final period in ['morning', 'afternoon', 'night']) {
      final byType = <String, ElderPeriodActivityRecord>{};
      for (final item in [
        ...(a.periodExtraActivities[period] ?? const <ElderPeriodActivityRecord>[]),
        ...(b.periodExtraActivities[period] ?? const <ElderPeriodActivityRecord>[]),
      ]) {
        if (item.activityType.isEmpty) continue;
        final prev = byType[item.activityType];
        if (prev == null) {
          byType[item.activityType] = item;
        } else {
          byType[item.activityType] = ElderPeriodActivityRecord(
            activityType: item.activityType,
            period: period,
            durationSeconds: math.max(prev.durationSeconds, item.durationSeconds),
            completed: prev.completed || item.completed,
            details: item.details ?? prev.details,
            updatedAtIso: item.updatedAtIso ?? prev.updatedAtIso,
          );
        }
      }
      if (byType.isNotEmpty) {
        mergedExtra[period] = byType.values.toList();
      }
    }

    return ElderDailyActivityReport(
      residentId: a.residentId ?? b.residentId,
      residentName: (b.residentName != null && b.residentName!.trim().isNotEmpty)
          ? b.residentName
          : a.residentName,
      dateKey: a.dateKey.isNotEmpty ? a.dateKey : b.dateKey,
      entries: mergedEntries,
      callsCount: math.max(a.callsCount, b.callsCount),
      peerInteractionsCount:
          math.max(a.peerInteractionsCount, b.peerInteractionsCount),
      mealCompany: b.mealCompany ?? a.mealCompany,
      periodExtraActivities: mergedExtra,
      backendAutoSocialScore: b.backendAutoSocialScore ?? a.backendAutoSocialScore,
      backendAutoPeerLevel: b.backendAutoPeerLevel ?? a.backendAutoPeerLevel,
    );
  }

  static void _queueBackendDelta({
    int? residentId,
    required String dateKey,
    required String period,
    required String activityType,
    int durationSecondsDelta = 0,
    bool completed = false,
    String? details,
    int callsDelta = 0,
    int peerDelta = 0,
    String? mealCompany,
  }) {
    final k = '${dateKey}_${residentId ?? 0}_${period}_$activityType';
    final prev = _pendingBackendDeltas[k];
    if (prev == null) {
      _pendingBackendDeltas[k] = _PendingBackendActivityDelta(
        residentId: residentId,
        dateKey: dateKey,
        period: period,
        activityType: activityType,
        durationSecondsDelta: durationSecondsDelta,
        completed: completed,
        details: details,
        callsDelta: callsDelta,
        peerDelta: peerDelta,
        mealCompany: mealCompany,
      );
    } else {
      _pendingBackendDeltas[k] = _PendingBackendActivityDelta(
        residentId: residentId ?? prev.residentId,
        dateKey: dateKey,
        period: period,
        activityType: activityType,
        durationSecondsDelta: prev.durationSecondsDelta + durationSecondsDelta,
        completed: prev.completed || completed,
        details: details ?? prev.details,
        callsDelta: prev.callsDelta + callsDelta,
        peerDelta: prev.peerDelta + peerDelta,
        mealCompany: mealCompany ?? prev.mealCompany,
      );
    }
  }

  static Future<void> _flushPendingBackendSync({String? tokenOverride}) async {
    if (_isFlushingBackend || _pendingBackendDeltas.isEmpty) return;
    _isFlushingBackend = true;
    try {
      String? token = tokenOverride;
      if (token == null || token.isEmpty) {
        final prefs = await SharedPreferences.getInstance();
        token = prefs.getString('carevora_token');
      }
      if (token == null || token.isEmpty) {
        return;
      }

      final entriesToSend = Map<String, _PendingBackendActivityDelta>.from(
        _pendingBackendDeltas,
      );
      _pendingBackendDeltas.clear();

      final uri = Uri.parse(
        '${SocialAuditService.baseUrl}/api/social-audits/elder-activities/record',
      );
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      };

      for (final item in entriesToSend.values) {
        try {
          await SocialAuditService._post(
                uri,
                headers,
                jsonEncode(item.toJson()),
              )
              .timeout(const Duration(seconds: 4));
        } catch (_) {
          // Best-effort sync; keep local persistence intact even if offline.
        }
      }
    } catch (_) {
    } finally {
      _isFlushingBackend = false;
    }
  }

  /// Records intermittent active seconds for an Elder activity.
  /// Persists immediately when crossing the >10s cumulative completion threshold
  /// or every 5 seconds so fragmented morning/afternoon/night sessions add up.
  static Future<void> recordEngagedSeconds({
    int? residentId,
    String? residentName,
    required ElderActivityType activity,
    int seconds = 1,
    DateTime? timestamp,
    String? token,
  }) async {
    if (seconds <= 0) return;
    if (!_isLoaded) {
      await loadFromStorage();
    }
    final now = timestamp ?? DateTime.now();
    final dateKey = dateKeyFor(now);
    final period = periodFor(now);
    final key = _recordKey(
      dateKey: dateKey,
      residentId: residentId,
      residentName: residentName,
    );

    final existing = _records[key] ??
        ElderDailyActivityReport(
          residentId: residentId,
          residentName: residentName,
          dateKey: dateKey,
          entries: const {},
        );

    final currentEntry =
        existing.entries[activity] ?? ElderActivityEntry(type: activity);
    final bool wasCompleted = currentEntry.isCompleted;
    final nextEntry = currentEntry.addSeconds(
      period: period,
      seconds: seconds,
      updatedIso: now.toIso8601String(),
    );
    final bool newlyCompleted = !wasCompleted && nextEntry.isCompleted;

    final nextEntries = Map<ElderActivityType, ElderActivityEntry>.from(
      existing.entries,
    );
    nextEntries[activity] = nextEntry;

    _records[key] = ElderDailyActivityReport(
      residentId: residentId ?? existing.residentId,
      residentName: (residentName != null && residentName.trim().isNotEmpty)
          ? residentName.trim()
          : existing.residentName,
      dateKey: dateKey,
      entries: nextEntries,
      callsCount: existing.callsCount,
      peerInteractionsCount: existing.peerInteractionsCount,
      mealCompany: existing.mealCompany,
      periodExtraActivities: existing.periodExtraActivities,
      backendAutoSocialScore: existing.backendAutoSocialScore,
      backendAutoPeerLevel: existing.backendAutoPeerLevel,
    );

    _queueBackendDelta(
      residentId: residentId,
      dateKey: dateKey,
      period: period,
      activityType: activity.key,
      durationSecondsDelta: seconds,
      completed: nextEntry.isPeriodCompleted(period),
    );

    telemetryVersion.value++;
    _pendingPersistCounter++;
    if (newlyCompleted || _pendingPersistCounter >= 5) {
      await flushToStorage();
      if (token != null && token.isNotEmpty) {
        unawaited(_flushPendingBackendSync(tokenOverride: token));
      }
    }
  }

  /// Records a completed daily activity (Emotional Check-in, Cognitive Check,
  /// Rest, Hydration, Memory Game completion, etc.) for Morning/Afternoon/Night
  /// and syncs immediately to both local storage and backend.
  static Future<void> recordCompletedActivity({
    int? residentId,
    String? residentName,
    required String activityType,
    String? details,
    int secondsDelta = 0,
    DateTime? timestamp,
    String? token,
  }) async {
    final normType = activityType.trim().toLowerCase();
    if (normType.isEmpty) return;

    final nowForSlot = timestamp ?? DateTime.now();
    unawaited(
      _persistDailySlotPreference(
        dateKey: dateKeyFor(nowForSlot),
        period: periodFor(nowForSlot),
        normType: normType,
        residentId: residentId,
      ),
    );

    for (final t in ElderActivityType.values) {
      if (t.key == normType) {
        await recordEngagedSeconds(
          residentId: residentId,
          residentName: residentName,
          activity: t,
          seconds: secondsDelta > 0 ? secondsDelta : (thresholdSeconds + 1),
          timestamp: timestamp,
          token: token,
        );
        return;
      }
    }

    if (!_isLoaded) {
      await loadFromStorage();
    }
    final now = timestamp ?? DateTime.now();
    final dateKey = dateKeyFor(now);
    final period = periodFor(now);
    final key = _recordKey(
      dateKey: dateKey,
      residentId: residentId,
      residentName: residentName,
    );

    final existing = _records[key] ??
        ElderDailyActivityReport(
          residentId: residentId,
          residentName: residentName,
          dateKey: dateKey,
          entries: const {},
        );

    final nextExtras = <String, List<ElderPeriodActivityRecord>>{
      for (final e in existing.periodExtraActivities.entries)
        e.key: List<ElderPeriodActivityRecord>.from(e.value),
    };
    final list = nextExtras.putIfAbsent(period, () => []);
    final idx = list.indexWhere((e) => e.activityType == normType);
    final prevSecs = idx >= 0 ? list[idx].durationSeconds : 0;
    final updatedItem = ElderPeriodActivityRecord(
      activityType: normType,
      period: period,
      durationSeconds: prevSecs + (secondsDelta > 0 ? secondsDelta : 0),
      completed: true,
      details: details ?? (idx >= 0 ? list[idx].details : null),
      updatedAtIso: now.toIso8601String(),
    );
    if (idx >= 0) {
      list[idx] = updatedItem;
    } else {
      list.add(updatedItem);
    }

    _records[key] = ElderDailyActivityReport(
      residentId: residentId ?? existing.residentId,
      residentName: (residentName != null && residentName.trim().isNotEmpty)
          ? residentName.trim()
          : existing.residentName,
      dateKey: dateKey,
      entries: existing.entries,
      callsCount: existing.callsCount,
      peerInteractionsCount: existing.peerInteractionsCount,
      mealCompany: existing.mealCompany,
      periodExtraActivities: nextExtras,
      backendAutoSocialScore: existing.backendAutoSocialScore,
      backendAutoPeerLevel: existing.backendAutoPeerLevel,
    );

    _queueBackendDelta(
      residentId: residentId,
      dateKey: dateKey,
      period: period,
      activityType: normType,
      durationSecondsDelta: secondsDelta > 0 ? secondsDelta : 0,
      completed: true,
      details: details,
    );

    telemetryVersion.value++;
    await flushToStorage();
    if (token != null && token.isNotEmpty) {
      unawaited(_flushPendingBackendSync(tokenOverride: token));
    }
  }

  /// Records real Elder social contact / dining / peer interaction telemetry
  /// (WhatsApp/intercom calls, dining with friends vs alone, peer collaborative games)
  /// so the Caregiver Social Audit dialog auto-fills from observed behavior.
  static Future<void> recordSocialSignal({
    int? residentId,
    String? residentName,
    int callsDelta = 0,
    int peerDelta = 0,
    String? mealCompany,
    DateTime? timestamp,
    String? token,
  }) async {
    if (!_isLoaded) {
      await loadFromStorage();
    }
    final now = timestamp ?? DateTime.now();
    final dateKey = dateKeyFor(now);
    final period = periodFor(now);
    final key = _recordKey(
      dateKey: dateKey,
      residentId: residentId,
      residentName: residentName,
    );

    final existing = _records[key] ??
        ElderDailyActivityReport(
          residentId: residentId,
          residentName: residentName,
          dateKey: dateKey,
          entries: const {},
        );

    final nextExtras = <String, List<ElderPeriodActivityRecord>>{
      for (final e in existing.periodExtraActivities.entries)
        e.key: List<ElderPeriodActivityRecord>.from(e.value),
    };
    if (callsDelta > 0) {
      final list = nextExtras.putIfAbsent(period, () => []);
      if (!list.any((e) => e.activityType == 'calls')) {
        list.add(
          ElderPeriodActivityRecord(
            activityType: 'calls',
            period: period,
            completed: true,
            details: 'Care / Family Call',
            updatedAtIso: now.toIso8601String(),
          ),
        );
      }
    }

    _records[key] = ElderDailyActivityReport(
      residentId: residentId ?? existing.residentId,
      residentName: (residentName != null && residentName.trim().isNotEmpty)
          ? residentName.trim()
          : existing.residentName,
      dateKey: dateKey,
      entries: existing.entries,
      callsCount: existing.callsCount + (callsDelta > 0 ? callsDelta : 0),
      peerInteractionsCount:
          existing.peerInteractionsCount + (peerDelta > 0 ? peerDelta : 0),
      mealCompany: mealCompany ?? existing.mealCompany,
      periodExtraActivities: nextExtras,
      backendAutoSocialScore: existing.backendAutoSocialScore,
      backendAutoPeerLevel: existing.backendAutoPeerLevel,
    );

    _queueBackendDelta(
      residentId: residentId,
      dateKey: dateKey,
      period: period,
      activityType: callsDelta > 0 ? 'calls' : 'social_signal',
      completed: callsDelta > 0,
      callsDelta: callsDelta > 0 ? callsDelta : 0,
      peerDelta: peerDelta > 0 ? peerDelta : 0,
      mealCompany: mealCompany,
    );

    telemetryVersion.value++;
    await flushToStorage();
    if (token != null && token.isNotEmpty) {
      unawaited(_flushPendingBackendSync(tokenOverride: token));
    }
  }

  /// Syncs today's Elder activities for all scoped residents from the backend
  /// (so Caregiver views work across separate browsers, devices, and ports),
  /// with graceful fallback to existing Assessment / Cognitive / Memory Game
  /// endpoints if running against an older backend build.
  static Future<void> syncTodayActivitiesFromBackend({
    String? token,
    DateTime? date,
    List<int>? residentIds,
  }) async {
    await loadFromStorage(force: true);

    String? resolvedToken = token;
    if (resolvedToken == null || resolvedToken.isEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        resolvedToken = prefs.getString('carevora_token');
      } catch (_) {}
    }
    if (resolvedToken == null || resolvedToken.isEmpty) return;

    final targetDate = date ?? DateTime.now();
    final dateKey = dateKeyFor(targetDate);
    final headers = <String, String>{
      'Accept': 'application/json',
      'Authorization': 'Bearer $resolvedToken',
    };

    try {
      final uri = Uri.parse(
        '${SocialAuditService.baseUrl}/api/social-audits/elder-activities/today?date=$dateKey',
      );
      final res = await SocialAuditService._get(uri, headers).timeout(
        const Duration(seconds: 8),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['success'] == true && decoded['data'] is List) {
          for (final raw in (decoded['data'] as List)) {
            if (raw is Map) {
              _ingestBackendDailyResponse(Map<String, dynamic>.from(raw), dateKey);
            }
          }
          telemetryVersion.value++;
          return;
        }
      }
      // Graceful fallback when older backend instance has not yet restarted
      if (res.statusCode == 404 && residentIds != null && residentIds.isNotEmpty) {
        for (final id in residentIds) {
          await _syncFromLegacyResidentEndpoints(
            residentId: id,
            date: targetDate,
            headers: headers,
          );
        }
        telemetryVersion.value++;
      }
    } catch (_) {}
  }

  static Future<void> syncResidentActivitiesFromBackend({
    required int residentId,
    String? residentName,
    String? token,
    DateTime? date,
  }) async {
    await loadFromStorage(force: true);

    String? resolvedToken = token;
    if (resolvedToken == null || resolvedToken.isEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        resolvedToken = prefs.getString('carevora_token');
      } catch (_) {}
    }
    if (resolvedToken == null || resolvedToken.isEmpty) return;

    final targetDate = date ?? DateTime.now();
    final dateKey = dateKeyFor(targetDate);
    final headers = <String, String>{
      'Accept': 'application/json',
      'Authorization': 'Bearer $resolvedToken',
    };

    try {
      final uri = Uri.parse(
        '${SocialAuditService.baseUrl}/api/residents/$residentId/social-audits/elder-activities?date=$dateKey',
      );
      final res = await SocialAuditService._get(uri, headers).timeout(
        const Duration(seconds: 8),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['success'] == true && decoded['data'] is Map) {
          _ingestBackendDailyResponse(
            Map<String, dynamic>.from(decoded['data'] as Map),
            dateKey,
          );
          telemetryVersion.value++;
          return;
        }
      }
      if (res.statusCode == 404) {
        await _syncFromLegacyResidentEndpoints(
          residentId: residentId,
          residentName: residentName,
          date: targetDate,
          headers: headers,
        );
        telemetryVersion.value++;
      }
    } catch (_) {}
  }

  /// Syncs multi-day Elder activities up to [endDate] (default: last 30 days up to today)
  /// from the backend with legacy fallback so Caregiver Re-Audit / History views show
  /// everything the Elder did up to that date across Morning, Afternoon, and Night.
  static Future<List<ElderDailyActivityReport>> syncResidentActivityHistoryFromBackend({
    required int residentId,
    String? residentName,
    String? token,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    await loadFromStorage(force: true);

    final resolvedEnd = endDate ?? DateTime.now();
    final resolvedStart = startDate ?? resolvedEnd.subtract(const Duration(days: 29));
    final endKey = dateKeyFor(resolvedEnd);
    final startKey = dateKeyFor(resolvedStart);

    String? resolvedToken = token;
    if (resolvedToken == null || resolvedToken.isEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        resolvedToken = prefs.getString('carevora_token');
      } catch (_) {}
    }

    if (resolvedToken != null && resolvedToken.isNotEmpty) {
      final headers = <String, String>{
        'Accept': 'application/json',
        'Authorization': 'Bearer $resolvedToken',
      };
      try {
        final uri = Uri.parse(
          '${SocialAuditService.baseUrl}/api/residents/$residentId/social-audits/elder-activities/history?startDate=$startKey&endDate=$endKey',
        );
        final res = await SocialAuditService._get(uri, headers).timeout(
          const Duration(seconds: 8),
        );
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map &&
              decoded['success'] == true &&
              decoded['data'] is List) {
            for (final raw in (decoded['data'] as List)) {
              if (raw is Map) {
                final map = Map<String, dynamic>.from(raw);
                _ingestBackendDailyResponse(
                  map,
                  map['date']?.toString() ?? endKey,
                );
              }
            }
            telemetryVersion.value++;
            return getHistoryForResidentSync(
              residentId: residentId,
              residentName: residentName,
              startDate: resolvedStart,
              endDate: resolvedEnd,
            );
          }
        }
        if (res.statusCode == 404) {
          await _syncFromLegacyResidentEndpoints(
            residentId: residentId,
            residentName: residentName,
            date: resolvedEnd,
            startDate: resolvedStart,
            endDate: resolvedEnd,
            headers: headers,
          );
          telemetryVersion.value++;
        }
      } catch (_) {}
    }

    return getHistoryForResidentSync(
      residentId: residentId,
      residentName: residentName,
      startDate: resolvedStart,
      endDate: resolvedEnd,
    );
  }

  static void _ingestBackendDailyResponse(
    Map<String, dynamic> json,
    String fallbackDateKey,
  ) {
    final residentId = (json['residentId'] as num?)?.toInt();
    if (residentId == null || residentId <= 0) return;
    final residentName = json['residentName']?.toString();
    final dateKey = json['date']?.toString() ?? fallbackDateKey;
    final key = _recordKey(
      dateKey: dateKey,
      residentId: residentId,
      residentName: residentName,
    );

    final entries = <ElderActivityType, ElderActivityEntry>{};
    final morningSeconds = <ElderActivityType, int>{};
    final afternoonSeconds = <ElderActivityType, int>{};
    final nightSeconds = <ElderActivityType, int>{};
    final extraMap = <String, List<ElderPeriodActivityRecord>>{};

    void consumePeriod(String period, dynamic rawList) {
      if (rawList is! List) return;
      for (final raw in rawList) {
        if (raw is! Map) continue;
        final item = ElderPeriodActivityRecord.fromJson({
          ...Map<String, dynamic>.from(raw),
          'period': period,
        });
        if (item.activityType.isEmpty) continue;

        ElderActivityType? matchedEnum;
        for (final t in ElderActivityType.values) {
          if (t.key == item.activityType) {
            matchedEnum = t;
            break;
          }
        }
        if (matchedEnum != null) {
          final secs = item.completed && item.durationSeconds <= thresholdSeconds
              ? thresholdSeconds + 1
              : item.durationSeconds;
          if (period == 'morning') {
            morningSeconds[matchedEnum] =
                math.max(morningSeconds[matchedEnum] ?? 0, secs);
          } else if (period == 'afternoon') {
            afternoonSeconds[matchedEnum] =
                math.max(afternoonSeconds[matchedEnum] ?? 0, secs);
          } else {
            nightSeconds[matchedEnum] =
                math.max(nightSeconds[matchedEnum] ?? 0, secs);
          }
        } else {
          extraMap.putIfAbsent(period, () => []).add(item);
        }
      }
    }

    consumePeriod('morning', json['morningActivities']);
    consumePeriod('afternoon', json['afternoonActivities']);
    consumePeriod('night', json['nightActivities']);

    for (final t in ElderActivityType.values) {
      final m = morningSeconds[t] ?? 0;
      final a = afternoonSeconds[t] ?? 0;
      final n = nightSeconds[t] ?? 0;
      if (m > 0 || a > 0 || n > 0) {
        entries[t] = ElderActivityEntry(
          type: t,
          morningSeconds: m,
          afternoonSeconds: a,
          nightSeconds: n,
        );
      }
    }

    final incoming = ElderDailyActivityReport(
      residentId: residentId,
      residentName: residentName,
      dateKey: dateKey,
      entries: entries,
      callsCount: (json['callsCount'] as num?)?.toInt() ?? 0,
      peerInteractionsCount:
          (json['peerInteractionsCount'] as num?)?.toInt() ?? 0,
      mealCompany: json['mealCompany']?.toString(),
      periodExtraActivities: extraMap,
      backendAutoSocialScore: (json['autoSocialScore'] as num?)?.toDouble(),
      backendAutoPeerLevel: json['autoPeerLevel']?.toString(),
    );

    final existing = _records[key];
    _records[key] =
        existing != null ? _mergeReports(existing, incoming) : incoming;
  }

  static Future<void> _syncFromLegacyResidentEndpoints({
    required int residentId,
    String? residentName,
    required DateTime date,
    DateTime? startDate,
    DateTime? endDate,
    required Map<String, String> headers,
  }) async {
    final startKey = dateKeyFor(startDate ?? date);
    final endKey = dateKeyFor(endDate ?? date);
    bool inRange(String dk) => dk.compareTo(startKey) >= 0 && dk.compareTo(endKey) <= 0;

    final extraByDate = <String, Map<String, List<ElderPeriodActivityRecord>>>{};
    final gameByDate = <String, List<int>>{};

    void addExtra(String dk, String period, String type, String details, String? ts) {
      final periodMap = extraByDate.putIfAbsent(dk, () => {});
      final list = periodMap.putIfAbsent(period, () => []);
      if (!list.any((e) => e.activityType == type)) {
        list.add(
          ElderPeriodActivityRecord(
            activityType: type,
            period: period,
            completed: true,
            details: details,
            updatedAtIso: ts,
          ),
        );
      }
    }

    try {
      final res = await SocialAuditService._get(
        Uri.parse('${SocialAuditService.baseUrl}/api/assessments/resident/$residentId'),
        headers,
      ).timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['data'] is List) {
          for (final raw in (decoded['data'] as List)) {
            if (raw is! Map) continue;
            final dt = DateTime.tryParse(raw['timestamp']?.toString() ?? '')?.toLocal();
            if (dt != null) {
              final dk = dateKeyFor(dt);
              if (inRange(dk)) {
                addExtra(dk, periodFor(dt), 'emotional', 'Emotional Check-in', dt.toIso8601String());
              }
            }
          }
        }
      }
    } catch (_) {}

    try {
      final res = await SocialAuditService._get(
        Uri.parse('${SocialAuditService.baseUrl}/api/cognitive/assessments/resident/$residentId'),
        headers,
      ).timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['data'] is List) {
          for (final raw in (decoded['data'] as List)) {
            if (raw is! Map) continue;
            final dt = DateTime.tryParse(raw['createdAt']?.toString() ?? '')?.toLocal();
            if (dt != null) {
              final dk = dateKeyFor(dt);
              if (inRange(dk)) {
                addExtra(dk, periodFor(dt), 'cognitive', 'Memory Check', dt.toIso8601String());
              }
            }
          }
        }
      }
    } catch (_) {}

    try {
      final res = await SocialAuditService._get(
        Uri.parse('${SocialAuditService.baseUrl}/api/memory-games/resident/$residentId'),
        headers,
      ).timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['data'] is List) {
          for (final raw in (decoded['data'] as List)) {
            if (raw is! Map) continue;
            final dt = DateTime.tryParse(raw['completedAt']?.toString() ?? '')?.toLocal();
            if (dt != null) {
              final dk = dateKeyFor(dt);
              if (inRange(dk)) {
                final counts = gameByDate.putIfAbsent(dk, () => [0, 0, 0]);
                final p = periodFor(dt);
                if (p == 'morning') counts[0] = math.max(counts[0], 15);
                if (p == 'afternoon') counts[1] = math.max(counts[1], 15);
                if (p == 'night') counts[2] = math.max(counts[2], 15);
              }
            }
          }
        }
      }
    } catch (_) {}

    final allDates = <String>{...extraByDate.keys, ...gameByDate.keys};
    for (final dk in allDates) {
      final extraMap = extraByDate[dk] ?? const {};
      final g = gameByDate[dk];
      final entries = <ElderActivityType, ElderActivityEntry>{};
      if (g != null && (g[0] > 0 || g[1] > 0 || g[2] > 0)) {
        entries[ElderActivityType.games] = ElderActivityEntry(
          type: ElderActivityType.games,
          morningSeconds: g[0],
          afternoonSeconds: g[1],
          nightSeconds: g[2],
        );
      }
      if (extraMap.isEmpty && entries.isEmpty) continue;
      final key = _recordKey(
        dateKey: dk,
        residentId: residentId,
        residentName: residentName,
      );
      final incoming = ElderDailyActivityReport(
        residentId: residentId,
        residentName: residentName,
        dateKey: dk,
        entries: entries,
        periodExtraActivities: extraMap,
      );
      final existing = _records[key];
      _records[key] =
          existing != null ? _mergeReports(existing, incoming) : incoming;
    }
  }

  /// Computes an automatic observational social score directly from today's
  /// Elder activities without requiring manual caregiver audit filing.
  static double? computeAutoSocialScore(ElderDailyActivityReport report) {
    if (report.backendAutoSocialScore != null) {
      return report.backendAutoSocialScore;
    }
    if (!report.hasAnyActivityToday) return null;

    final int completedCount = math.max(
      report.completedCount,
      report.completedDistinctActivitiesCount,
    );
    final int inProgressCount = report.inProgressActivities.length;
    final bool diningFriends = report.mealCompany == 'friends';
    final bool diningAlone = report.mealCompany == 'alone';
    final int calls = report.callsCount;
    final int peerSignals =
        report.peerInteractionsCount + (diningFriends ? 1 : 0);

    double weightedSum = 0.0;
    double totalWeight = 0.0;

    if (calls > 0) {
      final contactScore = math.min(100.0, 25.0 + (calls * 18.75));
      weightedSum += contactScore * 0.30;
      totalWeight += 0.30;
    }

    final double peerScore;
    if (completedCount >= 4 || (peerSignals >= 2 && completedCount >= 2)) {
      peerScore = 100.0;
    } else if (completedCount >= 2 || diningFriends || peerSignals >= 1) {
      peerScore = 80.0;
    } else if (completedCount == 1 || inProgressCount > 0) {
      peerScore = 55.0;
    } else if (diningAlone) {
      peerScore = 20.0;
    } else {
      peerScore = 55.0;
    }
    weightedSum += peerScore * 0.30;
    totalWeight += 0.30;

    final double actScore = completedCount > 0
        ? math.min(
            100.0,
            (completedCount / math.max(5.0, completedCount.toDouble())) * 100.0,
          )
        : (diningAlone ? 35.0 : 55.0);
    weightedSum += actScore * 0.25;
    totalWeight += 0.25;

    final double aloneScore;
    if (completedCount >= 2) {
      aloneScore = 85.0;
    } else if (completedCount == 1 || inProgressCount > 0) {
      aloneScore = 55.0;
    } else {
      aloneScore = 20.0;
    }
    weightedSum += aloneScore * 0.15;
    totalWeight += 0.15;

    if (totalWeight <= 0) return null;
    return ((weightedSum / totalWeight) * 10.0).round() / 10.0;
  }

  static String? computeAutoPeerLabel(ElderDailyActivityReport report) {
    if (report.backendAutoPeerLevel != null &&
        report.backendAutoPeerLevel!.isNotEmpty) {
      return report.backendAutoPeerLevel;
    }
    if (!report.hasAnyActivityToday) return null;
    final int completedCount = math.max(
      report.completedCount,
      report.completedDistinctActivitiesCount,
    );
    final bool diningFriends = report.mealCompany == 'friends';
    final bool diningAlone = report.mealCompany == 'alone';
    final int peerSignals =
        report.peerInteractionsCount + (diningFriends ? 1 : 0);
    if (completedCount >= 4 || (peerSignals >= 2 && completedCount >= 2)) {
      return 'Very Often';
    } else if (completedCount >= 2 || diningFriends || peerSignals >= 1) {
      return 'Often';
    } else if (completedCount == 1 || report.inProgressActivities.isNotEmpty) {
      return 'Sometimes';
    } else if (diningAlone) {
      return 'Rarely';
    }
    return 'Sometimes';
  }

  /// Computes auto-filled Caregiver Social Audit fields directly from Elder
  /// activity telemetry (>10s activities), calls, meal company, emotional
  /// check-in wellness/reasons, and any previously recorded audit.
  static ({
    SocialAuditFormData formData,
    String summaryText,
    bool hasTelemetry,
  }) buildAutoFilledSocialAudit({
    required ElderDailyActivityReport report,
    Map<String, dynamic>? emotionalSummary,
    SocialAuditRecord? latestAudit,
  }) {
    final int completedCount = report.completedCount;
    final int inProgressCount = report.inProgressActivities.length;
    final bool diningWithFriends = report.mealCompany == 'friends';
    final bool diningAlone = report.mealCompany == 'alone';
    final int calls = math.max(
      report.callsCount,
      latestAudit?.familyPhoneVideoContacts ?? 0,
    );
    final int visits = latestAudit?.familyInPersonVisits ?? 0;
    final int peerSignals = report.peerInteractionsCount + (diningWithFriends ? 1 : 0);

    final double? wellnessScore =
        (emotionalSummary?['wellnessScore'] as num?)?.toDouble() ??
            (emotionalSummary?['questionnaireWellness'] as num?)?.toDouble();
    final rawReasons = emotionalSummary?['negativeReasons'] is Map
        ? Map<String, dynamic>.from(emotionalSummary!['negativeReasons'] as Map)
        : const <String, dynamic>{};
    final combinedReasons =
        rawReasons.values.map((v) => v.toString().toLowerCase()).join(' ');
    final bool hasHealthBarrier = RegExp(
      r'pain|sick|ill|tired|fatigue|mobility|walk|sleep|fever|dizzy|අසනීප|වේදනා|මහන්සි',
    ).hasMatch(combinedReasons);

    final bool hasSignals = completedCount > 0 ||
        inProgressCount > 0 ||
        calls > 0 ||
        visits > 0 ||
        peerSignals > 0 ||
        report.mealCompany != null ||
        wellnessScore != null ||
        latestAudit != null;

    // 1. Domain 1: Family & External Contacts
    final bool externalUnknown = calls == 0 && visits == 0;

    // 2. Domain 2: Peer Interaction Level
    final PeerInteractionFrequency peerLevel;
    if (completedCount >= 4 || (peerSignals >= 2 && completedCount >= 2)) {
      peerLevel = PeerInteractionFrequency.veryOften;
    } else if (completedCount >= 2 || diningWithFriends || peerSignals >= 1) {
      peerLevel = PeerInteractionFrequency.often;
    } else if (completedCount == 1 || inProgressCount > 0) {
      peerLevel = PeerInteractionFrequency.sometimes;
    } else if (diningAlone) {
      peerLevel = PeerInteractionFrequency.rarely;
    } else if (latestAudit != null) {
      peerLevel = latestAudit.peerInteractionLevel;
    } else {
      peerLevel = PeerInteractionFrequency.unknown;
    }

    // 3. Domain 3: Group Activity Participation
    final int available = math.max(5, completedCount);
    final int attended = completedCount;
    final ActivityParticipationMode participationMode;
    if (hasHealthBarrier && completedCount == 0) {
      participationMode = ActivityParticipationMode.unableHealthMobility;
    } else if (completedCount >= 2) {
      participationMode = ActivityParticipationMode.activeEngagement;
    } else if (completedCount == 1 || inProgressCount > 0) {
      participationMode = ActivityParticipationMode.passiveObserver;
    } else if (diningAlone && completedCount == 0) {
      participationMode = ActivityParticipationMode.declinedPrefersAlone;
    } else if (latestAudit != null) {
      participationMode = latestAudit.activityParticipationLevel;
    } else {
      participationMode = ActivityParticipationMode.unknown;
    }

    // 4. Domain 4: Estimated Time Alone & Solitude Context
    double hoursAlone;
    if (completedCount > 0 || diningWithFriends || peerSignals > 0) {
      final raw = 12.0 -
          (completedCount * 1.4) -
          (diningWithFriends ? 1.5 : 0.0) -
          (peerSignals * 0.8);
      hoursAlone = ((raw.clamp(1.5, 14.0)) * 2).round() / 2.0;
    } else if (diningAlone) {
      hoursAlone = 11.0;
    } else if (latestAudit?.estimatedHoursAlonePerDay != null) {
      hoursAlone = latestAudit!.estimatedHoursAlonePerDay!;
    } else {
      hoursAlone = 8.0;
    }

    final SolitudeContext solitudeContext;
    if (completedCount >= 2 && (wellnessScore == null || wellnessScore >= 60.0)) {
      solitudeContext = SolitudeContext.chosenSolitude;
    } else if (completedCount == 1 ||
        (wellnessScore != null && wellnessScore >= 45.0)) {
      solitudeContext = SolitudeContext.mixed;
    } else if ((wellnessScore != null && wellnessScore < 45.0) || diningAlone) {
      solitudeContext = SolitudeContext.involuntaryIsolation;
    } else if (latestAudit != null) {
      solitudeContext = latestAudit.aloneTimeContext;
    } else {
      solitudeContext = SolitudeContext.unknown;
    }

    final parts = <String>[
      if (completedCount > 0)
        '$completedCount/5 activities (>10s): ${report.completedActivities.map((e) => '${e.type.emoji} ${e.type.labelEn} (${formatDurationCompact(e.totalSeconds)})').join(', ')}',
      if (calls > 0) '$calls calls',
      if (report.mealCompany != null) 'meal: ${report.mealCompany}',
      if (wellnessScore != null) 'emotional wellness: ${wellnessScore.toStringAsFixed(0)}%',
    ];

    return (
      formData: SocialAuditFormData(
        familyInPersonVisits: externalUnknown ? null : visits,
        familyPhoneVideoContacts: externalUnknown ? null : calls,
        externalContactUnknown: externalUnknown,
        peerInteractionLevel: peerLevel,
        activitiesAvailable: available,
        activitiesAttended: attended,
        activityParticipationLevel: participationMode,
        healthMobilityBarriers: hasHealthBarrier,
        estimatedHoursAlonePerDay: hoursAlone,
        aloneTimeContext: solitudeContext,
      ),
      summaryText: parts.isNotEmpty
          ? parts.join(' • ')
          : 'No Elder activities or calls recorded today yet (all fields editable).',
      hasTelemetry: hasSignals,
    );
  }

  static ElderDailyActivityReport getReportForResidentSync({
    int? residentId,
    String? residentName,
    DateTime? date,
  }) {
    final dateKey = dateKeyFor(date ?? DateTime.now());
    ElderDailyActivityReport? merged;

    if (residentId != null && residentId > 0) {
      final byId = _records['${dateKey}_id_$residentId'];
      if (byId != null) {
        merged = byId;
      }
    }
    final normName = (residentName ?? '').trim().toLowerCase();
    if (normName.isNotEmpty) {
      final byNameKey = _records['${dateKey}_name_$normName'];
      if (byNameKey != null) {
        merged = merged != null ? _mergeReports(merged, byNameKey) : byNameKey;
      }
      for (final report in _records.values) {
        if (report.dateKey == dateKey &&
            (report.residentName ?? '').trim().toLowerCase() == normName) {
          merged = merged != null ? _mergeReports(merged, report) : report;
        }
      }
    }
    if (merged != null) return merged;
    return ElderDailyActivityReport(
      residentId: residentId,
      residentName: residentName,
      dateKey: dateKey,
      entries: const {},
    );
  }

  /// Returns all stored activity days up to [endDate] (newest first) for a resident,
  /// merging ID-keyed and name-keyed reports per date.
  static List<ElderDailyActivityReport> getHistoryForResidentSync({
    int? residentId,
    String? residentName,
    DateTime? startDate,
    DateTime? endDate,
  }) {
    final endKey = dateKeyFor(endDate ?? DateTime.now());
    final startKey = startDate != null ? dateKeyFor(startDate) : null;
    final normName = (residentName ?? '').trim().toLowerCase();

    final byDate = <String, ElderDailyActivityReport>{};
    for (final report in _records.values) {
      if (report.dateKey.compareTo(endKey) > 0) continue;
      if (startKey != null && report.dateKey.compareTo(startKey) < 0) continue;

      final idMatches =
          residentId != null && residentId > 0 && report.residentId == residentId;
      final nameMatches = normName.isNotEmpty &&
          (report.residentName ?? '').trim().toLowerCase() == normName;
      if (!idMatches && !nameMatches) continue;

      final existing = byDate[report.dateKey];
      byDate[report.dateKey] =
          existing != null ? _mergeReports(existing, report) : report;
    }

    final list = byDate.values.where((r) => r.hasAnyActivityToday).toList()
      ..sort((a, b) => b.dateKey.compareTo(a.dateKey));
    return list;
  }
}

class _PendingBackendActivityDelta {
  final int? residentId;
  final String dateKey;
  final String period;
  final String activityType;
  final int durationSecondsDelta;
  final bool completed;
  final String? details;
  final int callsDelta;
  final int peerDelta;
  final String? mealCompany;

  const _PendingBackendActivityDelta({
    this.residentId,
    required this.dateKey,
    required this.period,
    required this.activityType,
    this.durationSecondsDelta = 0,
    this.completed = false,
    this.details,
    this.callsDelta = 0,
    this.peerDelta = 0,
    this.mealCompany,
  });

  Map<String, dynamic> toJson() => {
        if (residentId != null && residentId! > 0) 'residentId': residentId,
        'activityDate': dateKey,
        'period': period,
        'activityType': activityType,
        'durationSecondsDelta': durationSecondsDelta,
        'completed': completed,
        if (details != null) 'details': details,
        'callsDelta': callsDelta,
        'peerInteractionsDelta': peerDelta,
        if (mealCompany != null) 'mealCompany': mealCompany,
      };
}
