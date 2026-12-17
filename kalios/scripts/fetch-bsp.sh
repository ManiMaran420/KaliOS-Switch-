#!/usr/bin/env bash
# Download pinned upstream .debs and extract data only. No package scripts run.
set -Eeuo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
out="${1:-$repo/inputs/bsp-download}"
if [[ -e "$out" ]]; then echo "Refusing existing output: $out" >&2; exit 1; fi
mkdir -p "$out/debs" "$out/extracted"
base=https://theofficialgman.github.io/l4t-debs
while IFS=$'\t' read -r name version sha path; do
  [[ "$name" == \#* || -z "$name" ]] && continue
  [[ "$name" =~ ^[a-z0-9-]+$ && "$sha" =~ ^[a-f0-9]{64}$ && "$path" == pool/noble/* && "$path" != *..* ]]
  file="$out/debs/$name.deb"
  curl --fail --location --retry 3 --proto '=https' --proto-redir '=https' --tlsv1.2 -o "$file" "$base/$path"
  printf '%s  %s\n' "$sha" "$file" | sha256sum --strict -c -
  [[ "$(dpkg-deb -f "$file" Package)" == "$name" ]]
  [[ "$(dpkg-deb -f "$file" Version)" == "$version" ]]
  arch="$(dpkg-deb -f "$file" Architecture)"
  [[ "$arch" == arm64 || "$arch" == all ]]
  mkdir "$out/extracted/$name"
  dpkg-deb -x "$file" "$out/extracted/$name"
  dpkg-deb -I "$file" > "$out/$name-control.txt"
  dpkg-deb -c "$file" > "$out/$name-files.txt"
done < "$repo/config/bsp-lock.tsv"
printf 'Data extracted into %s. Maintainer scripts were NOT executed.\n' "$out"
