#!/usr/bin/env bash
#
# Set up redwood for Evolution X 17 QPR2 using the 7.3 Suvkernel tree.
#
# Run from the root of a synced Evolution X tree:
#   bash ~/redwood-evox-qpr2-setup/setup.sh
#
# Optional:
#   KEYS_SRC=/path/to/keys   default: ~/keys/redwood
#   UPDATE=1                 fetch/reset existing custom trees to branch tips
#
set -euo pipefail

die() { echo "setup: $*" >&2; exit 1; }
info() { echo "==> $*"; }

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

[ -d .repo ] && [ -f build/envsetup.sh ] ||
    die "run this from the root of a synced Evolution X tree"
[ -f vendor/lineage/config/evolution.mk ] ||
    die "this does not look like an Evolution X tree"
[ -f vendor/lineage/build/tools/createjson.py ] ||
    die "vendor/lineage/build/tools/createjson.py not found"

GH=https://github.com

# path | repo | branch | depth (0 = full history)
REPOS="
device/xiaomi/redwood xiaomi-sm7325-devs/device_xiaomi_redwood seventeen-qpr2 0
device/xiaomi/redwood-kernel-7.3 xiaomi-sm7325-devs/device_xiaomi_redwood-kernel-7.3 main 1
vendor/xiaomi/redwood xiaomi-sm7325-devs/vendor_xiaomi_redwood. seventeen-qpr2 1
vendor/xiaomi/redwood-miuicamera suvojeet-sengupta/redwood_miuicamera seventeen-qpr2 1
hardware/dolby xiaomi-sm7325-devs/hardware_dolby moto/dolby-dolbyvision 1
hardware/xiaomi xiaomi-sm7325-devs/android_hardware_xiaomi seventeen-qpr2 0
hardware/redwood-compat suvojeet-sengupta/android_hardware_redwood_compat seventeen 0
hardware/qcom-caf/sm8350/audio xiaomi-sm7325-devs/android_hardware_qcom_audio seventeen-qpr2-caf-sm8350 0
hardware/qcom-caf/sm8350/display xiaomi-sm7325-devs/android_hardware_qcom_display seventeen-qpr2-caf-sm8450 0
"

clone_repo() {
    local path=$1 repo=$2 branch=$3 depth=$4
    local url="" clone_url

    if [ -e "$path" ]; then
        url=$(git -C "$path" remote get-url origin 2>/dev/null || true)
        case "$url" in
            *"$repo"|*"$repo.git") ;;
            *)
                case "$path" in
                    hardware/qcom-caf/sm8350/audio|hardware/qcom-caf/sm8350/display)
                        echo "    $path: removing default checkout ($url)"
                        rm -rf "$path"
                        ;;
                    *)
                        die "$path exists but is not $repo ($url)"
                        ;;
                esac
                ;;
        esac
    fi

    if [ -e "$path" ]; then
        if [ "${UPDATE:-0}" = 1 ] && [ -e "$path/.git" ]; then
            if [ "$branch" = "main" ] || [ "$depth" = 1 ]; then
                git -C "$path" fetch -q --depth 1 origin "$branch" || true
            else
                git -C "$path" fetch -q origin "$branch" || true
            fi
            if git -C "$path" rev-parse -q --verify FETCH_HEAD >/dev/null 2>&1; then
                git -C "$path" reset -q --hard FETCH_HEAD ||
                    echo "    note: couldn't update $path"
                echo "    $path: updated ($repo $branch)"
            else
                echo "    note: couldn't fetch $path, keeping it as is"
            fi
        else
            echo "    $path: already there, skipped"
        fi
        return
    fi

    mkdir -p "$(dirname "$path")"
    clone_url="$GH/$repo"
    # The vendor repo name literally ends with a dot: use the ..git URL.
    case "$repo" in
        *.) clone_url="$GH/$repo.git" ;;
    esac
    local args=(-q -b "$branch")
    [ "$depth" != 0 ] && args+=(--depth "$depth")
    git clone "${args[@]}" "$clone_url" "$path" ||
        die "couldn't clone $repo ($branch) into $path"
    echo "    $path: cloned $repo ($branch)"
}

info "Cloning the redwood QPR2 trees"
while read -r path repo branch depth; do
    [ -n "$path" ] || continue
    clone_repo "$path" "$repo" "$branch" "$depth"
done <<< "$REPOS"

info "Installing signing keys"
KEYS_SRC=${KEYS_SRC:-$HOME/keys/redwood}
for f in keys.mk releasekey.pk8 releasekey.x509.pem avb.pem; do
    [ -f "$KEYS_SRC/$f" ] ||
        die "missing $KEYS_SRC/$f; upload/extract redwood-keys.tar.gz there first, or set KEYS_SRC"
done

