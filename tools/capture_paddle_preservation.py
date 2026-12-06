#!/usr/bin/env python3
"""Small preservation records for fresh PaddleOCR CLI jobs.

Cache observations are not proof of the model files opened by ONNX Runtime.
No model downloads, OCR initialization, or cache modifications here.
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.metadata as md
import json
import os
from pathlib import Path
import platform
import re
import struct
import subprocess
import sys

IMAGE_EXTENSIONS = {".png", ".jpg", ".jpeg", ".tif", ".tiff", ".webp", ".bmp"}
PREPARED = "00_prepared_input_identity.json"
RUNTIME = "00_ocr_runtime_provenance.json"
MODEL_NAMES = ("PP-OCRv6_small_det_onnx", "PP-OCRv6_small_rec_onnx")


def fingerprint(path: Path) -> dict:
    before = path.stat()
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    after = path.stat()
    if (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns) != (
        after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns
    ):
        raise ValueError(f"File changed during hash: {path}")
    return {"size": after.st_size, "sha256": h.hexdigest()}


def natural_key(path: Path) -> list:
    # Matches code/prepare_input_pages.py, not the v1 input inventory order.
    return [int(x) if x.isdigit() else x.lower() for x in re.split(r"(\d+)", path.name)]


def prepared_identity(path: Path) -> tuple[dict, int]:
    if path.is_dir():
        files = sorted(
            (p for p in path.iterdir() if p.is_file() and p.suffix.lower() in IMAGE_EXTENSIONS),
            key=natural_key,
        )
        # The upstream sort uses a stable key. Equal keys would depend on
        # directory enumeration order, so do not claim an unambiguous mapping.
        if not files or any(natural_key(a) == natural_key(b) for a,b in zip(files, files[1:])):
            raise ValueError("Empty or ambiguous natural-order image inventory")
        return {"kind":"image_directory","files_in_page_order":[
            {"page":i,"name":p.name,**fingerprint(p)} for i,p in enumerate(files,1)
        ]}, len(files)
    if path.suffix.lower() == ".pdf":
        import fitz
        before = fingerprint(path)
        with fitz.open(str(path)) as doc:
            count = len(doc)
        if before != fingerprint(path) or not count:
            raise ValueError("PDF changed or empty")
        return {"kind":"pdf","filename":path.name,**before}, count
    return {"kind":"image","filename":path.name,**fingerprint(path)}, 1


def rasters(pages: Path, count: int) -> list:
    files = list(pages.glob("*.png"))
    expected = [f"page_{i:04d}.png" for i in range(1,count+1)]
    if set(p.name for p in files) != set(expected):
        raise ValueError("Prepared PNG inventory mismatch")
    rows = []
    for i, name in enumerate(expected, 1):
        p = pages / name
        if p.is_symlink() or not p.is_file():
            raise ValueError("Unsafe PNG")
        info = fingerprint(p)
        with p.open("rb") as f:
            header = f.read(24)
        if len(header)!=24 or header[:8]!=b"\x89PNG\r\n\x1a\n" or header[12:16]!=b"IHDR":
            raise ValueError("Invalid PNG header")
        width,height=struct.unpack(">II",header[16:24])
        if not width or not height:
            raise ValueError("Invalid PNG dimensions")
        rows.append({"page":i,"filename":name,"dimensions":[width,height],**info})
    return rows


def package_versions(names: tuple) -> dict:
    result = {}
    for name in names:
        try:
            result[name] = md.version(name)
        except md.PackageNotFoundError:
            result[name] = None
    return result


def pipeline_identity() -> dict:
    root = Path(__file__).resolve().parent.parent
    paths = ("paddleocr_cli.py","paddle_batch_ocr.py","paddle_json_to_searchable_pdf.py",
             "code/prepare_input_pages.py","code/aggregate_paddle_outputs.py",
             "code/merge_pdfs.py","code/verify_searchable_pdf.py","code/compress_pdf_150dpi.py",
             "tools/normalize_pdf_for_ocr.py","tools/finalize_paddle_outputs.py",
             "tools/capture_paddle_preservation.py")
    def git(*args):
        try:
            r = subprocess.run(["git","-C",str(root),*args],capture_output=True,text=True)
            return r.stdout.strip() if r.returncode == 0 else None
        except OSError:
            return None
    return {"commit":git("rev-parse","HEAD"),
            "tracked_status":git("status","--porcelain","--untracked-files=no"),
            "files":[{"path":name,**fingerprint(root/name)} for name in paths]}


def raster_snapshot(prepared: Path, pages: Path, original_record: Path) -> dict:
    import fitz
    info,count = prepared_identity(prepared)
    return {"schema_version":1,"input_identity_sha256":fingerprint(original_record)["sha256"],
            "prepared_input":info,"page_count":count,"raster_pages":rasters(pages,count),
            "helper":{"python":sys.version,"executable":sys.executable,
                      "packages":package_versions(("PyMuPDF","Pillow","reportlab","pypdf","fonttools"))},
            "renderer":{"pdf":"PyMuPDF","version":fitz.VersionBind,
                        "pdf_colorspace":"RGB","alpha":False,"annotations":True,
                        "image":"Pillow EXIF transpose, RGB/L PNG output"},
            "pipeline":pipeline_identity()}


def runtime_snapshot() -> dict:
    # PaddleX 3.7.1 cache.py uses this environment variable and default.
    # Other versions/custom loaders may use different model locations.
    root = Path(os.environ.get("PADDLE_PDX_CACHE_HOME",str(Path.home()/".paddlex")))
    models=[]
    for name in MODEL_NAMES:
        directory=root/"official_models"/name
        files=[]
        if directory.is_dir():
            for p in sorted(directory.rglob("*")):
                if ".cache" in p.relative_to(directory).parts:
                    continue
                if p.is_file():
                    files.append({"path":p.relative_to(directory).as_posix(),**fingerprint(p)})
        models.append({"directory":str(directory.absolute()),"name":name,
                       "exists":directory.is_dir(),"files":files})
    return {"python":sys.version,"executable":sys.executable,"platform":platform.platform(),
            "packages":package_versions(("paddleocr","paddlex","onnxruntime",
                "opencv-contrib-python","numpy","Pillow")),
            "model_cache_candidates":models}


def write_new(path: Path, data: dict) -> None:
    with path.open("x",encoding="utf-8") as f:
        json.dump(data,f,ensure_ascii=False,indent=2,allow_nan=False)
        f.write("\n")


def main() -> None:
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("stage",choices=("raster-before","raster-after","runtime-before","runtime-after"))
    p.add_argument("--logs",required=True,type=Path)
    p.add_argument("--prepared",type=Path)
    p.add_argument("--pages",type=Path)
    a=p.parse_args()
    if a.stage.startswith("raster"):
        if not a.prepared or not a.pages:
            p.error("prepared and pages required")
        name=PREPARED
        snapshot=raster_snapshot(a.prepared,a.pages,a.logs/"00_input_identity.json")
    else:
        name=RUNTIME
        snapshot=runtime_snapshot()
    pending=a.logs/("."+name+".pending")
    final=a.logs/name
    if a.stage.endswith("before"):
        if final.exists():
            raise ValueError("Final record already exists")
        write_new(pending,snapshot)
    else:
        before=json.loads(pending.read_text(encoding="utf-8"))
        if name==PREPARED:
            if before!=snapshot:
                raise ValueError("Prepared input, PNG, helper or pipeline changed across OCR")
            result={**snapshot,"state":"verified_after_ocr",
                    "limitations":["Prepared input and PNG hashes bracket OCR, not preparation.",
                                   "Hashes do not preserve deleted image bytes."]}
        else:
            result={"schema_version":1,"state":"observed_after_ocr",
                    "before":before,"after":snapshot,"unchanged":before==snapshot,
                    "model_binding":"cache_candidates_only",
                    "limitations":["Cache payload observations, not files opened by the engine.",
                                   "Actual initialization settings remain in 02_paddle_ocr.log.",
                                   "A first run may legitimately download cache files."]}
        write_new(final,result)
        pending.unlink()
    print("[PRESERVATION]",a.stage)


if __name__=="__main__":
    main()
