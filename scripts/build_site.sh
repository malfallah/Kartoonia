#!/usr/bin/env bash
# Build the website into build/site: the landing page (site/) at the root and
# the real app, compiled for the browser, under app/.
# Preview it with: python3 -m http.server -d build/site
set -euo pipefail
cd "$(dirname "$0")/.."

flutter build web --release --no-web-resources-cdn --no-wasm-dry-run
python3 scripts/web_catalogs.py build/web/assets/assets

rm -rf build/site
mkdir -p build/site/img build/site/fonts
cp site/* build/site/
cp docs/screenshots/*.jpg build/site/img/
cp assets/fonts/*.ttf build/site/fonts/
cp web/favicon.png web/icons/Icon-512.png build/site/img/
cp -r build/web build/site/app
find build/site/app/canvaskit -name '*.symbols' -delete
touch build/site/.nojekyll
