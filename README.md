# Redwood Evolution X 17 QPR2 Build Setup

Setup and build scripts for the **Poco X5 Pro 5G (redwood)** Evolution X
Android 17 QPR2 build using the **7.3 Suvkernel** prebuilt tree.

This is the setup used for the 12.6 Unofficial build, with:
- ROM manifest: `Evolution-X/manifest` branch `cnb-q2`
- Device tree: `xiaomi-sm7325-devs/device_xiaomi_redwood` branch `seventeen-qpr2`
- Kernel: `xiaomi-sm7325-devs/device_xiaomi_redwood-kernel-7.3` branch `main`
  (7.3.6-android18-Suvkernel, build 98, KowSU rooted)
- Flavor: full GApps, Pixel SystemUI/Settings, `EVO_BUILD_TYPE := Unofficial`, `user` build
- SuvParts v1.12 preinstalled with the `suvpartsd` root helper
- Signed with your own redwood keys

## Trees used

| Path | Repository | Branch |
|---|---|---|
| `device/xiaomi/redwood` | `xiaomi-sm7325-devs/device_xiaomi_redwood` | `seventeen-qpr2` |
| `device/xiaomi/redwood-kernel-7.3` | `xiaomi-sm7325-devs/device_xiaomi_redwood-kernel-7.3` | `main` |
| `vendor/xiaomi/redwood` | `xiaomi-sm7325-devs/vendor_xiaomi_redwood.` | `seventeen-qpr2` |
| `vendor/xiaomi/redwood-miuicamera` | `suvojeet-sengupta/redwood_miuicamera` | `seventeen-qpr2` |
| `hardware/dolby` | `xiaomi-sm7325-devs/hardware_dolby` | `moto/dolby-dolbyvision` |
| `hardware/xiaomi` | `xiaomi-sm7325-devs/android_hardware_xiaomi` | `seventeen-qpr2` |
| `hardware/redwood-compat` | `suvojeet-sengupta/android_hardware_redwood_compat` | `seventeen` |
| `hardware/qcom-caf/sm8350/audio` | `xiaomi-sm7325-devs/android_hardware_qcom_audio` | `seventeen-qpr2-caf-sm8350` |
| `hardware/qcom-caf/sm8350/display` | `xiaomi-sm7325-devs/android_hardware_qcom_display` | `seventeen-qpr2-caf-sm8450` |

Default LineageOS `hardware/qcom-caf/sm8350/audio` and `display` checkouts
are removed and replaced with the two forks above.

**Do not confuse this with the repository's `evox` / `evox-setup` branches**:
those are for the 6.18 kernel setup, not this 7.3 QPR2 build.

## Prerequisites

- Ubuntu build server with Android 17 build dependencies and `repo`
- Synced Evolution X source tree:
  ```bash
  mkdir -p ~/evox && cd ~/evox
  repo init -u https://github.com/Evolution-X/manifest -b cnb-q2 --git-lfs
  repo sync -c --force-sync --no-clone-bundle --no-tags -j32 --retry-fetches=20
  ```
- Your signing keys extracted on the server at `~/keys/redwood`
  (from `redwood-keys.tar.gz`, 145 files, includes `releasekey.pk8`,
  `releasekey.x509.pem`, `avb.pem`, `keys.mk`). Do **not** commit keys here.
- Write access is not needed on the tree repositories; this repo only holds scripts.

## Usage

From the root of the synced Evolution X tree:

```bash
git clone https://github.com/R3tr0byte/redwood-evox-qpr2-setup.git ~/redwood-evox-qpr2-setup
cd ~/evox
bash ~/redwood-evox-qpr2-setup/setup.sh
bash ~/redwood-evox-qpr2-setup/build.sh
```

`setup.sh` is safe to re-run: existing custom trees are kept, configuration
patches are idempotent, and SuvParts/policies are re-applied.

Optional environment variables:

- `KEYS_SRC=/path/to/keys` — override `~/keys/redwood`
- `UPDATE=1 bash setup.sh` — update already-cloned custom trees to branch tips
- `ROM_TREE=/path/to/evox bash build.sh` — run build from another tree path

### Build options

`build.sh` runs:

```bash
source build/envsetup.sh
lunch lineage_redwood-user
m evolution 2>&1 | tee /tmp/redwood-build.log
```

Soong/Ninja picks its default job count automatically.

The ROM zip is written under `out/target/product/redwood/`.

## `redwood.xml` optional local manifest

`redwood.xml` is included for `repo sync`-based setup instead of manual git
clones. Copy it to `.repo/local_manifests/redwood.xml` **before** the first
`repo sync`. If you used `setup.sh`'s manual clone method and later run
`repo sync`, use this manifest and remove/disable duplicate projects first,
otherwise repo will restore the default LineageOS audio/display projects.

## Signing keys

Keys are copied by `setup.sh` from `~/keys/redwood` into the tree as a real
directory at `vendor/evolution-priv/keys` (never a symlink). The expected
release key SHA-256 fingerprint is:

```text
AC:E0:0D:5D:93:BF:B2:2C:8E:5B:6A:03:B6:2D:24:7A:83:53:7E:24:6C:1A:8D:89:A0:4B:21:60:E4:D7:65:0F
```

## Notes

- ROM zip is about 3.2 GB — upload it to SourceForge, not GitHub releases.
- OTA JSON is published at:
  `https://raw.githubusercontent.com/R3tr0byte/redwood-ota/main/redwood.json`
  with maintainer `R3tr0bi8`.
- The SourceForge upload folder used for 12.6 is `Evox A17 QPR2` under project
  `r3tr0bi8-s-roms`.
