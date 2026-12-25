#!/usr/bin/env bash
# Point execution-environment.yml at the awxkit wheel and the awx.awx
# collection of a Belfry release, with their SHA-256 checksums.
#
#   tools/pin-belfry-release.sh 1.4.0
#
# The files are downloaded from the release, checked against their build
# provenance attestation (gh attestation verify) and against the release's
# SHA256SUMS, and only then written to execution-environment.yml (URLs and
# checksums). The image build verifies the checksums again, so a replaced
# release asset fails the build instead of ending up in the image.
#
# Needs: gh (logged in), sha256sum, sed.

set -euo pipefail

repo=belfry-project/belfry
file="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/execution-environment.yml"

version=${1:-}
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-rc\.[0-9]+)?$ ]] \
  || { echo "usage: $0 X.Y.Z[-rc.N] (no v prefix)" >&2; exit 1; }
py_version=${version/-rc./rc}   # PEP 440: 1.0.0-rc.1 -> 1.0.0rc1

wheel="awxkit-${py_version}-py3-none-any.whl"
collection="awx-awx-${version}.tar.gz"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
gh release download "$version" -R "$repo" -D "$tmp" -p "$wheel" -p "$collection" -p SHA256SUMS

declare -A sum
for f in "$wheel" "$collection"; do
  gh attestation verify "$tmp/$f" --repo "$repo" > /dev/null
  expected=$(awk -v f="$f" '$2 == f {print $1}' "$tmp/SHA256SUMS")
  actual=$(sha256sum "$tmp/$f" | awk '{print $1}')
  if [ -z "$expected" ] || [ "$expected" != "$actual" ]; then
    echo "error: $f does not match SHA256SUMS of release $version" >&2
    exit 1
  fi
  sum[$f]=$actual
  echo "ok: $f $actual"
done

base="https://github.com/${repo}/releases/download/${version}"
sed -i -E \
  -e "s|${base%/*}/[^/ ]+/awxkit-[^ #]+\.whl(#sha256=[0-9a-f]{64})?|${base}/${wheel}#sha256=${sum[$wheel]}|" \
  -e "s|${base%/*}/[^/ ]+/awx-awx-[^ ]+\.tar\.gz|${base}/${collection}|" \
  -e "s|(echo \")[0-9a-f]{64}( +/tmp/awx-awx\.tar\.gz\")|\1${sum[$collection]}\2|" \
  "$file"
git -C "$(dirname "$file")" diff --stat -- "$file" || true
