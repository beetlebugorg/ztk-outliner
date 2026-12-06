#!/usr/bin/env python3
"""Makes the HTML pages of the docs for the site.

Usage: python3 -I tools/build-docs.py OUT
It reads the Markdown files of docs/ and CHANGELOG.md, and writes OUT/docs/.
The converter knows the Markdown that these docs use: headings, paragraphs,
lists, tables, code fences, notes, images, links, bold, italic, and code.
SPDX-License-Identifier: AGPL-3.0-or-later
"""
import html, os, posixpath, re, shutil, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = "https://github.com/beetlebugorg/ztk-outliner/blob/main/"
PAGES = [
    ("Guide", [("guide/getting-started.md", "Get started"), ("guide/outliner.md", "The outliner"),
               ("guide/links.md", "Links"), ("guide/journals.md", "Journals"), ("guide/queries.md", "Queries"),
               ("guide/plugins.md", "Plugins"), ("guide/tasks.md", "Agent tasks"), ("guide/web.md", "In a browser"),
               ("guide/security.md", "Security"), ("guide/keyboard.md", "Keyboard"),
               ("guide/from-logseq.md", "Move a Logseq graph")]),
    ("Developers", [("dev/architecture.md", "Architecture"), ("dev/plugins.md", "The plugin API"),
                    ("dev/building.md", "Build and test"), ("port-plan.md", "The port plan"),
                    ("plugins/README.md", "Plugins for Outliner"), ("release.md", "Releases")]),
    ("More", [("perf.md", "Speed"), ("changelog.md", "Changelog")]),
]


def out_name(path):
    path = re.sub(r"README\.md$", "index.md", path)
    return path[:-3] + ".html"


def link(url, page):
    """Maps a link of a Markdown page to a link of the site."""
    if re.match(r"^[a-z]+:", url) or url.startswith("#"):
        return url
    frag = ""
    if "#" in url:
        url, frag = url.split("#", 1)
        frag = "#" + frag
    target = posixpath.normpath(posixpath.join(posixpath.dirname("docs/" + page), url))
    if target.startswith("docs/"):
        if target.endswith(".md"):
            rel = out_name(target[5:])
        else:
            rel = target[5:]
        return posixpath.relpath(rel, posixpath.dirname(out_name(page)) or ".") + frag
    if target == "CHANGELOG.md":
        return posixpath.relpath("changelog.html", posixpath.dirname(out_name(page)) or ".")
    return REPO + target + frag


def inline(text, page):
    parts = re.split(r"(`+[^`]*?`+)", text)
    out = []
    for part in parts:
        if part.startswith("`") and len(part) > 1:
            n = len(part) - len(part.lstrip("`"))
            out.append("<code>" + html.escape(part[n:-n].strip()) + "</code>")
            continue
        s = html.escape(part, quote=False)
        s = re.sub(r"!\[([^\]]*)\]\(([^)]+)\)", lambda m: '<img alt="%s" src="%s" loading="lazy">' % (html.escape(m.group(1)), link(m.group(2), page)), s)
        s = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", lambda m: '<a href="%s">%s</a>' % (link(m.group(2), page), m.group(1)), s)
        s = re.sub(r"\*\*([^*]+)\*\*", r"<b>\1</b>", s)
        s = re.sub(r"(?<![\w*])\*([^*\s][^*]*)\*(?![\w*])", r"<i>\1</i>", s)
        s = re.sub(r"(?<![\"=(/\w])(https?://[^\s<)]+)", r'<a href="\1">\1</a>', s)
        out.append(s)
    return "".join(out)


def slug(text):
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


