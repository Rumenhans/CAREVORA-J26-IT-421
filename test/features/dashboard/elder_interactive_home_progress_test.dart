import 'package:carevora/core/localization/app_language.dart';
import 'package:carevora/features/assessment/application/social_audit_service.dart';
import 'package:carevora/features/auth/application/auth_controller.dart';
import 'package:carevora/features/dashboard/presentation/elder_interactive_home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      'ElderInteractiveHomePage updates Daily Care Pulse 0/5 -> 1/5 -> 2/5 when morning emotional/cognitive sessions complete',
      (tester) async {
    final now = DateTime.now();
    final morningTime = DateTime(now.year, now.month, now.day, 8, 30);

    SharedPreferences.setMockInitialValues({
      'carevora_app_language': 'si',
      'carevora_auth': true,
      'carevora_role': 'elder',
      'carevora_user_name': 'kumara',
      'carevora_resident_id': 135,
      'carevora_token': '',
    });

    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: ElderInteractiveHomePage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('දවසේ සුවතා ප්‍රගතිය'), findsOneWidget);
    expect(find.text('0/5'), findsOneWidget);

    // Complete an emotional wellness session in the morning (e.g. via sidebar)
    await ElderActivityTelemetryService.recordCompletedActivity(
      residentId: 135,
      residentName: 'kumara',
      activityType: 'emotional',
      details: 'Emotional Wellness Check-in',
      timestamp: morningTime,
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('1/5'), findsOneWidget);

    // Complete a cognitive session in the morning too -> 2/5
    await ElderActivityTelemetryService.recordCompletedActivity(
      residentId: 135,
      residentName: 'kumara',
      activityType: 'cognitive',
      details: 'Memory & Mind Check',
      timestamp: morningTime,
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('2/5'), findsOneWidget);

    // Ensure AuthNotifier/LanguageNotifier references stay active cleanly
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ElderInteractiveHomePage)),
    );
    expect(container.read(languageProvider).isSinhala, isTrue);
    expect(container.read(authProvider).state, isNotNull);
  });
}
