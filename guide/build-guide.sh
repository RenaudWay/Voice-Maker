#!/bin/bash
# Prints guide.html to release/Voice Maker guide.pdf (uses Google Chrome, headless).
cd "$(dirname "$0")"
OUT="../release/Voice Maker guide.pdf"
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --disable-gpu --no-pdf-header-footer \
  --allow-file-access-from-files --print-to-pdf="$OUT" "file://$PWD/guide.html" 2>/dev/null
ls -la "$OUT"
