#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
source "$ROOT_DIR/tool/lib/search.sh"

ALLOWED_IMPORT_PATHS_REGEX='^lib/core/firestore/|^lib/core/di/injection_module\.dart$'

violations=0

patterns=(
  "import 'package:cloud_firestore/cloud_firestore.dart';"
  "FirebaseFirestore.instance"
  "\\.collection\\("
  "collection:[[:space:]]*['\"]"
  "firestoreClient\\.(getById|setDoc|updateDoc|deleteDoc|addDoc)\\([[:space:]]*['\"]"
)
titles=(
  "direct import"
  "direct instance"
  "raw collection call"
  "raw collection literal"
  "raw collection literal"
)

matches="$(search "$(any_of "${patterns[@]}")" lib)"
while IFS= read -r line; do
  file="${line%%:*}"
  if [[ -z "$line" || "$file" =~ $ALLOWED_IMPORT_PATHS_REGEX ]]; then
    continue
  fi
  text="${line#*:*:}"
  for i in "${!patterns[@]}"; do
    if [[ "$text" =~ ${patterns[$i]} ]]; then
      if [[ $violations -eq 0 ]]; then
        echo "Firestore guard violations:"
      fi
      echo "  [${titles[$i]}] $line"
      violations=$((violations + 1))
    fi
  done
done <<< "$matches"

if [[ $violations -gt 0 ]]; then
  echo "Total Firestore guard violations: $violations"
  exit 1
fi

echo "Firestore guard passed."
