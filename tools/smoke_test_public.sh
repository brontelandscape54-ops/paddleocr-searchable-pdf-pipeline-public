#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INPUT_PATH="${1:-}"
JOB_NAME="${2:-public_smoke_$(date +%Y%m%d_%H%M%S)}"
DPI="${3:-180}"

fail() {
  echo "[ERROR] $*" >&2
  exit 1
}

check_file() {
  [ -f "$ROOT/$1" ] || fail "required file missing: $1"
}

echo "=== public tree smoke test ==="
echo "ROOT=$ROOT"

required_files=(
  "README.md"
  "README_en.md"
  "LICENSE"
  "THIRD_PARTY_LICENSES.md"
  "requirements-paddle.txt"
  "requirements-helper.txt"
  "paddleocr_cli.py"
  "tools/finalize_paddle_outputs.py"
  "tools/capture_paddle_preservation.py"
  "paddle_batch_ocr.py"
  "paddle_json_to_searchable_pdf.py"
  "docs/DEVELOPMENT_BACKGROUND.md"
  "docs/DEVELOPMENT_BACKGROUND_en.md"
  "docs/OCR_SELECTION_HISTORY_SUPPLEMENT.md"
  "docs/OCR_SELECTION_HISTORY_SUPPLEMENT_en.md"
  "docs/PIPELINE_HARDENING_HISTORY.md"
  "docs/PIPELINE_HARDENING_HISTORY_en.md"
  "code/aggregate_paddle_outputs.py"
  "code/compress_pdf_150dpi.py"
  "code/merge_pdfs.py"
  "code/prepare_input_pages.py"
  "code/verify_searchable_pdf.py"
  "tools/normalize_pdf_for_ocr.py"
  "tools/rebuild_paddle_venv.sh"
  "tools/report_font_fallbacks.py"
  "tools/setup.sh"
  "tools/setup_fonts.sh"
  "tools/setup_python_envs.py"
  "tools/setup_fonts.py"
  "tools/smoke_test_public.sh"
  "tools/validate_jigmo_supplementary.py"
  "tests/test_empty_ocr_page.py"
  "tests/test_reportlab_cmap_chunking.py"
  "tests/test_python_cli.py"
  "tests/test_cli_full_synthetic.py"
  "tests/test_paddle_output_bundle.py"
  "tests/test_ghostscript_discovery.py"
  "tests/test_setup_python_envs.py"
  "tests/test_setup_fonts.py"
)

for rel in "${required_files[@]}"; do
  check_file "$rel"
done

echo "[OK] required files present"

python3 - "$ROOT" <<'PY'
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
problems = []

skip_exact = {
    '.git',
    'jobs',
    '__pycache__',
    '.pytest_cache',
    '.paddlex',
    'models',
    'model_cache',
    'fonts',
}

def should_skip(path: Path) -> bool:
    for part in path.relative_to(root).parts:
        if part in skip_exact or part.startswith('.venv'):
            return True
    return False

home_pattern = re.compile(r'/(?:Users|home)/[^/\s"\']+/')
for path in root.rglob('*'):
    if not path.is_file() or should_skip(path):
        continue
    try:
        text = path.read_text(encoding='utf-8')
    except UnicodeDecodeError:
        continue
    for match in home_pattern.finditer(text):
        problems.append(f"{path.relative_to(root)}: absolute user-home path: {match.group(0)}")

renderer = (root / 'paddle_json_to_searchable_pdf.py').read_text(encoding='utf-8')
if 'project_root.parent' in renderer:
    problems.append('paddle_json_to_searchable_pdf.py: parent-repository font lookup remains')
if 'HanaMinA.ttf' in renderer or 'HanaMinB.ttf' in renderer:
    problems.append('paddle_json_to_searchable_pdf.py: legacy Hanazono default remains')

cli = (root / 'paddleocr_cli.py').read_text(encoding='utf-8')
# Build each forbidden token from fragments, so the exporter-wide privacy
# scan does not flag the smoke test's own source code.
for private_reference in (
    'PRIVATE_' 'PROJECTS0316_HELPER',
    'HELPER_' 'RUNTIME_VERSION',
    'runtimes/' 'helper-python',
):
    if private_reference in cli:
        problems.append('paddleocr_cli.py: private helper reference remains: ' + private_reference)

