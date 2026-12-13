import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:carevora/features/assessment/application/social_audit_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ElderActivityTelemetryService - Intermittent >10s Tracking', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('Intermittent morning listening adds up across breaks and auto-marks above 10s', () async {
      final morningTime1 = DateTime(2026, 12, 13, 8, 15);
      final morningTime2 = DateTime(2026, 12, 13, 10, 40);

      // 4s + 6s = 10s (not strictly > 10s yet)
      await ElderActivityTelemetryService.recordEngagedSeconds(
        residentId: 135,
        residentName: 'kumara',
        activity: ElderActivityType.music,
        seconds: 4,
        timestamp: morningTime1,
      );
      await ElderActivityTelemetryService.recordEngagedSeconds(
        residentId: 135,
        residentName: 'kumara',
        activity: ElderActivityType.music,
        seconds: 6,
        timestamp: morningTime2,
      );

      var report = ElderActivityTelemetryService.getReportForResidentSync(
        residentId: 135,
        residentName: 'kumara',
        date: morningTime1,
      );
      expect(report.completedCount, 0);
      expect(report.entries[ElderActivityType.music]!.morningSeconds, 10);
      expect(report.entries[ElderActivityType.music]!.isCompleted, isFalse);

      // +1s intermittent in morning -> 11s (> 10s) -> Auto-marked!
      await ElderActivityTelemetryService.recordEngagedSeconds(
        residentId: 135,
        residentName: 'kumara',
        activity: ElderActivityType.music,
        seconds: 1,
        timestamp: morningTime2,
      );

      report = ElderActivityTelemetryService.getReportForResidentSync(
        residentId: 135,
        residentName: 'kumara',
        date: morningTime1,
      );
      final music = report.entries[ElderActivityType.music]!;
      expect(music.morningSeconds, 11);
      expect(music.isPeriodCompleted('morning'), isTrue);
      expect(music.isCompleted, isTrue);
      expect(report.completedCount, 1);
    });

    test('All completed Elder activities (>10s) are marked and isolated per resident', () async {
      final day = DateTime(2026, 12, 14, 9, 30);

      for (final activity in ElderActivityType.values) {
        await ElderActivityTelemetryService.recordEngagedSeconds(
          residentId: 201,
          residentName: 'Resident A',
          activity: activity,
          seconds: 12,
          timestamp: day,
        );
      }

      // Separate resident only spent 5s in reading (not completed)
      await ElderActivityTelemetryService.recordEngagedSeconds(
        residentId: 202,
        residentName: 'Resident B',
        activity: ElderActivityType.reading,
        seconds: 5,
        timestamp: day,
      );

      final reportA = ElderActivityTelemetryService.getReportForResidentSync(
        residentId: 201,
        residentName: 'Resident A',
        date: day,
      );
      final reportB = ElderActivityTelemetryService.getReportForResidentSync(
        residentId: 202,
        residentName: 'Resident B',
        date: day,
      );

      expect(reportA.completedCount, ElderActivityType.values.length);
      expect(reportB.completedCount, 0);
      expect(reportB.inProgressActivities.length, 1);
      expect(reportB.inProgressActivities.first.totalSeconds, 5);
    });

    test('Persists cumulative seconds to SharedPreferences across flushes', () async {
      final day = DateTime(2026, 12, 15, 11, 0);
      await ElderActivityTelemetryService.recordEngagedSeconds(
        residentId: 301,
        residentName: 'Resident C',
        activity: ElderActivityType.creative,
        seconds: 15,
        timestamp: day,
      );
      await ElderActivityTelemetryService.flushToStorage();

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('carevora_elder_daily_activities_v1');
      expect(raw, isNotNull);
      expect(raw, contains('"creative":{"morningSeconds":15'));
    });

    test('Auto-fills all 4 Caregiver Social Audit domains from real Elder activities, calls, meal & wellness', () async {
      final day = DateTime(2026, 12, 16, 10, 0);
      await ElderActivityTelemetryService.recordEngagedSeconds(
        residentId: 401,
        residentName: 'Resident D',
        activity: ElderActivityType.music,
        seconds: 18,
        timestamp: day,
      );
      await ElderActivityTelemetryService.recordEngagedSeconds(
        residentId: 401,
        residentName: 'Resident D',
        activity: ElderActivityType.reading,
        seconds: 22,
        timestamp: day,
      );
      await ElderActivityTelemetryService.recordEngagedSeconds(
        residentId: 401,
        residentName: 'Resident D',
        activity: ElderActivityType.meal,
        seconds: 15,
        timestamp: day,
      );
      await ElderActivityTelemetryService.recordSocialSignal(
        residentId: 401,
        residentName: 'Resident D',
        callsDelta: 2,
        peerDelta: 1,
        mealCompany: 'friends',
        timestamp: day,
      );

      final reportD = ElderActivityTelemetryService.getReportForResidentSync(
        residentId: 401,
        residentName: 'Resident D',
        date: day,
      );
      final filledD = ElderActivityTelemetryService.buildAutoFilledSocialAudit(
        report: reportD,
        emotionalSummary: {'wellnessScore': 82.0},
      );

      expect(filledD.formData.externalContactUnknown, isFalse);
      expect(filledD.formData.familyPhoneVideoContacts, 2);
      expect(filledD.formData.activitiesAttended, 3);
      expect(filledD.formData.peerInteractionLevel, PeerInteractionFrequency.veryOften);
      expect(filledD.formData.activityParticipationLevel, ActivityParticipationMode.activeEngagement);
      expect(filledD.formData.aloneTimeContext, SolitudeContext.chosenSolitude);
      expect(filledD.formData.estimatedHoursAlonePerDay!, lessThan(7.0));

      // Isolated Elder case (0 activities >10s, ate alone, low emotional score)
      await ElderActivityTelemetryService.recordSocialSignal(
        residentId: 402,
        residentName: 'Resident E',
        mealCompany: 'alone',
        timestamp: day,
      );
      final reportE = ElderActivityTelemetryService.getReportForResidentSync(
        residentId: 402,
        residentName: 'Resident E',
        date: day,
      );
      final filledE = ElderActivityTelemetryService.buildAutoFilledSocialAudit(
        report: reportE,
        emotionalSummary: {'wellnessScore': 35.0},
      );

      expect(filledE.formData.externalContactUnknown, isTrue);
      expect(filledE.formData.activitiesAttended, 0);
      expect(filledE.formData.peerInteractionLevel, PeerInteractionFrequency.rarely);
      expect(filledE.formData.activityParticipationLevel, ActivityParticipationMode.declinedPrefersAlone);
      expect(filledE.formData.aloneTimeContext, SolitudeContext.involuntaryIsolation);
      expect(filledE.formData.estimatedHoursAlonePerDay, 11.0);
    });

    test('Groups Elder activities across Morning, Afternoon, and Night and computes auto score without caregiver filing', () async {
      final morning = DateTime(2026, 12, 17, 9, 15);
      final afternoon = DateTime(2026, 12, 17, 14, 30);
      final night = DateTime(2026, 12, 17, 20, 10);

      await ElderActivityTelemetryService.recordEngagedSeconds(
        residentId: 501,
        residentName: 'san',
        activity: ElderActivityType.music,
        seconds: 15,
        timestamp: morning,
      );
      await ElderActivityTelemetryService.recordCompletedActivity(
        residentId: 501,
        residentName: 'san',
        activityType: 'emotional',
        details: 'Emotional Wellness Check-in',
        timestamp: afternoon,
      );
      await ElderActivityTelemetryService.recordEngagedSeconds(
        residentId: 501,
        residentName: 'san',
        activity: ElderActivityType.reading,
        seconds: 18,
        timestamp: night,
      );
      await ElderActivityTelemetryService.recordCompletedActivity(
        residentId: 501,
        residentName: 'san',
        activityType: 'cognitive',
        details: 'Memory Check',
        timestamp: night,
      );

      final report = ElderActivityTelemetryService.getReportForResidentSync(
        residentId: 501,
        residentName: 'san',
        date: morning,
      );

      final morningItems = report.activitiesForPeriod('morning');
      final afternoonItems = report.activitiesForPeriod('afternoon');
      final nightItems = report.activitiesForPeriod('night');

      expect(morningItems.map((e) => e.activityType), contains('music'));
      expect(afternoonItems.map((e) => e.activityType), contains('emotional'));
      expect(nightItems.map((e) => e.activityType), containsAll(['reading', 'cognitive']));
      expect(report.hasAnyActivityToday, isTrue);

      final autoScore = ElderActivityTelemetryService.computeAutoSocialScore(report);
      expect(autoScore, isNotNull);
      expect(autoScore!, greaterThan(60.0));
    });
  });
}
