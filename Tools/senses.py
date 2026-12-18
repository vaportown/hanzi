"""Check context-dependent glosses in a bounded batch. Suggestions stay outside the checkout."""

from argparse import ArgumentParser
import json
from draft import ASTRA, DEEPSEEK, Path, ROOT, run

TASK = """Mandarin editorial review. Pure text only. Do not use tools or inspect any files.
This iPhone reader lets a heritage Mandarin speaker tap each character of a simplified Chinese
word, phrase or idiom. Input lines contain a term, its gloss and then each character's current
English gloss. Find incorrect or misleading character meanings IN THESE CONTEXTS.
Consider compounds, particles, idioms, kinship, names, loans and false friends.
Only for genuine errors output the correction as exactly three tab-separated fields per line:
the supplied term unchanged, one character from it, then a replacement concise English gloss for
that character IN THIS TERM (1–6 words). If it has no isolatable meaning, try "part of XX, word"
with the smallest relevant Chinese subword and its English meaning. No duplicate pairs.
Don't change an adequate gloss simply for wording. Never invent origins. Do not output
any headers, rationale, code fences or quotation marks. If all adequate, output OK.
"""


def groups():
    data = json.loads((ROOT / "Library/reader.json").read_text())
    by_text = {row["text"]: row for row in data["entries"]}
    rows = []
    for text, row in by_text.items():
        if len(text) < 2:
            continue
        senses = row.get("senses", [""] * len(text))
        details = [letter + "=" + (sense or by_text[letter]["meaning"]) for letter, sense in zip(text, senses)]
        rows.append(f"{text} ({row['meaning']}) " + " / ".join(details))
    return [rows[i:i + 96] for i in range(0, len(rows), 96)]


if __name__ == "__main__":
    p = ArgumentParser(description=__doc__)
    p.add_argument("ids", nargs="+", type=int)
    p.add_argument("--model", choices=[ASTRA, DEEPSEEK], default=ASTRA)
    p.add_argument("--execute", type=Path)
    args = p.parse_args()
    batches = groups()
    if len(args.ids) > 6 or any(i not in range(len(batches)) for i in args.ids):
        p.error("Choose one to six group indices")
    for i in args.ids:
        batch = batches[i]
        prompt = TASK + "\n".join(batch)
        if not args.execute:
            print(prompt)
            continue
        engine = "astra" if args.model == ASTRA else "deepseek"
        name = f"senses-{i:02}-{engine}"
        suggestions = run(args.execute, name, args.model, prompt)
        allowed = {line.split()[0] for line in batch}
        for row in suggestions:
            if row == "OK":
                continue
            fields = row.split("\t")
            if (len(fields) != 3 or fields[0] not in allowed or len(fields[1]) != 1
                    or fields[1] not in fields[0] or not 1 <= len(fields[2]) <= 100):
                raise ValueError(f"Review malformed suggestions in {name} manually")
        print(name, len(suggestions), "lines to review", flush=True)
