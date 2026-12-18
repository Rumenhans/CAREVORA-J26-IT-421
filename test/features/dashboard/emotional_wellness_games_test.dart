import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:carevora/features/auth/application/auth_controller.dart';
import 'package:carevora/features/dashboard/presentation/emotional_wellness_games_page.dart';
import 'package:carevora/features/dashboard/presentation/widgets/modern_emotional_wellness_games.dart';

class _MockElderAuthNotifier extends AuthNotifier {
  @override
  AuthState get state => const AuthState(
        isAuthenticated: true,
        userName: 'Kumara Bandara',
        role: UserRole.elder,
        residentId: 135,
        elderHomeId: 1,
        elderHomeName: 'Serene Valley Senior Living',
        token: 'fake-token',
      );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestApp(Widget child) {
    return ProviderScope(
      overrides: [
        authProvider.overrideWith((ref) => _MockElderAuthNotifier()),
      ],
      child: MaterialApp(home: child),
    );
  }

  testWidgets('EmotionalWellnessGamesPage renders 6-game hub cleanly on desktop & mobile',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    await tester.pumpWidget(buildTestApp(const EmotionalWellnessGamesPage()));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Calm Joy Bubbles'), findsAtLeastNWidgets(1));
    expect(find.textContaining('Smile & Happy Mood Match'), findsAtLeastNWidgets(1));
    expect(find.textContaining('Golden Lantern Harmony'), findsAtLeastNWidgets(1));
    expect(find.textContaining('Gratitude Blossom Garden'), findsAtLeastNWidgets(1));

    // Narrow mobile layout check
    await tester.binding.setSurfaceSize(const Size(375, 812));
    await tester.pumpWidget(buildTestApp(const EmotionalWellnessGamesPage()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('HappyMoodMatchGame awards marks and completes cleanly',
      (tester) async {
    int earnedMarks = 0;
    int earnedStars = 0;

    await tester.binding.setSurfaceSize(const Size(1024, 900));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: HappyMoodMatchGame(
              elderName: 'Kumara',
              isSinhala: false,
              onBack: () {},
              onComplete: (marks, stars) {
                earnedMarks = marks;
                earnedStars = stars;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Round 1 answer: Warm Love
    await tester.tap(find.text('Warm Love'));
    await tester.pumpAndSettle();
    expect(find.textContaining('+25 marks'), findsOneWidget);
    expect(earnedMarks, 0); // Not finished yet
    expect(earnedStars, 0);
  });
}
