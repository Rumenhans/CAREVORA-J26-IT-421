import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:carevora/features/assessment/application/social_audit_service.dart';
import 'package:carevora/features/assessment/presentation/caregiver_social_audit_dashboard_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    SocialAuditService.client = null;
  });

  testWidgets(
    'Social Audit page auto-displays Elder Morning/Afternoon/Night activities and auto status without caregiver filing',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({
        'carevora_auth': true,
        'carevora_role': 'caregiver',
        'carevora_user_name': 'kumari',
        'carevora_elder_home_name': 'Serene Valley Senior Living',
        'carevora_token': 'test-jwt-token',
      });

      final todayKey = ElderActivityTelemetryService.dateKeyFor(DateTime.now());

      SocialAuditService.client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/api/social-audits/dashboard-summary')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'totalResidents': 2,
                'residentsWithCompletedAudit': 1,
                'residentsAwaitingAudit': 1,
                'auditsCompletedToday': 0,
                'recentAudits': [],
              },
            }),
            200,
          );
        }
        if (path.endsWith('/api/social-audits/residents')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'residentId': 1,
                  'name': 'Sarah Jenkins',
                  'roomNumber': 'Suite 204',
                  'age': 78,
                  'hasCompletedAudit': true,
                  'latestSocialScore': 85.5,
                  'latestAuditDate': '2026-10-17T10:00:00',
                  'latestPeerInteractionLevel': 'OFTEN',
                  'auditCount': 1,
                },
                {
                  'residentId': 5,
                  'name': 'san',
                  'roomNumber': '101',
                  'age': 75,
                  'hasCompletedAudit': false,
                  'auditCount': 0,
                },
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/api/social-audits/elder-activities/today')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'residentId': 5,
                  'residentName': 'san',
                  'date': todayKey,
                  'morningActivities': [
                    {
                      'activityType': 'music',
                      'durationSeconds': 22,
                      'completed': true,
                    },
                  ],
                  'afternoonActivities': [
                    {
                      'activityType': 'emotional',
                      'durationSeconds': 0,
                      'completed': true,
                      'details': 'Emotional Wellness Check-in',
                    },
                  ],
                  'nightActivities': [
                    {
                      'activityType': 'reading',
                      'durationSeconds': 18,
                      'completed': true,
                    },
                    {
                      'activityType': 'games',
                      'durationSeconds': 16,
                      'completed': true,
                    },
                  ],
                  'callsCount': 1,
                  'peerInteractionsCount': 1,
                  'mealCompany': 'friends',
                  'autoSocialScore': 82.0,
                  'autoPeerLevel': 'Often',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{"success":false}', 404);
      });

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: CaregiverSocialAuditDashboardPage(),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(find.text('Caregiver Social Audit Command Center'), findsOneWidget);
      expect(find.text('Sarah Jenkins'), findsOneWidget);
      expect(find.text('Verified Audit • 85.5%'), findsOneWidget);

      expect(find.text('san'), findsOneWidget);
      expect(find.text('Auto-Tracked Today • 82.0%'), findsOneWidget);
      expect(
        find.text('Auto-updated from Elder daily activities (No caregiver filing needed)'),
        findsOneWidget,
      );
      expect(find.text('🌅 Morning'), findsWidgets);
      expect(find.text('☀️ Afternoon'), findsWidgets);
      expect(find.text('🌙 Night'), findsWidgets);
      expect(find.textContaining('Calming Music (22s)'), findsOneWidget);
      expect(find.textContaining('Emotional Check-in'), findsOneWidget);
      expect(find.textContaining('Reading & News (18s)'), findsOneWidget);
      expect(find.textContaining('Memory Games (16s)'), findsOneWidget);
      expect(
        find.text('Unassessed — No Caregiver Social Audit On File'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'Clicking Re-Audit shows Elder activities up to today without manual Caregiver Social Audit form',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({
        'carevora_auth': true,
        'carevora_role': 'caregiver',
        'carevora_user_name': 'kumari',
        'carevora_elder_home_name': 'Serene Valley Senior Living',
        'carevora_token': 'test-jwt-token',
      });

      final now = DateTime.now();
      final todayKey = ElderActivityTelemetryService.dateKeyFor(now);
      final prevKey = ElderActivityTelemetryService.dateKeyFor(
        now.subtract(const Duration(days: 2)),
      );

      SocialAuditService.client = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/api/social-audits/dashboard-summary')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'totalResidents': 1,
                'residentsWithCompletedAudit': 1,
                'residentsAwaitingAudit': 0,
                'auditsCompletedToday': 1,
                'recentAudits': [],
              },
            }),
            200,
          );
        }
        if (path.endsWith('/api/social-audits/residents')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'residentId': 7,
                  'name': 'kumara',
                  'roomNumber': '101',
                  'age': 78,
                  'hasCompletedAudit': true,
                  'latestSocialScore': 76.0,
                  'latestAuditDate': '2026-12-10T10:00:00',
                  'latestPeerInteractionLevel': 'OFTEN',
                  'auditCount': 1,
                },
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/api/social-audits/elder-activities/today')) {
          return http.Response(jsonEncode({'success': true, 'data': []}), 200);
        }
        if (path.endsWith('/api/residents/7/social-audits/elder-activities/history')) {
          return http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {
                  'residentId': 7,
                  'residentName': 'kumara',
                  'date': todayKey,
                  'morningActivities': [
                    {
                      'activityType': 'music',
                      'durationSeconds': 24,
                      'completed': true,
                    },
                  ],
                  'afternoonActivities': [
                    {
                      'activityType': 'meal',
                      'durationSeconds': 20,
                      'completed': true,
                    },
                  ],
                  'nightActivities': [],
                  'callsCount': 1,
                  'peerInteractionsCount': 0,
                  'mealCompany': 'friends',
                  'autoSocialScore': 81.5,
                  'autoPeerLevel': 'Often',
                },
                {
                  'residentId': 7,
                  'residentName': 'kumara',
                  'date': prevKey,
                  'morningActivities': [],
                  'afternoonActivities': [
                    {
                      'activityType': 'cognitive',
                      'durationSeconds': 0,
                      'completed': true,
                    },
                  ],
                  'nightActivities': [
                    {
                      'activityType': 'reading',
                      'durationSeconds': 30,
                      'completed': true,
                    },
                  ],
                  'callsCount': 0,
                  'peerInteractionsCount': 0,
                  'autoSocialScore': 72.0,
                  'autoPeerLevel': 'Often',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{"success":false}', 404);
      });

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: CaregiverSocialAuditDashboardPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      final reAuditBtn = find.text('Re-Audit');
      expect(reAuditBtn, findsOneWidget);
      await tester.tap(reAuditBtn);
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(find.text('Elder Activities Up To Today'), findsOneWidget);
      expect(find.text('Resident: kumara (Room 101)'), findsOneWidget);
      expect(find.textContaining('Active Days: 2'), findsOneWidget);
      expect(find.textContaining('Calming Music (24s)'), findsWidgets);
      expect(find.textContaining('Memory Check'), findsOneWidget);
      expect(find.textContaining('Reading & News (30s)'), findsOneWidget);

      // Manual form elements must be removed
      expect(find.text('Save & Verify Audit'), findsNothing);
      expect(find.text('Estimated hours alone per day:'), findsNothing);
      expect(find.text('5. Additional Factual Observations (Optional)'), findsNothing);
    },
  );
}
