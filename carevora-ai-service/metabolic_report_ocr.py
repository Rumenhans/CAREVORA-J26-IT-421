"""
Medical report reader for the metabolic screening form.

Turns an uploaded lab / check-up report (PDF, PNG or JPG) into values for the metabolic
form: body measurements, vitals and the clinic / extended lab tiers.

Pipeline
  1. Text: a PDF's own text layer (pypdf) when it has one; otherwise the pages are rendered
     (pypdfium2) and read with OCR (RapidOCR, ONNX runtime). Images go straight to OCR.
  2. Lines: OCR boxes are grouped into visual rows so a table row
     ("HDL Cholesterol   38   mg/dL   40 - 60") reads as one line.
  3. Parsing: each line is matched against the analyte labels below; the first number after
     the label is the result, its unit is read from the line (mmol/L, umol/L, mmol/mol ...)
     or, when absent, inferred from the value's magnitude, and converted to the form's unit.
     Values outside a plausible range are dropped.

Every dependency is pure pip (no system Tesseract) and imported lazily, so the service still
starts without them; only this feature then reports that it is unavailable.

Keys returned are the Flutter form's camelCase keys (heightCm, fastingGlucose ...).
The uploaded bytes are processed in memory and never written to disk.
"""

from __future__ import annotations

import io
import re
import threading
from dataclasses import dataclass, field
from typing import Callable, Dict, List, Optional, Sequence, Tuple

MAX_REPORT_BYTES = 10 * 1024 * 1024
MAX_PDF_PAGES = 6
# A PDF whose text layer has fewer characters than this per page is treated as scanned.
MIN_TEXT_CHARS_PER_PAGE = 40
PDF_RENDER_SCALE = 2.5  # ~180 dpi: good OCR accuracy without huge images

SUPPORTED_TYPES = {"pdf", "png", "jpg", "jpeg"}


class ReportReadError(Exception):
    """The file could not be read (corrupt, unsupported or empty)."""


class OcrUnavailableError(Exception):
    """An OCR dependency is missing on this server."""


# ============================================================================
# 1. Text extraction
# ============================================================================

def detect_file_type(data: bytes, filename: Optional[str] = None) -> str:
    """Identify the file from its magic bytes (falling back to the extension)."""
    if data.startswith(b"%PDF"):
        return "pdf"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "png"
    if data.startswith(b"\xff\xd8\xff"):
        return "jpg"
    ext = (filename or "").rsplit(".", 1)[-1].lower() if filename and "." in filename else ""
    if ext in SUPPORTED_TYPES:
        # Extension says supported but the bytes do not match: refuse rather than guess.
        raise ReportReadError(f"The file does not look like a valid {ext.upper()} file.")
    raise ReportReadError("Unsupported file type. Please upload a PDF, JPG or PNG report.")


_ocr_engine = None
_ocr_lock = threading.Lock()


def _get_ocr_engine():
    global _ocr_engine
    if _ocr_engine is None:
        with _ocr_lock:
            if _ocr_engine is None:
                try:
                    from rapidocr_onnxruntime import RapidOCR
                except ImportError as exc:  # pragma: no cover - depends on environment
                    raise OcrUnavailableError(
                        "OCR engine is not installed on the AI service (pip install rapidocr_onnxruntime)."
                    ) from exc
                _ocr_engine = RapidOCR()
    return _ocr_engine


def _ocr_image(image) -> List[str]:
    """Run OCR on a PIL image / numpy array and return its text as visual rows."""
    import numpy as np

    arr = np.asarray(image.convert("RGB")) if hasattr(image, "convert") else image
    engine = _get_ocr_engine()
    with _ocr_lock:  # onnxruntime sessions are shared; keep calls serial and predictable
        result, _ = engine(arr)
    if not result:
        return []
    boxes = []
    for box, text, score in result:
        if not text or (score is not None and float(score) < 0.5):
            continue
        xs = [p[0] for p in box]
        ys = [p[1] for p in box]
        boxes.append((min(xs), min(ys), max(ys), text.strip()))
    return group_boxes_into_lines(boxes)