if problems:
    for problem in problems:
        print(f"[ERROR] {problem}", file=sys.stderr)
    raise SystemExit(1)
PY

echo "[OK] no hard-coded user-home, parent-repository, or legacy Hanazono default detected"

if ! command -v python3 >/dev/null 2>&1; then
  fail "python3 not found"
fi

python3 -m py_compile \
  "$ROOT/paddle_batch_ocr.py" \
  "$ROOT/paddleocr_cli.py" \
  "$ROOT/tools/finalize_paddle_outputs.py" \
  "$ROOT/tools/capture_paddle_preservation.py" \
  "$ROOT/paddle_json_to_searchable_pdf.py" \
  "$ROOT/code/aggregate_paddle_outputs.py" \
  "$ROOT/code/compress_pdf_150dpi.py" \
  "$ROOT/code/merge_pdfs.py" \
  "$ROOT/code/prepare_input_pages.py" \
  "$ROOT/code/verify_searchable_pdf.py" \
  "$ROOT/tools/normalize_pdf_for_ocr.py" \
  "$ROOT/tools/report_font_fallbacks.py" \
  "$ROOT/tools/setup_python_envs.py" \
  "$ROOT/tools/setup_fonts.py" \
  "$ROOT/tools/validate_jigmo_supplementary.py"

echo "[OK] Python syntax compilation"

if [ -x "$ROOT/.venv_paddle/bin/python" ]; then
  if "$ROOT/.venv_paddle/bin/python" -c 'import paddleocr, paddlex, onnxruntime' >/dev/null 2>&1; then
    echo "[OK] PaddleOCR environment imports"
  else
    echo "[WARN] .venv_paddle exists but required OCR imports failed"
  fi
else
  echo "[WARN] .venv_paddle not present; run: python3 tools/setup_python_envs.py --install-envs"
fi

HELPER=""
for candidate in \
  "$ROOT/.venv/bin/python" \
  "$(command -v python3)"
do
  [ -x "$candidate" ] || continue
  if "$candidate" -c 'import pymupdf, PIL, reportlab, pypdf, fontTools' >/dev/null 2>&1; then
    HELPER="$candidate"
    break
  fi
done

if [ -n "$HELPER" ]; then
  echo "[OK] helper imports: $HELPER"
else
  echo "[WARN] helper imports unavailable; run: python3 tools/setup_python_envs.py --install-envs"
fi

FONT_READY=0
if [ -n "$HELPER" ]; then
  if "$HELPER" - "$ROOT" <<'PY'
from pathlib import Path
import sys

root = Path(sys.argv[1])
sys.path.insert(0, str(root))
from paddle_json_to_searchable_pdf import resolve_font_paths

try:
    fonts = resolve_font_paths(None)
except Exception as exc:
    print(f"[WARN] font discovery failed: {exc}")
    raise SystemExit(2)

print("[OK] discovered fonts:")
for font in fonts:
    print(f"  {font}")
PY
  then
    FONT_READY=1
  else
    status="$?"
    if [ "$status" -eq 2 ]; then
      echo "[WARN] no usable Japanese TTF found automatically; run: python3 tools/setup_fonts.py --install-fonts"
    else
      fail "font discovery check failed unexpectedly"
    fi
  fi
fi

if [ -z "$INPUT_PATH" ]; then
  cat <<'EOF'
[INFO] static smoke test completed.
[INFO] Python CLI end-to-end OCR smoke test:
  bash tools/smoke_test_public.sh "/path/to/input.pdf" [job_name] [dpi]
EOF
  exit 0
fi

[ -e "$INPUT_PATH" ] || fail "input does not exist: $INPUT_PATH"
[ -n "$HELPER" ] || fail "helper environment is required for Python CLI smoke test; run: python3 tools/setup_python_envs.py --install-envs"
[ "$FONT_READY" -eq 1 ] || fail "Japanese TTF fonts are required before end-to-end OCR; run: python3 tools/setup_fonts.py --install-fonts"

if [ ! -x "$ROOT/.venv_paddle/bin/python" ]; then
  fail ".venv_paddle is required for Python CLI smoke test; run: python3 tools/setup_python_envs.py --install-envs"
