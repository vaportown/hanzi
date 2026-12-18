"""Render the real Hanzi views on a dedicated, headless iOS simulator."""

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
os.environ.setdefault("NotificationTimeoutSeconds", "1200")
xcode = Path("/Applications/Xcode.app/Contents/Developer")
if xcode.exists():
    os.environ.setdefault("DEVELOPER_DIR", str(xcode))


def run(*cmd, timeout=80):
    return subprocess.run(cmd, text=True, stdout=subprocess.PIPE, timeout=timeout, check=True).stdout.strip()


def sim(*args, timeout=80):
    return run("xcrun", "simctl", *args, timeout=timeout)


def runtime():
    available = []
    for r in json.loads(sim("list", "runtimes", "-j"))["runtimes"]:
        if r["isAvailable"] and r["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-"):
            version = tuple(map(int, r["version"].split(".")))
            if version[0] >= 17:
                phones = [d["identifier"] for d in r.get("supportedDeviceTypes", [])
                          if re.search(r"DeviceType\.iPhone-(?:1[5-9]|2\d)$", d["identifier"])]
                available.append((version, max(phones, default="com.apple.CoreSimulator.SimDeviceType.iPhone-15"), r["identifier"]))
    if not available:
        raise SystemExit("Install an iOS 17+ Simulator runtime on this dedicated runner.")
    return max(available)[1:]


def build(derived):
    run("bash", "Scripts/generate.sh")
    cmd = ["xcodebuild", "-project", "Hanzi.xcodeproj", "-scheme", "Hanzi", "-configuration", "Debug",
           "-derivedDataPath", derived, "-destination", "generic/platform=iOS Simulator",
           "-onlyUsePackageVersionsFromResolvedFile", "-jobs", "4", "ARCHS=" + os.uname().machine, "build"]
    out = derived / "walk-build.log"
    derived.mkdir(exist_ok=True, parents=True)
    with out.open("w") as log:
        result = subprocess.run(cmd, stdout=log, stderr=subprocess.STDOUT, timeout=1000)
    if result.returncode:
        errors = [s[:300] for s in out.read_text().splitlines() if "error:" in s]
        raise SystemExit("\n".join(errors[:20]) or out.read_text()[-1800:])
    return derived / "Build/Products/Debug-iphonesimulator/Hanzi.app"


def fresh(path, started):
    # A reused simulator may still contain the previous run while iOS launches.
    try:
        return path.stat().st_mtime_ns >= started
    except FileNotFoundError:
        return False


def record(device, app, target):
    sim("install", device, app, timeout=240)
    container = Path(sim("get_app_container", device, "town.vapor.hanzi", "data"))
    proof = container / "Library/Application Support/Rehearsal/Checkpoints"
    photo = ["-check-photo"] if os.environ.get("HANZI_CHECK_PHOTO") == "1" else []
    started = time.time_ns()
    sim("launch", "--terminate-running-process", device, "town.vapor.hanzi",
        "-hanzi-walk", "-clear-example", "-render-walk", *photo, timeout=100)
    deadline = time.monotonic() + 255
    while time.monotonic() < deadline:
        if fresh(proof / "failed", started):
            raise SystemExit("Walk failed at " + (proof / "failed").read_text()[:180])
        if fresh(proof / "done", started):
            break
        time.sleep(1)
    else:
        raise SystemExit("Timed out waiting for the simulated reader. Check the simulator runtime and crash report.")
    target.mkdir(parents=True, exist_ok=True)
    steps = json.loads((ROOT / "ra.journeys.json").read_text())["journeys"]["follow-the-rice"]["steps"]
    for step in steps:
        path = proof / step["image"]
        if not fresh(path, started):
            raise SystemExit("Stale screenshot " + path.name)
        data = path.read_bytes()
        if data[:8] != b"\x89PNG\r\n\x1a\n" or len(data) < 16000:
            raise SystemExit("Invalid screenshot " + path.name)
        shutil.copy(path, target / path.name)
    if (target / "02-food.png").read_bytes() == (target / "03-sound.png").read_bytes():
        raise SystemExit("Tapping another component did not change the reading")
    if photo:
        print("Vision recognized the generated menu and paired both prices.")
    print(f"Checked {len(steps)} screenshots in {target}")


def main():
    target = Path(os.environ.get("RA_WALK_DIR", ".ra/checkpoints")).resolve()
    app = build(Path(os.environ.get("HANZI_DERIVED", ".build/Walk")).resolve())
    device = os.environ.get("HANZI_WALK_DEVICE")
    if device:
        # A local contributor may reuse the walk's own isolated simulator.
        devices = json.loads(sim("list", "devices", "-j"))["devices"]
        if not any(d["udid"] == device and d["state"] == "Booted" and d["name"].startswith("Hanzi ")
                   for group in devices.values() for d in group):
            raise SystemExit("HANZI_WALK_DEVICE must identify a booted, dedicated Hanzi simulator.")
        record(device, app, target)
        return
    model, system = runtime()
    device = sim("create", "Hanzi " + uuid.uuid4().hex[:10], model, system)
    try:
        # Wait for first boot migrations as well as SpringBoard. A device can be
        # listed as Booted by simctl long before it is ready to install an app.
        sim("bootstatus", device, "-b", timeout=540)
        record(device, app, target)
    finally:
        try:
            sim("shutdown", device, timeout=90)
        finally:
            sim("delete", device, timeout=90)


if __name__ == "__main__":
    main()