def group_boxes_into_lines(boxes: Sequence[Tuple[float, float, float, str]]) -> List[str]:
    """Group OCR boxes (x_left, y_top, y_bottom, text) into rows, left to right.

    A box joins the current row when its vertical centre lies within the row's band, so the
    cells of one table row end up on one line even when their baselines differ slightly."""
    items = sorted(boxes, key=lambda b: (b[1] + b[2]) / 2)
    rows: List[List[Tuple[float, float, float, str]]] = []
    for b in items:
        centre = (b[1] + b[2]) / 2
        if rows:
            row = rows[-1]
            top = sum(r[1] for r in row) / len(row)
            bottom = sum(r[2] for r in row) / len(row)
            height = max(bottom - top, 1.0)
            if top - 0.15 * height <= centre <= bottom + 0.15 * height:
                row.append(b)
                continue
        rows.append([b])
    return ["  ".join(r[3] for r in sorted(row, key=lambda b: b[0])) for row in rows]


def _pdf_text_layer(data: bytes) -> Tuple[List[str], int]:
    try:
        from pypdf import PdfReader
    except ImportError as exc:  # pragma: no cover
        raise OcrUnavailableError("PDF support is not installed on the AI service (pip install pypdf).") from exc
    try:
        reader = PdfReader(io.BytesIO(data))
        if reader.is_encrypted:
            try:
                reader.decrypt("")
            except Exception as exc:
                raise ReportReadError("This PDF is password-protected.") from exc
        pages = reader.pages[:MAX_PDF_PAGES]
        lines: List[str] = []
        for page in pages:
            try:
                text = page.extract_text(extraction_mode="layout") or ""
            except TypeError:  # older pypdf without layout mode
                text = page.extract_text() or ""
            lines.extend(text.splitlines())
        return lines, len(pages)
    except ReportReadError:
        raise
    except Exception as exc:
        raise ReportReadError("The PDF could not be read. It may be damaged.") from exc


def _pdf_ocr(data: bytes) -> List[str]:
    try:
        import pypdfium2 as pdfium
    except ImportError as exc:  # pragma: no cover
        raise OcrUnavailableError(
            "Scanned-PDF support is not installed on the AI service (pip install pypdfium2)."
        ) from exc
    try:
        pdf = pdfium.PdfDocument(data)
    except Exception as exc:
        raise ReportReadError("The PDF could not be opened for scanning.") from exc
    lines: List[str] = []
    try:
        for i in range(min(len(pdf), MAX_PDF_PAGES)):
            page = pdf[i]
            image = page.render(scale=PDF_RENDER_SCALE).to_pil()
            lines.extend(_ocr_image(image))
    finally:
        pdf.close()
    return lines


def extract_report_lines(data: bytes, filename: Optional[str] = None) -> Tuple[List[str], str]:
    """Return the report's text lines and how they were obtained: 'pdf_text' or 'ocr'."""
    if not data:
        raise ReportReadError("The uploaded file is empty.")
    if len(data) > MAX_REPORT_BYTES:
        raise ReportReadError("The report is larger than 10 MB.")
    kind = detect_file_type(data, filename)
    if kind == "pdf":
        lines, pages = _pdf_text_layer(data)
        chars = sum(len(l.strip()) for l in lines)
        if pages and chars >= MIN_TEXT_CHARS_PER_PAGE * pages:
            return lines, "pdf_text"
        return _pdf_ocr(data), "ocr"
    try:
        from PIL import Image, ImageOps
    except ImportError as exc:  # pragma: no cover
        raise OcrUnavailableError("Image support is not installed on the AI service (pip install pillow).") from exc
    try:
        image = Image.open(io.BytesIO(data))
        image = ImageOps.exif_transpose(image)  # phone photos are often stored rotated
    except Exception as exc:
        raise ReportReadError("The image could not be read. It may be damaged.") from exc
    return _ocr_image(image), "ocr"


# ============================================================================
# 2. Parsing lab values
# ============================================================================

_NUM = r"(\d{1,4}(?:[.,]\d{1,3})?)"


@dataclass(frozen=True)
class _Unit:
    pattern: str          # regex, matched case-insensitively right after the value
    factor: Callable[[float], float]
    name: str


