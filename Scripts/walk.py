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
# Match the journey that started this build, even if another edit adds a checkpoint.
STEPS = json.loads((ROOT / "ra.journeys.json").read_text())["journeys"]["follow-the-rice"]["steps"]
# Five serial touch tests share a simulator. Keep the outer deadline
# beyond xcodebuild's so its failure reaches the walk before cleanup.
GESTURE_SECONDS = 22 * 60
os.environ.setdefault("NotificationTimeoutSeconds", "1500")
xcode = Path("/Applications/Xcode.app/Contents/Developer")
if xcode.exists():
    os.environ.setdefault("DEVELOPER_DIR", str(xcode))


def run(*cmd, timeout=80):
    return subprocess.run(cmd, text=True, stdout=subprocess.PIPE, timeout=timeout, check=True).stdout.strip()


def sim(*args, timeout=80):
    return run("xcrun", "simctl", *args, timeout=timeout)


def runtime():
    available = []
    # A cold hosted Mac may be starting CoreSimulator on the first list.
    # Only read operations get a retry. Creating or installing twice could leave
    # the walkthrough pointed at the wrong simulator.
    try:
        catalog = sim("list", "runtimes", "-j")
    except subprocess.TimeoutExpired:
        report("CoreSimulator did not answer the first listing. Retrying once.")
        catalog = sim("list", "runtimes", "-j", timeout=160)
    for r in json.loads(catalog)["runtimes"]:
        if r["isAvailable"] and r["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-"):
            version = tuple(map(int, r["version"].split(".")))
            if version[0] >= 17:
                phones = [d["identifier"] for d in r.get("supportedDeviceTypes", [])
                          if re.search(r"DeviceType\.iPhone-(?:1[5-9]|2\d)$", d["identifier"])]
                available.append((version, max(phones, default="com.apple.CoreSimulator.SimDeviceType.iPhone-15"), r["identifier"]))
    if not available:
        raise SystemExit("Install an iOS 17+ Simulator runtime on this dedicated runner.")
    return max(available)[1:]


def wait_for_build(child, log, *, controls):
    # Compiling UI tests overlaps first boot on hosted Macs. At 1,000s
    # allow up to 400s more only if Xcode wrote output in the last 500s.
    # Keep one compiler and the original deadline for local walks.
    previous = 0
    elapsed = 0
    waits = (500, 500, 400) if controls else (1000,)
    for index, seconds in enumerate(waits):
        try:
            return child.wait(timeout=seconds)
        except subprocess.TimeoutExpired:
            elapsed += seconds
            size = log.stat().st_size
            if index == len(waits) - 1 or (index > 0 and size <= previous):
                raise SystemExit(f"Simulator build timed out after {elapsed} seconds. See {log}.") from None
            report(f"Compiling after {elapsed} seconds. Xcode wrote {size} bytes to {log}.")
            previous = size


def build(derived, *, controls=False):
    # Read the same checked-in project we distribute. XcodeGen uses the local
    # checkout directory for a package label, which would dirty a clean walk.
    cmd = ["xcodebuild", "-project", "Hanzi.xcodeproj", "-scheme", "Hanzi", "-configuration", "Debug",
           "-derivedDataPath", derived, "-destination", "generic/platform=iOS Simulator",
           # This disposable simulator build never serves an editor index.
           "-onlyUsePackageVersionsFromResolvedFile", "-jobs", "4", "COMPILER_INDEX_STORE_ENABLE=NO",
           "ARCHS=" + os.uname().machine,
           "build-for-testing" if controls else "build"]
    out = derived / "walk-build.log"
    derived.mkdir(exist_ok=True, parents=True)
    with out.open("w") as log:
        child = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT)
        try:
            status = wait_for_build(child, out, controls=controls)
        finally:
            if child.poll() is None:
                child.kill()
                child.wait(timeout=10)
    if status:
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


def wait_for_phone(device, derived):
    # simctl lists the phone as Booted before first-boot data migrations.
    # Waiting here applies to both new and reused private devices. A slow
    # migration must not burn the separate timeout for installing the app.
    start = time.monotonic()
    deadline = start + 900
    log = derived / "bootstatus.log"
    with log.open("w") as out:
        cmd = ["xcrun", "simctl", "bootstatus", device, "-b"]
        child = subprocess.Popen(cmd, stdout=out, stderr=subprocess.STDOUT)
        try:
            while time.monotonic() < deadline:
                try:
                    status = child.wait(timeout=min(90, max(1, deadline - time.monotonic())))
                except subprocess.TimeoutExpired:
                    report(f"Waiting for the iPhone after {int(time.monotonic() - start)} seconds. See {log}.")
                    continue
                # simctl can exit zero after a terminal migration error.
                if "data migration failed" in log.read_text(errors="replace").lower():
                    raise SystemExit(f"iPhone data migration failed before installation. Use a fresh device. See {log}.")
                if status:
                    raise SystemExit(f"iPhone boot failed with status {status}. See {log}.")
                return
            raise SystemExit(f"iPhone startup timed out. Check migrations in {log}.")
        finally:
            if child.poll() is None:
                child.kill()
                child.wait(timeout=10)


