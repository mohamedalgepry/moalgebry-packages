#!/usr/bin/env bash
# Offline self-test of the whole chain: fake .debs -> signed repo -> real `apt-get update/download` against localhost.
# Uses a throw-away key and temp dirs; touches nothing on your system.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); T=$(mktemp -d); export GNUPGHOME=$T/gnupg; mkdir -p "$GNUPGHOME" "$T/debs"; chmod 700 "$GNUPGHOME"
trap 'kill $(cat $T/http.pid 2>/dev/null) 2>/dev/null || true; rm -rf "$T"' EXIT
mk(){ d=$T/p-$1; mkdir -p $d/DEBIAN; printf "Package: $1\nVersion: $2\nArchitecture: $3\nMaintainer: t <t@example.com>\nDescription: test $1\n" > $d/DEBIAN/control; dpkg-deb --build $d "$T/debs/$1_$2_$3.deb" >/dev/null; }
mk moa-test "1:1.0~rc1+b2-1" all; mk moa-two "2.1-1+resolute" amd64
gpg --batch --passphrase '' --quick-generate-key "Selftest <t@example.com>" rsa4096 sign 1d >/dev/null 2>&1
FPR=$(gpg --list-keys --with-colons t@example.com | awk -F: '/^fpr:/{print $10; exit}'); gpg --export "$FPR" > "$T/key.gpg"
"$HERE/publish-apt.sh" --debs "$T/debs" --key "$FPR" --out "$T/srv/releases/download/apt-resolute" --no-upload
( cd "$T/srv" && python3 -m http.server 8099 >/dev/null 2>&1 & echo $! > "$T/http.pid" ); sleep 1
mkdir -p $T/a/state/lists/partial $T/a/cache/archives/partial $T/a/s.d; touch $T/a/status $T/a/sources.list
printf 'Dir::State "%s/a/state";\nDir::State::status "%s/a/status";\nDir::Cache "%s/a/cache";\nDir::Etc::sourcelist "%s/a/sources.list";\nDir::Etc::sourceparts "%s/a/s.d";\nAPT::Architecture "amd64";\nAPT::Architectures "amd64";\n' $T $T $T $T $T > $T/a/apt.conf
printf 'Types: deb\nURIs: http://127.0.0.1:8099/releases/download/apt-resolute\nSuites: ./\nSigned-By: %s/key.gpg\n' $T > $T/a/s.d/t.sources
export APT_CONFIG=$T/a/apt.conf
apt-get update 2>&1 | tail -3
mkdir -p $T/dl && cd $T/dl && apt-get download moa-test moa-two 2>&1 | grep -v '^W:' | tail -2
ls "$T/dl" | grep -q moa-two && echo "SELFTEST OK: signed repo is readable by apt and packages download correctly"