@dataclass(frozen=True)
class _Analyte:
    key: str
    label: str
    unit: str             # the form's unit
    patterns: Tuple[str, ...]
    plausible: Tuple[float, float]
    units: Tuple[_Unit, ...] = ()
    # When no unit is printed: (threshold, converter, unit name) applied if value < threshold
    # (or > threshold for 'above').
    guess: Optional[Tuple[str, float, Callable[[float], float], str]] = None
    # Checked only near the label (25 characters either side), so a two-column row such as
    # "Glucose random 140   Fasting glucose 98" still yields the fasting value.
    exclude: Tuple[str, ...] = ()
    # Units that show the number belongs to a different measurement (e.g. eAG in mg/dL next to HbA1c).
    reject_units: Tuple[str, ...] = ()
    decimals: int = 0


def _same(v: float) -> float:
    return v


_GLUCOSE_MMOL = _Unit(r"mmol\s*/\s*l", lambda v: v * 18.016, "mmol/L")
_CHOL_MMOL = _Unit(r"mmol\s*/\s*l", lambda v: v * 38.67, "mmol/L")
_TG_MMOL = _Unit(r"mmol\s*/\s*l", lambda v: v * 88.57, "mmol/L")
_MGDL = _Unit(r"mg\s*/\s*d\s*l|mg\s*%", _same, "mg/dL")
_UL = _Unit(r"u\s*/\s*l|iu\s*/\s*l|units?\s*/\s*l", _same, "U/L")
_UKAT = _Unit(r"[µμu]\s*kat\s*/\s*l", lambda v: v * 60.0, "µkat/L")

# Labels near these are about something else (ratios, urine tests).
_COMMON_EXCLUDE = (
    r"\bratio\b", r"\burine\b", r"\burinary\b",
    r"\b(?:LDL|HDL|TC|TG|chol\w*|trig\w*)\s*/\s*(?:HDL|LDL)\b",
)
_EXCLUDE_WINDOW = 25

# OCR often runs a label into its value ("HbA1c6.1", "Creatinine97"), where a regex \b fails.
# Label patterns therefore use a letter boundary: letters on one side, anything else (digits,
# punctuation, line edge) on the other.
_LETTER_BOUNDARY = r"(?:(?<![A-Za-z])(?=[A-Za-z])|(?<=[A-Za-z])(?![A-Za-z]))"
_compiled: Dict[str, "re.Pattern[str]"] = {}


def _rx(pattern: str) -> "re.Pattern[str]":
    rx = _compiled.get(pattern)
    if rx is None:
        rx = _compiled[pattern] = re.compile(pattern.replace(r"\b", _LETTER_BOUNDARY), re.I)
    return rx

