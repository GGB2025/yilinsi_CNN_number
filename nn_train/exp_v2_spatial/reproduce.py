"""Recreate V2 under nn_train/run_NAME, leaving the released model and RTL alone."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

from verify_release import ROOT, V2, check_data


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("name", help="new run name, using letters, digits, _ or -")
    parser.add_argument("--from-release", action="store_true", help="verify/export the archived checkpoints without training")
    args = parser.parse_args()
    if not __debug__ or not re.fullmatch(r"[a-zA-Z0-9_-]+", args.name):
        parser.error("Use normal Python mode with a simple run name.")
    nn = V2.parent
    data = nn / "datasets" / "mnist.npz"
    if not data.is_file():
        raise SystemExit("Prepare MNIST first with python nn_train/datasets.py --mnist-only")
    check_data(False)
    run = nn / ("run_" + args.name)
    run.mkdir(exist_ok=False)
    for name in ["train.py", "model.py", "preprocess.py", "datasets.py", "integer_infer.py",
                 "validate_export.py", "real_data.npz", "real_manifest.json", "orientation_analysis.json",
                 "gate_policy.json", "preprocessing_spec.json"]:
        shutil.copyfile(V2 / name, run / name)
    locked = json.loads((ROOT / "doc/NN_V2_MANIFEST.json").read_text(encoding="utf-8"))["implementation_inputs"]
    for path in [data, *nn.glob("*.npz"), *nn.glob("*.json"), *V2.glob("*.pt"), *V2.glob("*.npz")]:
        locked[path.relative_to(ROOT).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
    for row in json.loads((run / "real_manifest.json").read_text(encoding="utf-8"))["records"]:
        locked[row["source"]] = row["sha256"]
    (run / "baseline_integrity.json").write_text(json.dumps(locked, indent=2), encoding="utf-8")
    if args.from_release:
        for name in ["fp32_pretrained.pt", "fp32_finetuned.pt", "qat_model.pt", "quantized_model.npz",
                     "internal_validation.npz", "training_history.json", "training_config.json"]:
            shutil.copyfile(V2 / name, run / name)
    else:
        subprocess.run([sys.executable, "-u", str(run / "train.py")], cwd=ROOT, check=True)
    subprocess.run([sys.executable, "-u", str(run / "validate_export.py")], cwd=ROOT, check=True)
    print("Report:", run / "REPORT_V2.md")
    print("Review before hardware changes:", run / "promotion_decision.json")


if __name__ == "__main__":
    main()
