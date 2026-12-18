import 'dart:convert';
import 'dart:typed_data';
import '../domain/models.dart';

/// Pure-Dart pharmacy-ready Medical Prescription PDF (PDF-1.4 A4) and printable
/// bilingual HTML builder. Produces a real downloadable `.pdf` file without
/// requiring external native plugins.
class PharmacyPrescriptionPdfBuilder {
  PharmacyPrescriptionPdfBuilder._();

  static String buildSuggestedFileName(Resident resident, DateTime issuedAt) {
    final safeName = resident.name
        .trim()
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final namePart = safeName.isEmpty ? 'Resident_${resident.id}' : safeName;
    final datePart = _isoDate(issuedAt);
    return 'Carevora_Prescription_${namePart}_$datePart.pdf';
  }

  /// Estimates total units needed by a pharmacy for the full prescription duration.
  static int estimateTotalUnits(Prescription rx) {
    final daily = rx.pattern.morning +
        rx.pattern.afternoon +
        rx.pattern.evening +
        rx.pattern.night;
    if (daily <= 0) return rx.durationDays;
    return (daily * rx.durationDays).ceil();
  }

  static String _isoDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String _dateTimeReadable(DateTime dt) {
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '${_isoDate(dt)}  $hour12:$min $ampm';
  }

  static String _mealEn(MealTiming m) {
    return switch (m) {
      MealTiming.beforeMeal => 'Before Meal',
      MealTiming.afterMeal => 'After Meal',
      MealTiming.withMeal => 'With Meal',
      MealTiming.emptyStomach => 'Empty Stomach',
      MealTiming.anyTime => 'Any Time',
    };
  }

  static String _mealSi(MealTiming m) {
    return switch (m) {
      MealTiming.beforeMeal => 'කෑමට පෙර (Before Meal)',
      MealTiming.afterMeal => 'කෑමට පසු (After Meal)',
      MealTiming.withMeal => 'කෑම සමඟ (With Meal)',
      MealTiming.emptyStomach => 'හිස් බඩට (Empty Stomach)',
      MealTiming.anyTime => 'ඕනෑම වේලාවක (Any Time)',
    };
  }

  static String _formEn(PrescriptionForm f) {
    final n = f.name;
    return n[0].toUpperCase() + n.substring(1);
  }

  static String _fmtDoseNum(num n) =>
      n == n.roundToDouble() ? n.toInt().toString() : n.toString();

  static String _scheduleBreakdownEn(DosePattern p) {
    final parts = <String>[];
    if (p.morning > 0) parts.add('M:${_fmtDoseNum(p.morning)}');
    if (p.afternoon > 0) parts.add('A:${_fmtDoseNum(p.afternoon)}');
    if (p.evening > 0) parts.add('E:${_fmtDoseNum(p.evening)}');
    if (p.night > 0) parts.add('N:${_fmtDoseNum(p.night)}');
    return parts.isEmpty ? p.summary : '${p.summary} (${parts.join(' ')})';
  }

