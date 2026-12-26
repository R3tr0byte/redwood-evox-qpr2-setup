#!/usr/bin/env bash
#
# Build Evolution X 17 QPR2 (Unofficial) for redwood with the 7.3 Suvkernel tree.
#
# Run from the root of the configured Evolution X tree:
#   bash ~/redwood-evox-qpr2-setup/build.sh
#
# Optional environment:
#   LOG=/tmp/redwood-build.log
#   ROM_TREE=/path/to/evox   if not running from the tree root
#
set -euo pipefail

die() { echo "build: $*" >&2; exit 1; }

if [ -n "${ROM_TREE:-}" ]; then
    cd "$ROM_TREE"
fi

[ -f build/envsetup.sh ] || die "run this from the root of the configured Evolution X tree (or set ROM_TREE)"
[ -f device/xiaomi/redwood/lineage_redwood.mk ] || die "redwood device tree missing; run setup.sh first"
[ -f device/xiaomi/redwood-kernel-7.3/Image ] || die "redwood 7.3 kernel tree missing; run setup.sh first"
[ -f device/xiaomi/redwood/suvparts/SuvParts.apk ] || die "SuvParts missing; run setup.sh first"

KEYS=vendor/evolution-priv/keys
[ -L "$KEYS" ] && die "$KEYS is a symlink; setup.sh installs a real key directory"
for f in keys.mk releasekey.pk8 releasekey.x509.pem avb.pem Android.bp; do
    [ -f "$KEYS/$f" ] || die "missing $KEYS/$f; run setup.sh first"
done
key_count=$(find "$KEYS" -type f | wc -l)
[ "$key_count" -ge 100 ] || die "only $key_count key files in $KEYS; run setup.sh again"

grep -q 'TARGET_PROVIDES_WFD := true' device/xiaomi/redwood/lineage_redwood.mk ||
    die "WFD flag missing; run setup.sh first"
grep -q 'SuvParts' device/xiaomi/redwood/device.mk ||
    die "SuvParts not configured; run setup.sh first"

LOG=${LOG:-/tmp/redwood-build.log}

echo "==> Building Evolution X for redwood"
echo "    log: $LOG"
echo "    keys: $key_count files in $KEYS"

source build/envsetup.sh
lunch lineage_redwood-user

set -o pipefail
if ! m evolution 2>&1 | tee "$LOG"; then
    die "build failed; see $LOG"
fi

OUT=out/target/product/redwood
zip=$(ls -t "$OUT"/EvolutionX-*.zip 2>/dev/null | head -n 1 || true)
[ -n "$zip" ] || die "build finished but no EvolutionX zip found in $OUT"

echo "==> Build finished"
echo "    zip: $zip"
ls -lh "$zip"
[ -f "$zip.sha256sum" ] && cat "$zip.sha256sum"
echo "    json: $OUT/redwood.json"
