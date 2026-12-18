"""Exercise the native spectator as a separate process over atomic local files."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
ENGINE = Path(sys.argv[1]).resolve()
HISTORY = Path(sys.argv[2]).resolve()
FRAMES = sorted(HISTORY.glob("*.json"))
assert len(FRAMES) >= 2


def run(directory):
    path = directory / "watch $trial; frame.json"
    partial = directory / "next.json"
    log = directory / "stdout"

    def publish(body, stale=False):
        partial.write_bytes(body)
        if stale:
            os.utime(partial, (1, 1))
        partial.replace(path)

    def wait_for(expected):
        deadline = time.monotonic() + 4
        while time.monotonic() < deadline:
            lines = [line for line in log.read_text().splitlines() if line.startswith("WATCH_FILE")]
            if lines and lines[-1] == expected:
                return
            time.sleep(0.03)
        raise AssertionError((expected, log.read_text()))

    for invalid in ["relative.json", "https://example.invalid/feed.json", "/dev/null",
                    "res://project.godot", "//share/file.json", "/tmp/../file.json"]:
        result = subprocess.run([ENGINE, "--headless", "--",
                                 "--follow-file", invalid], capture_output=True, timeout=3)
        assert result.returncode == 2, invalid

    with log.open("wb") as stream:
        proc = subprocess.Popen([ENGINE, "--headless", "--",
                                 "--follow-file", str(path)], stdout=stream,
                                stderr=subprocess.STDOUT, cwd=ROOT)
        try:
            wait_for("WATCH_FILE_OFFLINE Missing or unsafe local file")
            for frame in FRAMES:
                body = frame.read_bytes()
                data = json.loads(body)
                publish(body)
                accepted = f"WATCH_FILE seq={data['sequence']} rooms={len(data['rooms'])}"
                wait_for(accepted)
            publish(body)
            time.sleep(0.6)
            assert log.read_text().count(accepted + "\n") == 1
            publish(body, stale=True)
            wait_for("WATCH_FILE_STALE")
            publish(body)
            wait_for("WATCH_FILE_FRESH")
            for bad, reason in [
                (b"{", "Incompatible or unavailable public feed"),
                (FRAMES[0].read_bytes(), "Invalid or outdated sequence or cycle"),
                (json.dumps(dict(data, world_id="different")).encode(), "Unexpected world"),
                (b"x" * (4194304 + 1), "Invalid local file size"),
            ]:
                publish(bad)
                wait_for("WATCH_FILE_OFFLINE " + reason)
                publish(body)
                wait_for(accepted)
            prior = log.read_text().count(accepted + "\n")
            data["agents"] = []
            publish(json.dumps(data).encode())
            time.sleep(0.6)
            assert log.read_text().count(accepted + "\n") == prior + 1
            publish(b"")
            wait_for("WATCH_FILE_OFFLINE Invalid local file size")
            publish(body)
            wait_for(accepted)
            path.unlink()
            path.symlink_to(FRAMES[0])
            wait_for("WATCH_FILE_OFFLINE Missing or unsafe local file")
            publish(body)
            wait_for(accepted)
            path.unlink()
            os.mkfifo(path)
            wait_for("WATCH_FILE_OFFLINE Missing or unsafe local file")
            publish(body)
            wait_for(accepted)
            assert proc.poll() is None
            assert "ERROR:" not in log.read_text(), log.read_text()
            print(f"WATCH_FOLLOW_OK frames={len(FRAMES)} {accepted}")
        finally:
            proc.terminate()
            proc.wait(timeout=5)


with tempfile.TemporaryDirectory(dir=ROOT / "build") as tmp:
    run(Path(tmp))
