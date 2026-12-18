"""Tests for metabolic report auto-fill: the lab-value parser and /api/ml/metabolic/extract-report."""
import io
import os
import sys
import unittest

current_dir = os.path.dirname(os.path.abspath(__file__))
parent_dir = os.path.dirname(current_dir)
if parent_dir not in sys.path:
    sys.path.insert(0, parent_dir)

from metabolic_report_ocr import (  # noqa: E402
    ReportReadError, detect_file_type, group_boxes_into_lines, parse_report_lines,
)

LAB_REPORT = """CITY LABORATORIES
Patient Name : Mr. K. Perera          Age/Sex : 68 Y / M
Test                         Result    Units     Reference Range
Fasting Blood Sugar (FBS)    112       mg/dL     70 - 110
Post Prandial Blood Sugar    168       mg/dL     < 140
HbA1c (NGSP)                 6.1       %         4.0 - 5.6
Estimated Average Glucose (eAG)  128   mg/dL
Total Cholesterol            220       mg/dL     < 200
HDL Cholesterol              38   L    mg/dL     40 - 60
LDL Cholesterol (Calc.)      130  H    mg/dL     < 100
VLDL Cholesterol             42        mg/dL
Triglycerides                210  H    mg/dL     < 150
Non-HDL Cholesterol          182       mg/dL
Chol/HDL Ratio               5.8
SGPT (ALT)                   45        U/L       < 41
SGOT (AST)                   38        U/L       < 40
Gamma GT                     62        U/L       8 - 61
Serum Creatinine             1.1       mg/dL     0.7 - 1.3
eGFR                         65        mL/min/1.73m2
Urine Creatinine             90        mg/dL
"""

CHECKUP_SI_UNITS = """Name: Jane Doe   Gender: Female   Age: 72 years
Height: 158 cm  Weight: 64.5 kg  Waist circumference: 88 cm
Blood Pressure: 138/86 mmHg    Pulse: 74 bpm
Glucose, fasting  6.2 mmol/L  (3.9-5.5)
HbA1c  48 mmol/mol
HDL-C 1.0 mmol/L    LDL-C 3.4 mmol/L
Triglyceride 1.9 mmol/L
Creatinine 97 umol/L
2 HR Post prandial glucose 9.1 mmol/L
"""


