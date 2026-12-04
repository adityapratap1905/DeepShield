"""Evaluate and calibrate the active mobile face ONNX detector on held-out FF++ data.

Thresholds are selected from the official validation split to meet explicit
false-positive targets, then reported on the untouched test split. This does
not update model weights.
"""

from __future__ import annotations

import argparse
import csv
import json
import math
import sys
from pathlib import Path

REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
MODEL_ROOT = REPOSITORY_ROOT / "model"
sys.path.insert(0, str(MODEL_ROOT / "src"))

DEFAULT_MODEL = MODEL_ROOT / "artifacts" / "face_swap" / "deepfake_hybrid_final.onnx"
DEFAULT_DETECTOR = MODEL_ROOT / "artifacts" / "face_swap" / "yunet.onnx"
DEFAULT_MANIFEST = MODEL_ROOT / "data" / "processed" / "image_manifest.csv"
DEFAULT_OUTPUT = MODEL_ROOT / "reports" / "mobile_photo_face_threshold_calibration.json"
REVIEW_MARGIN = 0.05
TARGET_FPRS = (0.05, 0.10, 0.20)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=DEFAULT_MODEL)
    parser.add_argument("--face-detector", type=Path, default=DEFAULT_DETECTOR)
    parser.add_argument("--manifest", type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument(
        "--target-fprs", nargs="+", type=float, default=list(TARGET_FPRS),
        help="Validation false-positive targets used to select candidate thresholds.",
    )
    return parser.parse_args()


def _score_rows(rows: list[dict[str, object]], cutoff: float) -> dict[str, object]:
    face_rows = [row for row in rows if row["score"] is not None]
    real = [row for row in face_rows if row["label"] == 0]
    fake = [row for row in face_rows if row["label"] == 1]
    predicted_fake = [row for row in face_rows if float(row["score"]) > cutoff]
    false_positives = sum(row["label"] == 0 for row in predicted_fake)
    true_positives = sum(row["label"] == 1 for row in predicted_fake)
    true_negatives = len(real) - false_positives
    false_negatives = len(fake) - true_positives
    precision = true_positives / len(predicted_fake) if predicted_fake else 0.0
    recall = true_positives / len(fake) if fake else 0.0
    fpr = false_positives / len(real) if real else 0.0
    specificity = true_negatives / len(real) if real else 0.0
    accuracy = (true_positives + true_negatives) / len(face_rows) if face_rows else 0.0
    f1 = 2 * precision * recall / (precision + recall) if precision + recall else 0.0
    inconclusive = [
        row for row in face_rows
        if cutoff - 2 * REVIEW_MARGIN <= float(row["score"]) <= cutoff
    ]
    return {
        "decision_cutoff": cutoff,
        "face_images": len(face_rows),
        "no_face_images": len(rows) - len(face_rows),
        "real_images": len(real),
        "fake_images": len(fake),
        "accuracy": accuracy,
        "precision_fake": precision,
        "recall_fake": recall,
        "f1_fake": f1,
        "specificity_real": specificity,
        "false_positive_rate_real": fpr,
        "false_positive_images": false_positives,
        "false_negative_images": false_negatives,
        "inconclusive_images_at_review_margin": len(inconclusive),
    }


def _choose_cutoff(rows: list[dict[str, object]], target_fpr: float) -> float:
    real_scores = [
        float(row["score"])
        for row in rows
        if row["label"] == 0 and row["score"] is not None
    ]
    if not real_scores:
        raise ValueError("The validation split has no real face predictions.")
    candidates = sorted(set(real_scores))
    for candidate in candidates:
        observed_fpr = sum(score > candidate for score in real_scores) / len(real_scores)
        if observed_fpr <= target_fpr:
            return candidate
    return math.nextafter(max(real_scores), math.inf)


def _load_rows(manifest_path: Path) -> dict[str, list[dict[str, str]]]:
    split_rows: dict[str, list[dict[str, str]]] = {"val": [], "test": []}
    with manifest_path.open("r", newline="", encoding="utf-8") as manifest_file:
        for item in csv.DictReader(manifest_file):
            split = item.get("split", "").strip()
            label_name = item.get("class", "").strip().casefold()
            if split not in split_rows:
                continue
            if label_name not in {"real", "fake"}:
                raise ValueError(f"Unexpected class in FF++ manifest: {label_name!r}")
            relative_path = item.get("full_image_path", "").strip()
            if not relative_path:
                raise ValueError("The FF++ manifest is missing full_image_path values.")
            split_rows[split].append(
                {
                    "path": relative_path,
                    "label": "0" if label_name == "real" else "1",
                    "source_video": item.get("source_video", ""),
                    "manipulation_type": item.get("manipulation_type", ""),
                }
            )
    for split in ("val", "test"):
        if not split_rows[split]:
            raise ValueError(f"No {split} examples found in {manifest_path}.")
    return split_rows


def main() -> None:
    args = parse_args()
    for target_fpr in args.target_fprs:
        if not 0.0 < target_fpr < 1.0:
            raise SystemExit("All --target-fprs values must be between 0 and 1.")
    if not args.manifest.is_file():
        raise SystemExit(f"FF++ manifest is missing: {args.manifest}")

    from deepshield_model.face_manipulation import FaceManipulationClassifier

    classifier = FaceManipulationClassifier(args.model, args.face_detector)
    splits = _load_rows(args.manifest)
    scored_splits: dict[str, list[dict[str, object]]] = {}
    for split_name, manifest_rows in splits.items():
        scored: list[dict[str, object]] = []
        for index, row in enumerate(manifest_rows, start=1):
            image_path = (args.manifest.parent / row["path"]).resolve()
            if not image_path.is_file():
                raise FileNotFoundError(f"Manifest image is missing: {image_path}")
            prediction = classifier.predict(image_path.read_bytes())
            score = prediction.manipulation_probability
            scored.append(
                {
                    "label": int(row["label"]),
                    "score": score,
                    "source_video": row["source_video"],
                    "manipulation_type": row["manipulation_type"],
                    "faces_analyzed": prediction.faces_analyzed,
                }
            )
            if index % 500 == 0 or index == len(manifest_rows):
                print(f"{split_name}: scored {index}/{len(manifest_rows)} frames")
        scored_splits[split_name] = scored

    validation = scored_splits["val"]
    test = scored_splits["test"]
    candidates: dict[str, object] = {}
    for target_fpr in args.target_fprs:
        cutoff = _choose_cutoff(validation, target_fpr)
        candidates[f"{target_fpr:.0%}"] = {
            "target_validation_fpr": target_fpr,
            "validation": _score_rows(validation, cutoff),
            "test": _score_rows(test, cutoff),
            "production_threshold_center": cutoff - REVIEW_MARGIN,
            "production_review_margin": REVIEW_MARGIN,
        }

    baseline_cutoff = classifier.threshold + classifier.review_margin
    report = {
        "purpose": "calibrate the active mobile face ONNX score threshold; weights unchanged",
        "model_version": classifier.model_version,
        "model_path": str(args.model.resolve()),
        "dataset": "local FaceForensics++ C23 prepared full frames with official video-separated splits",
        "manifest": str(args.manifest.resolve()),
        "split_selection": "validation only",
        "held_out_test_used_for_selection": False,
        "class_convention": {"real": 0, "fake": 1},
        "baseline": {
            "production_threshold_center": classifier.threshold,
            "production_review_margin": classifier.review_margin,
            "positive_signal_cutoff": baseline_cutoff,
            "validation": _score_rows(validation, baseline_cutoff),
            "test": _score_rows(test, baseline_cutoff),
        },
        "candidates": candidates,
        "notes": [
            "Candidate thresholds are fit on validation frames and then applied unchanged to test frames.",
            "Each full frame is scored through the same YuNet plus face-crop path as the mobile photo route.",
            "The held-out data is FF++ video imagery and may not represent casual phone photos or every manipulation method.",
            "Metrics treat a borderline score as not positive for threshold comparison; deployed predictions retain an inconclusive band.",
        ],
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(args.output.resolve()), "baseline": report["baseline"], "candidates": candidates}, indent=2))


if __name__ == "__main__":
    main()
