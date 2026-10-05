#!/usr/bin/env python3
"""Render the project's Markdown documentation as print-ready PDFs.

Mermaid blocks are rendered to SVG before Chromium prints the document, so
diagrams remain sharp at any zoom level. The bundled Warsh font is embedded
through CSS for Arabic/Quranic text.
"""

from __future__ import annotations

import argparse
import html
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import fitz
import markdown


DOCUMENTS = (
    ("COMPLETE_MODEL_AND_ALGORITHM_COURSE.md", "COMPLETE_MODEL_AND_ALGORITHM_COURSE.pdf"),
    ("MODEL_AND_APP_GUIDE.md", "MODEL_AND_APP_GUIDE.pdf"),
    ("OPEN_SOURCE_TECHNICAL_REPORT.md", "OPEN_SOURCE_TECHNICAL_REPORT.pdf"),
    ("PROJECT_PROGRESS.md", "PROJECT_PROGRESS.pdf"),
    ("README.md", "README.pdf"),
    ("THIRD_PARTY_NOTICES.md", "THIRD_PARTY_NOTICES.pdf"),
    ("WARSH_PRONUNCIATION_AUDIT.md", "WARSH_PRONUNCIATION_AUDIT.pdf"),
    ("research/MODEL_TRAINING.md", "RESEARCH_MODEL_TRAINING.pdf"),
    ("research/README.md", "RESEARCH_README.pdf"),
)

MERMAID_RE = re.compile(r"```mermaid\s*\n(.*?)\n```", re.DOTALL | re.IGNORECASE)
TITLE_RE = re.compile(r"^#\s+(.+?)\s*$", re.MULTILINE)


