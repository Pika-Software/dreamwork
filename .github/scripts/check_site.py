"""
Checks the internal links of a built static site: every link has to reach a page
or file of the site, and every `#anchor` an element id on the target page.

Usage: check_site.py <site dir> [--base-path </repo>] [--limit <count>]
"""

from __future__ import annotations

import argparse
import html
import re
import sys
from pathlib import Path
from urllib.parse import unquote, urlsplit

HREF_RE = re.compile(r'\shref="([^"]*)"')
ID_RE = re.compile(r'\sid="([^"]*)"')


def target_file(site: Path, path: str) -> Path | None:
    """The file a site path is served from: `a/b/` and `a/b` use `a/b/index.html`."""
    candidate = site / path.lstrip("/")
    if candidate.is_file():
        return candidate

    index = candidate / "index.html"
    if index.is_file():
        return index

    return None


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("site", type=Path, help="directory of the built site")
    parser.add_argument("--base-path", default="", help="URL path the site is served from, e.g. /repo")
    parser.add_argument("--limit", type=int, default=50, help="how many problems to print")
    args = parser.parse_args()

    site = args.site.resolve()
    base = "/" + args.base_path.strip("/") if args.base_path.strip("/") else ""

    pages = sorted(site.rglob("*.html"))
    ids: dict[Path, set[str]] = {}
    links: dict[Path, set[str]] = {}
    for page in pages:
        text = page.read_text(encoding="utf-8")
        ids[page] = {html.unescape(value) for value in ID_RE.findall(text)}
        links[page] = {html.unescape(value) for value in HREF_RE.findall(text)}

    problems: list[str] = []
    checked = 0
    for page, hrefs in links.items():
        name = page.relative_to(site).as_posix()
        for href in sorted(hrefs):
            url = urlsplit(href)
            if url.scheme or url.netloc or href.startswith(("mailto:", "javascript:")):
                continue

            checked += 1
            if url.path == "":
                target = page
            else:
                path = unquote(url.path)
                if path.startswith("/"):
                    if base and not (path == base or path.startswith(base + "/")):
                        problems.append(f"{name}: {href} is outside of the base path {base}")
                        continue

                    path = path[len(base):]
                else:
                    path = (page.parent.relative_to(site) / path).as_posix()

                target = target_file(site, path)
                if target is None:
                    problems.append(f"{name}: missing page {href}")
                    continue

            anchor = unquote(url.fragment)
            if anchor and anchor != "_top" and target in ids and anchor not in ids[target]:
                problems.append(f"{name}: missing anchor {href}")

    for problem in problems[: args.limit]:
        print("::error::" + problem)

    if len(problems) > args.limit:
        print(f"... and {len(problems) - args.limit} more broken links")

    print(f"checked {checked} links on {len(pages)} pages, {len(problems)} broken")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
