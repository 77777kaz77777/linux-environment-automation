#!/usr/bin/env python3
# Description: Merges Brave/Firefox bookmark exports into one linkding import file, turning folders into tags.
"""Merge Brave/Firefox bookmark exports into one linkding-ready file, turning folders into tags.

linkding's importer ignores folders (it only reads the TAGS attribute), so a bookmark in
  Bookmarks bar > Linux > Rocky
becomes tagged  linux rocky.

Usage:
  python3 -I browser-import.py brave.html firefox.html [-o linkding-import.html] [--flat]
    --flat   only tag with the innermost folder (rocky), not the whole path (linux rocky)

Then in linkding: Settings > General > Import > choose linkding-import.html.
Duplicates (same URL in both browsers / several folders) are merged into one bookmark
with all their tags. Non-web links (javascript:, place:, about:, chrome://) are skipped.
"""
import argparse, html, re, sys
from html.parser import HTMLParser
from urllib.parse import urlsplit, urlunsplit

# browser root folders that carry no meaning as tags
ROOTS = {"bookmarks bar", "bookmarks toolbar", "other bookmarks", "bookmarks menu",
         "mobile bookmarks", "bookmarks", "toolbar", "menu", "unfiled", "imported",
         "imported from firefox", "imported from brave", "imported from chrome"}


def slug(name):
    t = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")
    return t[:60]


class Parser(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.path, self.pending_folder, self.items = [], None, []
        self.cur, self.in_h3, self.in_a, self.in_dd = None, False, False, False

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "h3":
            self.in_h3, self.pending_folder = True, ""
        elif tag == "dl":
            # a <DL> right after an <H3> opens that folder
            self.path.append(self.pending_folder)
            self.pending_folder = None
        elif tag == "a" and a.get("href"):
            self.in_a = True
            self.cur = {"url": a["href"], "title": "", "desc": "",
                        "add_date": a.get("add_date", ""),
                        "tags": [t.strip() for t in (a.get("tags") or "").split(",") if t.strip()],
                        "path": [p for p in self.path if p]}
            self.items.append(self.cur)
        elif tag == "dd" and self.cur is not None:
            self.in_dd = True

    def handle_endtag(self, tag):
        if tag == "h3":
            self.in_h3 = False
        elif tag == "dl":
            if self.path:
                self.path.pop()
            self.in_dd = False
        elif tag == "a":
            self.in_a = False

    def handle_data(self, data):
        if self.in_h3:
            self.pending_folder += data
        elif self.in_a and self.cur is not None:
            self.cur["title"] += data
        elif self.in_dd and self.cur is not None:
            self.cur["desc"] += data


def norm(url):
    s = urlsplit(url.strip())
    return urlunsplit((s.scheme.lower(), s.netloc.lower(), s.path.rstrip("/") or "/", s.query, ""))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("files", nargs="+")
    ap.add_argument("-o", "--out", default="linkding-import.html")
    ap.add_argument("--flat", action="store_true")
    o = ap.parse_args()

    merged, skipped, total = {}, 0, 0
    for f in o.files:
        p = Parser()
        p.feed(open(f, encoding="utf-8", errors="replace").read())
        for b in p.items:
            total += 1
            if urlsplit(b["url"]).scheme not in ("http", "https"):
                skipped += 1
                continue
            folders = [x for x in b["path"] if x.strip().lower() not in ROOTS]
            if o.flat:
                folders = folders[-1:]
            tags = {slug(x) for x in folders} | {slug(t) for t in b["tags"]}
            tags.discard("")
            k = norm(b["url"])
            if k in merged:
                merged[k]["tags"] |= tags
                merged[k]["desc"] = merged[k]["desc"] or b["desc"].strip()
            else:
                merged[k] = {"url": b["url"].strip(), "title": b["title"].strip() or b["url"],
                             "desc": b["desc"].strip(), "add_date": b["add_date"], "tags": tags}

    out = ["<!DOCTYPE NETSCAPE-Bookmark-file-1>",
           '<META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">',
           "<TITLE>Bookmarks</TITLE><H1>Bookmarks</H1><DL><p>"]
    for b in merged.values():
        attrs = f'HREF="{html.escape(b["url"])}"'
        if b["add_date"].isdigit():
            attrs += f' ADD_DATE="{b["add_date"]}"'
        if b["tags"]:
            attrs += f' TAGS="{html.escape(",".join(sorted(b["tags"])))}"'
        out.append(f"<DT><A {attrs}>{html.escape(b['title'])}</A>")
        if b["desc"]:
            out.append(f"<DD>{html.escape(b['desc'])}")
    out.append("</DL><p>")
    open(o.out, "w", encoding="utf-8").write("\n".join(out) + "\n")

    tagcount = {}
    for b in merged.values():
        for t in b["tags"]:
            tagcount[t] = tagcount.get(t, 0) + 1
    print(f"read {total} bookmarks from {len(o.files)} file(s)")
    print(f"skipped {skipped} non-web links, merged {total - skipped - len(merged)} duplicates")
    print(f"wrote {len(merged)} bookmarks -> {o.out}")
    print("untagged:", sum(1 for b in merged.values() if not b["tags"]))
    print("top tags:", ", ".join(f"{t}({n})" for t, n in sorted(tagcount.items(), key=lambda x: -x[1])[:25]))


if __name__ == "__main__":
    sys.exit(main())
