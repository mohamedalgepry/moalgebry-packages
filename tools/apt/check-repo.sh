#!/usr/bin/env bash
# After the first upload: checks that GitHub serves the exact URLs apt asks for.
# usage: ./check-repo.sh USER/REPO [TAG]
set -uo pipefail
R="${1:?usage: check-repo.sh USER/REPO [TAG]}"; TAG="${2:-apt-resolute}"
B="https://github.com/$R/releases/download/$TAG"; ok=1
for p in ./InRelease ./Packages.gz Release.gpg; do
  code=$(curl -s -o /dev/null -L -w '%{http_code}' "$B/$p"); printf '%-14s HTTP %s\n' "$p" "$code"; [ "$code" = 200 ] || ok=0
done
f=$(curl -sL "$B/Packages" | awk '/^Filename:/{print $2; exit}')
if [ -n "$f" ]; then code=$(curl -s -o /dev/null -L -w '%{http_code}' "$B/$f"); printf '%-14s HTTP %s  (first package: %s)\n' "deb file" "$code" "$f"; [ "$code" = 200 ] || ok=0; else echo "could not read Packages"; ok=0; fi
if [ $ok = 1 ]; then echo "OK - apt can use this repo."; else
  echo "FAILED. If only the ./ paths fail, GitHub does not normalise '/./' in URLs: put a thin proxy in front"
  echo "(GitHub Pages redirect, Cloudflare Worker) or move the files to Cloudflare R2 / your own server."; fi
