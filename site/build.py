#!/usr/bin/env python3
"""Builds the SPANTHER website: one static copy of every page per language.

    python3 site/build.py OUT_DIR

Russian sits at the site root, Kazakh under kk/, English under en/.
Texts live in src/strings.json as {"key": {"ru": ..., "kk": ..., "en": ...}}.
A value of "@ru" copies the Russian text (used for legal pages in Kazakh).
The build stops if a key is missing, a text has an em or en dash, or a
medical word appears outside the keys allowed to carry the disclaimer.
"""
import json
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SRC = ROOT / "src"
LANGS = {"ru": "", "kk": "kk/", "en": "en/"}
LANG_LABEL = {"ru": "РУС", "kk": "ҚАЗ", "en": "ENG"}
PAGES = ["index", "privacy", "support", "terms"]
EMAIL = "azekakaratay04@gmail.com"
APPSTORE = "https://apps.apple.com/app/id6832000600"

DASHES = re.compile("[–—]")
MEDICAL = re.compile(r"(?i)\b(леч|диагност|терап|медицин|treat|diagnos|therap|cure|medical|емде)")
MEDICAL_OK = ("disclaimer.", "support.body", "terms.body")
KEY = re.compile(r"\{\{\s*([@\w.\-]+)\s*\}\}")


def load_strings():
    data = json.loads((SRC / "strings.json").read_text(encoding="utf-8"))
    errors = []
    for key, val in data.items():
        if isinstance(val, str):
            val = data[key] = {lang: val for lang in LANGS}
        for lang in LANGS:
            text = val.get(lang)
            if text is None:
                errors.append(f"{key}: no {lang}")
                continue
            if text == "@ru":
                val[lang] = text = val["ru"]
            if DASHES.search(text):
                errors.append(f"{key}.{lang}: em or en dash")
            if MEDICAL.search(text) and not key.startswith(MEDICAL_OK):
                errors.append(f"{key}.{lang}: medical word outside the disclaimer")
    return data, errors


def out_path(page, lang):
    base = LANGS[lang] + ("" if page == "index" else page + "/")
    return base + "index.html"


def root_of(page, lang):
    depth = out_path(page, lang).count("/")
    return "../" * depth if depth else "./"


def link(page, lang, from_page, from_lang):
    target = LANGS[lang] + ("" if page == "index" else page + "/")
    return root_of(from_page, from_lang) + target


def render(page, lang, strings, layout, errors):
    root = root_of(page, lang)
    current = ' aria-current="true"'
    langs = "".join(
        f'<a href="{link(page, other, page, lang)}" hreflang="{other}"'
        f'{current if other == lang else ""}>{LANG_LABEL[other]}</a>'
        for other in LANGS
    )
    special = {
        "@lang": lang,
        "@page": page,
        "@root": root,
        "@home": link("index", lang, page, lang),
        "@privacy": link("privacy", lang, page, lang),
        "@support": link("support", lang, page, lang),
        "@terms": link("terms", lang, page, lang),
        "@play": root + "play/",
        "@langs": langs,
        "@email": EMAIL,
        "@appstore": APPSTORE,
        "@title": strings[f"{page}.title"][lang],
    }
    body = (SRC / f"{page}.html").read_text(encoding="utf-8")
    html = layout.replace("{{@body}}", body)

    def sub(match):
        key = match.group(1)
        if key in special:
            return special[key]
        if key not in strings:
            errors.append(f"{page}.html: unknown key {key}")
            return ""
        return KEY.sub(sub, strings[key][lang])

    html = KEY.sub(sub, html)
    if DASHES.search(body):
        errors.append(f"{page}.html: em or en dash in the template")
    return html


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = Path(sys.argv[1])
    strings, errors = load_strings()
    layout = (SRC / "layout.html").read_text(encoding="utf-8")
    pages = {}
    for lang in LANGS:
        for page in PAGES:
            pages[out_path(page, lang)] = render(page, lang, strings, layout, errors)
    if errors:
        sys.exit("Site build failed:\n  " + "\n  ".join(errors))
    if out.exists():
        shutil.rmtree(out)
    shutil.copytree(ROOT / "static", out / "static")
    for rel, html in pages.items():
        path = out / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(html, encoding="utf-8")
    (out / ".nojekyll").write_text("")
    print(f"Built {len(pages)} pages into {out}")


if __name__ == "__main__":
    main()
