# PaddleOCR Searchable PDF Pipeline

English | [日本語](README.md)

A practical tool for turning PDFs, single images, or image folders into searchable PDFs and OCR text and JSON files with PaddleOCR. A single command handles page preparation, recognition, PDF generation, optional compression, and output verification and packaging.

The project began with OCR work on documents containing tables and lists of printed horizontal Japanese text. It uses PaddleOCR recognition and text-region coordinates to make text inside tables searchable as well as ordinary body text.

> This is an unofficial independent project using PaddleOCR. It is not affiliated with or endorsed by PaddlePaddle.

## Features

- **OCR for documents containing tables and lists** — uses PaddleOCR, which performed well on the table material examined during development.
- **Automatic searchable PDFs** — invisible Unicode text is placed over page images, retaining the visual appearance of tables, rules, and illustrations.
- **Multi-page processing** — automates page preparation, OCR, PDF merging and validation, with an optional 150-dpi PDF when explicitly requested (Ghostscript required).
- **Saved OCR results** — packages per-page and merged text, JSON containing recognized strings, text-region coordinates and confidence scores, and run records in a ZIP archive.
- **Japanese font coverage** — M PLUS 1p and Jigmo/Jigmo2/Jigmo3 help embed recognized old forms, variant characters, and CJK extension characters into the PDF text layer. This does not improve the recognition model itself.
- **Validation and long-term preservation** — records input identities, runtime information and observations of model-cache candidates, and verifies extractable PDF text and ZIP integrity.

## Why PaddleOCR was selected

NDL Classical OCR Lite and Yomitoku were useful for ordinary body text, but some bibliographic lists and other printed horizontal Japanese tables were difficult to process satisfactorily. Marker, NDL Classical OCR Lite, Yomitoku and PaddleOCR were therefore compared on the same material.

In June 2026, a comparison using 231 Marker TableCells as a common frame yielded the following results.

| OCR | Mean string similarity to Marker | Exact matches among cells with text in both outputs |
| --- | ---: | ---: |
| PaddleOCR small | 96.1% | 86.8% (158/182) |
| Yomitoku-full | 87.9% | 66.8% (125/187) |
| Yomitoku-lite | 87.1% | 64.7% (121/187) |
| NDL Classical OCR Lite | 77.6% | 62.0% (114/184) |

Marker is not ground truth, and assignment of text regions to cells can affect these results. These figures are a relative comparison on specific material and settings at the time, not general OCR accuracy or a guarantee of current performance. They nevertheless provided evidence that PaddleOCR recognition and coordinates were promising for the target table documents.

Marker also gave good recognition results, but its processing cost on the development machine was high, with MPS out-of-memory failures during multi-page processing. A hybrid using Marker for table structure and PaddleOCR for recognition was explored. For searchable PDFs, directly using PaddleOCR text and coordinates proved sufficient, so the production pipeline was simplified.

See [Development Background and Design Rationale](docs/DEVELOPMENT_BACKGROUND_en.md) and [OCR Selection History Supplement](docs/OCR_SELECTION_HISTORY_SUPPLEMENT_en.md) for the comparison history and evaluation limits.

### Follow-up comparisons on practical documents (November–December 2026)

After the initial selection, we compared standard NDLOCR-Lite (distinct from its classical-book counterpart) with PaddleOCR on financial tables in printed Japanese documents. In particular, both engines were evaluated on the same six 180-dpi upright images of previously sideways budget tables.

| Selected nonblank amount positions and input condition | NDLOCR-Lite | PaddleOCR |
| --- | ---: | ---: |
| **Budget tables, 537 positions, upright (identical scoring rules)** | 62.0% (333/537) | 98.7% (530/537) |
| Same budget tables, original layout (identical scoring rules) | 65.4% (351/537) | 81.6% (438/537) |
| Financial statement tables, 215 positions, original layout (different scoring rules) | 70.2% (151/215) | 94.9% (204/215) |

For the budget tables, NDLOCR-Lite directly processed upright PNGs with the same SHA-256 hashes as the prepared PNGs previously passed to PaddleOCR. The identical scoring rule requires a single recognized item whose bounding-box center is inside the same cell rectangle; commas and surrounding whitespace are removed, without other recovery adjustments. All four conditions matched all 165 blank positions. Under the earlier review-assisted rule that permits limited separation of amounts from merged notes, upright PaddleOCR matched 537/537 amounts.

