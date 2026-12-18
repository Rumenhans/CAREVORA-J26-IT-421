import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:carevora/features/dashboard/presentation/widgets/resident_full_profile_card.dart';

void main() {
  final sampleProfile = ResidentProfileDetails(
    residentId: 135,
    fullName: 'Kumara Bandara',
    localizedDisplayName: 'කුමාර බණ්ඩාර',
    age: 75,
    gender: 'Male',
    localizedGender: 'පුරුෂ',
    roomNo: '101',
    elderHomeName: 'Serene Valley Senior Living',
    educationYears: 12,
    bloodGroup: 'O+',
    homeGuardianName: 'Nimal Bandara',
    homeGuardianRelationship: 'Son',
    homeGuardianPhone: '+94 77 123 4567',
    emergencyContactName: 'Nimal Bandara',
    emergencyContactPhone: '+94 77 123 4567',
    medicalConditions: 'Diabetes, Hypertension, Arthritis',
    allergies: 'Penicillin',
    assignedCaregiverName: 'Kumari',
    pastOccupation: 'Retired School Principal (34 years)',
    additionalNotes: 'Prefers morning walks.',
    activeMedications: const ['Metformin 500mg', 'Losartan 50mg'],
    doctorPrescriptions: [
      DoctorPrescriptionSummary(
        id: '101',
        doctorName: 'Dr. Nimal Fernando',
        medicineName: 'Metformin',
        strength: '500mg',
        form: 'tablet',
        doseAmount: '1 tablet',
        morningDose: 1,
        nightDose: 1,
        mealTiming: 'afterMeal',
        startDate: DateTime(2026, 12, 18),
        endDate: DateTime(2026, 12, 25),
        durationDays: 8,
        instructions: 'Monitor blood sugar after lunch and drink plenty of water.',
        status: 'active',
        createdAt: DateTime(2026, 12, 18, 10, 30),
      ),
    ],
  );

  Future<void> pumpCard(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ResidentFullProfileCard(
              profile: sampleProfile,
              isSinhala: true,
              canEdit: true,
              loggedInCaregiverName: 'Kumari',
              onSaveProfile: (_) async => const ResidentProfileSaveResult(
                success: true,
                savedToServer: true,
                message: 'Saved',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('ResidentFullProfileCard renders cleanly on desktop & mobile without layout assertions', (tester) async {
    await pumpCard(tester, const Size(1280, 900));
    expect(tester.takeException(), isNull);
    expect(find.text('වැඩිහිටියාගේ සම්පූර්ණ විස්තර'), findsOneWidget);
    expect(find.text('+94 77 123 4567'), findsAtLeastNWidgets(1));
    expect(find.textContaining('Dr. Nimal Fernando'), findsAtLeastNWidgets(1));
    expect(find.textContaining('Metformin 500mg'), findsAtLeastNWidgets(1));
    expect(
      find.textContaining('Monitor blood sugar after lunch', findRichText: true),
      findsAtLeastNWidgets(1),
    );

    // Tap filter pills
    await tester.tap(find.text('හදිසි හා පවුලේ'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('රෝග සහ සෞඛ්‍ය (3)'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('සියලු විස්තර'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Verify narrow mobile width renders with zero overflow or assertions
    await pumpCard(tester, const Size(375, 812));
    expect(tester.takeException(), isNull);
  });
}
