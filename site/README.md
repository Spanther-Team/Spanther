# SPANTHER website

Static site in three languages, built by `build.py` with no dependencies beyond Python 3.

- `src/strings.json`: every text, as `{"key": {"ru", "kk", "en"}}`. `"@ru"` copies the Russian text (Kazakh legal pages for now).
- `src/layout.html`: header and footer. `src/index.html`, `privacy.html`, `support.html`, `terms.html`: page bodies with `{{key}}` slots.
- `static/`: CSS, JS, fonts (Inter and Unbounded, OFL), logo and game shots.

Build and preview:

```
python3 site/build.py /tmp/site && cp -r web /tmp/site/play
python3 -m http.server -d /tmp/site 8000
```

The build fails on a missing key, an em or en dash, or a medical word (treatment, diagnosis, therapy, medical) outside `disclaimer.*`, `support.body` and `terms.body`.

GitHub Pages (`.github/workflows/pages.yml`) publishes the site at the root and the browser camera demo from `web/` under `play/`. Addresses:

- Site: https://spanther-team.github.io/Spanther/ (`kk/`, `en/` for other languages)
- Privacy Policy: `privacy/` (`en/privacy/`)
- Support: `support/` (`en/support/`)
- Terms of Use: `terms/` (`en/terms/`)
