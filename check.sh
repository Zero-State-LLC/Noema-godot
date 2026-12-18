#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
engine="${GODOT:-godot}"
engine_version="$("$engine" --version)"
expected_version="${NOEMA_GODOT_VERSION:-}"
if [[ -n "$expected_version" && "$engine_version" != "$expected_version"* ]]; then
    echo "Expected Godot ${expected_version}*, got ${engine_version}" >&2
    exit 1
fi
mkdir -p build/{web,linux,windows,macos}
touch build/.gdignore
run() {
    local name="$1"
    shift
    "$engine" --headless --path . "$@" >"build/$name.log" 2>&1 || { cat "build/$name.log"; return 1; }
    # Some isolated hosts prohibit the editor's optional TCP listener.
    if grep -E 'ERROR:|SCRIPT ERROR' "build/$name.log" | grep -vE '^ERROR: Condition "(_sock == -1|err != OK)" is true\. Returning: (FAILED|ERR_CANT_CREATE)$'; then
        cat "build/$name.log"
        return 1
    fi
    if grep -q 'ERROR:' "build/$name.log"; then
        echo "$name: socket diagnostics in build/$name.log" >&2
    fi
}
node tests/watch-feed.test.mjs
run import --import
for test in projection browser_fixture scene compact_watch resident_batches replay inspect elevation institution industry fabrication workshop_audio repeat_feed facility_kind; do
    run "$test" --script "tests/${test}_test.gd"
    grep 'failures = 0' "build/$test.log"
done
for platform in Web Linux Windows; do
    run "$platform" --export-release "$platform"
done
package_macos() (
    local output="$PWD/build/macos"
    local stage bundle="Noema · WATCH.app"
    stage="$(mktemp -d "$output/.stage.XXXXXX")"
    trap 'rm -rf -- "$stage"' EXIT
    # Godot stages its ZIP export in the system temp directory. Export the app
    # directly to the build volume so that space for the bundle is predictable.
    run macOS --export-release macOS "$stage/$bundle"
    python3 - "$stage" "$bundle" <<'PY'
import os
from pathlib import Path
import plistlib
import sys
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

stage = Path(sys.argv[1])
bundle = stage / sys.argv[2]
contents = bundle / "Contents"
with (contents / "Info.plist").open("rb") as source:
    name = plistlib.load(source)["CFBundleExecutable"]
executable = contents / "MacOS" / name
if not executable.is_file() or not executable.stat().st_size or not os.access(executable, os.X_OK):
    raise SystemExit(f"Missing executable in macOS bundle: {executable}")
with (contents / "Resources" / f"{name}.pck").open("rb") as pack:
    if pack.read(4) != b"GDPC":
        raise SystemExit("Invalid Godot pack in macOS bundle")

with ZipFile(stage / "noema.zip", "w", compression=ZIP_DEFLATED) as archive:
    for path in sorted(bundle.rglob("*")):
        member = path.relative_to(stage).as_posix()
        if path.is_symlink():
            entry = ZipInfo(member)
            entry.create_system = 3
            entry.external_attr = path.lstat().st_mode << 16
            archive.writestr(entry, os.fsencode(os.readlink(path)))
        else:
            archive.write(path, member)
PY
    unzip -tq "$stage/noema.zip"
    mv -f -- "$stage/noema.zip" "$output/noema.zip"
)
package_macos
cp watch-feed.js build/web/
grep -Fq '<script src="./watch-feed.js"></script>' build/web/index.html
grep -q 'GODOT_THREADS_ENABLED = false' build/web/index.html
for artifact in build/web/index.{wasm,pck,html,js} build/linux/noema.x86_64 build/windows/noema.{exe,pck} build/macos/noema.zip; do
    test -s "$artifact"
    wc -c "$artifact"
done
if (( $# )); then
    run timeline --quit-after 3 -- --replay "$@"
    build/linux/noema.x86_64 --headless --quit-after 3 -- --replay "$@" >build/linux-timeline.log
    grep "^WATCH_HISTORY frames=$# " build/linux-timeline.log
    diff -u <(grep '^WATCH_HISTORY ' build/timeline.log) <(grep '^WATCH_HISTORY ' build/linux-timeline.log)
    run history -- --verify-history "$@"
    build/linux/noema.x86_64 --headless -- --verify-history "$@" >build/linux-history.log
    grep "^WATCH_REWOUND frames=$# " build/linux-history.log
    diff -u <(grep '^WATCH_REWOUND ' build/history.log) <(grep '^WATCH_REWOUND ' build/linux-history.log)
    run verify -- --verify "$@"
    build/linux/noema.x86_64 --headless -- --verify "$@" >build/linux-replay.log
    grep '^WATCH_OK ' build/linux-replay.log
    test "$(grep -c '^WATCH_OK ' build/linux-replay.log)" -eq "$#"
    diff -u <(grep '^WATCH_OK ' build/verify.log) <(grep '^WATCH_OK ' build/linux-replay.log)
fi
