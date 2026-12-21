"""Build an offline edition using only reviewed content already present in the checkout."""
import argparse
from hashlib import sha256
from pathlib import Path
import sys
import json
import re
from draft import ROOT

READINGS = ROOT / "Readings"
OUTPUT = ROOT / "Library"
PARTS = ["reader", "dictionary", "ink", "atlas"]
SWAP = re.compile(r"\b(?:Swap|Replace|Change) ([\u3400-\u9fff]+) (?:for|with|to) [\u3400-\u9fff]+ in ([\u3400-\u9fff]+)")


def rows(name, fields, sep="|"):
    for i, line in enumerate((READINGS / name).read_text().splitlines(), 1):
        if line and not line.startswith("#"):
            values = line.split(sep)
            if len(values) != fields or any(not v.strip() for v in values):
                sys.exit(f"Check {name} line {i}")
            yield values


def picture_hints(terms):
    pictures = []
    assigned, patterns = set(), set()
    for drawing, label, targets in rows("pictures.txt", 3):
        glyphs = drawing.split()
        if (not 1 <= len(glyphs) <= 3 or drawing in patterns or len(label) > 90 or
                re.search(r"[\u3400-\u9fff]", label)):
            sys.exit(f"Review picture and spoken description for {drawing}")
        for token in glyphs:
            symbol = re.fullmatch(r"@[a-z0-9.]{1,64}", token)
            # The native check also requires a single emoji grapheme or a
            # working UIImage(systemName:). No free-form text in the hint.
            if not symbol and not (ord(token[0]) >= 0x2100 and len(token) <= 12):
                sys.exit(f"Check picture token {token}")
        patterns.add(drawing)
        for key in targets.split():
            word, sep, index = key.partition("#")
            if key in assigned or word not in terms or (sep and
                    (not re.fullmatch("[1-9][0-9]?", index) or len(word) < 2 or int(index) > len(word))):
                sys.exit(f"Missing, duplicate or out-of-range picture target {key}")
            assigned.add(key)
        pictures.append(dict(glyphs=glyphs, label=label, targets=targets.split()))
    print(f"{len(pictures)} pictures for {len(assigned)} exact targets")
    return pictures


def stamp_trails(terms):
    stamps, ids, assigned, prompts = [], set(), set(), set()
    for number, line in enumerate((READINGS / "stamps.txt").read_text().splitlines(), 1):
        if not line or line.startswith("#"):
            continue
        fields = line.split("|")
        if line.startswith("@") and len(fields) == 4:
            key, seal, title, story = fields
            if (not re.fullmatch("@[a-z]{1,30}", key) or key in ids or len(seal) != 1 or
                    seal not in terms or seal in assigned or not 1 <= len(title) <= 60 or
                    not 1 <= len(story) <= 240):
                sys.exit(f"Review stamp {key}")
            ids.add(key)
            assigned.add(seal)
            stamps.append(dict(id=key[1:], seal=seal, title=title, story=story, stops=[]))
        elif len(fields) == 2 and stamps:
            text, prompt = fields
            if (text not in terms or len(text) < 2 or text in assigned or prompt in prompts or
                    not 1 <= len(prompt) <= 140 or re.search(r"[\u3400-\u9fff]", prompt)):
                sys.exit(f"Review stamp answer and question for {text}")
            assigned.add(text)
            prompts.add(prompt)
            stamps[-1]["stops"].append(dict(text=text, prompt=prompt))
        else:
            sys.exit(f"Check stamps.txt line {number}")
    if not stamps or any(len(x["stops"]) != 3 for x in stamps):
        sys.exit("Each stamp needs three expressions")
    print(f"{len(stamps)} stamps with {len(prompts)} scenes")
    return stamps