def convert(md, page):
    lines = md.split("\n")
    out = []
    i = 0
    title = ""
    while i < len(lines):
        line = lines[i]
        if line.startswith("```"):
            fence = line[: len(line) - len(line.lstrip("`"))]
            code = []
            i += 1
            while i < len(lines) and not lines[i].startswith(fence):
                code.append(lines[i])
                i += 1
            out.append("<pre><code>" + html.escape("\n".join(code)) + "</code></pre>")
        elif re.match(r"^#{1,4} ", line):
            n = len(line) - len(line.lstrip("#"))
            text = line[n + 1:]
            if n == 1 and not title:
                title = text
            out.append('<h%d id="%s">%s</h%d>' % (n, slug(text), inline(text, page), n))
        elif line.startswith("|") and i + 1 < len(lines) and re.match(r"^\|[\s:|-]+\|$", lines[i + 1]):
            cells = lambda l: [c.strip() for c in re.split(r"(?<!\\)\|", l.strip()[1:-1])]
            out.append("<table><tr>" + "".join("<th>%s</th>" % inline(c, page) for c in cells(line)) + "</tr>")
            i += 2
            while i < len(lines) and lines[i].startswith("|"):
                out.append("<tr>" + "".join("<td>%s</td>" % inline(c.replace("\\|", "|"), page) for c in cells(lines[i])) + "</tr>")
                i += 1
            out.append("</table>")
            continue
        elif line.startswith(">"):
            quote = []
            while i < len(lines) and lines[i].startswith(">"):
                quote.append(lines[i][1:].strip())
                i += 1
            quote = [q for q in quote if not re.match(r"^\[!\w+\]$", q)]
            out.append('<div class="note">%s</div>' % inline(" ".join(quote), page))
            continue
        elif re.match(r"^\s*(- |\d+\. )", line):
            # A list. Items with more indent are a list inside the item.
            stack = []
            while i < len(lines) and (re.match(r"^\s*(- |\d+\. )", lines[i]) or (lines[i].startswith("  ") and lines[i].strip())):
                m = re.match(r"^(\s*)(- |\d+\. )(.*)$", lines[i])
                if not m:
                    out.append(" " + inline(lines[i].strip(), page))
                    i += 1
                    continue
                depth = len(m.group(1).replace("\t", "  "))
                tag = "ul" if m.group(2) == "- " else "ol"
                while stack and stack[-1][0] > depth:
                    out.append("</li></%s>" % stack.pop()[1])
                if stack and stack[-1][0] == depth:
                    out.append("</li>")
                else:
                    stack.append((depth, tag))
                    out.append("<%s>" % tag)
                out.append("<li>" + inline(m.group(3), page))
                i += 1
            while stack:
                out.append("</li></%s>" % stack.pop()[1])
            continue
        elif line.strip() == "":
            pass
        else:
            para = [line]
            while i + 1 < len(lines) and lines[i + 1].strip() and not re.match(r"^(#{1,4} |```|\||>|\s*- |\d+\. )", lines[i + 1]):
                i += 1
                para.append(lines[i])
            out.append("<p>%s</p>" % inline(" ".join(para), page))
        i += 1
    return title, "\n".join(out)


STYLE = """
body { margin:0; font:var(--fs-body)/var(--lh-body) Inter, system-ui, -apple-system, "Segoe UI", sans-serif; }
a { color:var(--accent); text-decoration:none; } a:hover { text-decoration:underline; }
.page { display:flex; max-width:var(--wrap); margin:0 auto; padding:0 var(--gutter); }
aside { width:230px; flex:none; padding:24px 12px 24px 0; font-size:14.5px; }
aside h4 { margin:16px 0 4px; font-size:12px; text-transform:uppercase; letter-spacing:.06em; color:var(--text-3); }
aside a { display:block; padding:3px 8px; border-radius:6px; color:var(--text); } aside a.here { background:var(--bg-soft); font-weight:600; }
main { flex:1; min-width:0; padding:24px 32px 80px; max-width:calc(var(--measure) + 64px); }
h1, h2, h3 { line-height:var(--lh-head); }
h1 { font-size:var(--fs-h1); margin:8px 0 16px; } h2 { font-size:var(--fs-h2); margin:36px 0 10px; } h3 { font-size:var(--fs-h3); margin:26px 0 8px; }
img { max-width:100%; height:auto; border:1px solid var(--line); border-radius:10px; }
code { font:14px/1.5 ui-monospace, "JetBrains Mono", Menlo, monospace; background:var(--bg-soft); border:1px solid var(--line); border-radius:5px; padding:1px 5px; }
pre { background:var(--bg-soft); border:1px solid var(--line); border-radius:10px; padding:14px; overflow:auto; } pre code { border:none; background:none; padding:0; }
table { border-collapse:collapse; width:100%; font-size:15px; display:block; overflow-x:auto; } th, td { text-align:left; padding:7px 10px; border-bottom:1px solid var(--line); vertical-align:top; } th { color:var(--text-3); }
.note { border-left:3px solid var(--accent); padding:6px 14px; background:var(--bg-soft); border-radius:0 8px 8px 0; margin:14px 0; }
@media (max-width: 820px) { .page { display:block; } aside { width:auto; } main { padding:16px 0; } }
"""


