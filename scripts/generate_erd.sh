#!/usr/bin/env bash
# generate_erd.sh — regenerates docs/ERD.drawio and docs/ERD.png from the LIVE schema.
#   1. dump metadata from Oracle's data dictionary (tools/erd_metadata.sql)
#   2. build the draw.io diagram (tools/generate_erd.py)
#   3. export PNG with the draw.io desktop CLI (brew install --cask drawio)
source "$(dirname "$0")/common.sh"
require_container_running
META="$ROOT/docs/erd-metadata.txt"
printf '@%s/tools/erd_metadata.sql\nEXIT\n' "$C_PROJECT" | sql_ums | grep -E '^(COL|REL)\|' > "$META"
python3 -I "$ROOT/tools/generate_erd.py" "$META" "$ROOT/docs/ERD.drawio"
if command -v drawio >/dev/null; then
  drawio --export --format png --scale 1.5 --border 20 --output "$ROOT/docs/ERD.png" "$ROOT/docs/ERD.drawio" 2>/dev/null
  echo "Exported docs/ERD.png"
else
  echo "draw.io CLI not found: open docs/ERD.drawio in draw.io and export PNG manually."
fi