def compile_reader():
    places, collections, roles = [], [], {}
    for slug, title, name, symbol, focus, tip, words, phrases in rows("places.txt", 8):
        if any(place["id"] == slug for place in places):
            sys.exit(f"Duplicate place id {slug}")
        if focus not in words + phrases:
            sys.exit(f"No context for {focus} in {slug}")
        places.append(dict(id=slug, title=title, name=name, symbol=symbol, focus=focus, tip=tip,
                           words=words.split(), phrases=phrases.split()))
        roles.update(dict.fromkeys(words.split(), "word"))
        roles.update(dict.fromkeys(phrases.split(), "phrase"))
    for slug, title, terms in rows("sayings.txt", 3):
        collections.append(dict(id=slug, title=title, terms=terms.split()))
        roles.update(dict.fromkeys(terms.split(), "idiom"))
    for slug, title, terms in rows("figures.txt", 3):
        if any(c["id"] == slug for c in collections):
            sys.exit(f"Duplicate collection id {slug}")
        collections.append(dict(id=slug, title=title, terms=terms.split(), kind="figure"))
        roles.update(dict.fromkeys(terms.split(), "figure"))
    characters = list(dict.fromkeys("".join(roles)))
    notes = {}
    for text, source, history in rows("history.tsv", 3, "\t"):
        single = text in characters and re.fullmatch(r"[\u3400-\u9fff]", source)
        story = roles.get(text) == "idiom" and re.fullmatch(r"moe[1-9][0-9]{0,6}", source)
        # A figurative expression links to its 汉典 entry. "told" marks a popular
        # explanation that the sources don't establish.
        figure = roles.get(text) == "figure" and source in ("zdic", "told")
        if text in notes or not (single or story or figure) or len(history) > 600:
            sys.exit(f"Check reference or duplicate history for {text}")
        notes[text] = (source, history)
    examples = {}
    for text, sentence, translation in rows("examples.tsv", 3, "\t"):
        if text in examples or text not in sentence:
            sys.exit(f"Check example for {text}")
        examples[text] = dict(sentence=sentence, translation=translation)
    if set(examples) != {k for k in roles if roles[k] in ("idiom", "figure")}:
        sys.exit("Give every four-character and figurative expression a usage example")
    contexts = {}
    for token, letter, gloss in rows("context.txt", 3):
        if ((token, letter) in contexts or len(letter) != 1 or len(gloss) > 100 or
                (not token.startswith("@") and (letter not in token or len(token) < 2))):
            sys.exit(f"Check context for {letter} in {token}")
        contexts[token, letter] = gloss
    # Scene words that read in pieces, as in 马上: horse + on. Glosses live in context.txt.
    pieces = {row[0] for row in rows("literal.txt", 1)}
    # Literal glosses belong to their own word. A longer phrase that contains
    # it reads the word as a unit, as in 小心台阶: part of 小心, be careful.
    # Lowercase the meaning unless it starts with a name, as in China or Chinese cabbage.
    whole = {text: (lambda m: m if text.endswith("国") or m.startswith("Chinese") else m[:1].lower() + m[1:])(re.split(r"[;,]", meaning)[0].strip())
             for text, _, meaning, _ in rows("words.tsv", 4, "\t")
             if text in pieces or roles.get(text) == "figure"}
    used = set()
    entries = []
    terms = {}
    for file in ["characters.tsv", "words.tsv"]:
        for text, reading, meaning, note in rows(file, 4, "\t"):
            if not re.fullmatch(r"[\u3400-\u9fff]{1,16}", text) or text in terms:
                sys.exit(f"Invalid or duplicate text {text}")
            if len(text) != len(reading.split()) or re.search(r"[^a-züāáǎàēéěèīíǐìōóǒòūúǔùǖǘǚǜ ]", reading):
                sys.exit(f"Review the reading {text} {reading}")
            if (file == "characters.tsv") != (len(text) == 1) or len(meaning) > 100 or len(note) > 400:
                sys.exit(f"Check entry length or kind for {text}")
            if any(sound == "r" and ch != "儿" for ch, sound in zip(text, reading.split())):
                sys.exit(f"Check contracted reading for {text}")
            if any(original not in phrase for original, phrase in SWAP.findall(note)):
                sys.exit(f"The substitution in the clue for {text} needs its original phrase.")
            term = dict(text=text, kind=roles.get(text, "character"), reading=reading, meaning=meaning, note=note)
            if text in examples:
                term["example"] = examples[text]
            if len(text) > 1:
                senses = []
                for i, (letter, sound) in enumerate(zip(text, reading.split())):
                    # A matching syllable gives a fallback. Prefer the longest
                    # subword containing this exact position, then the full line.
                    choices = [("@" + sound, letter)]
                    for width in range(2, len(text) + 1):
                        for start in range(max(0, i - width + 1), min(i + 1, len(text) - width + 1)):
                            choices.append((text[start:start + width], letter))
                    # Overlapping words can be equally long. Reject conflicting
                    # definitions instead of silently picking the one on the right.
                    matching = [key for key in choices[1:] if key in contexts]
                    if matching:
                        width = len(matching[-1][0])
                        best = [key for key in matching if len(key[0]) == width]
                    else:
                        best = [choices[0]] if choices[0] in contexts else []
                    values = {f"part of {key[0]}, {whole[key[0]]}" if key[0] in whole and key[0] != text
                              else contexts[key] for key in best}
                    if len(values) > 1:
                        sys.exit(f"Ambiguous gloss for {letter} at {i + 1} in {text}. Add a longer context.")
                    used.update(best)
                    senses.append(next(iter(values), ""))
                if any(senses):
                    term["senses"] = senses
            if text in pieces:
                if roles.get(text) not in ("word", "phrase"):
                    sys.exit(f"Only scene words go in literal.txt: {text}")
                term["literal"] = True
            if (roles.get(text) == "figure" or text in pieces) and (
                    not all(term.get("senses", [""])) or len(term.get("senses", [])) != len(text)):
                sys.exit(f"Give each character of {text} its literal sense in context.txt")
            if text in notes:
                source, term["history"] = notes[text]
                term["source"] = "zdic" if source == "told" else source
                if source == "told":
                    term["told"] = True
            terms[text] = term
            entries.append(term)
    for (row,) in rows("atlas-lines.txt", 1):
        lines = row.split()
        text = "".join(lines)
        if (text not in roles or text not in terms or "atlasLines" in terms[text] or not 2 <= len(lines) <= 3 or
                any(len(line) > 4 for line in lines)):
            sys.exit(f"Check Atlas line breaks for {row}")
        terms[text]["atlasLines"] = lines
    if not pieces <= set(terms):
        sys.exit(f"Unknown literal.txt entries {pieces - set(terms)}")
    if used != set(contexts):
        sys.exit(f"Orphaned context clues {set(contexts) - used}")
    expected = set(characters).union(roles)
    if set(terms) != expected or not notes.keys() <= expected:
        sys.exit(f"Review missing or extraneous terms {expected ^ set(terms) | (notes.keys() - expected)}")
    if sum(len(p["words"]) + len(p["phrases"]) for p in places) + sum(len(c["terms"]) for c in collections) != len(roles):
        sys.exit("A word belongs to more than one place")
    if set(json.loads((OUTPUT / "dictionary.json").read_bytes())["forms"]) != set(characters):
        sys.exit("Run Tools/forms.py for the new set of characters")
    if set(json.loads((OUTPUT / "atlas.json").read_bytes())["neighborhoods"]) != set(roles):
        sys.exit("Run Tools/map.py for the new set of expressions")
    print(f"{len(places)} places, {len(characters)} characters, {len(roles)} expressions, {len(notes)} source notes")
    return dict(places=places, collections=collections, entries=entries,
                pictures=picture_hints(terms), stamps=stamp_trails(terms))


def encode(value):
    return (json.dumps(value, ensure_ascii=False, separators=(",", ":")) + "\n").encode()


def render(edition, check):
    reader = encode(compile_reader())
    contents = {part: (OUTPUT / f"{part}.json").read_bytes() for part in PARTS[1:]}
    contents["reader"] = reader
    # Schema 2 adds the figure kind. Builds that only read schema 1 stop at the
    # 4 KB manifest instead of downloading a library they can't decode.
    manifest = encode(dict(schema=2, edition=edition, files={name: dict(sha256=sha256(contents[name]).hexdigest(),
                            size=len(contents[name])) for name in PARTS}))
    for path, new in [("reader.json", reader), ("current.json", manifest)]:
        if check:
            if (OUTPUT / path).read_bytes() != new:
                sys.exit("Stale " + path + ". Rebuild the library with Tools/pack.py.")
        else:
            (OUTPUT / path).write_bytes(new)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--edition", type=int)
    p.add_argument("--check", action="store_true")
    args = p.parse_args()
    edition = args.edition or json.loads((OUTPUT / "current.json").read_text())["edition"]
    render(edition, args.check)
