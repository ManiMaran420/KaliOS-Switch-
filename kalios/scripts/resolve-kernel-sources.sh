#!/usr/bin/env bash
# Resolve public upstream branches to immutable Git objects before compiling.
set -Eeuo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
lock="${1:-$repo/dist/l4s-source-lock.tsv}"
mkdir -p "$(dirname "$lock")"
temp="$(mktemp "$(dirname "$lock")/.source-lock.XXXXXXXX")"
trap 'rm -f -- "$temp"' EXIT
printf '# checkout path\tupstream URL\tcommit SHA\tinput ref\n' > "$temp"
export GIT_TERMINAL_PROMPT=0
resolve() {
  local url="$1" ref="$2" listing sha
  if [[ "$ref" =~ ^[0-9a-f]{40}$ ]]; then printf '%s\n' "$ref"; return; fi
  listing="$(git ls-remote "$url" "refs/heads/$ref" "refs/tags/$ref^{}" "refs/tags/$ref")" || return 1
  sha="$(awk -v branch="refs/heads/$ref" '$2==branch {print $1; exit}' <<< "$listing")"
  [[ -n "$sha" ]] || sha="$(awk -v tag="refs/tags/$ref^{}" '$2==tag {print $1; exit}' <<< "$listing")"
  [[ -n "$sha" ]] || sha="$(awk -v tag="refs/tags/$ref" '$2==tag {print $1; exit}' <<< "$listing")"
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || return 1
  printf '%s\n' "$sha"
}
while IFS=$'\t' read -r dest url ref; do
  [[ "$dest" == \#* || -z "$dest" ]] && continue
  [[ "$dest" =~ ^[A-Za-z0-9._/-]+$ && "$dest" != /* && "$dest" != *..* ]]
  if ! sha="$(resolve "$url" "$ref")"; then
    # Some references use the historical renamed GitLab project path.
    if [[ "$dest" == kernel-4.9 && "$url" == https://gitlab.com/l4t-community/kernel/l4t-kernel-4.9.git ]]; then
      url=https://gitlab.com/l4t-community/kernel/switch-l4t-kernel-4.9.git
      sha="$(resolve "$url" "$ref")" || { echo "Cannot resolve main kernel $ref" >&2; exit 1; }
    else
      echo "Cannot resolve $url $ref" >&2; exit 1
    fi
  fi
  printf '%s\t%s\t%s\t%s\n' "$dest" "$url" "$sha" "$ref" | tee -a "$temp"
done < "$repo/config/l4s-sources.tsv"
[[ "$(grep -vc '^#' "$temp")" == 9 ]]
mv -f -- "$temp" "$lock"
echo "Resolved source lock: $lock"
