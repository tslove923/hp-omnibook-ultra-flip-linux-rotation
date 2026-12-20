# Auto-rotation on the HP OmniBook Ultra Flip 14t-fh000

A fresh-install runbook for **Arch / Omarchy, Hyprland and Intel Lunar Lake**.
Two independent failures looked like one broken accelerometer. Fix them in order.

| Symptom | What fixed it here |
| --- | --- |
| Only proximity sensors; `ISH loader: cmd 2 failed 10` | Use HP’s **extension** image, not the base image with the same firmware version. |
| Rotation works for a second, then snaps back | Give the undocked laptop its own **Auto** profile. Stop the competing rotation script. |
| Sensor reports a turn but the screen stays still in laptop mode | Fold the keyboard back into tablet mode before testing. |

Tested on HP board **8CDE**, ISH **8086:a845**, kernel **7.2.15-1-omarchy**,
Hyprland **0.56.2**, iio-sensor-proxy **3.9**, hyprmoncfg **1.28.0**.
This is one verified configuration, not a claim that every SKU needs an override.
No Windows partition, firmware redistribution or BIOS flash required.

## 1. Check stock Linux first

On a fully updated Arch installation:

```bash
sudo pacman -S --needed iio-sensor-proxy
lspci -nnk | grep -i -A3 'sensor hub'
sudo journalctl -k -b | grep -Ei 'intel_ish_ipc|ISH loader|hid-sensor-hub'
cat /sys/bus/iio/devices/iio:device*/name
monitor-sensor --accel
```

Run the last command in the active desktop session. Turn the machine, then
press Ctrl+C. **If orientation changes are reported, skip to step 3.**
If you have an accelerometer but no events, check the proxy and active session
before replacing firmware. A lone `prox` on this machine came from the camera,
not an accelerometer. IIO device numbers can change.

## 2. Recover a missing sensor hub

