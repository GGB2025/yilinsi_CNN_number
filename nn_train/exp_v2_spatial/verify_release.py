"""Offline, read-only checks of the team dataset, V2 inputs, outputs and ROMs."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path

import numpy as np
from integer_infer import evaluate, infer

V2 = Path(__file__).resolve().parent
ROOT = V2.parents[1]
NN = ROOT / "rtl" / "nn"


def check_data(rebuild):
    rows = json.loads((V2 / "real_manifest.json").read_text(encoding="utf-8"))["records"]
    data = np.load(V2 / "real_data.npz")
    assert len(rows) == len(data["labels"]) == 200
    hashes = {"train": set(), "test": set()}
    counts = Counter()
    dropped = set()
    if rebuild:
        from PIL import Image
        from preprocess import preprocess_rgb
    for i, row in enumerate(rows):
        path = ROOT / row["source"]
        label, split = row["label"], row["split"]
        assert path.parent == ROOT / "nn_train" / "real_photos" / str(label)
        assert (label, split, row["quality_ok"]) == tuple(data[k][i] for k in ("labels", "splits", "quality_ok"))
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        assert digest == row["sha256"], path
        hashes[split].add(digest)
        counts[label, split] += 1
        if not row["quality_ok"]:
            assert split == "train"
            dropped.add(row["source"])
        if rebuild:
            with Image.open(path) as im:
                cuts, _ = preprocess_rgb(np.asarray(im.convert("RGB")))
            assert len(cuts) == 1, path
            np.testing.assert_array_equal(cuts[0], data["images"][i], err_msg=str(path))
    exclusions = json.loads((V2.parent / "quality_exclusions.json").read_text(encoding="utf-8"))
    assert dropped == {r["source"] for r in exclusions["excluded"]} and len(dropped) == 5
    assert all(counts[c, "train"] == 14 and counts[c, "test"] == 6 for c in range(10))
    assert hashes["train"].isdisjoint(hashes["test"])
    test = np.load(V2 / "real_test_preprocessed.npz")
    for key in ("labels", "images"):
        np.testing.assert_array_equal(test[key], data[key][data["splits"] == "test"])
    print("PASS 200 photo hashes, 135 train / 5 excluded / 60 test, disjoint by SHA-256")
    if rebuild:
        print("PASS 200/200 resized images from original JPEGs")


def check_roms(q):
    for name, tensor in q.items():
        raw = (NN / "weights" / (name + ".mem")).read_text().split()
        bits = 8 if name.endswith("_w") else 32
        np.testing.assert_array_equal([int(w, 16) for w in raw], tensor.flatten().astype(np.int64) & ((1 << bits) - 1))
    golden = NN / "sim_golden"
    index = json.loads((golden / "index.json").read_text(encoding="utf-8"))
    assert len(index) == 20
    words = 0
    for item in index:
        directory = golden / item["directory"]
        image = np.array([int(w, 16) for w in (directory / "input.mem").read_text().split()], np.uint8)
        traces = infer(image.reshape(1, 28, 28), q, trace=True)
        assert set(traces) == set(item["files"])
        for name, arr in traces.items():
            ref = np.loadtxt(directory / (name + ".txt"), dtype=np.int32)
            np.testing.assert_array_equal(arr.flatten(), ref, err_msg=str(directory / name))
            words += arr.size
    assert words == 690920
    print(f"PASS {len(q)} ROMs, 20 Golden samples, {words} intermediate and output values")


def check_predictions(split, q):
    data = np.load(V2 / (split + "_test_preprocessed.npz"))
    actual, logits, margins = evaluate(data["images"], data["labels"], q)
    expected = np.load(V2 / (split + "_integer_predictions.npz"))
    for key, arr in [("labels", data["labels"]), ("logits", logits), ("margins", margins)]:
        np.testing.assert_array_equal(arr, expected[key])
    accepted = margins >= 8565
    print(f"{split}  {actual['correct']}/{actual['n']}  accepted {accepted.sum()}  "
          f"correct among accepted {((logits.argmax(1) == data['labels']) & accepted).sum()}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--photos", action="store_true", help="reprocess all 200 original JPEGs")
    parser.add_argument("--mnist", action="store_true", help="also evaluate the 10,000 normalized test images")
    args = parser.parse_args()
    if not __debug__:
        raise SystemExit("Run without -O to enable integrity checks.")
    check_data(args.photos)
    with np.load(V2 / "quantized_model.npz") as model:
        arrays = dict(model)
    check_roms(arrays)
    check_predictions("real", arrays)
    if args.mnist:
        check_predictions("mnist", arrays)