ANALYTES: Tuple[_Analyte, ...] = (
    _Analyte(
        "fastingGlucose", "Fasting glucose", "mg/dL",
        patterns=(
            r"fasting\s*(?:blood|plasma|serum|capillary)?\s*(?:glucose|sugar)",
            r"(?:blood|plasma|serum)?\s*(?:glucose|sugar)\s*[\(\[,\-–]?\s*fasting",
            r"\bF\.?\s?B\.?\s?S\b", r"\bF\.?\s?B\.?\s?G\b", r"\bF\.?\s?P\.?\s?G\b",
        ),
        plausible=(30, 600),
        units=(_GLUCOSE_MMOL, _MGDL),
        guess=("below", 35.0, lambda v: v * 18.016, "mmol/L"),
        # The labels require "fasting" / FBS, so random and post-prandial rows never match them.
        exclude=(r"\bP\.?P\.?B\.?S\b",),
    ),
    _Analyte(
        "hba1c", "HbA1c", "%",
        patterns=(
            r"\bH\s?b\s?A\s?1\s?c\b", r"\bHbA1C\b", r"\bA1c\b",
            r"glycated\s*ha?emoglobin", r"glycosylated\s*ha?emoglobin", r"glyco\s*hemoglobin",
        ),
        plausible=(3.0, 20.0),
        units=(
            _Unit(r"mmol\s*/?\s*mol", lambda v: v / 10.929 + 2.15, "mmol/mol"),
            _Unit(r"%", _same, "%"),
        ),
        guess=("above", 25.0, lambda v: v / 10.929 + 2.15, "mmol/mol"),
        exclude=(r"estimated\s*average\s*glucose", r"\beAG\b", r"\bmean\s*(?:plasma\s*|blood\s*)?glucose"),
        reject_units=(r"mg\s*/\s*d\s*l", r"mmol\s*/\s*l\b"),
        decimals=1,
    ),
    _Analyte(
        "hdl", "HDL cholesterol", "mg/dL",
        patterns=(r"(?<!non[\s-])(?<!non)\bHDL(?:[\s-]*(?:cholesterol|chol|c)\b|\b)", r"high\s*density\s*lipoprotein"),
        plausible=(10, 150),
        units=(_CHOL_MMOL, _MGDL),
        guess=("below", 6.0, lambda v: v * 38.67, "mmol/L"),
        exclude=(r"non[\s-]*hdl",),
    ),
    _Analyte(
        "ldl", "LDL cholesterol", "mg/dL",
        patterns=(r"\bLDL(?:[\s-]*(?:cholesterol|chol|c)\b|\b)", r"low\s*density\s*lipoprotein"),
        plausible=(10, 400),
        units=(_CHOL_MMOL, _MGDL),
        guess=("below", 15.0, lambda v: v * 38.67, "mmol/L"),
        exclude=(r"very\s*low",),
    ),
    _Analyte(
        "triglycerides", "Triglycerides", "mg/dL",
        patterns=(r"triglycerides?", r"triacylglycerols?", r"\bTGL?\b"),
        plausible=(20, 2000),
        units=(_TG_MMOL, _MGDL),
        guess=("below", 15.0, lambda v: v * 88.57, "mmol/L"),
    ),
    _Analyte(
        "alt", "ALT", "U/L",
        patterns=(r"\bALT\b", r"\bS\.?\s?G\.?\s?P\.?\s?T\b", r"alanine\s*(?:amino\s*)?transaminase", r"alanine\s*aminotransferase"),
        plausible=(1, 1000),
        units=(_UKAT, _UL),
        exclude=(r"\bAST\s*/\s*ALT\b", r"\bALT\s*/\s*AST\b", r"\bSGOT\s*/\s*SGPT\b"),
    ),
    _Analyte(
        "ast", "AST", "U/L",
        patterns=(r"\bAST\b", r"\bS\.?\s?G\.?\s?O\.?\s?T\b", r"aspartate\s*(?:amino\s*)?transaminase", r"aspartate\s*aminotransferase"),
        plausible=(1, 1000),
        units=(_UKAT, _UL),
        exclude=(r"\bAST\s*/\s*ALT\b", r"\bALT\s*/\s*AST\b", r"\bSGOT\s*/\s*SGPT\b"),
    ),
    _Analyte(
        "ggt", "GGT", "U/L",
        patterns=(r"\bG\.?\s?G\.?\s?T\.?\b", r"\bgamma[\s-]*G\.?T\b", r"(?<![A-Za-z])[γy][\s-]*GT\b",
                  r"gamma[\s-]*glutamyl\s*(?:trans(?:ferase|peptidase))?", r"\bGGTP\b"),
        plausible=(1, 2000),
        units=(_UKAT, _UL),
    ),
    _Analyte(
        "creatinine", "Creatinine", "mg/dL",
        patterns=(r"(?:serum\s*|plasma\s*|s\.\s*)?creatinine\b",),
        plausible=(0.2, 15.0),
        units=(_Unit(r"[µμu]\s*mol\s*/\s*l|umol\s*/\s*l", lambda v: v / 88.42, "µmol/L"), _MGDL),
        guess=("above", 20.0, lambda v: v / 88.42, "µmol/L"),
        exclude=(r"clearance", r"kinase", r"\bCK\b", r"\beGFR\b", r"\bGFR\b", r"albumin", r"\bACR\b", r"\bBUN\b"),
        decimals=2,
    ),
    _Analyte(
        "restingHr", "Resting heart rate", "bpm",
        patterns=(r"(?:resting\s*)?heart\s*rate", r"\bpulse(?:\s*rate)?\b"),
        plausible=(30, 200),
        units=(_Unit(r"b\.?p\.?m|beats|/\s*min", _same, "bpm"),),
        exclude=(r"variability", r"\bmax", r"target", r"prandial"),
    ),
    _Analyte(
        "waistCm", "Waist", "cm",
        patterns=(r"waist(?:\s*circumference)?",),
        plausible=(40, 200),
        units=(_Unit(r"cm\b", _same, "cm"), _Unit(r"in(?:ch(?:es)?)?\b|\"", lambda v: v * 2.54, "in")),
        guess=("below", 60.0, lambda v: v * 2.54, "in"),
        exclude=(r"hip\s*ratio", r"\bWHR\b", r"to\s*hip", r"/\s*hip"),
    ),
    _Analyte(
        "weightKg", "Weight", "kg",
        patterns=(r"(?:body\s*)?we[il1]ght\b", r"\bwt\b\.?"),
        plausible=(25, 300),
        units=(_Unit(r"kg|kilo", _same, "kg"), _Unit(r"lbs?\b|pounds?", lambda v: v * 0.45359, "lb")),
        exclude=(r"birth\s*weight", r"molecular", r"ideal", r"target"),
        decimals=1,
    ),
)