def _text_pdf(lines):
    """A minimal one-page PDF with a real text layer (Helvetica)."""
    def esc(t):
        return t.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
    ops = ["BT /F1 10 Tf 12 TL 40 800 Td"] + [f"({esc(l)}) Tj T*" for l in lines] + ["ET"]
    stream = "\n".join(ops).encode("latin-1")
    objs = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R "
        b"/Resources << /Font << /F1 5 0 R >> >> >>",
        b"<< /Length " + str(len(stream)).encode() + b" >>\nstream\n" + stream + b"\nendstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>",
    ]
    out = io.BytesIO()
    out.write(b"%PDF-1.4\n")
    offsets = []
    for i, body in enumerate(objs, 1):
        offsets.append(out.tell())
        out.write(f"{i} 0 obj\n".encode() + body + b"\nendobj\n")
    xref = out.tell()
    out.write(f"xref\n0 {len(objs) + 1}\n0000000000 65535 f \n".encode())
    for off in offsets:
        out.write(f"{off:010d} 00000 n \n".encode())
    out.write(f"trailer\n<< /Size {len(objs) + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode())
    return out.getvalue()


def _report_image(lines):
    from PIL import Image, ImageDraw, ImageFont
    font = ImageFont.load_default(size=26)
    img = Image.new("RGB", (1300, 60 + 44 * len(lines)), "white")
    draw = ImageDraw.Draw(img)
    for i, line in enumerate(lines):
        x = 40
        for cell in line:
            draw.text((x, 30 + 44 * i), cell, fill="black", font=font)
            x += 430
    return img


class TestReportParser(unittest.TestCase):
    def test_lab_report_in_conventional_units(self):
        values = parse_report_lines(LAB_REPORT.splitlines()).values
        self.assertEqual(values, {
            "age": 68.0, "sex": "male", "fastingGlucose": 112.0, "hba1c": 6.1, "hdl": 38.0,
            "ldl": 130.0, "triglycerides": 210.0, "alt": 45.0, "ast": 38.0, "ggt": 62.0,
            "creatinine": 1.1,
        })

    def test_si_units_are_converted(self):
        r = parse_report_lines(CHECKUP_SI_UNITS.splitlines())
        v = r.values
        self.assertEqual(v["sex"], "female")
        self.assertEqual((v["age"], v["heightCm"], v["weightKg"], v["waistCm"]), (72.0, 158.0, 64.5, 88.0))
        self.assertEqual((v["systolicBp"], v["diastolicBp"], v["restingHr"]), (138.0, 86.0, 74.0))
        self.assertEqual(v["fastingGlucose"], 112.0)   # 6.2 mmol/L
        self.assertEqual(v["hba1c"], 6.5)              # 48 mmol/mol (IFCC)
        self.assertEqual(v["hdl"], 39.0)               # 1.0 mmol/L
        self.assertEqual(v["ldl"], 131.0)              # 3.4 mmol/L
        self.assertEqual(v["triglycerides"], 168.0)    # 1.9 mmol/L
        self.assertEqual(v["creatinine"], 1.1)         # 97 umol/L
        hba1c = next(d for d in r.details if d.key == "hba1c").to_dict()
        self.assertEqual((hba1c["originalValue"], hba1c["originalUnit"]), (48.0, "mmol/mol"))

    def test_ignores_other_measurements_and_ranges(self):
        lines = [
            "Glucose random 140   Fasting glucose 98",
            "Hematocrit (Ht) 49 %",
            "LDL/HDL 3.4",
            "Total cholesterol/HDL ratio 5.1",
            "Fasting blood sugar  Ref range 70 - 110",
        ]
        v = parse_report_lines(lines).values
        self.assertEqual(v, {"fastingGlucose": 98.0})

    def test_implausible_values_are_dropped(self):
        v = parse_report_lines(["HDL Cholesterol 380 mg/dL", "HbA1c 61 %", "Weight 7 kg"]).values
        self.assertEqual(v, {})

    def test_height_in_feet_and_metres(self):
        self.assertEqual(parse_report_lines(["Height 5' 7\""]).values["heightCm"], 170.0)
        self.assertEqual(parse_report_lines(["Height: 1.62 m"]).values["heightCm"], 162.0)

    def test_value_on_next_line(self):
        v = parse_report_lines(["Triglycerides", "210 mg/dL"]).values
        self.assertEqual(v["triglycerides"], 210.0)

    def test_ocr_boxes_are_grouped_into_rows(self):
        boxes = [(400, 102, 122, "38"), (10, 100, 120, "HDL Cholesterol"), (600, 101, 121, "mg/dL"),
                 (10, 140, 160, "LDL Cholesterol"), (400, 141, 161, "130")]
        self.assertEqual(group_boxes_into_lines(boxes), ["HDL Cholesterol  38  mg/dL", "LDL Cholesterol  130"])

    def test_file_type_detection(self):
        self.assertEqual(detect_file_type(b"%PDF-1.4 ..."), "pdf")
        self.assertEqual(detect_file_type(b"\x89PNG\r\n\x1a\n...."), "png")
        self.assertEqual(detect_file_type(b"\xff\xd8\xff\xe0...."), "jpg")
        with self.assertRaises(ReportReadError):
            detect_file_type(b"not a pdf", "report.pdf")
        with self.assertRaises(ReportReadError):
            detect_file_type(b"MZ....", "report.exe")


class TestExtractReportApi(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from fastapi.testclient import TestClient
        from main import app
        cls.client = TestClient(app)

    def post(self, data, name, mime):
        return self.client.post("/api/ml/metabolic/extract-report", files={"file": (name, data, mime)})

    def test_text_pdf(self):
        resp = self.post(_text_pdf(LAB_REPORT.splitlines()), "report.pdf", "application/pdf")
        self.assertEqual(resp.status_code, 200, resp.text)
        data = resp.json()["data"]
        self.assertEqual(data["textSource"], "pdf_text")
        self.assertEqual(data["values"]["fastingGlucose"], 112.0)
        self.assertEqual(data["values"]["hdl"], 38.0)
        self.assertEqual(data["values"]["creatinine"], 1.1)
        field = next(f for f in data["fields"] if f["key"] == "hdl")
        self.assertIn("HDL Cholesterol", field["sourceText"])

    def test_rejects_unsupported_file(self):
        resp = self.post(b"hello", "notes.txt", "text/plain")
        self.assertEqual(resp.status_code, 422)

    def test_rejects_corrupt_pdf(self):
        resp = self.post(b"%PDF-1.4 garbage", "report.pdf", "application/pdf")
        self.assertEqual(resp.status_code, 422)


try:
    import rapidocr_onnxruntime  # noqa: F401
    import pypdfium2  # noqa: F401
    _HAS_OCR = True
except ImportError:  # pragma: no cover
    _HAS_OCR = False


@unittest.skipUnless(_HAS_OCR, "OCR dependencies not installed")
class TestOcrEndToEnd(unittest.TestCase):
    ROWS = [
        ("Fasting Blood Sugar", "118 mg/dL", "70 - 110"),
        ("HbA1c", "6.4 %", "4.0 - 5.6"),
        ("HDL Cholesterol", "42 mg/dL", "40 - 60"),
        ("Triglycerides", "180 mg/dL", "< 150"),
        ("SGPT (ALT)", "33 U/L", "< 41"),
    ]
    EXPECTED = {"fastingGlucose": 118.0, "hba1c": 6.4, "hdl": 42.0, "triglycerides": 180.0, "alt": 33.0}

    @classmethod
    def setUpClass(cls):
        from fastapi.testclient import TestClient
        from main import app
        cls.client = TestClient(app)
        cls.image = _report_image(cls.ROWS)

    def _extract(self, data, name, mime):
        resp = self.client.post("/api/ml/metabolic/extract-report", files={"file": (name, data, mime)})
        self.assertEqual(resp.status_code, 200, resp.text)
        return resp.json()["data"]

    def test_photo_of_report(self):
        buf = io.BytesIO()
        self.image.save(buf, format="PNG")
        data = self._extract(buf.getvalue(), "report.png", "image/png")
        self.assertEqual(data["textSource"], "ocr")
        for key, value in self.EXPECTED.items():
            self.assertEqual(data["values"].get(key), value, (key, data))

    def test_scanned_pdf(self):
        buf = io.BytesIO()
        self.image.save(buf, format="PDF", resolution=150)
        data = self._extract(buf.getvalue(), "scan.pdf", "application/pdf")
        self.assertEqual(data["textSource"], "ocr")
        for key, value in self.EXPECTED.items():
            self.assertEqual(data["values"].get(key), value, (key, data))


if __name__ == "__main__":
    unittest.main()
