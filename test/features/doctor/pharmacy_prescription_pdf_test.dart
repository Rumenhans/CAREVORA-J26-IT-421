import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:carevora/features/doctor/application/pharmacy_prescription_pdf_builder.dart';
import 'package:carevora/features/doctor/domain/models.dart';

void main() {
  test('PharmacyPrescriptionPdfBuilder builds valid multi-medicine PDF-1.4 and HTML', () {
    const resident = Resident(
      id: '135',
      name: 'Kumara Bandara',
      roomNo: '101',
      age: 75,
      gender: 'Male',
      allergies: ['Penicillin'],
    );

    final start = DateTime(2026, 12, 18);
    final prescriptions = [
      Prescription(
        id: '1',
        residentId: '135',
        doctorId: 'Dr. Nimal Fernando',
        medicineName: 'Metformin',
        strength: '500mg',
        form: PrescriptionForm.tablet,
        doseAmount: '1 tablet',
        pattern: const DosePattern(morning: 1, night: 1),
        mealTiming: MealTiming.afterMeal,
        startDate: start,
        durationDays: 14,
        endDate: start.add(const Duration(days: 13)),
        instructions: 'Take after breakfast and dinner with water.',
        type: PrescriptionType.regular,
        status: PrescriptionStatus.active,
        createdAt: DateTime(2026, 12, 18, 14, 30),
      ),
      Prescription(
        id: '2',
        residentId: '135',
        doctorId: 'Dr. Nimal Fernando',
        medicineName: 'Amlodipine',
        strength: '5mg',
        form: PrescriptionForm.tablet,
        doseAmount: '1 tablet',
        pattern: const DosePattern(morning: 1),
        mealTiming: MealTiming.afterMeal,
        startDate: start,
        durationDays: 30,
        endDate: start.add(const Duration(days: 29)),
        instructions: 'Check blood pressure weekly.',
        type: PrescriptionType.regular,
        status: PrescriptionStatus.active,
        createdAt: DateTime(2026, 12, 18, 14, 30),
      ),
      Prescription(
        id: '3',
        residentId: '135',
        doctorId: 'Dr. Nimal Fernando',
        medicineName: 'Atorvastatin',
        strength: '20mg',
        form: PrescriptionForm.tablet,
        doseAmount: '1 tablet',
        pattern: const DosePattern(night: 1),
        mealTiming: MealTiming.afterMeal,
        startDate: start,
        durationDays: 30,
        endDate: start.add(const Duration(days: 29)),
        instructions: 'Take at night.',
        type: PrescriptionType.regular,
        status: PrescriptionStatus.active,
        createdAt: DateTime(2026, 12, 18, 14, 30),
      ),
    ];

    final bytes = PharmacyPrescriptionPdfBuilder.buildPdfBytes(
      resident: resident,
      prescriptions: prescriptions,
      facilityName: 'Serene Valley Senior Living',
      attendingDoctorName: 'Dr. Nimal Fernando',
      recordedBy: 'Kumari',
      issuedAt: DateTime(2026, 12, 18, 14, 35),
    );

    final pdfText = latin1.decode(bytes);
    expect(pdfText.startsWith('%PDF-1.4'), isTrue);
    expect(pdfText.contains('xref'), isTrue);
    expect(pdfText.trimRight().endsWith('%%EOF'), isTrue);
    expect(pdfText.contains('Kumara Bandara'), isTrue);
    expect(pdfText.contains('Penicillin'), isTrue);
    expect(pdfText.contains('Dr. Nimal Fernando'), isTrue);
    expect(pdfText.contains('Metformin 500mg'), isTrue);
    expect(pdfText.contains('Amlodipine 5mg'), isTrue);
    expect(pdfText.contains('Atorvastatin 20mg'), isTrue);
    expect(pdfText.contains('Qty: 28'), isTrue);
    expect(pdfText.contains('Qty: 30'), isTrue);

    final html = PharmacyPrescriptionPdfBuilder.buildPrintableHtml(
      resident: resident,
      prescriptions: prescriptions,
      facilityName: 'Serene Valley Senior Living',
      attendingDoctorName: 'Dr. Nimal Fernando',
    );
    expect(html.contains('Metformin'), isTrue);
    expect(html.contains('Amlodipine'), isTrue);
    expect(html.contains('Atorvastatin'), isTrue);
    expect(html.contains('වෛද්‍ය බෙහෙත් වට්ටෝරුව'), isTrue);
  });
}