def app_container(device):
    # Even after a successful install, a cold simulator may stall on the
    # data directory query. Retry the read on the same phone, never install.
    query = ("get_app_container", device, "town.vapor.hanzi", "data")
    try:
        path = sim(*query)
    except subprocess.TimeoutExpired:
        report("The data directory lookup timed out. Retrying once on the same phone.")
        path = sim(*query, timeout=160)
    container = Path(path)
    if not container.is_absolute() or not container.is_dir():
        raise SystemExit("The simulator did not return an accessible Hanzi data directory.")
    return container


def record(device, app, target, *, fresh_device=False):
    if os.environ.get("HANZI_LARGE_TEXT") == "1":
        report("Checking the reader at accessibility-large")
        sim("ui", device, "content_size", "accessibility-large")
    report("Installing Hanzi")
    sim("install", device, app, timeout=240)
    report("Locating Hanzi's data directory")
    container = app_container(device)
    proof = container / "Library/Application Support/Rehearsal/Checkpoints"
    photo = ["-check-photo"] if os.environ.get("HANZI_CHECK_PHOTO") == "1" else []
    started = time.time_ns()
    # Cold, virtualized devices can take longer to launch than a warm local
    # phone. Watch the app's fresh proof directly, independently of simctl's
    # stdout. A simulator child may keep a captured file descriptor open.
    # A booted, caller-supplied phone can also be brand new. Terminating a
    # nonexistent deployment can stall the first launch after data migration.
    flags = [] if fresh_device or not proof.parent.exists() else ["--terminate-running-process"]
    report("Launching the reader and checking for fresh evidence")
    command = ["xcrun", "simctl", "launch", *flags, device, "town.vapor.hanzi",
               "-hanzi-walk", "-clear-example", "-render-walk", *photo]
    start = time.monotonic()
    # A larger printed page and accessibility text can take longer on
    # shared runners. Allow time per checkpoint while still catching stalls.
    deadline = start + min(680, 160 + 9 * len(STEPS))
    last_report = last_progress = start
    completed = 0
    launcher = subprocess.Popen(command, stdout=subprocess.DEVNULL)
    try:
        while time.monotonic() < deadline:
            if fresh(proof / "failed", started):
                raise SystemExit("Walk failed at " + (proof / "failed").read_text()[:180])
            if fresh(proof / "done", started):
                break
            if launcher.poll() not in (None, 0):
                raise SystemExit(f"Simulator launch failed with status {launcher.returncode}")
            if time.monotonic() - last_report > 75:
                last_report = time.monotonic()
                count = sum(fresh(path, started) for path in proof.glob("*.png"))
                if count > completed:
                    last_progress, completed = last_report, count
                elif last_report - last_progress > 210:
                    raise SystemExit(f"No new screenshots after {count} of {len(STEPS)} checkpoints.")
                report(f"Waiting for the app after {int(last_report - start)} seconds. "
                       f"Launch status {launcher.poll()}, fresh screens {count} of {len(STEPS)}.")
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
    for step in STEPS:
        path = proof / step["image"]
        if not fresh(path, started):
            raise SystemExit("Stale screenshot " + path.name)
        data = path.read_bytes()
        if data[:8] != b"\x89PNG\r\n\x1a\n" or len(data) < 16000:
            raise SystemExit("Invalid screenshot " + path.name)
        shutil.copy(path, target / path.name)
    for before, after in [("01-menu", "01a-hint"), ("02-food", "03-sound"),
                          ("03-sound", "03a-rating"), ("04-dish", "04a-dish-read"), ("05a-front", "05b-hint"),
                          ("05b-hint", "05c-back"), ("05c-back", "05d-next"),
                          ("22-spot", "23-retry"),
                          ("23-retry", "24-rice"), ("21-stamp", "26-earned"),
                          ("27-trains", "28-stairs"), ("29-doors", "30-receipts"),
                          ("31-arrivals", "32-again"), ("33-photo", "34-other"),
                          ("34-other", "35-type"), ("35-type", "36-heard"),
                          ("36-heard", "37-show"), ("33-photo", "38-edited"),
                          ("38-edited", "39-shared"), ("39-shared", "39a-names"),
                          ("39a-names", "39b-pronunciation"), ("39b-pronunciation", "39c-gate"),
                          ("39c-gate", "40-gallery"),
                          ("40-gallery", "41-message"),
                          ("41-message", "42-bubbles"), ("42-bubbles", "43-lunch"),
                          ("43-lunch", "44-shops"), ("44-shops", "45-subway"),
                          ("45-subway", "46-air"), ("46-air", "47-rail"),
                          ("47-rail", "48-write"), ("48-write", "48a-drawn"),
                          ("48a-drawn", "49-compare"),
                          ("05b-hint", "05b1-association"), ("05b1-association", "05b2-part"),
                          ("05b1-association", "05b1a-choose"), ("05b2-part", "05b2a-stroke"),
                          ("05b2-part", "05b3-letters"), ("05b3-letters", "05b4-pinyin"),
                          ("50-home", "51-words"),
                          ("53-miss", "54-retry"), ("55-order", "56-note"),
                          ("57-return", "58-tone"), ("58a-saved", "58b-sense"),
                          ("58b-sense", "58c-compare"), ("58c-compare", "58d-listen"),
                          ("61-conversation", "62-translation"), ("64-family", "64a-water"),
                          ("64a-water", "64b-compare"),
                          ("63-contrast", "64-family"), ("67-personal", "67a-excerpts"),
                          ("67a-excerpts", "67b-sign"), ("67b-sign", "68-excerpt"),
                          ("69-unseen", "70-practice"), ("70-practice", "71-results"),
                          ("92a-basics", "92b-all"), ("92c-word", "92d-reveal"),
                          ("92d-reveal", "92e-sentence"),
                          ("99-phrasebooks", "99a-clinic"), ("99a-clinic", "99a-pharmacy"),
                          ("99a-pharmacy", "99a-label"), ("99a-label", "99a-metro"), ("99a-metro", "99b-subway"),
                          ("99b-subway", "99c-wedding"), ("99c-wedding", "100-wishes"), ("100-wishes", "101-listen"),
                          ("101-listen", "102-reply"), ("102a-ratings", "103-next"),
                          ("103-next", "104-saved"), ("104-saved", "105-toast"),
                          ("105-toast", "105a-silent"), ("105a-silent", "105b-line"),
                          ("105b-line", "105c-thanks"), ("105c-thanks", "105d-done"),
                          ("105d-done", "106-job"), ("106-job", "107-taiwan-work"),
                          ("58b-sense", "58b1-lookup"), ("58b1-lookup", "58b2-return"),
                          ("109-deck", "110-later"), ("110-later", "111-reveal"),
                          ("113-resume", "113a-link"), ("113a-link", "114-parts"),
                          ("114-parts", "115-fix"), ("115-fix", "116-fixed"),
                          ("117-traditional", "118-count"), ("118-count", "119-start"),
                          ("119-start", "120-next"), ("120-next", "121-trace"), ("121-trace", "122-assisted"),
                          ("122-assisted", "123-skills"), ("123-skills", "124-other"),
                          ("124-other", "125-paused"), ("125-paused", "126-finished"),
                          ("126-finished", "127-practice"), ("127-practice", "128-ungraded"),
                          ("128-ungraded", "129-changed"), ("129-changed", "130-pinyin"),
                          ("130-pinyin", "131-clean"), ("131-clean", "132-helped"),
                          ("132-helped", "133-inside"), ("133-inside", "134-inside-tw"),
                          ("134-inside-tw", "135-opening"), ("135-opening", "136-opening-fix"),
                          ("136-opening-fix", "137-opening-repaired"), ("137-opening-repaired", "138-enter"),
                          ("138-enter", "139-enter-fix"), ("139-enter-fix", "140-enter-repaired"),
                          ("140-enter-repaired", "141-noon"), ("141-noon", "142-noon-fix"),
                          ("142-noon-fix", "143-noon-repaired"),
                          ("107-taiwan-work", "108-work-forms")]:
        if (target / (before + ".png")).read_bytes() == (target / (after + ".png")).read_bytes():
            raise SystemExit(f"Reading view did not change from {before} to {after}")
    if photo:
        if not fresh(proof / "prints.txt", started):
            raise SystemExit("Missing Vision checks for the sample gallery")
        print((proof / "prints.txt").read_text().strip())
        print("Vision recognized the menu and both prices, then reread each cropped line.")
    print(f"Checked {len(STEPS)} screenshots in {target}")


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
        app = build(derived)
        wait_for_phone(device, derived)
        record(device, app, target)
        return
    model, system = runtime()
    device = sim("create", "Hanzi " + uuid.uuid4().hex[:10], model, system)
    try:
        report("Starting the private simulator and compiling during its first boot")
        sim("boot", device, timeout=150)
        controls = os.environ.get("HANZI_CI_CONTROLS") == "1"
        app = build(derived, controls=controls)
        report("Compiled. Waiting for initial migrations and SpringBoard")
        wait_for_phone(device, derived)
        record(device, app, target, fresh_device=True)
        if controls:
            report("Running the gesture suite on the same dedicated hosted device")
            subprocess.run([sys.executable, "Scripts/controls.py", device, derived], check=True, timeout=GESTURE_SECONDS + 30)
    finally:
        try:
            sim("shutdown", device, timeout=90)
        finally:
            sim("delete", device, timeout=90)


if __name__ == "__main__":
    main()
