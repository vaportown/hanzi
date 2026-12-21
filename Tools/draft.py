"""One bounded Devin pass. Print requests by default. Never write into the reading pack."""
from argparse import ArgumentParser
import datetime as dt
import hashlib
import os
from allowance import remaining
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
ASTRA = "gpt-6-3-astra-low"
DEEPSEEK = "deepseek-v4-1-flash-1214-low"
INSTRUCTIONS = """Language task only. Do not use tools, read files, execute commands or edit files.
Teach an adult heritage Mandarin speaker to read Simplified Chinese in mainland China.
One line per supplied item in order. Four fields separated by real tabs, no headings or Markdown.
1. Exact item unchanged. 2. Natural tone-marked standard pinyin with one space per syllable,
dictionary tones for 一 and 不 and third tone sequences, neutral syllables unmarked.
3. Short idiomatic English gloss. 4. One concrete, memorable clue in clear everyday English,
8–18 words, include relevant Simplified Chinese. Keep the English natural, use complete sentences.
No colon or semicolon, no made-up history, no dictionary filler, no restatement of the gloss.
"""
WORD = """Give a real usage, a component contrast, a substitution or a trick for reading a sign.
Use accurate specific information. The situation is {title}. Items: """
FIGURE = """For the last field explain why the literal picture means this, then who says it and
how rude, teasing or regional it is, up to 40 words. Label any origin story as a popular story.
The theme is {title}. Figurative expressions: """
STORY = """For the last field give a vivid literal picture or the familiar story then the
circumstance where someone would say this, up to 32 words. No claimed date or provenance.
The theme is {title}. Four-character expressions: """
HAN = re.compile(r"[\u3400-\u9fff]+")


def chapters(missing=False):
    edited = set()
    if missing:
        for line in (ROOT / "Readings/words.tsv").read_text().splitlines():
            if line and not line.startswith("#"):
                edited.add(line.split("\t", 1)[0])
    for file in ("places", "sayings", "figures"):
        path = ROOT / f"Readings/{file}.txt"
        if file == "figures" and not path.exists():
            continue
        for line in path.read_text().splitlines():
            if line and not line.startswith("#"):
                parts = line.split("|")
                prompt = {"places": WORD, "sayings": STORY}.get(file, FIGURE)
                terms = " ".join(parts[6:]) if file == "places" else parts[2]
                pending = [term for term in terms.split() if term not in edited]
                yield parts[0], pending, INSTRUCTIONS + prompt.format(title=parts[1]) + " ".join(pending)


def run(folder, slug, model, prompt, limit=150):
    if not re.fullmatch(r"[a-z0-9_-]+", slug) or model not in (ASTRA, DEEPSEEK):
        raise ValueError("Unknown slug or model")
    if len(prompt) > 14500:
        raise ValueError("Request too large")
    folder = folder.resolve()
    if folder == ROOT or ROOT in folder.parents:
        raise ValueError("Use an empty, private folder outside the project")
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    dest = folder / (slug + ".tsv")
    if folder.stat().st_mode & 0o077:
        raise ValueError("The staging directory must be private")
    for ext in (".tsv", ".partial", ".request"):
        if (folder / (slug + ext)).exists():
            raise FileExistsError(folder / (slug + ext))
    floor = int(os.environ.get("HANZI_DEVIN_RESERVE", "90"))
    if not 0 <= floor <= 100:
        raise ValueError("HANZI_DEVIN_RESERVE must be a percentage")
    allowance = remaining()
    if not floor < allowance <= 100:
        raise RuntimeError(f"Stopped before {slug}. Max shows {allowance}% remaining, reserve {floor}%.")
    print(f"Devin Max {allowance}% remaining. Reserve {floor}%.", flush=True)
    digest = hashlib.sha256(prompt.encode()).hexdigest()
    ticket = folder / (slug + ".request")
    with ticket.open("x") as f:
        json.dump(dict(model=model, sha256=digest, before=allowance, sent=dt.datetime.now(dt.timezone.utc).isoformat()), f)
    with (folder / (slug + ".partial")).open("x") as f:
        try:
            subprocess.run([shutil.which("devin") or "devin", "--process-model", "in-process",
                        "--permission-mode", "normal", "--model", model, "--verbosity", "0",
                        "-p", prompt], cwd=folder, stdin=subprocess.DEVNULL, stdout=f,
                       timeout=limit, check=True, env={**os.environ, "NotificationTimeoutSeconds": str(limit)})
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
            raise RuntimeError(f"{slug} stopped ({type(error).__name__}). Review staging before retrying.") from None
    partial = folder / (slug + ".partial")
    if partial.stat().st_size > 70000:
        raise ValueError("Output too large")
    partial.rename(dest)
    return dest.read_text().strip().splitlines()


def main():
    p = ArgumentParser(description=__doc__)
    p.add_argument("chapters", nargs="+")
    p.add_argument("--missing", action="store_true", help="Skip expressions already in Readings/words.tsv")
    p.add_argument("--execute", type=Path, metavar="PRIVATE_DIRECTORY")
    p.add_argument("--model", choices=[ASTRA, DEEPSEEK], default=ASTRA)
    args = p.parse_args()
    index = {k: (terms, prompt) for k, terms, prompt in chapters(missing=args.missing)}
    if (len(args.chapters) > 6 or len(set(args.chapters)) != len(args.chapters)
            or set(args.chapters) - index.keys()):
        sys.exit("Choose one to six distinct chapter ids")
    for name in args.chapters:
        terms, prompt = index[name]
        if not terms:
            print(name, "has no missing expressions. Skipped.")
            continue
        if args.execute is None:
            print(prompt)
            continue
        print("Drafting", name, flush=True)
        rows = run(args.execute, name, args.model, prompt)
        if ([l.split("\t")[0] for l in rows] != terms or
            any(len(l.split("\t")) != 4 for l in rows)):
            sys.exit(f"Check {name} manually. No automatic retry.")
        print(name, len(rows), "rows to review", flush=True)


if __name__ == "__main__":
    main()
