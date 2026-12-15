#!/usr/bin/env python3
"""Render the final landing Markdown as a styled HTML preview."""
import html
import re
import sys
from pathlib import Path

SOURCE = Path(sys.argv[1])
TARGET = Path(sys.argv[2])


def inline(text: str) -> str:
    text = html.escape(text, quote=False)
    text = re.sub(r"`([^`]+)`", r"<code>\1</code>", text)
    text = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", text)
    text = re.sub(r"(?<!\*)\*([^*]+)\*(?!\*)", r"<em>\1</em>", text)
    text = re.sub(
        r"\[([^\]]+)\]\(([^)\s]+)\)",
        lambda m: f'<a href="{html.escape(m.group(2))}">{m.group(1)}</a>',
        text,
    )
    return text


def render(markdown: str) -> str:
    lines = markdown.splitlines()
    if lines and lines[0].strip() == "---":
        for index in range(1, len(lines)):
            if lines[index].strip() == "---":
                lines = lines[index + 1:]
                break
    out: list[str] = []
    paragraph: list[str] = []
    in_list = False
    list_tag = "ul"
    in_code = False
    code_lines: list[str] = []
    index = 0

    def flush_paragraph() -> None:
        nonlocal paragraph
        if paragraph:
            out.append("<p>" + inline(" ".join(paragraph)) + "</p>")
            paragraph = []

    def close_list() -> None:
        nonlocal in_list
        if in_list:
            out.append(f"</{list_tag}>")
            in_list = False

    while index < len(lines):
        line = lines[index]
        stripped = line.strip()
        if in_code:
            if stripped.startswith("```"):
                out.append("<pre><code>" + html.escape("\n".join(code_lines)) + "</code></pre>")
                code_lines = []
                in_code = False
            else:
                code_lines.append(line)
            index += 1
            continue
        if stripped.startswith("```"):
            flush_paragraph()
            close_list()
            in_code = True
            index += 1
            continue
        if not stripped:
            flush_paragraph()
            close_list()
            index += 1
            continue
        if stripped.startswith("|") and index + 1 < len(lines) and re.match(r"^\|?[\s:|-]+\|?$", lines[index + 1].strip()):
            flush_paragraph()
            close_list()
            header = [cell.strip() for cell in stripped.strip("|").split("|")]
            rows = []
            index += 2
            while index < len(lines) and lines[index].strip().startswith("|"):
                rows.append([cell.strip() for cell in lines[index].strip().strip("|").split("|")])
                index += 1
            table = ["<table><thead><tr>"]
            table += [f"<th>{inline(cell)}</th>" for cell in header]
            table.append("</tr></thead><tbody>")
            for row in rows:
                table.append("<tr>" + "".join(f"<td>{inline(cell)}</td>" for cell in row) + "</tr>")
            table.append("</tbody></table>")
            out.append("".join(table))
            continue
        heading = re.match(r"^(#{1,4})\s+(.*)$", stripped)
        if heading:
            flush_paragraph()
            close_list()
            level = len(heading.group(1))
            out.append(f"<h{level}>{inline(heading.group(2))}</h{level}>")
            index += 1
            continue
        if stripped in {"---", "***", "___"}:
            flush_paragraph()
            close_list()
            out.append("<hr>")
            index += 1
            continue
        if stripped.startswith(">"):
            flush_paragraph()
            close_list()
            out.append("<blockquote>" + inline(stripped.lstrip("> ")) + "</blockquote>")
            index += 1
            continue
        ordered = re.match(r"^\d+[.)]\s+(.*)$", stripped)
        bullet = re.match(r"^[-*+]\s+(.*)$", stripped)
        if ordered or bullet:
            flush_paragraph()
            tag = "ol" if ordered else "ul"
            if not in_list or list_tag != tag:
                close_list()
                out.append(f"<{tag}>")
                in_list = True
                list_tag = tag
            out.append("<li>" + inline((ordered or bullet).group(1)) + "</li>")
            index += 1
            continue
        paragraph.append(stripped)
        index += 1
    flush_paragraph()
    close_list()
    if in_code:
        out.append("<pre><code>" + html.escape("\n".join(code_lines)) + "</code></pre>")
    return "\n".join(out)