EVO_KEYS=vendor/evolution-priv/keys
if [ -L "$EVO_KEYS" ]; then
    rm -f "$EVO_KEYS"
fi
rm -rf "$EVO_KEYS"
mkdir -p "$EVO_KEYS"
cp -a "$KEYS_SRC/." "$EVO_KEYS/"
chmod 700 vendor/evolution-priv "$EVO_KEYS"
find "$EVO_KEYS" -type d -exec chmod 700 {} +
find "$EVO_KEYS" -type f -exec chmod 600 {} +
echo "    installed $(find "$EVO_KEYS" -type f | wc -l) key files into $EVO_KEYS"
echo "    release key fingerprint:"
openssl x509 -in "$EVO_KEYS/releasekey.x509.pem" -noout -fingerprint -sha256 2>/dev/null |
    sed 's/^/    /' || true

info "Applying device tree configuration"
python3 - <<'PY'
from pathlib import Path
import re

# ---- lineage_redwood.mk ----
p = Path('device/xiaomi/redwood/lineage_redwood.mk')
s = p.read_text()

s = s.replace("# Inherit some common Lineage stuff.\n",
              "# Inherit some common Evolution X stuff\n", 1)

if 'TARGET_PROVIDES_WFD := true' not in s:
    anchor = '$(call inherit-product, device/xiaomi/redwood/device.mk)\n'
    assert anchor in s, 'lineage_redwood.mk: device.mk inherit anchor not found'
    ins = ('# Use the proprietary WFD blobs from vendor/xiaomi/redwood instead of\n'
           '# hardware/lineage/wfd; the vendor blobs already define WfdCommon.\n'
           'TARGET_PROVIDES_WFD := true\n\n') + anchor
    s = s.replace(anchor, ins, 1)

if 'EVO_BUILD_TYPE := Unofficial' not in s:
    block = '''
# Evolution X
EVO_BUILD_TYPE := Unofficial

# Full Google apps, with the Pixel SystemUI and Settings
WITH_GMS := true
TARGET_USES_MINI_GAPPS := false
TARGET_USES_PICO_GAPPS := false

# Side mounted fingerprint, no Quick Tap sensors
TARGET_HAS_UDFPS := false
TARGET_SUPPORTS_QUICK_TAP := false

# Software face unlock (no face HAL on redwood)
TARGET_FACE_UNLOCK_SUPPORTED := true

# Blur stays on, the props in vendor.prop already expect it
TARGET_ENABLE_BLUR := true

# Some packages the tree lists (vendor blobs, Dolby) are not in every build
TARGET_DISABLE_EPPE := true
'''
    if not s.endswith('\n'):
        s += '\n'
    s += block

if 'device/xiaomi/redwood/security/suvkernel' not in s:
    anchor = '$(call inherit-product, vendor/lineage/config/common_full_phone.mk)\n'
    assert anchor in s, 'lineage_redwood.mk: common_full_phone.mk anchor not found'
    ins = anchor + (
        "\n# Trust Suvkernel's signing key in recovery. Must come after\n"
        '# common_full_phone.mk because vendor/evolution-priv/keys/keys.mk\n'
        '# resets PRODUCT_EXTRA_RECOVERY_KEYS.\n'
        'PRODUCT_EXTRA_RECOVERY_KEYS += \\\n'
        '    device/xiaomi/redwood/security/suvkernel\n'
    )
    s = s.replace(anchor, ins, 1)

p.write_text(s)

# ---- device.mk ----
p = Path('device/xiaomi/redwood/device.mk')
s = p.read_text()

block = (
    "\n# Trust Suvkernel's signing key in recovery, so its kernel zips install\n"
    '# without the "Signature verification failed" prompt. Other unsigned zips\n'
    '# still get it. Only the certificate is here; the private key stays on the\n'
    '# kernel build host.\n'
    'PRODUCT_EXTRA_RECOVERY_KEYS += \\\n'
    '    device/xiaomi/redwood/security/suvkernel\n'
)
if block in s:
    s = s.replace(block, '\n', 1)
else:
    s = re.sub(
        r'(?ms)^# Trust Suvkernel.*?PRODUCT_EXTRA_RECOVERY_KEYS \+= \\\n\s*device/xiaomi/redwood/security/suvkernel\n',
        '', s, count=1
    )

if 'SuvParts' not in s:
    anchor = (
        'PRODUCT_COPY_FILES += \\\n'
        '    $(LOCAL_PATH)/parts/privapp-permissions-parts.xml:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/permissions/privapp-permissions-parts.xml\n'
    )
    assert anchor in s, 'device.mk: privapp-permissions-parts anchor not found'
    ins = anchor + (
        '\n# SuvParts, with its root helper, so it works without root\n'
        'PRODUCT_PACKAGES += \\\n'
        '    SuvParts\n'
    )
    s = s.replace(anchor, ins, 1)

