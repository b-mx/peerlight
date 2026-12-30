#!/bin/bash
# How often Peerlight is installed and downloaded. Needs gh and jq, only the owner can see the traffic.
# The app itself doesn't report anything.
set -euo pipefail

echo "Homebrew installs (public, without people who turned off its analytics)"
for days in 30 90 365; do
    count=$(curl -fsS "https://formulae.brew.sh/api/analytics/install/${days}d.json" \
        | jq -r '[.items[] | select(.formula == "b-mx/tap/peerlight") | .count][0] // "none yet"') || count="not available"
    printf '  %-14s %s\n' "$days days" "$count"
done

echo "Downloads of files attached to releases"
gh api --paginate repos/b-mx/peerlight/releases \
    --jq '.[] | "  \(.tag_name)\t\(if .assets == [] then "no files" else ([.assets[].download_count] | add) end)"' \
    | expand -t 17

echo "GitHub, last 14 days"
for repository in peerlight homebrew-tap; do
    for kind in views clones; do
        count=$(gh api "repos/b-mx/$repository/traffic/$kind" --jq '"\(.count), \(.uniques) unique"' 2>/dev/null) \
            || count="only for the owner"
        printf '  %-22s %s\n' "$repository $kind" "$count"
    done
done
