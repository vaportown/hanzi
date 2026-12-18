"""Draft application-specific memory cues, separate from source-backed form notes."""
from argparse import ArgumentParser
from hashlib import sha256
from draft import ASTRA, DEEPSEEK, ROOT, Path, chapters, run

PROMPT = """Teach Simplified Chinese to an adult heritage speaker. Pure text task. Do not use
tools, inspect files or make edits. Return exactly one TSV row per Hanzi in order. Four fields:
the character unchanged, then a single tone-marked pinyin syllable for its FIRST given context
(use dictionary tone, even if the word often reduces it), then a natural 1–5 word English meaning
for that use, then one vivid practical memory cue of 8–18 words. Use the character or word in your
cue and write the rest in natural English. Specific cues help a reader decode a new sign or recognize
a spoken word in print. Connect a shared character across real words, or point out a minimal visual
contrast with a similar-looking glyph. Use accurate simplified forms. Vary your strategies. Avoid
asserting origins or invented explanations, literal translations that might mislead or stereotypes.
No prose outside the TSV. No colons, semicolons, line numbers, headers, Markdown or quotation marks.
Each item below has a focus character followed by one or more contexts, separated by spaces:
"""


def groups(missing=False):
    examples = {}
    for _, terms, _ in chapters():
        for term in terms:
            for ch in dict.fromkeys(term):
                examples.setdefault(ch, []).append(term)
    existing = set()
    if missing:
        existing = {line.split("\t")[0] for line in (ROOT / "Readings/characters.tsv").read_text().splitlines()}
    items = [key for key in examples if key not in existing]
    return [items[i:i+36] for i in range(0, len(items), 36)], examples


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--missing", action="store_true", help="Draft only new shapes in added scenes")
    parser.add_argument("ids", nargs="+", type=int)
    parser.add_argument("--execute", type=Path)
    parser.add_argument("--model", choices=[ASTRA, DEEPSEEK], default=ASTRA)
    args = parser.parse_args()
    chunks, examples = groups(args.missing)
    if len(args.ids) > 6 or any(i not in range(len(chunks)) for i in args.ids):
        parser.error("Provide up to six valid group indices")
    for i in args.ids:
        slug = ("new-" + sha256("".join(chunks[i]).encode()).hexdigest()[:12] if args.missing else f"glyphs{i:02}")
        prompt = PROMPT + "\n".join(" ".join([key] + examples[key][:4]) for key in chunks[i])
        if args.execute is None:
            print(slug, prompt)
            continue
        print(slug, flush=True)
        lines = run(args.execute, slug, args.model, prompt, limit=165)
        if [line.split("\t")[0] for line in lines] != chunks[i] or any(len(line.split("\t")) != 4 for line in lines):
            raise ValueError(f"Review {slug} manually")