  /// Strips non-ASCII characters for PDF standard Helvetica WinAnsi encoding
  /// while keeping clean readable ASCII text.
  static String _pdfAscii(String input) {
    final cleaned = input
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll('•', '-')
        .replaceAll('→', '->')
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"');
    final buf = StringBuffer();
    for (final code in cleaned.codeUnits) {
      if (code >= 32 && code <= 126) {
        buf.writeCharCode(code);
      } else if (code == 10 || code == 13 || code == 9) {
        buf.write(' ');
      }
    }
    return buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _pdfEscape(String text) {
    return _pdfAscii(text)
        .replaceAll(r'\', r'\\')
        .replaceAll('(', r'\(')
        .replaceAll(')', r'\)');
  }

  static List<String> _wrapText(String text, int maxChars) {
    final clean = _pdfAscii(text);
    if (clean.isEmpty) return const [];
    final words = clean.split(' ');
    final lines = <String>[];
    var current = '';
    for (final w in words) {
      if (current.isEmpty) {
        current = w;
      } else if (current.length + 1 + w.length <= maxChars) {
        current = '$current $w';
      } else {
        lines.add(current);
        current = w;
      }
    }
    if (current.isNotEmpty) lines.add(current);
    return lines;
  }

  /// Generates a genuine, standards-compliant A4 PDF-1.4 document containing
  /// all prescribed medicines, patient info, allergies, doctor details,
  /// pharmacy dispense quantities, and signature lines.
  static Uint8List buildPdfBytes({
    required Resident resident,
    required List<Prescription> prescriptions,
    required String facilityName,
    String? attendingDoctorName,
    String? recordedBy,
    DateTime? issuedAt,
  }) {
    final now = issuedAt ?? DateTime.now();
    final doctorNames = <String>[];
    if (attendingDoctorName != null && attendingDoctorName.trim().isNotEmpty) {
      doctorNames.add(attendingDoctorName.trim());
    }
    for (final rx in prescriptions) {
      final d = rx.doctorId.trim();
      if (d.isNotEmpty && !doctorNames.contains(d)) {
        doctorNames.add(d);
      }
    }
    final primaryDoctor = doctorNames.isNotEmpty
        ? doctorNames.join(', ')
        : 'Attending Physician';

    DateTime? nextReviewDate;
    for (final rx in prescriptions) {
      if (rx.status == PrescriptionStatus.active) {
        if (nextReviewDate == null || rx.endDate.isBefore(nextReviewDate)) {
          nextReviewDate = rx.endDate;
        }
      }
    }

    final rxRef =
        'RX-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-${resident.id}';

    // Page size: A4 (595 x 842 pt)
    const double pageW = 595;
    const double pageH = 842;
    const double margin = 38;
    const double contentW = pageW - margin * 2;

    final pageStreams = <StringBuffer>[];
    StringBuffer stream = StringBuffer();
    double y = pageH - margin;

    void startNewPage({required bool isFirst}) {
      stream = StringBuffer();
      pageStreams.add(stream);
      y = pageH - margin;

      // Top Header Banner
      final double bannerH = isFirst ? 72 : 42;
      stream.writeln('0.192 0.180 0.506 rg'); // Deep Carevora indigo #312E81
      stream.writeln('$margin ${y - bannerH} $contentW $bannerH re f');

      // Accent teal stripe below header
      stream.writeln('0.051 0.580 0.533 rg'); // Teal #0D9488
      stream.writeln('$margin ${y - bannerH - 4} $contentW 4 re f');

      // Header white text
      stream.writeln('1 1 1 rg');
      if (isFirst) {
        _drawText(stream, 'CAREVORA ELDERLY CARE', margin + 16, y - 24,
            font: 'F2', size: 15);
        _drawText(
            stream,
            'OFFICIAL MEDICAL PRESCRIPTION (FOR PHARMACY DISPENSING)',
            margin + 16,
            y - 42,
            font: 'F1',
            size: 9.5);
        _drawText(
            stream,
            'Facility: ${facilityName.trim().isEmpty ? "Carevora Senior Living" : facilityName.trim()}',
            margin + 16,
            y - 58,
            font: 'F1',
            size: 9);

        _drawText(stream, 'Rx', pageW - margin - 46, y - 34,
            font: 'F2', size: 24);
        _drawText(stream, rxRef, pageW - margin - 135, y - 56,
            font: 'F2', size: 8.5);
      } else {
        _drawText(
            stream,
            'CAREVORA MEDICAL PRESCRIPTION (Continued) - ${resident.name}',
            margin + 14,
            y - 25,
            font: 'F2',
            size: 11);
        _drawText(stream, rxRef, pageW - margin - 120, y - 25,
            font: 'F1', size: 9);
      }

      y -= (bannerH + 18);
    }

    startNewPage(isFirst: true);

    // Patient & Prescriber Info Box (Page 1)
    const double infoBoxH = 88;
    stream.writeln('0.973 0.976 1.000 rg'); // Soft lavender tint
    stream.writeln('$margin ${y - infoBoxH} $contentW $infoBoxH re f');
    stream.writeln('0.82 0.84 0.95 RG 0.8 w');
    stream.writeln('$margin ${y - infoBoxH} $contentW $infoBoxH re S');

    // Vertical divider inside info box
    final double midX = margin + contentW * 0.54;
    stream.writeln('$midX ${y - infoBoxH + 8} m $midX ${y - 8} l S');

    // Left column: Patient details
    stream.writeln('0.11 0.14 0.25 rg');
    _drawText(stream, 'PATIENT INFORMATION', margin + 12, y - 16,
        font: 'F2', size: 8.5);
    _drawText(
        stream, 'Name: ${resident.name}', margin + 12, y - 32,
        font: 'F2', size: 11);
    _drawText(
        stream,
        'Resident ID: #${resident.id}   |   Age: ${resident.age} yrs   |   ${resident.gender}',
        margin + 12,
        y - 47,
        font: 'F1',
        size: 9);
    _drawText(stream, 'Room No: ${resident.roomNo}', margin + 12, y - 61,
        font: 'F1', size: 9);

    final allergyStr = resident.allergies.isEmpty
        ? 'Allergies: None reported'
        : 'ALLERGIES: ${resident.allergies.join(', ')}';
    if (resident.allergies.isNotEmpty) {
      stream.writeln('0.80 0.12 0.12 rg');
    } else {
      stream.writeln('0.28 0.33 0.42 rg');
    }
    _drawText(stream, allergyStr, margin + 12, y - 76,
        font: resident.allergies.isNotEmpty ? 'F2' : 'F1', size: 8.8);

    // Right column: Physician & Date details
    stream.writeln('0.11 0.14 0.25 rg');
    _drawText(stream, 'PRESCRIBING PHYSICIAN', midX + 12, y - 16,
        font: 'F2', size: 8.5);
    final docLines = _wrapText(primaryDoctor, 30);
    _drawText(
        stream, docLines.isNotEmpty ? docLines.first : 'Attending Physician',
        midX + 12, y - 32,
        font: 'F2', size: 10.5);
    _drawText(stream, 'Date: ${_dateTimeReadable(now)}', midX + 12, y - 47,
        font: 'F1', size: 9);
    _drawText(
        stream,
        'Medicines Prescribed: ${prescriptions.length}',
        midX + 12,
        y - 61,
        font: 'F2',
        size: 9);
    if (nextReviewDate != null) {
      stream.writeln('0.05 0.47 0.43 rg');
      _drawText(stream, 'Next Review: ${_isoDate(nextReviewDate)}',
          midX + 12, y - 76,
          font: 'F2', size: 9);
    } else if (recordedBy != null && recordedBy.trim().isNotEmpty) {
      stream.writeln('0.28 0.33 0.42 rg');
      _drawText(stream, 'Recorded By: $recordedBy', midX + 12, y - 76,
          font: 'F1', size: 8.8);
    }

    y -= (infoBoxH + 18);

    // Rx Table Section Heading
    stream.writeln('0.192 0.180 0.506 rg');
    _drawText(stream, 'Rx  PRESCRIBED MEDICATIONS (${prescriptions.length})',
        margin, y,
        font: 'F2', size: 12);
    y -= 14;

    void drawTableHeader() {
      const double h = 22;
      stream.writeln('0.24 0.27 0.56 rg');
      stream.writeln('$margin ${y - h} $contentW $h re f');
      stream.writeln('1 1 1 rg');
      _drawText(stream, '#', margin + 6, y - 15, font: 'F2', size: 8.5);
      _drawText(stream, 'MEDICINE & STRENGTH', margin + 24, y - 15,
          font: 'F2', size: 8.5);
      _drawText(stream, 'DOSE & FORM', margin + 178, y - 15,
          font: 'F2', size: 8.5);
      _drawText(stream, 'SCHEDULE (M-A-E-N)', margin + 275, y - 15,
          font: 'F2', size: 8.5);
      _drawText(stream, 'MEAL', margin + 392, y - 15, font: 'F2', size: 8.5);
      _drawText(stream, 'DAYS / QTY', margin + 455, y - 15,
          font: 'F2', size: 8.5);
      y -= h;
    }

    drawTableHeader();

    // Render each prescribed medicine row
    for (int i = 0; i < prescriptions.length; i++) {
      final rx = prescriptions[i];
      final medTitle = rx.strength.trim().isNotEmpty
          ? '${rx.medicineName.trim()} ${rx.strength.trim()}'
          : rx.medicineName.trim();
      final medLines = _wrapText(medTitle, 24);
      final doseStr = rx.doseAmount.trim().isNotEmpty
          ? '${rx.doseAmount.trim()} (${_formEn(rx.form)})'
          : _formEn(rx.form);
      final doseLines = _wrapText(doseStr, 17);
      final schedStr = _scheduleBreakdownEn(rx.pattern);
      final schedLines = _wrapText(schedStr, 20);
      final mealStr = _mealEn(rx.mealTiming);
      final estQty = estimateTotalUnits(rx);
      final qtyStr = '${rx.durationDays}d  (Qty: $estQty)';
      final dateRangeStr =
          '${_isoDate(rx.startDate)} -> ${_isoDate(rx.endDate)}';

      final instrLines = rx.instructions.trim().isNotEmpty
          ? _wrapText('Note: ${rx.instructions.trim()}', 82)
          : const <String>[];

      final int topLineCount = [
        medLines.length,
        doseLines.length,
        schedLines.length,
        2,
      ].reduce((a, b) => a > b ? a : b);
      final double rowH =
          (topLineCount * 12.5) + (instrLines.isEmpty ? 12 : instrLines.length * 11 + 14) + 8;

      // Paginate safely if nearing footer margin
      if (y - rowH < 130) {
        startNewPage(isFirst: false);
        drawTableHeader();
      }

      // Alternating row background
      if (i.isEven) {
        stream.writeln('0.988 0.990 1.000 rg');
      } else {
        stream.writeln('1 1 1 rg');
      }
      stream.writeln('$margin ${y - rowH} $contentW $rowH re f');
      stream.writeln('0.86 0.88 0.93 RG 0.6 w');
      stream.writeln('$margin ${y - rowH} $contentW $rowH re S');

      // Row text
      stream.writeln('0.11 0.14 0.25 rg');
      _drawText(stream, '${i + 1}.', margin + 6, y - 15, font: 'F2', size: 9.5);

      for (int k = 0; k < medLines.length; k++) {
        _drawText(stream, medLines[k], margin + 24, y - 15 - (k * 12),
            font: 'F2', size: 9.5);
      }

      stream.writeln('0.20 0.25 0.35 rg');
      for (int k = 0; k < doseLines.length; k++) {
        _drawText(stream, doseLines[k], margin + 178, y - 15 - (k * 12),
            font: 'F1', size: 8.8);
      }

      stream.writeln('0.19 0.18 0.51 rg');
      for (int k = 0; k < schedLines.length; k++) {
        _drawText(stream, schedLines[k], margin + 275, y - 15 - (k * 12),
            font: 'F2', size: 8.8);
      }

      stream.writeln('0.05 0.47 0.43 rg');
      _drawText(stream, mealStr, margin + 392, y - 15, font: 'F1', size: 8.5);

      stream.writeln('0.11 0.14 0.25 rg');
      _drawText(stream, qtyStr, margin + 455, y - 15, font: 'F2', size: 8.5);
      stream.writeln('0.40 0.45 0.55 rg');
      _drawText(stream, dateRangeStr, margin + 24, y - 15 - (medLines.length * 12),
          font: 'F1', size: 7.8);

      if (instrLines.isNotEmpty) {
        final double instrStartY = y - (topLineCount * 12.5) - 12;
        stream.writeln('0.36 0.13 0.71 rg');
        for (int k = 0; k < instrLines.length; k++) {
          _drawText(stream, instrLines[k], margin + 24, instrStartY - (k * 11),
              font: 'F1', size: 8.3);
        }
      }

      y -= rowH;
    }

    // Ensure room for Footer / Doctor Signature & Pharmacist Verification block
    if (y < 145) {
      startNewPage(isFirst: false);
    }

    y -= 24;
    stream.writeln('0.965 0.975 0.995 rg');
    stream.writeln('$margin ${y - 84} $contentW 84 re f');
    stream.writeln('0.80 0.84 0.92 RG 0.8 w');
    stream.writeln('$margin ${y - 84} $contentW 84 re S');

    stream.writeln('0.11 0.14 0.25 rg');
    _drawText(stream, 'PHARMACY DISPENSING & VERIFICATION', margin + 12, y - 16,
        font: 'F2', size: 8.5);
    stream.writeln('0.30 0.35 0.45 rg');
    _drawText(
        stream,
        'Please dispense the exact strengths and quantities listed above. Verify patient allergies prior to dispensing.',
        margin + 12,
        y - 31,
        font: 'F1',
        size: 8.3);

    // Signature lines
    stream.writeln('0.45 0.50 0.60 RG 0.7 w');
    stream.writeln('${margin + 12} ${y - 62} m ${margin + 205} ${y - 62} l S');
    stream.writeln('${pageW - margin - 205} ${y - 62} m ${pageW - margin - 12} ${y - 62} l S');

    stream.writeln('0.11 0.14 0.25 rg');
    _drawText(stream, 'Prescribing Doctor: ${_pdfAscii(primaryDoctor)}',
        margin + 12, y - 75,
        font: 'F2', size: 8.5);
    _drawText(stream, 'Pharmacist Signature & Stamp',
        pageW - margin - 205, y - 75,
        font: 'F1', size: 8.5);

    // Page footers
    for (int p = 0; p < pageStreams.length; p++) {
      final ps = pageStreams[p];
      ps.writeln('0.45 0.50 0.58 rg');
      _drawText(
          ps,
          'Generated by CAREVORA Healthcare Platform  |  Ref: $rxRef  |  Page ${p + 1} of ${pageStreams.length}',
          margin,
          20,
          font: 'F1',
          size: 7.8);
    }

    return _assemblePdfDocument(pageStreams, pageW, pageH);
  }

  static void _drawText(
    StringBuffer s,
    String text,
    double x,
    double y, {
    required String font,
    required double size,
  }) {
    final safe = _pdfEscape(text);
    s.writeln('BT /$font ${size.toStringAsFixed(1)} Tf ${x.toStringAsFixed(1)} ${y.toStringAsFixed(1)} Td ($safe) Tj ET');
  }

  static Uint8List _assemblePdfDocument(
    List<StringBuffer> pageStreams,
    double pageW,
    double pageH,
  ) {
    // Object layout:
    // 1: Catalog
    // 2: Pages
    // 3: Font Helvetica (F1)
    // 4: Font Helvetica-Bold (F2)
    // For each page i:
    //   5 + 2*i: Page object
    //   6 + 2*i: Content stream object
    final objects = <String>[];
    final pageIds = <int>[];
    for (int i = 0; i < pageStreams.length; i++) {
      pageIds.add(5 + i * 2);
    }

    objects.add('<< /Type /Catalog /Pages 2 0 R >>');
    objects.add(
      '<< /Type /Pages /Kids [${pageIds.map((id) => '$id 0 R').join(' ')}] /Count ${pageIds.length} >>',
    );
    objects.add(
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
    );
    objects.add(
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>',
    );

    for (int i = 0; i < pageStreams.length; i++) {
      final contentObjId = 6 + i * 2;
      final contentStr = pageStreams[i].toString();
      final contentBytes = latin1.encode(contentStr);
      objects.add(
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${pageW.toInt()} ${pageH.toInt()}] '
        '/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> '
        '/Contents $contentObjId 0 R >>',
      );
      objects.add(
        '<< /Length ${contentBytes.length} >>\nstream\n$contentStr\nendstream',
      );
    }

    final out = BytesBuilder();
    out.add(latin1.encode('%PDF-1.4\n%\u00E2\u00E3\u00CF\u00D3\n'));

    final offsets = <int>[0];
    for (int i = 0; i < objects.length; i++) {
      offsets.add(out.length);
      final objNum = i + 1;
      out.add(latin1.encode('$objNum 0 obj\n${objects[i]}\nendobj\n'));
    }

    final xrefOffset = out.length;
    out.add(latin1.encode('xref\n0 ${objects.length + 1}\n'));
    out.add(latin1.encode('0000000000 65535 f \n'));
    for (int i = 1; i < offsets.length; i++) {
      out.add(latin1.encode('${offsets[i].toString().padLeft(10, '0')} 00000 n \n'));
    }

    out.add(latin1.encode(
      'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
      'startxref\n$xrefOffset\n%%EOF\n',
    ));

    return out.toBytes();
  }

  static String _htmlEsc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  /// Generates a clean bilingual (Sinhala + English) print-ready A4 HTML
  /// prescription sheet suitable for browser Print -> Save as PDF.
  static String buildPrintableHtml({
    required Resident resident,
    required List<Prescription> prescriptions,
    required String facilityName,
    String? attendingDoctorName,
    DateTime? issuedAt,
  }) {
    final now = issuedAt ?? DateTime.now();
    final doctorNames = <String>[];
    if (attendingDoctorName != null && attendingDoctorName.trim().isNotEmpty) {
      doctorNames.add(attendingDoctorName.trim());
    }
    for (final rx in prescriptions) {
      if (rx.doctorId.trim().isNotEmpty &&
          !doctorNames.contains(rx.doctorId.trim())) {
        doctorNames.add(rx.doctorId.trim());
      }
    }
    final doctorStr =
        doctorNames.isNotEmpty ? doctorNames.join(', ') : 'Attending Physician';
    final rxRef =
        'RX-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-${resident.id}';

    final rowsHtml = StringBuffer();
    for (int i = 0; i < prescriptions.length; i++) {
      final rx = prescriptions[i];
      final estQty = estimateTotalUnits(rx);
      final instr = rx.instructions.trim();
      rowsHtml.writeln('''
        <tr>
          <td style="text-align:center;font-weight:700;">${i + 1}</td>
          <td>
            <div style="font-weight:800;color:#0f172a;">${_htmlEsc(rx.medicineName)} ${_htmlEsc(rx.strength)}</div>
            <div style="font-size:11px;color:#64748b;">${_isoDate(rx.startDate)} → ${_isoDate(rx.endDate)}</div>
            ${instr.isNotEmpty ? '<div style="margin-top:4px;font-size:11.5px;color:#5b21b6;font-weight:600;">උපදෙස් / Note: ${_htmlEsc(instr)}</div>' : ''}
          </td>
          <td>${_htmlEsc(rx.doseAmount)}<br/><span style="font-size:11px;color:#64748b;">${_formEn(rx.form)}</span></td>
          <td style="font-weight:700;color:#312e81;">${_htmlEsc(_scheduleBreakdownEn(rx.pattern))}</td>
          <td>${_htmlEsc(_mealSi(rx.mealTiming))}</td>
          <td style="font-weight:700;">${rx.durationDays} days<br/><span style="font-size:11px;color:#0f766e;">Est. Qty: $estQty</span></td>
        </tr>
      ''');
    }

    final allergyHtml = resident.allergies.isEmpty
        ? '<span style="color:#475569;">None Reported / අසාත්මිකතා වාර්තා නොවේ</span>'
        : '<span style="color:#dc2626;font-weight:800;">⚠ ${_htmlEsc(resident.allergies.join(', '))}</span>';

    return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<title>Carevora Prescription - ${_htmlEsc(resident.name)}</title>
<style>
  @page { size: A4; margin: 14mm; }
  body { font-family: "Segoe UI", "Noto Sans Sinhala", Arial, sans-serif; color: #0f172a; margin: 0; padding: 20px; background: #fff; }
  .header { background: linear-gradient(135deg, #312e81, #4f46e5, #0d9488); color: #fff; padding: 20px 24px; border-radius: 14px; display: flex; justify-content: space-between; align-items: center; }
  .rx-badge { font-size: 36px; font-weight: 900; letter-spacing: 1px; }
  .info-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; margin: 18px 0; }
  .info-box { border: 1px solid #cbd5e1; background: #f8fafc; border-radius: 12px; padding: 14px; font-size: 13px; line-height: 1.6; }
  .info-title { font-size: 11px; font-weight: 800; color: #4f46e5; text-transform: uppercase; letter-spacing: 0.6px; margin-bottom: 6px; }
  table { width: 100%; border-collapse: collapse; margin-top: 10px; font-size: 12.5px; }
  th { background: #312e81; color: #fff; text-align: left; padding: 10px 8px; font-size: 11.5px; }
  td { border: 1px solid #cbd5e1; padding: 10px 8px; vertical-align: top; }
  tr:nth-child(even) td { background: #f8fafc; }
  .footer { margin-top: 28px; border: 1px solid #cbd5e1; border-radius: 12px; padding: 16px; display: flex; justify-content: space-between; gap: 24px; }
  .sig-line { border-top: 1px solid #475569; padding-top: 6px; margin-top: 34px; font-size: 12px; font-weight: 700; width: 220px; }
  .print-btn { margin-bottom: 14px; padding: 10px 18px; background: #4f46e5; color: #fff; border: none; border-radius: 10px; font-weight: 700; cursor: pointer; font-size: 14px; }
  @media print { .no-print { display: none !important; } body { padding: 0; } }
</style>
</head>
<body>
  <div class="no-print" style="text-align:right;">
    <button class="print-btn" onclick="window.print()">🖨️ Print / Save as PDF</button>
  </div>
  <div class="header">
    <div>
      <div style="font-size:20px;font-weight:900;">CAREVORA ELDERLY CARE</div>
      <div style="font-size:12.5px;opacity:0.92;margin-top:2px;">Official Medical Prescription • වෛද්‍ය බෙහෙත් වට්ටෝරුව (Pharmacy Copy)</div>
      <div style="font-size:11.5px;opacity:0.86;margin-top:4px;">${_htmlEsc(facilityName.trim().isEmpty ? 'Carevora Senior Living' : facilityName)}</div>
    </div>
    <div style="text-align:right;">
      <div class="rx-badge">℞</div>
      <div style="font-size:11px;font-weight:700;">$rxRef</div>
    </div>
  </div>
  <div class="info-grid">
    <div class="info-box">
      <div class="info-title">Patient / රෝගියාගේ විස්තර</div>
      <div style="font-size:15px;font-weight:800;">${_htmlEsc(resident.name)}</div>
      <div>ID: #${_htmlEsc(resident.id)} &nbsp;|&nbsp; Age: ${resident.age} yrs &nbsp;|&nbsp; Room: ${_htmlEsc(resident.roomNo)}</div>
      <div>Allergies: $allergyHtml</div>
    </div>
    <div class="info-box">
      <div class="info-title">Prescribing Physician / වෛද්‍යවරයා</div>
      <div style="font-size:15px;font-weight:800;">${_htmlEsc(doctorStr)}</div>
      <div>Issued: ${_dateTimeReadable(now)}</div>
      <div>Total Medicines: <strong>${prescriptions.length}</strong></div>
    </div>
  </div>
  <table>
    <thead>
      <tr>
        <th style="width:28px;text-align:center;">#</th>
        <th>Medicine &amp; Instructions / ඖෂධය</th>
        <th>Dose &amp; Form</th>
        <th>Schedule (M-A-E-N)</th>
        <th>Meal Timing</th>
        <th>Duration &amp; Qty</th>
      </tr>
    </thead>
    <tbody>
      ${rowsHtml.toString()}
    </tbody>
  </table>
  <div class="footer">
    <div>
      <div style="font-size:11.5px;color:#475569;">Verify allergies &amp; strengths before pharmacy dispensing.</div>
      <div class="sig-line">Doctor: ${_htmlEsc(doctorStr)}</div>
    </div>
    <div>
      <div style="font-size:11.5px;color:#475569;">Pharmacy Dispensing Verification</div>
      <div class="sig-line">Pharmacist Signature &amp; Stamp</div>
    </div>
  </div>
</body>
</html>''';
  }
}
