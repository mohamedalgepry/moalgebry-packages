#!/usr/bin/env bash
# Copies the .deb files built for ONE suite into a folder. apkg builds every package for every target suite
# (noble / resolute / stonking); we only publish the one this repo serves.
# usage: collect-debs.sh SEARCH_DIR OUT_DIR [suite=resolute]
set -euo pipefail
SRC="${1:?search dir}"; OUT="${2:?out dir}"; SUITE="${3:-resolute}"
others=$(printf 'noble stonking resolute' | tr ' ' '\n' | grep -vx "$SUITE" | paste -sd'|')
mkdir -p "$OUT"; kept=0; skipped=0
while IFS= read -r f; do
  v=$(dpkg-deb -f "$f" Version)
  # skip a deb when its version or path names another suite and not ours
  if printf '%s %s' "$f" "$v" | grep -qE "$others" && ! printf '%s %s' "$f" "$v" | grep -q "$SUITE"; then skipped=$((skipped+1)); continue; fi
  cp -f "$f" "$OUT/"; kept=$((kept+1)); printf 'keep  %-60s %s\n' "$(basename "$f")" "$v"
done < <(find "$SRC" -type f -name '*.deb' -not -path "$OUT/*" -not -path '*/obj/*' | sort)
echo "collected $kept debs for $SUITE (skipped $skipped for other suites)"
[ "$kept" -gt 0 ] || { echo "no .deb found - did apkg build produce files? try: find . -name '*.deb'"; exit 1; }