_SEX_RE = re.compile(r"\b(?:sex|gender)\s*[:\-/]?\s*(female|male|f\b|m\b)", re.I)
# "Age/Sex: 68 Y / M", "68Y/F", "Sex/Age: M/68"
_AGE_SEX_RE = re.compile(r"\b(\d{2,3})\s*(?:y(?:ears?|rs?)?\.?)?\s*[/,]\s*(male|female|m|f)\b", re.I)
_SEX_AGE_RE = re.compile(r"\b(male|female|m|f)\s*[/,]\s*(\d{2,3})\s*(?:y(?:ears?|rs?)?)?\b", re.I)
_AGE_RE = re.compile(r"\bage\b(?:\s*[/&]\s*(?:sex|gender))?\s*[:\-]?\s*(\d{2,3})\s*(?:y(?:ears?|rs?)?\b|\b)", re.I)
_BP_RE = re.compile(
    r"\b(?:blood\s*pressure|B\.?P\.?)\b[^0-9]{0,25}?(\d{2,3})\s*/\s*(\d{2,3})", re.I)
_SYS_RE = re.compile(r"\bsystolic(?:\s*(?:blood\s*pressure|b\.?p\.?))?\b[^0-9]{0,15}(\d{2,3})", re.I)
_DIA_RE = re.compile(r"\bdiastolic(?:\s*(?:blood\s*pressure|b\.?p\.?))?\b[^0-9]{0,15}(\d{2,3})", re.I)
_HEIGHT_RE = re.compile(
    r"\bheight\b\s*(?:\(\s*cm\s*\))?\s*[:\-]?\s*(?:(\d)\s*(?:'|ft|feet)\s*(\d{1,2})?\s*(?:\"|in(?:ches)?)?|"
    r"(\d{1,3}(?:[.,]\d{1,2})?)\s*(cm|m\b|in(?:ches)?\b|\")?)", re.I)

# Numbers that belong to the label or a method and not the result: "HbA1c (IFCC)", "LDL (calc.)".
_LEADING_NOISE = re.compile(r"^(?:[\s:=\-\])\[|*.,]+|\((?:[^()0-9]|[A-Za-z]\d)*\))*", re.I)


@dataclass
class ExtractedValue:
    key: str
    label: str
    value: float
    unit: str
    source_text: str
    original_value: Optional[float] = None
    original_unit: Optional[str] = None

    def to_dict(self) -> Dict[str, object]:
        d: Dict[str, object] = {
            "key": self.key, "label": self.label, "value": self.value, "unit": self.unit,
            "sourceText": self.source_text,
        }
        if self.original_unit is not None and self.original_unit != self.unit:
            d["originalValue"] = self.original_value
            d["originalUnit"] = self.original_unit
        return d


@dataclass
class ReportExtraction:
    values: Dict[str, object] = field(default_factory=dict)
    details: List[ExtractedValue] = field(default_factory=list)
    warnings: List[str] = field(default_factory=list)


def _to_float(text: str) -> Optional[float]:
    try:
        return float(text.replace(",", "."))
    except ValueError:
        return None


def _round(v: float, decimals: int) -> float:
    r = round(v, decimals)
    return float(int(r)) if decimals == 0 else r


def _clean(line: str) -> str:
    # Common OCR confusions inside numbers are left alone; only normalise whitespace / dashes.
    return re.sub(r"\s+", " ", line.replace("–", "-").replace("—", "-")).strip()