p.write_text(s)

# ---- BoardConfig.mk ----
p = Path('device/xiaomi/redwood/BoardConfig.mk')
s = p.read_text()

old = (
    'BOARD_AVB_RECOVERY_KEY_PATH := external/avb/test/data/testkey_rsa2048.pem\n'
    'BOARD_AVB_RECOVERY_ALGORITHM := SHA256_RSA2048\n'
)
new = (
    'BOARD_AVB_KEY_PATH := vendor/evolution-priv/keys/avb.pem\n'
    'BOARD_AVB_ALGORITHM := SHA256_RSA4096\n'
    'BOARD_AVB_RECOVERY_KEY_PATH := $(BOARD_AVB_KEY_PATH)\n'
    'BOARD_AVB_RECOVERY_ALGORITHM := $(BOARD_AVB_ALGORITHM)\n'
)
if 'BOARD_AVB_KEY_PATH := vendor/evolution-priv/keys/avb.pem' not in s:
    assert old in s, 'BoardConfig.mk: AVB recovery key lines not found'
    s = s.replace(old, new, 1)

old2 = (
    'BOARD_AVB_VBMETA_SYSTEM_KEY_PATH := external/avb/test/data/testkey_rsa2048.pem\n'
    'BOARD_AVB_VBMETA_SYSTEM_ALGORITHM := SHA256_RSA2048\n'
)
new2 = (
    'BOARD_AVB_VBMETA_SYSTEM_KEY_PATH := $(BOARD_AVB_KEY_PATH)\n'
    'BOARD_AVB_VBMETA_SYSTEM_ALGORITHM := $(BOARD_AVB_ALGORITHM)\n'
)
if old2 in s:
    s = s.replace(old2, new2, 1)
elif 'BOARD_AVB_VBMETA_SYSTEM_KEY_PATH := $(BOARD_AVB_KEY_PATH)' not in s:
    raise SystemExit('BoardConfig.mk: AVB vbmeta_system key lines not found')

p.write_text(s)
print('device configs updated')
PY

info "Fetching SuvParts v1.12 and source files"
APK=/tmp/SuvParts-1.12.apk
curl -fL --retry 3 -o "$APK" \
    https://github.com/xiaomi-sm7325-devs/SuvParts/releases/download/v1.12/SuvParts-1.12.apk
echo "b37d0e553d1e71b3ccac07f179eb091efaca9144ef55a6ff7c09f8cab469b1df  $APK" |
    sha256sum -c -

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
git clone -q -b seventeen-suvparts --depth 1 \
    https://github.com/xiaomi-sm7325-devs/device_xiaomi_redwood.git \
    "$TMP/suvparts-src" ||
    die "couldn't clone seventeen-suvparts source"

DEV=device/xiaomi/redwood
mkdir -p "$DEV/suvparts"
cp "$APK" "$DEV/suvparts/SuvParts.apk"
for f in Android.bp suvpartsd.c suvpartsd.rc default-permissions-suvparts.xml; do
    cp "$TMP/suvparts-src/suvparts/$f" "$DEV/suvparts/$f"
done

info "Installing SuvParts sepolicy"
cat > "$DEV/sepolicy/public/suvkernel.te" <<'EOF'
type sysfs_suvkernel, fs_type, sysfs_type;
type proc_suvkernel, fs_type, proc_type;
EOF

cat > "$DEV/sepolicy/private/file_contexts" <<'EOF'
/(system_ext|system/system_ext)/bin/suvpartsd              u:object_r:suvpartsd_exec:s0
/dev/socket/suvparts                      u:object_r:suvpartsd_socket:s0
/data/misc/suvparts(/.*)?                 u:object_r:suvparts_data_file:s0
EOF

cat > "$DEV/sepolicy/private/suvparts_app.te" <<'EOF'
type suvparts_app, domain;
typeattribute suvparts_app coredomain;

app_domain(suvparts_app)
net_domain(suvparts_app)
priv_app_domain(suvparts_app)

unix_socket_connect(suvparts_app, suvpartsd, su)
allow suvparts_app su:unix_stream_socket { ioctl read write getattr getopt setopt shutdown };
EOF

cat > "$DEV/sepolicy/private/suvpartsd.te" <<'EOF'
# SuvParts root helper: started by init in the permissive su domain.
# Only suvparts_app may connect; suvpartsd.c checks the peer context.
type suvpartsd_exec, system_file_type, exec_type, file_type;
type suvpartsd_socket, file_type, coredomain_socket, mlstrustedobject;
type suvparts_data_file, file_type, data_file_type, core_data_file_type;

domain_auto_trans(init, suvpartsd_exec, su)
EOF

rm -f "$DEV/sepolicy/vendor/suvpartsd.te"