The financial statement evaluation retained thousands separators and allowed limited separation of merged items; the two samples should not be pooled. These are matches against AI-reviewed image transcriptions, not independently human-validated reference data. They involve detection, recognition and spatial assignment at purposefully selected positions, not general character accuracy or logical table reconstruction. A separate comparison also found a missing amount after rotation.

### Choosing an OCR tool for the material

On ordinary body text in November (101 selected lines, 1,959 reference characters), character error rates were 0.102% for NDLOCR-Lite and 4.543% for PaddleOCR. For documents dominated by ordinary Japanese body text, especially vertical writing and multiple columns, we recommend considering another OCR tool, such as NDLOCR-Lite, whose recognition, reading order and text-layer placement suit the material.

This pipeline lays out recognized strings horizontally within bounding rectangles and processes them by top and then left coordinates. It does not provide dedicated vertical-text placement or precise reconstruction of multi-column reading order. Correct recognition does not guarantee the expected search positions or copy order in a searchable PDF.

### Splitting and rotating before OCR, then restoring the layout

Consider rotating sideways tables upright before OCR. For documents mixing body text and tables, the separately published [PDF Workbench](https://github.com/brontelandscape54-ops/pdf-workbench-public) GUI can split PDF pages into regions and specify OCR rotation for each region. One possible workflow is to use a suitable OCR tool for body text and this pipeline for upright tables.

PDF Workbench restores externally OCR-processed searchable PDF pages to their original layout and orientation. When combining different engines, users must arrange the result pages in the split-document order, preserving page count, order and normalized positional relationships. It does not semantically classify body text versus tables or automatically select OCR engines. This pipeline itself does not automatically rotate or split tables. The complete mixed-engine workflow was not tested in this evaluation.

## Searchable PDFs for documents containing tables

Recognition of text inside tables is provided by PaddleOCR. This tool uses recognized strings and text-region coordinates to add an invisible text layer to page images. It preserves the visual appearance of rules, tables and illustrations without reconstructing rows or columns, while making recognized text searchable and copyable.

This is not logical table extraction into Excel or CSV. The Markdown output collects recognized text by page; it does not reconstruct table or heading structure automatically. The tool does not provide specialized recognition models or layout analysis for classical books or cursive historical handwriting.

## Pipeline

```text
PDF / image / image folder
→ OCR-safe preprocessing for oversized PDF pages
→ page images
→ PaddleOCR
→ per-page JSON / TXT
→ merged TXT / Markdown / JSON / JSONL
→ character-by-character Japanese font fallback
→ searchable PDF pages
→ merged searchable PDF
→ searchable-text verification
→ optional 150-dpi compressed PDF only when explicitly requested (Ghostscript required)
→ verified OCR bundle publication and intermediate cleanup
```

The searchable-PDF renderer embeds real TrueType fonts and checks each font's cmap before selecting a font for each character.

## Tested environments

The **Python CLI is the sole supported OCR execution entry point**. The legacy Bash OCR entry points are no longer included in the current distribution.

- **macOS (Apple Silicon):** A disposable public export built fresh Python environments, downloaded fonts, and processed a synthetic one-page image into a searchable PDF, including a Ghostscript-compressed version with preserved extractable text, on Python 3.10.4.
- **Physical Boot Camp Windows x64:** Python 3.13.15 AMD64 built fresh Python environments and Japanese fonts in a formal fresh public checkout, where preflight was verified on a real PDF with a Japanese path. In a separate disposable public test checkout, a real ten-page Japanese document completed end-to-end OCR, searchable-PDF generation, verified ZIP finalization, and default intermediate cleanup. A cold model-cache test downloaded the OCR models automatically, `--keep-intermediates` was verified, and Ghostscript 10.08.0 performed actual 150dpi compression with 616/616 extracted characters retained on the one-page compression test.
- **Preservation features introduced in November 2026:** Real OCR was tested on both Apple Silicon and Intel Macs. On December 7, 2026, the public candidate passed all 71 regression tests and a real OCR run on a synthetic one-page Japanese image PDF using existing runtimes. The normal and 150-dpi PDFs retained identical extracted text after whitespace removal (88 characters), and all three preservation records matched their copies inside the ZIP.
- **Scope note:** The latest preservation features have not been revalidated on physical Windows hardware or through a completely fresh installation. The OCR runs above are functional tests, not quantitative OCR-accuracy evaluations.
- **Not yet verified:** Linux end-to-end, Windows ARM64, and Windows x64 emulation on ARM. These specific tests do not establish compatibility across all Python and OS combinations.

This project uses Python 3.10–3.13, PaddleOCR / PaddleX / ONNX Runtime from `requirements-paddle.txt`, and PDF/image helpers from `requirements-helper.txt`. Ghostscript is optional and used only for the compressed PDF variant.

## Setup and run (primary Python CLI)

Clone the repository, then explicitly select an installed, supported Python interpreter. **Environment installation and font installation are separate commands.** The Python setup preserves working environments and user-supplied fonts by default and refuses to replace an existing unusable virtual environment automatically. The first OCR run may download model files.

### macOS

```bash
cd "/path/to/paddleocr-searchable-pdf-pipeline"
python3 tools/setup_python_envs.py --check
python3 tools/setup_python_envs.py --install-envs
python3 tools/setup_fonts.py --install-fonts
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" --check
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" my_new_job 180
```

Confirm that `python3` is Python 3.10–3.13. `--check` validates the input and prerequisites without creating a job. The job name and rendering DPI (`180` in this example) are optional.

### Windows x64 (PowerShell)

Install x64 Python 3.10–3.13 first. These commands use the Python 3.13 launcher; change `py -V:3.13` if you use another supported version.

```powershell
Set-Location "C:\path\to\paddleocr-searchable-pdf-pipeline"
py -V:3.13 tools/setup_python_envs.py --check
py -V:3.13 tools/setup_python_envs.py --install-envs
py -V:3.13 tools/setup_fonts.py --install-fonts
& ".\.venv\Scripts\python.exe" ".\paddleocr_cli.py" "C:\path\to\input.pdf" --check
& ".\.venv\Scripts\python.exe" ".\paddleocr_cli.py" "C:\path\to\input.pdf" "my_new_job" 180
```

The tested Windows x64 host needed Microsoft Visual C++ Redistributable x64 for ONNX Runtime DLL loading. The Python CLI configures UTF-8 for its child-process logs; manual PowerShell encoding environment overrides are unnecessary.

**Input** can be a PDF, a single image, or a directory of page images. The Python CLI requires a new job name for every run and refuses to resume any existing job.

### Subsequent runs (after first-time setup)

You normally do **not** need to reinstall the Python environments or Japanese fonts for each OCR job. To process a new input, just run the CLI:

macOS (Terminal):

```bash
cd "/path/to/paddleocr-searchable-pdf-pipeline"
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf"
```

Paste the input path using Finder’s Copy as Pathname command, or drag the input from Finder into Terminal. Existing development environments without a repository-local `.venv` can use `.venv_paddle/bin/python` to launch the CLI if it has the required dependencies; the CLI independently selects its OCR and PDF-processing interpreters.

Windows x64 (PowerShell):

```powershell
Set-Location "C:\path\to\paddleocr-searchable-pdf-pipeline"
.\.venv\Scripts\python.exe .\paddleocr_cli.py "C:\path\to\input.pdf"
```

Copy the input path from File Explorer with “Copy as path” and paste it into PowerShell. Dragging the file into the terminal may also insert its path, depending on the terminal environment. The executable paths above have no spaces, so PowerShell’s call operator `&` and executable-path quotes are unnecessary. For an executable path containing spaces, use the `& "C:\path with spaces\python.exe" ...` form.

Omitting the job name creates a new timestamped job. Use a new job name whenever rerunning OCR, including after an interruption and for unchanged input. See the setup examples above for explicit job name and DPI arguments.

## Japanese font fallback

Font fallback is a core part of the searchable-PDF renderer, not only a visual preference.

The recommended order is:

```text
MPLUS1p-Medium.ttf
→ Jigmo.ttf
→ Jigmo2.ttf
→ Jigmo3.ttf
```

For every OCR character, the renderer reads each registered TTF's cmap and selects the first font that contains that Unicode code point.

- **M PLUS 1p** handles ordinary Japanese text as the primary font.
- **Jigmo** covers CJK Unified Ideographs in the BMP / Extension A range needed when M PLUS lacks a code point.
- **Jigmo2** and **Jigmo3** extend fallback coverage into supplementary-plane CJK blocks through Unicode 17.0 / Extension J.
- If a character is not present in any registered font, the renderer records it as unsupported and prints a warning.

The renderer also tries a one-character NFKC-normalized form when the original code point is unavailable. This should not be treated as a substitute for suitable historical-character fonts.

The Jigmo migration was validated against an existing 10-page historical-document OCR result: the old Hanazono configuration and the new Jigmo configuration produced identical coverage totals (`7870` M PLUS occurrences plus `14` fallback occurrences, `9` unique fallback characters, `0` unsupported). A real supplementary-plane character (`U+20000`) was also rendered with Jigmo2, extracted exactly with pypdf, and parsed by Ghostscript without a CMap warning.

### Supplying fonts

Font binaries are intentionally **not bundled in Git history**.

The easiest route is:

```bash
python3 tools/setup_fonts.py --install-fonts
```

This populates the ignored local directory:

```text
fonts/
├── MPLUS1p-Medium.ttf
├── Jigmo.ttf
├── Jigmo2.ttf
├── Jigmo3.ttf
└── licenses/
```

The setup helper uses pinned sources and integrity checks. See `THIRD_PARTY_LICENSES.md` for provenance and licensing notes.

You can instead place your own compatible TTF files under `fonts/`, use system fonts, or set `PADDLE_PDF_FONTS` explicitly:

```bash
export PADDLE_PDF_FONTS="$PWD/fonts/MPLUS1p-Medium.ttf:$PWD/fonts/Jigmo.ttf:$PWD/fonts/Jigmo2.ttf:$PWD/fonts/Jigmo3.ttf"
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf"
```

The renderer also searches common system font locations on macOS and Linux, including:

```text
~/Library/Fonts
/Library/Fonts
/System/Library/Fonts/Supplemental
~/.local/share/fonts
~/.fonts
/usr/local/share/fonts
/usr/share/fonts
```

When invoking `paddle_json_to_searchable_pdf.py` or `tools/report_font_fallbacks.py` directly, `--font-path` may be repeated in priority order. If at least one `--font-path` is supplied, only those explicitly supplied font files are used; automatic local/system fallback discovery is not appended. `PADDLE_PDF_FONTS` behaves the same way as an explicit priority list.

If no usable Japanese TTF is found, searchable-PDF generation stops with an error rather than silently creating a text layer with an unknown substitute font.

### Checking which font was used

PDF generation prints each registered font and its used-character count. Unsupported characters are also reported.

Per-page compact OCR JSON is stored in the ZIP by default. To audit font assignments with the following command, use a JSON directory retained with `--keep-intermediates`:

```bash
.venv/bin/python tools/report_font_fallbacks.py \
  jobs/<job_name>/paddle_ocr/json
```

To validate the supplementary-plane path against the locally installed Jigmo fonts:

```bash
.venv/bin/python tools/validate_jigmo_supplementary.py
```

## Usage

The primary entry point is `paddleocr_cli.py`. On macOS:

```bash
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf"
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" my_new_job 180
```

On Windows, use `& ".\.venv\Scripts\python.exe" ".\paddleocr_cli.py" "C:\path\to\input.pdf" "my_new_job" 180`. Run the `--check` form first to validate the input and setup without writing a job.

Input can be a PDF, a single image, or a directory of page images. Use a new job name when the input or processing settings change; the standard completed job stores OCR results in the ZIP and removes known intermediates.

## Output

A successful standard Python CLI run leaves:

```text
jobs/<job_name>/
├── <name>_paddle_ocr_bundle.zip
├── searchable_pdf/
│   ├── <name>_paddleocr_searchable.pdf
│   └── <name>_paddleocr_searchable_small_150dpi.pdf  # only with --generate-150dpi-pdf
└── logs/
    ├── finalization_status.log
    └── (stage logs, timing_summary.log, and related records)
```

The ZIP contains combined TXT, Markdown, JSON and JSONL outputs,
per-page compact OCR JSON and TXT, the OCR batch summary,
run settings and stage logs.
Searchable PDFs remain outside the ZIP.

By default, only the normal searchable PDF is generated, even when Ghostscript is installed.
Ghostscript is not needed or checked for ordinary runs.

Use `--generate-150dpi-pdf` only when the additional compressed PDF is wanted.
If Ghostscript is missing, the command fails before creating a job.

`--no-generate-150dpi-pdf` explicitly selects the default behavior and is retained for compatibility.
If Ghostscript is detected but compression itself fails,
the job fails and intermediates are preserved.

```bash
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" required_job 180 --generate-150dpi-pdf
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" normal_only_job 180 --no-generate-150dpi-pdf
```

After publishing and verifying the ZIP, the default run removes
recognized intermediates, its generated normalized working PDF,
and empty intermediate directories.

To retain intermediates for inspection,
explicitly pass `--keep-intermediates`.

```bash
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" inspection_job 180 --keep-intermediates
```

`jobs/` is excluded from Git.
Do not indiscriminately delete existing jobs:
failed runs and jobs from earlier versions may contain useful diagnostic data.

### Input identity and long-term preservation

The Python CLI requires a fresh job directory for every run, even after an interrupted run and even for identical input. Successful jobs retain these records in their ZIP and logs:

- `00_input_identity.json`: original input and settings (existing version 1 format).
- `00_prepared_input_identity.json`: prepared input, natural-order image-to-page mapping, OCR PNG hashes/dimensions/sizes, helper environment and pipeline identity.
- `00_ocr_runtime_provenance.json`: OCR interpreter and package versions, before/after hashes of known model-cache candidates.

Cache observations do not prove which individual files the engine opened. Consult the OCR initialization log as well. Hashes record stage-boundary observations and cannot restore deleted images or model bytes. Ambiguous equal natural-sort keys are rejected.

Identity and preservation records can include local input and runtime paths. Review their contents before sharing OCR artifacts or logs with others.

Keep a completed job as a whole directory in any chosen location. Preserve its actual input and any necessary split manifest separately. Existing jobs are not retroactively modified. Direct low-level batch-script reprocessing is outside this CLI policy.

## Re-running OCR

Existing jobs, whether completed or interrupted, are never resumed or overwritten by the CLI.
Use a new job name even when rerunning the same input and settings.

```bash
.venv/bin/python paddleocr_cli.py "/path/to/input.pdf" another_job_name 180
```

Use a distinct job name whenever the input or processing settings change.
Inspect logs and finalization status before handling an incomplete job;
do not silently delete or overwrite its existing outputs.

## Large PDF pages

PDF pages estimated to exceed 25 million pixels at the selected DPI are normalized to roughly 3400 px on the long edge before OCR. Normal-sized pages are left unchanged.

On macOS, disable normalization with:

```bash
PADDLE_NORMALIZE_PDF=0 .venv/bin/python paddleocr_cli.py "/path/to/input.pdf"
```

Or adjust its thresholds:

```bash
PADDLE_MAX_PIXELS=30000000 PADDLE_TARGET_LONG_EDGE_PX=3800 \
  .venv/bin/python paddleocr_cli.py "/path/to/input.pdf" my_new_job 180
```

On Windows PowerShell set the corresponding environment variables, e.g. `$env:PADDLE_NORMALIZE_PDF = "0"`. Use a new job name when changing processing settings.

## Validation and smoke tests

After merging page PDFs, the pipeline verifies page count and extractable text, then builds and verifies an OCR output ZIP. The optional 150-dpi compressed PDF is generated only when explicitly requested; its page count and extracted text are checked. Ghostscript is not required for the normal searchable PDF.

After Python setup, run the exported regression tests on macOS with:

```bash
.venv/bin/python -m unittest discover -s tests -p 'test_*.py' -v
```

`bash tools/smoke_test_public.sh` performs static public-tree checks. When given an input file, its end-to-end mode invokes the Python CLI and checks the ZIP, searchable PDF, finalization status, and intermediate cleanup. The shell script itself is not the Windows execution entry point.

## Third-party software

This repository does not commit PaddleOCR, PaddleX, Japanese font binaries, PyMuPDF/MuPDF, or Ghostscript source trees. They remain third-party components under their respective licenses. See `THIRD_PARTY_LICENSES.md`.
