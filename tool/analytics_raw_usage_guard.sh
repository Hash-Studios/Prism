#!/usr/bin/env bash

set -euo pipefail

# When given a workspace path (e.g. from tests), cd there first so the search covers the right tree
if [[ -n "${1:-}" ]]; then
  cd "$1"
fi

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/search.sh"

patterns=(
  'analytics\.logEvent\('
  'analytics\.logScreenView\('
  "logEvent\\(name:[[:space:]]*['\"]"
  'package:mixpanel_flutter/mixpanel_flutter\.dart'
  '(^|[^A-Za-z0-9_])mixpanel\.(track|identify|reset|registerSuperProperties|getPeople|set|setOnce)'
  'FirebaseAnalytics\.(instance|observer)|FirebaseAnalyticsObserver\('
)
messages=(
  "Forbidden analytics.logEvent usage detected outside analytics internals:"
  "Forbidden analytics.logScreenView usage detected outside analytics internals:"
  "Forbidden raw event-name literals detected outside analytics internals:"
  "Forbidden direct mixpanel_flutter import detected outside analytics internals:"
  "Forbidden direct Mixpanel client usage detected outside analytics internals:"
  "Forbidden direct Firebase analytics usage detected outside analytics internals:"
)

matches="$(search "$(any_of "${patterns[@]}")" lib test)"
for i in "${!patterns[@]}"; do
  found=''
  while IFS= read -r line; do
    if [[ -n "$line" && ! "$line" =~ ^(lib|test)/core/analytics/ && "${line#*:*:}" =~ ${patterns[$i]} ]]; then
      found+="$line"$'\n'
    fi
  done <<< "$matches"
  if [[ -n "$found" ]]; then
    echo "${messages[$i]}"
    printf '%s' "$found"
    exit 1
  fi
done

echo "analytics_raw_usage_guard passed: no raw analytics event usage found."