grep -qxF 'user=_app isPrivApp=true name=com.suvkernel.suvparts domain=suvparts_app type=privapp_data_file levelFrom=user' \
    "$DEV/sepolicy/private/seapp_contexts" ||
    echo 'user=_app isPrivApp=true name=com.suvkernel.suvparts domain=suvparts_app type=privapp_data_file levelFrom=user' \
        >> "$DEV/sepolicy/private/seapp_contexts"

if ! grep -q 'sysfs_suvkernel' "$DEV/sepolicy/vendor/genfs_contexts"; then
    cat >> "$DEV/sepolicy/vendor/genfs_contexts" <<'EOF'
genfscon sysfs /module/teo/parameters u:object_r:sysfs_suvkernel:s0
genfscon sysfs /module/camera/parameters/flashlight_ma u:object_r:sysfs_suvkernel:s0
genfscon proc /sys/vm/vfs_cache_pressure u:object_r:proc_suvkernel:s0
genfscon proc /sys/kernel/timer_migration u:object_r:proc_suvkernel:s0
genfscon proc /sys/kernel/sched_pelt_multiplier u:object_r:proc_suvkernel:s0
genfscon proc /sys/kernel/sched_bore u:object_r:proc_suvkernel:s0
EOF
    for pair in 0:a 1:b 2:c 3:d 4:e 5:f; do
        n=${pair%%:*}
        l=${pair##*:}
        base="/devices/platform/soc/1d84000.ufshc/host0/target0:0:0/0:0:0:$n/block/sd$l/queue"
        echo "genfscon sysfs $base/scheduler u:object_r:sysfs_suvkernel:s0" >> "$DEV/sepolicy/vendor/genfs_contexts"
        echo "genfscon sysfs $base/read_ahead_kb u:object_r:sysfs_suvkernel:s0" >> "$DEV/sepolicy/vendor/genfs_contexts"
    done
    echo 'genfscon sysfs /devices/platform/soc/ac0000.qcom,qupv3_1_geni_se/a84000.i2c/i2c-3/3-005a/gain u:object_r:sysfs_suvkernel:s0' \
        >> "$DEV/sepolicy/vendor/genfs_contexts"
fi

info "Patching vendor/lineage/build/tools/createjson.py"
python3 - <<'PY'
from pathlib import Path

p = Path('vendor/lineage/build/tools/createjson.py')
s = p.read_text()

old_url = 'https://sourceforge.net/projects/your_unoffical_sourceforge_project/files/{target_device}/{android_version}/{file_name}/download'
new_url = 'https://sourceforge.net/projects/r3tr0bi8-s-roms/files/Evox%20A17%20QPR2/{file_name}/download'
if old_url in s:
    s = s.replace(old_url, new_url, 1)
elif new_url not in s:
    raise SystemExit('createjson.py: download URL anchor not found')

if 'maintainer = "R3tr0bi8"' not in s:
    start = s.index('    maintainer = ""')
    end_marker = '        extra_images = response_data.get("extra_images", [])\n'
    end = s.index(end_marker) + len(end_marker)
    new = '''    # Unofficial redwood OTA metadata (maintainer is only changed in the OTA JSON)
    maintainer = "R3tr0bi8"
    currently_maintained = True
    oem = "Xiaomi"
    device = "Poco X5 Pro 5G"
    forum = ""
    firmware = ""
    paypal = ""
    github = "R3tr0byte"
    initial_installation_images = ["boot", "dtbo", "vendor_boot"]
    extra_images = []
'''
    s = s[:start] + new + s[end:]

p.write_text(s)
print('createjson.py patched')
PY
python3 -m py_compile vendor/lineage/build/tools/createjson.py

info "Verification"
for d in \
    device/xiaomi/redwood \
    device/xiaomi/redwood-kernel-7.3 \
    vendor/xiaomi/redwood \
    vendor/xiaomi/redwood-miuicamera \
    hardware/dolby \
    hardware/xiaomi \
    hardware/redwood-compat \
    hardware/qcom-caf/sm8350/audio \
    hardware/qcom-caf/sm8350/display
do
    [ -e "$d/.git" ] || die "missing git tree $d"
    echo "    $d -> $(git -C "$d" branch --show-current) @ $(git -C "$d" rev-parse --short HEAD)"
done

[ -f "$DEV/suvparts/SuvParts.apk" ] || die "SuvParts.apk missing"
grep -q 'SuvParts' "$DEV/device.mk" || die "SuvParts missing from device.mk"
grep -q 'TARGET_PROVIDES_WFD := true' "$DEV/lineage_redwood.mk" || die "WFD flag missing"
[ -f "$DEV/sepolicy/public/suvkernel.te" ] || die "SuvParts sepolicy missing"

info "Setup complete"
echo "Build with:"
echo "    bash $SCRIPT_DIR/build.sh"
