import 'dart:typed_data';
import 'pharmacy_prescription_exporter_stub.dart'
    if (dart.library.html) 'pharmacy_prescription_exporter_web.dart' as impl;

/// Downloads a generated Pharmacy Prescription `.pdf` file on Web.
/// Returns `true` if the download was triggered successfully.
bool downloadPharmacyPrescriptionPdf(Uint8List pdfBytes, String fileName) {
  return impl.downloadPharmacyPrescriptionPdf(pdfBytes, fileName);
}

/// Opens a print-ready bilingual A4 Pharmacy Prescription sheet so the user can
/// print or Save as PDF directly from Chrome (preserving Sinhala Unicode text).
bool openPrintablePrescriptionSheet(String htmlContent) {
  return impl.openPrintablePrescriptionSheet(htmlContent);
}
