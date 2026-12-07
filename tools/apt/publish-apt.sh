#!/usr/bin/env bash
# Builds a signed flat apt repository from .deb files and publishes it as ONE GitHub Release.
#
#   ./publish-apt.sh --repo USER/REPO --key FINGERPRINT [--debs DIR] [--tag apt-resolute]
#   ./publish-apt.sh --out ./repo --no-upload --key FINGERPRINT        # build only (local test)
#
# Needs: dpkg-dev gnupg gzip coreutils  (+ gh for upload:  https://cli.github.com , run `gh auth login` once)
set -euo pipefail
REPO=""; KEY=""; DEBS="."; TAG="apt-resolute"; OUT=""; UPLOAD=1; LABEL="Moalgebry OS"
while [ $# -gt 0 ]; do case "$1" in
  --repo) REPO="$2"; shift 2;; --key) KEY="$2"; shift 2;; --debs) DEBS="$2"; shift 2;;
  --tag) TAG="$2"; shift 2;; --out) OUT="$2"; shift 2;; --no-upload) UPLOAD=0; shift;;
  -h|--help) sed -n 2,9p "$0"; exit 0;; *) echo "unknown option: $1"; exit 1;; esac; done
[ -n "$OUT" ] && OUT=$(realpath -m "$OUT")
for t in dpkg-scanpackages gpg gzip sha256sum md5sum; do command -v $t >/dev/null || { echo "missing tool: $t (sudo apt install dpkg-dev gnupg)"; exit 1; }; done
[ -n "$KEY" ] || { echo "--key FINGERPRINT is required (see make-key.sh)"; exit 1; }
if [ "$UPLOAD" = 1 ]; then command -v gh >/dev/null || { echo "gh not found: https://cli.github.com"; exit 1; }; [ -n "$REPO" ] || { echo "--repo USER/REPO is required"; exit 1; }; fi

WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
# 1) collect debs. File names are made URL-safe ( ~ + : -> . ) and the index is generated AFTER renaming,
#    so the Filename: lines always match what is uploaded, whatever GitHub does with special characters.
n=0
while IFS= read -r f; do
  s=$(basename "$f" | sed 's/[^A-Za-z0-9._-]/./g')
  if [ -e "$WORK/$s" ]; then cmp -s "$f" "$WORK/$s" || { echo "two different files map to $s"; exit 1; }; continue; fi
  cp "$f" "$WORK/$s"; n=$((n+1))
done < <(find "$DEBS" -type f -name '*.deb' -not -path '*/obj/*' | sort)
[ "$n" -gt 0 ] || { echo "no .deb files found under $DEBS"; exit 1; }
[ "$n" -le 950 ] || { echo "$n files: a GitHub release holds at most 1000 assets. Prune old versions or split the repo."; exit 1; }
find "$WORK" -name '*.deb' -size +2000M | grep . && { echo "a file is over the 2 GiB per-asset limit"; exit 1; } || true

# 2) index (Filename: without the leading ./ so the URL is exactly <release>/<file>)
cd "$WORK"
dpkg-scanpackages --multiversion . /dev/null 2>/dev/null | sed 's#^Filename: \./#Filename: #' > Packages
[ -s Packages ] || { echo "dpkg-scanpackages produced an empty index"; exit 1; }
gzip -9 -n -c Packages > Packages.gz
ARCHS=$(awk '/^Architecture:/{print $2}' Packages | sort -u | tr '\n' ' ' | sed 's/ $//')

# 3) Release
{
  echo "Origin: $LABEL"; echo "Label: $LABEL"; echo "Description: $LABEL package repository"
  echo "Date: $(LC_ALL=C date -Ru)"; echo "Architectures: $ARCHS"
  echo "MD5Sum:";  for f in Packages Packages.gz; do printf ' %s %16d %s\n' "$(md5sum "$f" | cut -d' ' -f1)" "$(stat -c %s "$f")" "$f"; done
  echo "SHA256:";  for f in Packages Packages.gz; do printf ' %s %16d %s\n' "$(sha256sum "$f" | cut -d' ' -f1)" "$(stat -c %s "$f")" "$f"; done
} > Release

# 4) sign (set GPG_PASSPHRASE to avoid the prompt, e.g. in CI)
G=(gpg --batch --yes --local-user "$KEY"); [ -n "${GPG_PASSPHRASE:-}" ] && G+=(--pinentry-mode loopback --passphrase "$GPG_PASSPHRASE")
"${G[@]}" --armor --detach-sign -o Release.gpg Release
"${G[@]}" --clearsign -o InRelease Release
echo "built: $n packages, architectures: $ARCHS"

# 5) local output
if [ -n "$OUT" ]; then mkdir -p "$OUT"; cp -f ./*.deb Packages Packages.gz Release Release.gpg InRelease "$OUT"/; echo "repo written to $OUT"; fi
[ "$UPLOAD" = 1 ] || exit 0

# 6) upload: packages first, index LAST (so clients never see an index that points to missing files)
gh release view "$TAG" -R "$REPO" >/dev/null 2>&1 || gh release create "$TAG" -R "$REPO" --title "$LABEL apt repository ($TAG)" --notes "Signed flat apt repository. Do not download files by hand."
mapfile -t DEBFILES < <(ls *.deb)
gh release upload "$TAG" -R "$REPO" --clobber "${DEBFILES[@]}"
gh release upload "$TAG" -R "$REPO" --clobber Packages Packages.gz Release Release.gpg InRelease
# remove assets that are no longer part of the repo
gh release view "$TAG" -R "$REPO" --json assets -q '.assets[].name' | while read -r a; do
  [ -e "$a" ] || { echo "removing stale asset $a"; gh release delete-asset "$TAG" "$a" -R "$REPO" -y; }
done
echo
echo "Published. Your apt source line:"
echo "  deb [signed-by=/usr/share/keyrings/anduinos-archive-keyring.gpg] https://github.com/$REPO/releases/download/$TAG ./"