markdown_text = SOURCE.read_text(encoding="utf-8")
body = render(markdown_text)
document = f"""<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>3set.tech — превью лендинга (bar-optimize)</title>
<style>
  :root {{
    --bg: #0e1512;
    --bg-top: #101a05;
    --card: #18231d;
    --border: #0c4f36;
    --accent: #b7ff45;
    --accent-soft: #d4ff85;
    --secondary: #63d7c8;
    --muted: #6b7b70;
    --warning: #ffd166;
    --error: #ff7a6b;
    --text: #e8f0e9;
  }}
  * {{ box-sizing: border-box; }}
  body {{
    margin: 0;
    background: linear-gradient(180deg, var(--bg-top), var(--bg) 320px);
    color: var(--text);
    font: 17px/1.65 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
  }}
  main {{
    max-width: 860px;
    margin: 0 auto;
    padding: 56px 24px 120px;
  }}
  h1, h2, h3, h4 {{
    line-height: 1.2;
    letter-spacing: -0.01em;
    margin: 1.6em 0 0.55em;
  }}
  h1 {{ font-size: clamp(34px, 6vw, 54px); margin-top: 0; }}
  h1::after {{
    content: "";
    display: block;
    width: 64px;
    height: 4px;
    margin-top: 18px;
    background: var(--accent);
    border-radius: 2px;
  }}
  h2 {{ font-size: clamp(24px, 3.6vw, 32px); color: var(--accent-soft); }}
  h3 {{ font-size: 20px; color: var(--secondary); }}
  p {{ margin: 0 0 1em; }}
  a {{ color: var(--accent); text-decoration: none; border-bottom: 1px solid rgba(183, 255, 69, .35); }}
  a:hover {{ color: var(--accent-soft); border-bottom-color: var(--accent-soft); }}
  strong {{ color: #fff; }}
  ul, ol {{ padding-left: 1.4em; margin: 0 0 1.2em; }}
  li {{ margin: .35em 0; }}
  li::marker {{ color: var(--accent); }}
  hr {{ border: 0; border-top: 1px solid var(--border); margin: 2.4em 0; }}
  blockquote {{
    margin: 1.2em 0;
    padding: 12px 18px;
    border-left: 3px solid var(--accent);
    background: var(--card);
    border-radius: 0 10px 10px 0;
  }}
  code {{
    background: var(--card);
    border: 1px solid var(--border);
    border-radius: 6px;
    padding: 1px 6px;
    font-size: .92em;
    color: var(--accent-soft);
  }}
  pre {{
    background: var(--card);
    border: 1px solid var(--border);
    border-radius: 12px;
    padding: 16px;
    overflow-x: auto;
  }}
  pre code {{ border: 0; padding: 0; background: none; }}
  table {{
    width: 100%;
    border-collapse: collapse;
    margin: 1.2em 0 1.6em;
    background: var(--card);
    border: 1px solid var(--border);
    border-radius: 12px;
    overflow: hidden;
    font-size: .96em;
  }}
  th, td {{ padding: 10px 14px; text-align: left; border-bottom: 1px solid rgba(12, 79, 54, .55); vertical-align: top; }}
  th {{ background: rgba(12, 79, 54, .35); color: var(--accent-soft); font-weight: 600; }}
  tr:last-child td {{ border-bottom: 0; }}
  .badge {{
    display: inline-block;
    margin-bottom: 28px;
    padding: 6px 12px;
    border: 1px solid var(--border);
    border-radius: 999px;
    color: var(--secondary);
    font-size: 13px;
    letter-spacing: .04em;
    text-transform: uppercase;
  }}
</style>
</head>
<body>
<main>
<div class="badge">3set.tech · bar-optimize · publication_ready_with_limits</div>
{body}
</main>
</body>
</html>
"""
TARGET.parent.mkdir(parents=True, exist_ok=True)
TARGET.write_text(document, encoding="utf-8")
print(f"rendered {TARGET} ({len(document)} bytes)")
