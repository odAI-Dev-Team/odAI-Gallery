#!/bin/bash
# Probelauf: gutes Modul besteht, fehlerhaftes und schädliches nicht.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
checker="${1:-$here/../werkzeuge/.build/release/odai-module-check}"
fail=0
expect() { "$checker" "$here/$1" > /dev/null; got=$?; if [ "$got" -ne "$2" ]; then echo "✘ $1: Rückgabe $got, erwartet $2"; fail=1; else echo "✓ $1"; fi; }
expect gut 0
expect fehlerhaft 1
expect schaedlich 1
"$checker" "$here/../vorlage" > /dev/null || { echo "✘ vorlage besteht nicht"; fail=1; }
exit $fail
