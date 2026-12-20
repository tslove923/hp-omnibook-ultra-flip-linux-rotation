#!/usr/bin/env bash
# Extract one known HP image to a user directory. Never writes system firmware.
set -euo pipefail
if (( $# != 2 )); then
    echo 'Usage: bash extract.sh /path/to/sp172652.exe /path/to/output-directory' >&2
    exit 2
fi
pkg=$(realpath -- "$1")
out=$(realpath -- "$2")
[[ -f "$pkg" && -d "$out" ]] || { echo 'Need a package and existing output directory.' >&2; exit 1; }
check() {
    local sum
    sum=$(sha256sum < "$1")
    [[ ${sum%% *} == "$2" ]] || { echo "SHA-256 mismatch: $1" >&2; exit 1; }
}
check "$pkg" afc68c76f3fdc8fef029b488a1d17eb4f9950bdc5347ac4e586d57afdd667024
name=$(python3 - <<'PY'
from pathlib import Path
from zlib import crc32
base = Path('/sys/class/dmi/id')
def dmi(key):
    return (base / key).read_bytes().rstrip(b'\n')
fields = [dmi(k) for k in ('sys_vendor','product_family','product_name','product_sku')]
if (fields[0] != b'HP' or dmi('board_name') != b'8CDE' or
    fields[2] != b'HP OmniBook Ultra Flip Laptop 14t-fh000' or
    not all(fields)):
    raise SystemExit('Not the tested HP 14t-fh000 / 8CDE; refusing to guess.')
print('ish_lnlm_' + '_'.join(f'{crc32(v):08x}' for v in fields) + '.bin')
PY
)
tmp=$(mktemp "$out/.ish.XXXXXXXX")
trap 'rm -f -- "$tmp"' EXIT
7z x -so "$pkg" 'src/Driver/IshHeciExtensionTemplate/FWImage/0003/ishC_SI_20260309.bin' > "$tmp"
check "$tmp" 4041198cddf5a712306339de7ec417d46363338f12a5b3a933aed555e72f02b9
ln -T -- "$tmp" "$out/$name"
printf '%s\n' "$out/$name"