def _value_after(text: str) -> Optional[Tuple[float, str, str]]:
    """First number after a label, plus the text right after it (for the unit).
    Returns (value, raw_number, remainder)."""
    rest = _LEADING_NOISE.sub("", text, count=1)
    # A result can be flagged before or after: "H 210", "210 H", "*210".
    m = re.match(r"^(?:[HL]\b\s*|[<>≤≥]\s*|\*\s*)?" + _NUM, rest)
    if not m:
        # Allow a short gap of non-digit text (e.g. "Result", ":", a method name) before the number.
        m = re.match(r"^[^\d\n]{0,30}?" + r"(?<![\d.])" + _NUM, rest)
        if not m:
            return None
        gap = rest[: m.start(1)]
        if re.search(r"\b(?:ref|range|normal|interval|upto|up\s+to|less\s+than|<|>)\b", gap, re.I):
            return None  # the number is a reference value, not a result
    raw = m.group(1)
    value = _to_float(raw)
    if value is None:
        return None
    remainder = rest[m.end(1):]
    # "130 - 200" right after the label with no unit is more likely a range than a result;
    # but table rows put the result first and the range later, so only reject when the
    # number is immediately followed by a dash and another number.
    if re.match(r"^\s*-\s*\d", remainder):
        return None
    return value, raw, remainder


def _excluded(an: _Analyte, line: str, start: int, end: int) -> bool:
    window = line[max(0, start - _EXCLUDE_WINDOW): end + _EXCLUDE_WINDOW]
    return any(_rx(p).search(window) for p in an.exclude + _COMMON_EXCLUDE)


def _parse_analyte(an: _Analyte, line: str, next_line: Optional[str]) -> Optional[ExtractedValue]:
    for pat in an.patterns:
        m = next((m for m in _rx(pat).finditer(line) if not _excluded(an, line, m.start(), m.end())), None)
        if not m:
            continue
        found = _value_after(line[m.end():])
        if found is None and next_line is not None and re.match(r"^\s*[<>HL*]?\s*\d", next_line):
            found = _value_after(next_line)
        if found is None:
            continue
        value, raw, remainder = found
        unit_text = remainder[:20]
        if any(re.match(r"^\s*(?:" + u + ")", unit_text, re.I) for u in an.reject_units):
            continue
        converted, unit_name = value, an.unit
        unit_found = False
        for u in an.units:
            if re.match(r"^\s*(?:[HL]\b\s*|\*\s*)?(?:" + u.pattern + ")", unit_text, re.I):
                converted, unit_name = u.factor(value), u.name
                unit_found = True
                break
        if not unit_found and an.guess is not None:
            direction, threshold, conv, name = an.guess
            if (direction == "below" and value < threshold) or (direction == "above" and value > threshold):
                converted, unit_name = conv(value), name
        lo, hi = an.plausible
        if not lo <= converted <= hi:
            continue
        return ExtractedValue(
            key=an.key, label=an.label, value=_round(converted, an.decimals), unit=an.unit,
            source_text=line[:160], original_value=value, original_unit=unit_name,
        )
    return None


def _parse_height(line: str) -> Optional[ExtractedValue]:
    m = _HEIGHT_RE.search(line)
    if not m:
        return None
    if m.group(1):
        cm = int(m.group(1)) * 30.48 + int(m.group(2) or 0) * 2.54
        unit = "ft/in"
        orig = float(m.group(1))
    else:
        v = _to_float(m.group(3))
        if v is None:
            return None
        unit_raw = (m.group(4) or "").lower()
        orig = v
        if unit_raw == "m" or (not unit_raw and v < 3):
            cm, unit = v * 100, "m"
        elif unit_raw.startswith("in") or unit_raw == '"' or (not unit_raw and 48 <= v <= 90):
            cm, unit = v * 2.54, "in"
        else:
            cm, unit = v, "cm"
    if not 100 <= cm <= 230:
        return None
    return ExtractedValue("heightCm", "Height", _round(cm, 0), "cm", line[:160], orig, unit)


