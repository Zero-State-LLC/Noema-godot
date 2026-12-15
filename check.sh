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
for test in projection browser_fixture scene replay inspect elevation institution industry fabrication workshop_audio; do
    run "$test" --script "tests/${test}_test.gd"
    grep 'failures = 0' "build/$test.log"
done
for platform in Web Linux Windows macOS; do
    run "$platform" --export-release "$platform"
done
cp watch-feed.js build/web/
grep -Fq '<script src="./watch-feed.js"></script>' build/web/index.html
grep -q 'GODOT_THREADS_ENABLED = false' build/web/index.html
unzip -tq build/macos/noema.zip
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
