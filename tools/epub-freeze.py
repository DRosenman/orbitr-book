#!/usr/bin/env python3
"""Create _freeze/*/execute-results/epub.json from the committed html.json.

Lets the EPUB be built without R (e.g. on CI), in the same way the website is
built from _freeze/. Run from the book root:

    python3 tools/epub-freeze.py
    QUARTO_PROFILE=ci quarto render --to epub

What it changes relative to html.json:
  * drops interactive htmlwidget (plotly) outputs, which an EPUB cannot show;
    the chunks that make them are not evaluated for EPUB anyway (their
    `eval:` uses knitr::is_html_output(excludes = "epub")), so this mirrors
    what a real render with R produces: the code, no output.
  * drops the widget JavaScript/CSS that html.json asks to include.
  * turns off the HTML post-processing flag (it corrupts the .epub zip).
  * normalises Windows path separators in the list of supporting files.

If you render locally with R, Quarto writes real epub.json files and this
script is not needed. It never overwrites an epub.json that is newer than
its html.json unless --force is given.
"""
import glob
import json
import os
import re
import sys

OPEN = re.compile(
    r"\n::: \{[^}\n]*\.cell-output-display\}\n\n```\{=html\}\n"
    r"<div class=\"[^\"]*html-widget"
)


def drop_widgets(md):
    """Remove each `::: {.cell-output-display}` div that holds a widget,
    including any caption, up to its closing `:::`."""
    n = 0
    while (m := OPEN.search(md)):
        raw_end = md.index("\n```\n", m.end())       # end of the raw html block
        div_end = md.index("\n:::\n", raw_end)       # closing fence of the div
        md = md[: m.start()] + md[div_end + len("\n:::"):]
        n += 1
    return md, n


force = "--force" in sys.argv
for html in sorted(glob.glob("_freeze/*/execute-results/html.json")):
    epub = os.path.join(os.path.dirname(html), "epub.json")
    if (not force and os.path.exists(epub)
            and os.path.getmtime(epub) >= os.path.getmtime(html)):
        continue
    with open(html, encoding="utf-8") as fh:
        data = json.load(fh)
    res = data["result"]
    md, n = drop_widgets(res["markdown"])
    res["markdown"] = md
    if n:
        res["includes"] = {}
    # knitr does no HTML "preserve" post-processing for EPUB (Quarto excludes
    # epub from its HTML formats there). Leaving html.json's postProcess flag
    # on makes Quarto rewrite the finished .epub as text and corrupt the zip.
    res["preserve"] = None
    res["postProcess"] = False
    res["supporting"] = [p.replace("\\", "/") for p in res.get("supporting", [])]
    with open(epub, "w", encoding="utf-8") as fh:
        fh.write(json.dumps(data, indent=2, ensure_ascii=False))
    print(f"{epub}: {n} widget output(s) removed")