def header(base):
    """The header of the beetlebug site kit (tools/kit-header.html), the same as the one of docs/site/index.html."""
    links = ('<a class="bb-keep" href="%s/index.html" aria-current="page">Docs</a><a href="%s/../app/">Try it</a>'
             '<a href="%s/../#download">Download</a><a href="https://github.com/beetlebugorg/ztk-outliner">Source</a>') % (base, base, base)
    kit = open(os.path.join(ROOT, "tools", "kit-header.html"), encoding="utf-8").read()
    for key, value in [("HERE_URL", base + "/../"), ("GLYPH", "ol"), ("HERE_NAME", "Outliner"), ("LINKS", links), ("SIBS", "")]:
        kit = kit.replace("{{%s}}" % key, value)
    return kit.rstrip("\n")


def page_html(title, body, page):
    here = out_name(page)
    base = posixpath.relpath(".", posixpath.dirname(here) or ".")
    nav = []
    for group, items in PAGES:
        nav.append("<h4>%s</h4>" % group)
        for path, name in items:
            cls = ' class="here"' if path == page else ""
            nav.append('<a%s href="%s">%s</a>' % (cls, posixpath.join(base, out_name(path)), name))
    return """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>%s - Outliner</title><link rel="icon" href="%s/../icon.png">
<script>try{var t=localStorage.getItem("beetlebug-theme");if(t=="light"||t=="dark")document.documentElement.dataset.theme=t}catch(e){}</script><script src="https://beetlebug.org/kit/menu.js" defer></script>
<link rel="stylesheet" href="%s/../kit/bb.css"><link rel="stylesheet" href="%s/../colors.css">
<script src="%s/../kit/bb.js" defer></script><style>%s</style></head>
<body>%s
<div class="page"><aside>%s</aside><main>%s</main></div></body></html>
""" % (html.escape(title), base, base, base, base, STYLE, header(base), "\n".join(nav), body)


def main():
    out = os.path.join(sys.argv[1], "docs")
    os.makedirs(out, exist_ok=True)
    shutil.copytree(os.path.join(ROOT, "docs", "screens"), os.path.join(out, "screens"), dirs_exist_ok=True)
    index = ["<h1>Documentation</h1>"]
    for group, items in PAGES:
        index.append("<h2>%s</h2><ul>" % group)
        for path, name in items:
            src = os.path.join(ROOT, "CHANGELOG.md") if path == "changelog.md" else os.path.join(ROOT, "docs", path)
            title, body = convert(open(src, encoding="utf-8").read(), path)
            dst = os.path.join(out, out_name(path))
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            open(dst, "w", encoding="utf-8").write(page_html(title or name, body, path))
            index.append('<li><a href="%s">%s</a></li>' % (out_name(path), name))
        index.append("</ul>")
    open(os.path.join(out, "index.html"), "w", encoding="utf-8").write(page_html("Documentation", "\n".join(index), "index.md"))
    print("wrote the docs to", out)


main()