def find_browser() -> Path:
    candidates = (
        Path(r"C:\Program Files\Google\Chrome\Application\chrome.exe"),
        Path(r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"),
        Path(r"C:\Program Files\Microsoft\Edge\Application\msedge.exe"),
    )
    for candidate in candidates:
        if candidate.exists():
            return candidate
    for name in ("chrome", "msedge", "chromium"):
        located = shutil.which(name)
        if located:
            return Path(located)
    raise RuntimeError("Chrome, Edge, or Chromium is required to print PDFs.")


def find_mermaid_cli(project_root: Path) -> Path:
    candidates = (
        project_root / ".pdf_tools" / "npm" / "node_modules" / ".bin" / "mmdc.cmd",
        project_root / ".pdf_tools" / "npm" / "node_modules" / ".bin" / "mmdc",
    )
    for candidate in candidates:
        if candidate.exists():
            return candidate
    located = shutil.which("mmdc")
    if located:
        return Path(located)
    raise RuntimeError(
        "Mermaid CLI was not found. Install @mermaid-js/mermaid-cli under "
        ".pdf_tools/npm before running this script."
    )


def render_mermaid_blocks(
    source: str,
    work_dir: Path,
    mmdc: Path,
    puppeteer_config: Path,
    stem: str,
) -> tuple[str, int]:
    count = 0

    def replace(match: re.Match[str]) -> str:
        nonlocal count
        count += 1
        diagram_source = work_dir / f"{stem}-diagram-{count}.mmd"
        diagram_svg = work_dir / f"{stem}-diagram-{count}.svg"
        diagram_source.write_text(match.group(1).strip() + "\n", encoding="utf-8")
        subprocess.run(
            [
                str(mmdc),
                "-i",
                str(diagram_source),
                "-o",
                str(diagram_svg),
                "--backgroundColor",
                "transparent",
                "--puppeteerConfigFile",
                str(puppeteer_config),
            ],
            check=True,
            cwd=work_dir,
        )
        return (
            '<figure class="diagram">'
            f'<img src="{diagram_svg.as_uri()}" alt="Mermaid diagram {count}">'
            "</figure>"
        )

    return MERMAID_RE.sub(replace, source), count


def build_html(title: str, body: str, font_uri: str) -> str:
    escaped_title = html.escape(title)
    return f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{escaped_title}</title>
  <style>
    @font-face {{
      font-family: "Project Warsh";
      src: url("{font_uri}") format("truetype");
      font-display: swap;
    }}
    @page {{ size: A4; margin: 18mm 17mm 20mm; }}
    :root {{
      --ink: #17231f;
      --muted: #54645e;
      --green: #12483c;
      --gold: #a77d27;
      --line: #d6ddd9;
      --soft: #f3f7f5;
      --code: #edf3f0;
    }}
    * {{ box-sizing: border-box; }}
    html {{ print-color-adjust: exact; -webkit-print-color-adjust: exact; }}
    body {{
      color: var(--ink);
      font-family: "Segoe UI", Arial, sans-serif;
      font-size: 10.25pt;
      line-height: 1.55;
      margin: 0;
      overflow-wrap: anywhere;
    }}
    h1, h2, h3, h4 {{
      color: var(--green);
      line-height: 1.23;
      break-after: avoid-page;
      page-break-after: avoid;
    }}
    h1 {{
      border-bottom: 3px solid var(--gold);
      font-size: 25pt;
      margin: 0 0 18pt;
      padding: 0 0 8pt;
    }}
    h2 {{
      border-bottom: 1px solid var(--line);
      font-size: 17pt;
      margin: 22pt 0 8pt;
      padding-bottom: 4pt;
    }}
    h3 {{ font-size: 13.5pt; margin: 16pt 0 6pt; }}
    h4 {{ font-size: 11.5pt; margin: 13pt 0 5pt; }}
    p, li, td, th, blockquote {{ unicode-bidi: plaintext; }}
    p {{ orphans: 3; widows: 3; margin: 6pt 0; }}
    ul, ol {{ margin: 5pt 0 9pt; padding-inline-start: 24pt; }}
    li {{ margin: 2pt 0; }}
    a {{ color: #0b5b8c; text-decoration: none; }}
    blockquote {{
      border-inline-start: 4px solid var(--gold);
      background: #fbf8ef;
      color: #3d4944;
      margin: 10pt 0;
      padding: 7pt 11pt;
    }}
    code {{
      background: var(--code);
      border-radius: 3px;
      font-family: Consolas, "Courier New", monospace;
      font-size: 8.8pt;
      padding: 1px 3px;
    }}
    pre {{
      background: var(--code);
      border: 1px solid #d8e2dd;
      border-radius: 6px;
      break-inside: avoid-page;
      line-height: 1.4;
      margin: 8pt 0 12pt;
      overflow-wrap: normal;
      padding: 9pt;
      white-space: pre-wrap;
      word-break: break-word;
    }}
    pre code {{ background: transparent; padding: 0; }}
    table {{
      border-collapse: collapse;
      font-size: 8.7pt;
      margin: 9pt 0 13pt;
      width: 100%;
    }}
    thead {{ display: table-header-group; }}
    tr {{ break-inside: avoid-page; }}
    th, td {{ border: 1px solid #cbd6d1; padding: 5pt 6pt; vertical-align: top; }}
    th {{ background: #e8f0ec; color: var(--green); text-align: start; }}
    hr {{ border: 0; border-top: 1px solid var(--line); margin: 18pt 0; }}
    img {{ max-width: 100%; }}
    .diagram {{
      background: #fbfdfc;
      border: 1px solid var(--line);
      border-radius: 8px;
      break-inside: avoid-page;
      margin: 13pt auto;
      padding: 9pt;
      text-align: center;
    }}
    .diagram img {{ max-height: 215mm; object-fit: contain; }}
    [dir="rtl"], .arabic {{
      direction: rtl;
      font-family: "Project Warsh", "Traditional Arabic", "Segoe UI", sans-serif;
    }}
    h1 + p {{ color: var(--muted); font-size: 11pt; }}
  </style>
</head>
<body>
{body}
</body>
</html>
"""


def render_document(
    source_path: Path,
    output_path: Path,
    work_dir: Path,
    browser: Path,
    mmdc: Path,
    puppeteer_config: Path,
    font_path: Path,
) -> tuple[int, int, str]:
    source = source_path.read_text(encoding="utf-8")
    title_match = TITLE_RE.search(source)
    title = title_match.group(1).strip() if title_match else source_path.stem.replace("_", " ").title()
    source, diagrams = render_mermaid_blocks(
        source, work_dir, mmdc, puppeteer_config, output_path.stem.lower()
    )
    body = markdown.markdown(
        source,
        extensions=("extra", "sane_lists", "toc"),
        output_format="html5",
    )
    html_path = work_dir / f"{output_path.stem}.html"
    html_path.write_text(build_html(title, body, font_path.as_uri()), encoding="utf-8")
    output_path.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [
            str(browser),
            "--headless=new",
            "--disable-gpu",
            "--allow-file-access-from-files",
            "--no-pdf-header-footer",
            f"--print-to-pdf={output_path}",
            html_path.as_uri(),
        ],
        check=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    pdf = fitz.open(output_path)
    pages = pdf.page_count
    pdf.close()
    return pages, diagrams, title


def combine_pdfs(items: list[tuple[Path, str]], destination: Path) -> int:
    combined = fitz.open()
    toc: list[list[object]] = []
    for pdf_path, title in items:
        start_page = combined.page_count + 1
        part = fitz.open(pdf_path)
        combined.insert_pdf(part)
        part.close()
        toc.append([1, title, start_page])
    combined.set_toc(toc)
    combined.set_metadata(
        {
            "title": "Quran Warsh Hifdh — Documentation Bundle",
            "author": "Quran Warsh Hifdh project",
            "subject": "Model, algorithm, dataset, application, and project documentation",
        }
    )
    combined.save(destination, garbage=4, deflate=True)
    pages = combined.page_count
    combined.close()
    return pages


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--project-root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--output-dir", type=Path)
    args = parser.parse_args()

    root = args.project_root.resolve()
    output_dir = (args.output_dir or root / "docs" / "pdf").resolve()
    browser = find_browser()
    mmdc = find_mermaid_cli(root)
    font_path = root / "assets" / "fonts" / "warsh.10.ttf"
    if not font_path.exists():
        raise FileNotFoundError(f"Bundled Warsh font not found: {font_path}")

    rendered: list[tuple[Path, str]] = []
    results: list[dict[str, object]] = []
    with tempfile.TemporaryDirectory(prefix="quran-warsh-pdf-") as temp_name:
        work_dir = Path(temp_name)
        puppeteer_config = work_dir / "puppeteer.json"
        puppeteer_config.write_text(
            json.dumps(
                {
                    "executablePath": str(browser),
                    "args": ["--no-sandbox", "--disable-dev-shm-usage"],
                }
            ),
            encoding="utf-8",
        )
        for source_name, output_name in DOCUMENTS:
            source_path = root / source_name
            if not source_path.exists():
                raise FileNotFoundError(source_path)
            output_path = output_dir / output_name
            pages, diagrams, title = render_document(
                source_path,
                output_path,
                work_dir,
                browser,
                mmdc,
                puppeteer_config,
                font_path,
            )
            rendered.append((output_path, title))
            results.append(
                {
                    "source": source_name,
                    "pdf": output_name,
                    "pages": pages,
                    "diagrams": diagrams,
                    "bytes": output_path.stat().st_size,
                }
            )

    bundle_path = output_dir / "QURAN_WARSH_DOCUMENTATION_BUNDLE.pdf"
    bundle_pages = combine_pdfs(rendered, bundle_path)
    manifest = {
        "browser": str(browser),
        "documents": results,
        "bundle": {
            "pdf": bundle_path.name,
            "pages": bundle_pages,
            "bytes": bundle_path.stat().st_size,
        },
    }
    (output_dir / "manifest.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )
    print(json.dumps(manifest, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
