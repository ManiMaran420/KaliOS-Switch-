#!/usr/bin/env bash
# Run as a normal user in Bash with authenticated gh and sha256sum.
# Keep the verified original ZIPs. Never pass a ZIP directly to a flasher.
set -euo pipefail
repo=ManiMaran420/Vortex-NX
sign_run=51718000196
out=$(mktemp -d ./vortex-inputs.XXXXXXXX)
echo "Working directory: $out"
cd "$out"
while read -r id digest archive; do
  gh api "repos/$repo/actions/artifacts/$id/zip" > "$archive.part"
  printf '%s  %s\n' "$digest" "$archive.part" | sha256sum --strict -c -
  mv "$archive.part" "$archive"
  gh run download "$sign_run" -R "$repo" -n "TEST-signature-$id" -D "proof-$id"
  gh attestation verify "$archive" --repo "$repo" --bundle "proof-$id/signature.json" \
    --predicate-type "https://github.com/$repo/attestations/test-archive/v1" \
    --cert-identity "https://github.com/$repo/.github/workflows/sign-test.yml@refs/heads/test"
done <<'INPUTS'
17790891485 572bf5e8ad258ea507663226ae9c99bd72dbab0a975a092dfb9432a4cf7bd305 kalios-integration-rootfs-ONLY.zip
17790522467 32e879e7c4b7c4cdc224c5cbd4dee84451b5ad23e0adc8910acfbcc01fb336ff hekate-integration-report.zip
17790167166 f42e016073383350b229129a1b49787cb6664aa96331d0a86f85fd87d33aa862 kalios-l4s-kernel-build.zip
INPUTS
echo "Verified all three TEST archives. See kalios/README.md for local assembly. Hardware untested."
