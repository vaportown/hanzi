"""Print picture candidates for an editor. Never write a match into the reader."""
import argparse
from pathlib import Path

from map import embeddings, normalize, np
from pack import rows


def suggest(source, count):
    # Keep exact positional hints out of the pool. Their meaning is local.
    anchors = {key: icons for icons, _, targets in rows("pictures.txt", 3)
               for key in targets.split() if "#" not in key}
    glosses = {text: meaning for file in ("characters.tsv", "words.tsv")
               for text, _, meaning, _ in rows(file, 4, "\t")}
    known = list(anchors)
    unseen = [key for key in glosses if key not in anchors]
    if not known or not unseen:
        return
    vectors = embeddings(source, known + unseen)
    vectors = normalize(vectors - vectors.mean(axis=0))
    scores = vectors[len(known):] @ vectors[:len(known)].T
    # A score ranks semantic neighbors. Even an excellent score can hide
    # negation or the other half of an opposed pair, e.g. 出口 and 入口.
    for i in np.argsort(-scores.max(axis=1), kind="stable")[:count]:
        word = unseen[i]
        ranked = np.argsort(-scores[i], kind="stable")
        seen = set()
        candidates = []
        for j in ranked:
            match = known[j]
            if anchors[match] in seen:
                continue
            seen.add(anchors[match])
            candidates.append(f"{scores[i, j]:.3f} {match} ({glosses[match]}) {anchors[match]}")
            if len(seen) == 3:
                break
        print(word, glosses[word], *candidates, sep="\t")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--limit", type=int, default=120)
    args = parser.parse_args()
    suggest(args.source, max(0, args.limit))