fi
if ! "$ROOT/.venv_paddle/bin/python" -c 'import paddleocr, paddlex, onnxruntime' >/dev/null 2>&1; then
  fail "PaddleOCR environment imports failed"
fi

echo "=== end-to-end pipeline smoke test ==="
"$HELPER" "$ROOT/paddleocr_cli.py" "$INPUT_PATH" "$JOB_NAME" "$DPI"

JOB_DIR="$ROOT/jobs/$JOB_NAME"
[ -d "$JOB_DIR" ] || fail "job directory not created: $JOB_DIR"

"$HELPER" - "$JOB_DIR" <<'PYVERIFY'
from pathlib import Path
import shutil
import sys
import zipfile

from pypdf import PdfReader

job = Path(sys.argv[1])

archives = list(job.glob("*_paddle_ocr_bundle.zip"))
normal_pdfs = list(
    (job / "searchable_pdf").glob("*_paddleocr_searchable.pdf")
)

assert len(archives) == 1, f"Expected one OCR bundle: {archives}"
assert len(normal_pdfs) == 1, f"Expected one searchable PDF: {normal_pdfs}"

archive = archives[0]
normal_pdf = normal_pdfs[0]

assert archive.is_file()
assert normal_pdf.is_file()

with zipfile.ZipFile(archive) as bundle:
    assert bundle.testzip() is None, "ZIP integrity check failed"
    members = set(bundle.namelist())

    assert any(
        item.startswith("paddle_ocr/json/page_")
        and item.endswith("_paddle_small.json")
        for item in members
    ), "Page OCR JSON missing from ZIP"

    assert "logs/timing_summary.log" in members
    for name in ("00_input_identity.json", "00_prepared_input_identity.json", "00_ocr_runtime_provenance.json"):
        assert "logs/" + name in members, name
    assert "logs/finalization_status.log" not in members
    assert not any(item.endswith(".pdf") for item in members)

pdf = PdfReader(str(normal_pdf))
assert len(pdf.pages) >= 1

assert any(
    (page.extract_text() or "").strip()
    for page in pdf.pages
), "Searchable PDF has no extractable text"

status_log = job / "logs" / "finalization_status.log"
assert status_log.is_file()

status_lines = set(
    status_log.read_text(encoding="utf-8").splitlines()
)

assert "status=success" in status_lines
assert "archive_published=1" in status_lines

for relative in (
    "preprocessed",
    "pages",
    "output",
    "paddle_ocr/json",
    "paddle_ocr/txt",
    "searchable_pdf/pages_pdf",
):
    directory = job / relative

    assert not directory.exists() and not directory.is_symlink(), (
        f"Intermediate directory remains: {directory}"
    )

compressed_pdfs = list(
    (job / "searchable_pdf").glob(
        "*_paddleocr_searchable_small_150dpi.pdf"
    )
)

ghostscript_available = any(
    shutil.which(name) is not None
    for name in ("gs", "gswin64c.exe", "gswin32c.exe")
)

expected_status = (
    f"compressed_pdf_requested={int(ghostscript_available)}"
)

assert expected_status in status_lines, (
    f"Compression request status mismatch: {expected_status}"
)

if ghostscript_available:
    assert len(compressed_pdfs) == 1, (
        f"Expected compressed PDF: {compressed_pdfs}"
    )

    compressed = PdfReader(str(compressed_pdfs[0]))

    assert len(compressed.pages) == len(pdf.pages)

    for index, (normal_page, compressed_page) in enumerate(
        zip(pdf.pages, compressed.pages), start=1
    ):
        normal_text = "".join(
            (normal_page.extract_text() or "").split()
        )
        compressed_text = "".join(
            (compressed_page.extract_text() or "").split()
        )

        assert normal_text == compressed_text, (
            f"Compressed PDF text mismatch on page {index}"
        )

    print("[OK] default 150-dpi PDF and page text verified")
else:
    assert not compressed_pdfs, (
        f"Unexpected compressed PDF: {compressed_pdfs}"
    )
    print("[OK] normal-only output without Ghostscript")

print(f"[OK] verified OCR ZIP: {archive}")
print(f"[OK] verified searchable PDF: {normal_pdf}")
print("[OK] finalization status and intermediate cleanup")
PYVERIFY

echo "[DONE] public smoke test passed"