Credit: [aarch-angel’s OmniBook 14-fh0xxx guide](https://github.com/aarch-angel/HP-Omnibook-Ultra-Flip-14-fh0xxx-Linux#auto-rotation)
identified the HP package and extension. Read that first for the manual method.
It credits [dantmnf’s Zenbook work](https://github.com/dantmnf/zenbook-s14-ux5406sa-linux).
The [Linux ISH loader](https://github.com/torvalds/linux/blob/master/drivers/hid/intel-ish-hid/ishtp/loader.c)
is the reference for firmware selection.

### The same-version trap

HP SoftPaq **SP172652** contains both of these under `src/Driver/`:

| Image | Bytes | Result on this board |
| --- | ---: | --- |
| `IshHeci/FWImage/0003/ishS_SI_5.8.0.7729.bin` | 1,051,136 | Same bytes as the base image we extracted from Windows. Correct DMI filename, but start failed with status 10. |
| `IshHeciExtensionTemplate/FWImage/0003/ishC_SI_20260309.bin` | 838,144 | Loaded successfully. Base **5.8.0.7729**, project **1.0.0.13417**. |

The first log line names the file the driver tried. It does **not** prove
the image booted. Status 10 alone does not diagnose a signing problem.
After a failed start, our unbind/rebind attempts timed out waiting for hardware;
those were not valid tests of replacement files. Use a full shutdown instead.

### Extract without running the Windows installer

From a clone of this repository, in Bash, as your normal user:

```bash
sudo pacman -S --needed curl 7zip python
work=$(mktemp -d)
curl -fL https://ftp.hp.com/pub/softpaq/sp172501-173000/sp172652.exe -o "$work/sp172652.exe"
image=$(bash ./extract.sh "$work/sp172652.exe" "$work") && sha256sum "$image"
```

**Stop on any error.** The [helper](extract.sh) checks the pinned package
and extracted image hashes, checks board and product, and writes only to the
output directory. Hashes record what was tested, not an independent HP signature.
If HP changes the package, investigate rather than bypassing the checks.

The name is `ish_lnlm_` followed by four lowercase, zero-padded CRC32 values
for **sys_vendor, product_family, product_name, product_sku**, in that order,
and `.bin`. Use the actual DMI bytes without the trailing newline. Our
14t-fh000 differs from the example in the upstream guide. Don't paste another
SKU’s filename, rename a random generic image, or install seven fallback copies.

Expected SHA-256 of the extracted image:

```text
4041198cddf5a712306339de7ec417d46363338f12a5b3a933aed555e72f02b9
```

### Install only the exact override

In the same terminal, after checking the digest:

```bash
install_ish() {
    local src=$1 dst
    [[ -f "$src" && ${src##*/} == ish_lnlm_*.bin ]] || return 1
    dst="/usr/lib/firmware/updates/intel/ish/${src##*/}"
    for candidate in "$dst" "$dst.zst" "$dst.xz"; do
        if [[ -e "$candidate" || -L "$candidate" ]]; then
            echo "Existing override: $candidate — inspect and back it up first." >&2
            return 1
        fi
    done
    sudo install -D -m 0644 -- "$src" "$dst" &&
        cmp -- "$src" "$dst" && printf 'Installed: %s\n' "$dst"
}
install_ish "$image"
```

Record the printed path. This leaves packaged files under
`/usr/lib/firmware/intel/ish/` untouched. If an old compressed override is
present, compare its **decompressed** bytes, not the hash of the archive.
Our earlier failed experiments left compressed copies; the working installation
loaded the raw 838,144-byte image. A clean install needs just that one file.

**Early boot:** Our Omarchy unified kernel image contained neither the ISH
driver nor this firmware, so we did not rebuild it. Inspect your actual boot
image with `sudo lsinitcpio /path/to/your/image | grep -E 'intel_ish_ipc|ish_lnlm'`.
If ISH starts in the initramfs, include the exact override there and rebuild
using your distribution’s normal boot-image tooling (e.g. `sudo mkinitcpio -P`
on a standard mkinitcpio preset setup). Verify the resulting image.

**Shut down completely, then power on.** Repeat step 1. Our successful boot:

```text
ISH loader: load firmware: intel/ish/ish_lnlm_12128606_e0c3b2ba_9328babb_d3baf944.bin
ISH loader: firmware loaded. size:838144
ISH loader: FW base version: 5.8.0.7729
ISH loader: FW project version: 1.0.0.13417
```

Linux now exposed `accel_3d`, `gyro_3d`, `hinge` and other sensors. If no
accelerometer appears, stop here: compositor settings cannot fix a missing sensor.

## 3. Make rotation stick in Hyprland

We used [crmne/hyprmoncfg](https://github.com/crmne/hyprmoncfg), not a custom
daemon in the final setup. See its [2-in-1 guide](https://github.com/crmne/hyprmoncfg/blob/v1.28.0/docs/_guide/two-in-one.md)
and [profile matching documentation](https://hyprmoncfg.dev/daemon/).
If you already have a working rotation manager, don't add a second one.

**What went wrong:** With only the laptop panel connected, our docked profile
still scored **70** because it included that panel. A custom listener rotated
the display; roughly a second later the profile daemon reapplied a fixed
landscape layout at the dock’s coordinates. The logs also showed position
verification failures. The sensor was fine. Merely unlocking rotation didn't
make a fixed profile automatic.

1. Back up existing Hyprland and monitor profiles. Disconnect all external
   displays. Put the laptop upright in normal landscape.
2. Install hyprmoncfg if missing (Arch AUR example below). Let it own monitor
   configuration; it can add an include to Hyprland. Disable any other rotation
   listener. Our old unit was `hypr-autorotate.service`; this is not a required
   package or a service to create on a fresh install.

```bash
yay -S hyprmoncfg-bin
# Only if you have our old custom service:
# systemctl --user disable --now hypr-autorotate.service
systemctl --user daemon-reload
systemctl --user enable --now hyprmoncfgd
hyprmoncfg status
hyprmoncfg rotation status
```

3. In `hyprmoncfg` or its Omarchy panel, create a **laptop-only** profile
   named `laptop-auto`. Set the internal panel to position **0,0**, upright
   **Normal**, then **Rotation → Auto**. Save and confirm the preview.
   Keep docked profiles separate. If Auto is missing, verify step 1, then
   restart `hyprmoncfgd` after installing the sensor proxy.
4. Our actual CLI route was `hyprmoncfg save laptop-auto` while undocked,
   then editing the **single internal output** in
   `~/.config/hyprmoncfg/profiles/laptop-auto.json` to match the fields below.
   This is an excerpt, **not** a replacement profile. Retain detected identifiers,
   mode and workspace settings. Scale 1.6 was our preference, not a requirement.

```json
{"name":"eDP-1","x":0,"y":0,"scale":1.6,"transform":0,"rotation_auto":true}
```

If using the CLI route instead of the UI, run `hyprmoncfg apply laptop-auto`
and confirm the preview. We restarted the daemon to verify automatic selection:

```bash
systemctl --user restart hyprmoncfgd
hyprmoncfg status
hyprmoncfg rotation status
journalctl --user -b -u hyprmoncfgd -n 30 --no-pager
hyprctl configerrors
```

### Acceptance test

Our undocked profile scored **100**. The important check is that the daemon
actually selects the laptop profile. It may say **paused while folded as a
laptop**: that is intentional. Fold the keyboard back into tablet mode, turn
sideways and hold for at least 10 seconds. In another terminal:

```bash
for i in {1..6}; do
    hyprmoncfg rotation status
    hyprctl -j monitors | jq -c '.[] | select(.name=="eDP-1") | [.transform,.x,.y]'
    sleep 2
done
```

Install `jq` if needed. We saw **turned 90°** and `[1,0,0]` for all six
samples. Return upright, try the other side, check touch and pen at the
corners, then dock and undock. Those last checks are recommendations, not
claims that every configuration was tested. If a turn snaps back, watch
`journalctl --user -fu hyprmoncfgd` for the profile being reapplied before
changing firmware. If locked, use `hyprmoncfg rotation unlock`.

## Rollback

- **Desktop only:** In the laptop profile set Rotation to Normal instead of
  Auto. To leave hyprmoncfg entirely, disable its user service and use
  `hyprmoncfg unmanage` to hand control back to Hyprland. Restore only the
  previous settings you changed.
- **Firmware only:** Remove just the exact raw file printed by the install
  step, restore any prior override you backed up, rebuild early boot images
  if applicable, then power off and back on. Never delete the firmware tree.
  When trying newer stock firmware, remember that a local override can mask it.