def parse_report_lines(lines: Sequence[str]) -> ReportExtraction:
    """Find metabolic form values in report text lines.

    The first plausible value of each kind wins (reports list current results before history)."""
    out = ReportExtraction()
    cleaned = [_clean(l) for l in lines]
    cleaned = [l for l in cleaned if l]
    found: Dict[str, ExtractedValue] = {}
    sex: Optional[str] = None
    age: Optional[ExtractedValue] = None

    for i, line in enumerate(cleaned):
        nxt = cleaned[i + 1] if i + 1 < len(cleaned) else None

        if sex is None or age is None:
            m = _AGE_SEX_RE.search(line)
            sm = _SEX_AGE_RE.search(line) if not m else None
            if m or sm:
                a = int(m.group(1) if m else sm.group(2))
                s = (m.group(2) if m else sm.group(1)).lower()
                if age is None and 18 <= a <= 120 and re.search(r"\bage\b|\by(?:ears?|rs?)?\b|\bsex\b|\bgender\b", line, re.I):
                    age = ExtractedValue("age", "Age", float(a), "years", line[:160])
                if sex is None and re.search(r"\bsex\b|\bgender\b|\bage\b", line, re.I):
                    sex = "male" if s.startswith("m") else "female"
            if sex is None:
                m = _SEX_RE.search(line)
                if m:
                    sex = "male" if m.group(1).lower().startswith("m") else "female"
            if age is None:
                m = _AGE_RE.search(line)
                if m and 18 <= int(m.group(1)) <= 120:
                    age = ExtractedValue("age", "Age", float(m.group(1)), "years", line[:160])

        if "systolicBp" not in found:
            m = _BP_RE.search(line)
            if m:
                s, d = int(m.group(1)), int(m.group(2))
                if 60 <= s <= 260 and 30 <= d <= 160 and s > d:
                    found["systolicBp"] = ExtractedValue("systolicBp", "Systolic BP", float(s), "mmHg", line[:160])
                    found["diastolicBp"] = ExtractedValue("diastolicBp", "Diastolic BP", float(d), "mmHg", line[:160])
            else:
                m = _SYS_RE.search(line)
                if m and 60 <= int(m.group(1)) <= 260:
                    found["systolicBp"] = ExtractedValue("systolicBp", "Systolic BP", float(m.group(1)), "mmHg", line[:160])
        if "diastolicBp" not in found:
            m = _DIA_RE.search(line)
            if m and 30 <= int(m.group(1)) <= 160:
                found["diastolicBp"] = ExtractedValue("diastolicBp", "Diastolic BP", float(m.group(1)), "mmHg", line[:160])

        if "heightCm" not in found:
            h = _parse_height(line)
            if h:
                found["heightCm"] = h

        for an in ANALYTES:
            if an.key in found:
                continue
            v = _parse_analyte(an, line, nxt)
            if v:
                found[an.key] = v

    if age:
        found["age"] = age
    if "systolicBp" in found and "diastolicBp" in found:
        if found["systolicBp"].value <= found["diastolicBp"].value:
            out.warnings.append("Blood pressure values looked inconsistent and were skipped.")
            found.pop("systolicBp")
            found.pop("diastolicBp")

    order = ["age", "heightCm", "weightKg", "waistCm", "systolicBp", "diastolicBp", "restingHr",
             "fastingGlucose", "hba1c", "hdl", "ldl", "triglycerides", "alt", "ast", "ggt", "creatinine"]
    for key in order:
        if key in found:
            out.details.append(found[key])
            out.values[key] = found[key].value
    if sex:
        out.values["sex"] = sex
    return out


def extract_from_report(data: bytes, filename: Optional[str] = None) -> Dict[str, object]:
    """Full pipeline: file bytes -> form values with provenance."""
    lines, source = extract_report_lines(data, filename)
    parsed = parse_report_lines(lines)
    warnings = list(parsed.warnings)
    if not any(l.strip() for l in lines):
        warnings.append("No readable text was found. Try a clearer photo or the original PDF.")
    elif not parsed.values:
        warnings.append("No metabolic values were recognised in this report.")
    converted = [d.label for d in parsed.details if d.original_unit and d.original_unit != d.unit]
    if converted:
        warnings.append("Converted to the form's units: " + ", ".join(converted) + ".")
    return {
        "values": parsed.values,
        "fields": [d.to_dict() for d in parsed.details],
        "textSource": source,
        "linesRead": len([l for l in lines if l.strip()]),
        "warnings": warnings,
        "disclaimer": "Values were read automatically from the report. Check each one against the "
                      "report before running the screening.",
    }
