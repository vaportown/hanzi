"""Prepare the semantic atlas offline. No model, prompts or network calls in the reader."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path

for variable in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "VECLIB_MAXIMUM_THREADS"):
    os.environ[variable] = "1"
os.environ["TOKENIZERS_PARALLELISM"] = "false"

import numpy as np
import onnxruntime as ort
import shufflesnap
from scipy.sparse import csr_matrix
from scipy.sparse.csgraph import minimum_spanning_tree
from sklearn.manifold import TSNE
from tokenizers import Padding, Tokenizer

from draft import ROOT, chapters
from pack import rows


def checked(path, digest):
    if sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Unexpected digest for {path.name}")
    return str(path)


def embeddings(src, texts):
    tokenizer = Tokenizer.from_file(checked(src / "tokenizer.json",
        "48cea5d44424912a6fd1ea647bf4fe50b55ab8b1e5879c3275f80e339e8fae26"))
    tokenizer = tokenizer.compile()
    options = ort.SessionOptions()
    options.intra_op_num_threads = 2
    options.inter_op_num_threads = 1
    encoder = ort.InferenceSession(checked(src / "bge.onnx",
        "15b717c382bcb518ba457b93ea6850ede7f4f1cd8937454aa06972366cd19bcc"),
        sess_options=options, providers=["CPUExecutionProvider"])
    vectors = []
    for i in range(0, len(texts), 32):
        pieces = tokenizer.encode_batch(texts[i:i + 32], padding=Padding())
        inputs = {name: np.array([getattr(piece, field) for piece in pieces], dtype=np.int64)
                  for name, field in (("input_ids", "ids"), ("attention_mask", "attention_mask"),
                                      ("token_type_ids", "type_ids"))}
        vectors.extend(encoder.run(None, inputs)[0][:, 0])
    return normalize(np.array(vectors, dtype=np.float64))


def normalize(matrix):
    return matrix / np.maximum(1e-9, np.linalg.norm(matrix, axis=1, keepdims=True))


def layout(points, mask):
    grid = shufflesnap.Grid(mask)
    result = shufflesnap.assign(points, grid, preset="quality", threads=1, device="cpu", seed=31)
    if not result.finished or len(set(result.cell)) != len(points):
        raise ValueError("Not a one-to-one placement")
    return np.flatnonzero(mask)[result.cell]


def neighborhood_indices(words, scene, headings, scores):
    """Keep the local Atlas traversable in both directions as chapters grow."""
    n, slots = len(words), 14
    if n <= slots:
        raise ValueError("The Atlas needs at least 15 expressions")
    np.fill_diagonal(scores, -np.inf)
    ranking = np.argsort(-scores, axis=1, kind="stable")

    # The 14 nearest neighbors alone can make a term impossible to discover.
    # A sparse minimum spanning tree keeps strong links and gives every word
    # a path back. Only widen the candidate pool if there are separate islands.
    width = min(2 * slots, n - 1)
    while True:
        targets = ranking[:, :width].ravel()
        origins = np.repeat(np.arange(n), width)
        costs = 2.0 - scores[origins, targets]
        graph = csr_matrix((costs, (origins, targets)), shape=(n, n))
        tree = minimum_spanning_tree(graph)
        if tree.nnz == n - 1:
            break
        if width == n - 1:
            raise ValueError("No path between Atlas neighborhoods")
        width = min(2 * width, n - 1)
    tree = (tree + tree.T).tocsr()

    result = []
    for i, word in enumerate(words):
        keep = set(tree.indices[tree.indptr[i]:tree.indptr[i + 1]])
        if len(keep) > slots:
            raise ValueError(f"Too many essential connections at {word}")
        # Make space for familiar context, a related word with different
        # writing, and a way into another scene. Stay close in meaning.
        nearby = ranking[i, :min(3 * slots, n - 1)]
        same = [j for j in nearby if scene[j] == scene[i]]
        heading = headings[scene[i]]
        letters = set(word)
        anchor = next((j for j in same if words[j] == heading), same[0] if same else None)
        contrast = next((j for j in same if letters.isdisjoint(words[j])), None)
        outside = next((j for j in nearby if scene[j] != scene[i]), None)
        for j in [anchor, contrast, outside, *nearby]:
            if len(keep) == slots:
                break
            if j is not None:
                keep.add(j)
        result.append(sorted(keep, key=lambda j: (-scores[i, j], j)))
    return np.array(result)


def build(src):
    words = []
    scene = []
    names = {row[0]: row[2] for row in rows("places.txt", 8)}
    headings = []
    for i, (slug, terms, _) in enumerate(chapters()):
        headings.append(names.get(slug))
        words.extend(terms)
        scene.extend([i] * len(terms))
    if len(words) != len(set(words)):
        raise ValueError("Duplicate term")
    vec = embeddings(src, words)
    centered = normalize(vec - vec.mean(axis=0))
    # Context and orthography are small tie breakers. The layout is driven by meaning.
    same = np.eye(max(scene) + 1)[scene]
    letters = sorted(set("".join(words)))
    shared = normalize(np.array([[float(ch in w) for ch in letters] for w in words]))
    # A short string like 换乘 can otherwise drift toward retail exchanges like 换货.
    prototypes = normalize(same.T @ centered)
    contextual = normalize(centered + 0.40 * prototypes[scene])
    features = normalize(np.hstack((contextual, 0.32 * same, 0.1 * shared)))
    scores = features @ features.T
    neighbors = neighborhood_indices(words, scene, headings, scores)
    points = TSNE(n_components=2, random_state=31, init="random", perplexity=18, max_iter=1200,
                  n_jobs=1).fit_transform(features).astype(np.float64)
    width = int(np.sqrt(len(words)))
    mask = np.ones(((len(words) + width - 1) // width, width), dtype=bool)
    cells = [""] * mask.size
    for w, cell in zip(words, layout(points, mask)):
        cells[cell] = w
    # A phone-size lens around every term. Reserve its middle cell and solve for the rest.
    lens = np.ones((5, 3), dtype=bool)
    lens[2, 1] = False
    neighborhoods = {}
    for i, word in enumerate(words):
        ids = neighbors[i]
        local = features[ids] - features[ids].mean(axis=0)
        u, singular, _ = np.linalg.svd(local, full_matrices=False)
        coords = u[:, :2] * singular[:2]
        board = [""] * 15
        board[7] = word
        for other, cell in zip(ids, layout(coords, lens)):
            board[cell] = words[other]
        neighborhoods[word] = board
    # Compare the semantic similarity of actual neighbors to a shuffled layout.
    by_word = {word: i for i, word in enumerate(words)}
    def coherence(grid):
        pairs = [(by_word[a], by_word[b]) for i, a in enumerate(grid) if a
                 for j in (i + 1, i + width) if j < len(grid) and (j != i + 1 or j % width)
                 and (b := grid[j])]
        return np.mean([centered[i] @ centered[j] for i, j in pairs])
    random = list(np.random.default_rng(31).permutation(cells))
    print(f"{len(words)} terms, centered cosine of adjacent words {coherence(cells):.3f}"
          f" vs shuffled {coherence(random):.3f}")
    if coherence(cells) <= coherence(random) + 0.05:
        raise SystemExit("Check map quality before publishing")
    for word in ["米饭", "换乘", "入乡随俗", "机场"]:
        print(word, " ".join(neighborhoods[word]))
    (ROOT / "Library/atlas.json").write_text(json.dumps(
        dict(width=width, cells=cells, neighborhoods=neighborhoods),
        ensure_ascii=False, separators=(",", ":")) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    build(parser.parse_args().source)
