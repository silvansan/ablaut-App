#!/usr/bin/env bash
#
# Fails the build if an iOS pod references a private Apple API that App Review
# rejects under Guideline 2.5.1 (Performance: Software Requirements).
#
# Why this exists: ablaut 0.3.5 (8) was rejected for referencing
#
#     RPSystemBroadcastPickerView.buttonPressed:
#
# No ablaut code calls that. It came from flutter_webrtc 1.4.0, which used the
# private selector to open the ReplayKit screen-broadcast picker — a feature
# ablaut does not use at all. Apple scans the binary's symbols, so a dependency
# bringing in an unused private selector is still a rejection, and the feedback
# arrives after a review cycle rather than from CI.
#
# Upstream fixed it in flutter_webrtc 1.6.0 (#2121). This script makes a
# regression loud and immediate, including one arriving through a transitive
# dependency bump that nobody reviewed.
#
# Run from the `app` directory, after a build has installed the pods.

set -euo pipefail

PODS_DIR="${1:-ios/Pods}"

if [ ! -d "$PODS_DIR" ]; then
  echo "No pods directory at '$PODS_DIR' — run this after an iOS build." >&2
  exit 1
fi

# Each entry is "ClassName:selector". A file is only flagged when it mentions
# both, so an unrelated pod with its own public `buttonPressed` handler does
# not trip the check.
CHECKS=(
  "RPSystemBroadcastPickerView:buttonPressed"
)

failed=0

for check in "${CHECKS[@]}"; do
  class="${check%%:*}"
  selector="${check##*:}"

  # Files that use the class at all. No matches is the normal, healthy case,
  # so an empty result must not end the script under `set -e`.
  candidates="$(grep -rl --include='*.m' --include='*.mm' --include='*.h' \
    --include='*.swift' -- "$class" "$PODS_DIR" 2>/dev/null || true)"

  if [ -z "$candidates" ]; then
    echo "ok: no pod references $class"
    continue
  fi

  class_failed=0
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    if grep -q -- "$selector" "$file"; then
      echo "::error file=${file}::References the private selector" \
        "${class}.${selector}: — App Review rejects this under Guideline" \
        "2.5.1. See docs/IOS_RELEASE.md."
      class_failed=1
      failed=1
    fi
  done <<< "$candidates"

  if [ "$class_failed" -eq 0 ]; then
    echo "ok: pods use $class but not its private ${selector}: selector"
  fi
done

if [ "$failed" -ne 0 ]; then
  echo
  echo "Private Apple API found in the pods. Do not upload this build." >&2
  echo "docs/IOS_RELEASE.md has the dependency floor that keeps it out." >&2
  exit 1
fi

echo "No private Apple APIs found in $PODS_DIR."
