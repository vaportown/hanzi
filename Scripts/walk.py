"""Render the real Hanzi views on a dedicated, headless iOS simulator."""

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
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
    # Read the same checked-in project we distribute. XcodeGen uses the local
    # checkout directory for a package label, which would dirty a clean walk.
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


def report(message):
    print(f"[{time.strftime('%H:%M:%S')}] {message}", flush=True)


def record(device, app, target, *, fresh_device=False):
    report("Installing Hanzi")
    sim("install", device, app, timeout=240)
    container = Path(sim("get_app_container", device, "town.vapor.hanzi", "data"))
    proof = container / "Library/Application Support/Rehearsal/Checkpoints"
    photo = ["-check-photo"] if os.environ.get("HANZI_CHECK_PHOTO") == "1" else []
    started = time.time_ns()
    # Cold, virtualized devices can take longer to launch than a warm local
    # phone. Watch the app's fresh proof directly, independently of simctl's
    # stdout. A simulator child may keep a captured file descriptor open.
    flags = [] if fresh_device else ["--terminate-running-process"]
    report("Launching the reader and checking for fresh evidence")
    command = ["xcrun", "simctl", "launch", *flags, device, "town.vapor.hanzi",
               "-hanzi-walk", "-clear-example", "-render-walk", *photo]
    start = time.monotonic()
    deadline = start + 380
    last_progress = start
    launcher = subprocess.Popen(command, stdout=subprocess.DEVNULL)
    try:
        while time.monotonic() < deadline:
            if fresh(proof / "failed", started):
                raise SystemExit("Walk failed at " + (proof / "failed").read_text()[:180])
            if fresh(proof / "done", started):
                break
            if launcher.poll() not in (None, 0):
                raise SystemExit(f"Simulator launch failed with status {launcher.returncode}")
            if time.monotonic() - last_progress > 75:
                last_progress = time.monotonic()
                count = sum(fresh(path, started) for path in proof.glob("*.png"))
                report(f"Waiting for the app after {int(last_progress - start)} seconds. "
                       f"Launch status {launcher.poll()}, fresh screens {count}.")
            time.sleep(1)
        else:
            raise SystemExit("Timed out waiting for new simulator checkpoints. Check the last progress report.")
    finally:
        if launcher.poll() is None:
            launcher.terminate()
            try:
                launcher.wait(timeout=8)
            except subprocess.TimeoutExpired:
                launcher.kill()
                launcher.wait(timeout=8)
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
    derived = Path(os.environ.get("HANZI_DERIVED", ".build/Walk")).resolve()
    device = os.environ.get("HANZI_WALK_DEVICE")
    if device:
        # A local contributor may reuse the walk's own isolated simulator.
        devices = json.loads(sim("list", "devices", "-j"))["devices"]
        if not any(d["udid"] == device and d["state"] == "Booted" and d["name"].startswith("Hanzi ")
                   for group in devices.values() for d in group):
            raise SystemExit("HANZI_WALK_DEVICE must identify a booted, dedicated Hanzi simulator.")
        record(device, build(derived), target)
        return
    model, system = runtime()
    device = sim("create", "Hanzi " + uuid.uuid4().hex[:10], model, system)
    try:
        report("Starting the private simulator and compiling during its first boot")
        sim("boot", device, timeout=150)
        app = build(derived)
        report("Compiled. Waiting for initial migrations and SpringBoard")
        # Wait for first boot migrations as well as SpringBoard. A device can be
        # listed as Booted by simctl long before it is ready to install an app.
        sim("bootstatus", device, "-b", timeout=540)
        record(device, app, target, fresh_device=True)
        if os.environ.get("HANZI_CI_CONTROLS") == "1":
            report("Running the gesture suite on the same dedicated hosted device")
            subprocess.run([sys.executable, "Scripts/controls.py", device], check=True, timeout=710)
    finally:
        try:
            sim("shutdown", device, timeout=90)
        finally:
            sim("delete", device, timeout=90)


if __name__ == "__main__":
    main()
