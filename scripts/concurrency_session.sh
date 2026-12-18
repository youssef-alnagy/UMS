#!/usr/bin/env bash
# concurrency_session.sh A|B — opens an interactive UMS session running the
# concurrency demo script for that side. Open TWO terminals:
#   Terminal 1:  ./scripts/concurrency_session.sh A
#   Terminal 2:  ./scripts/concurrency_session.sh B
# Press ENTER only when the >>> prompts tell you to.
source "$(dirname "$0")/common.sh"
require_container_running
case "${1:-}" in
  A|a) script=11_concurrency_session_a.sql ;;
  B|b) script=12_concurrency_session_b.sql ;;
  *) echo "usage: $0 A|B"; exit 1 ;;
esac
# Your keystrokes (ENTER) flow through 'cat' to the SQL*Plus PAUSE prompts.
# When the script prints "... DONE", press Ctrl+D to close the session.
{ printf '@%s/sql/%s\n' "$C_PROJECT" "$script"; cat; } | sql_ums
