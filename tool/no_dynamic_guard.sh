#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
source "$ROOT_DIR/tool/lib/search.sh"

# Paths excluded from the dynamic-type check.
# - lib/core/firestore/: raw Firestore boundary — dynamic is expected there.
# - Generated files: *.g.dart, *.freezed.dart, *.gr.dart, *.config.dart
EXCLUDED_PATHS_REGEX='^lib/core/firestore/|\.g\.dart$|\.freezed\.dart$|\.gr\.dart$|\.config\.dart$'

violations=0

patterns=(
  ': dynamic($|[^A-Za-z0-9_])'
  'List<dynamic>'
  'Map<dynamic, dynamic>'
  ' as dynamic($|[^A-Za-z0-9_])'
)
titles=(
  ': dynamic'
  'List<dynamic>'
  'Map<dynamic, dynamic>'
  'as dynamic'
)

matches="$(search "$(any_of "${patterns[@]}")" lib test)"
while IFS= read -r line; do
  file="${line%%:*}"
  if [[ -z "$line" || "$file" =~ $EXCLUDED_PATHS_REGEX ]]; then
    continue
  fi
  text="${line#*:*:}"
  for i in "${!patterns[@]}"; do
    if [[ "$text" =~ ${patterns[$i]} ]]; then
      if [[ $violations -eq 0 ]]; then
        echo "No-dynamic guard violations:"
      fi
      echo "  [${titles[$i]}] $line"
      violations=$((violations + 1))
    fi
  done
done <<< "$matches"

if [[ $violations -gt 0 ]]; then
  echo "Total no-dynamic guard violations: $violations"
  exit 1
fi

echo "No-dynamic guard passed."
