"""Calibrate FF++ three-way review bands with validation videos, then report held-out test."""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import sys
from pathlib import Path
from typing import Any

MODEL_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(MODEL_ROOT / "src"))

from deepshield_model.ffpp_data import read_sampled_frames
from deepshield_model.face_preprocessing import FACE_CONTEXT_RATIO, MAX_DETECTION_SIDE
from deepshield_model.metrics import binary_metrics, choose_review_band
from deepshield_model.multimedia_inference import DeepfakeImageClassifier


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--video-manifest", type=Path, default=MODEL_ROOT / "data/processed/video_manifest.csv")
    parser.add_argument("--preparation-report", type=Path, default=MODEL_ROOT / "data/processed/preparation_report.json")
    parser.add_argument("--image-checkpoint", type=Path, default=MODEL_ROOT / "artifacts/deepfake_image_best.pt")
    parser.add_argument("--face-detector", type=Path, default=MODEL_ROOT / "artifacts/face_swap/yunet.onnx")
    parser.add_argument("--video-config", type=Path, default=MODEL_ROOT / "artifacts/deepfake_video_config.json")
    parser.add_argument("--video-reports-dir", type=Path, default=MODEL_ROOT / "reports/video")
    parser.add_argument("--output", type=Path, default=MODEL_ROOT / "config/deepfake_decision_bands.json")
    parser.add_argument("--target-fpr", type=float, default=0.05)
    parser.add_argument("--target-fnr", type=float, default=0.05)
    return parser.parse_args()


def _read_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def _sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _triage_confusion(labels: list[int], scores: list[float], low: float, high: float) -> list[list[int]]:
    matrix = [[0, 0, 0], [0, 0, 0]]
    for label, score in zip(labels, scores):
        decision = 0 if score < low else 1 if score >= high else 2
        matrix[label][decision] += 1
    return matrix


def _score_raw_image_split(
    split: str,
    *,
    rows: list[dict[str, str]],
    dataset_root: Path,
    classifier: DeepfakeImageClassifier,
    video_config: dict[str, Any],
) -> tuple[list[int], list[float], list[float]]:
    selected = [row for row in rows if row.get("split") == split]
    if not selected:
        raise SystemExit(f"No source videos were found for split {split}.")
    labels: list[int] = []
    largest_scores: list[float] = []
    mean_scores: list[float] = []
    for index, row in enumerate(selected, start=1):
        video_path = dataset_root / Path(row["source_video"])
        frames, _ = read_sampled_frames(
            video_path,
            sampling_fps=float(video_config["sampling_fps"]),
            frames_per_video=int(video_config["frames_per_video"]),
            maximum_frames=int(video_config["maximum_frames"]),
        )
        if not frames:
            raise RuntimeError(f"No sampled frame could be decoded for {row.get('video_id')}.")
        # One middle frame per source video prevents repeated frames dominating the image audit.
        rgb = frames[len(frames) // 2][2]
        largest = classifier.predict_rgb(rgb)
        mean = classifier.predict_rgb_batch([rgb], face_aggregation="mean")[0]
        labels.append(1 if row["class"].casefold() == "fake" else 0)
        largest_scores.append(largest.fake_probability)
        mean_scores.append(mean.fake_probability)
        if index % 50 == 0 or index == len(selected):
            print(f"Scored {index}/{len(selected)} raw {split} videos")
    return labels, largest_scores, mean_scores


def _load_video_scores(reports_dir: Path, split: str) -> tuple[list[int], list[float]]:
    path = reports_dir / f"video_{split}_predictions.json"
    if not path.is_file():
        raise SystemExit(f"Missing {path}; run evaluate_video.py --split {split} first.")
    rows = _read_json(path)
    labels = [1 if row["class"].casefold() == "fake" else 0 for row in rows]
    scores = [float(row["mean_fake_probability"]) for row in rows]
    return labels, scores


def main() -> None:
    args = parse_args()
    if not 0.0 < args.target_fpr < 1.0 or not 0.0 < args.target_fnr < 1.0:
        raise SystemExit("--target-fpr and --target-fnr must be between zero and one.")
    for path in (args.video_manifest, args.preparation_report, args.image_checkpoint, args.face_detector, args.video_config):
        if not path.is_file():
            raise SystemExit(f"Required calibration input is missing: {path}")

    preparation = _read_json(args.preparation_report)
    video_config = _read_json(args.video_config)
    checkpoint_hash = _sha256(args.image_checkpoint)
    if video_config.get("image_checkpoint_sha256") != checkpoint_hash:
        raise SystemExit("Video calibration and image checkpoint hashes do not match.")
    with args.video_manifest.open("r", newline="", encoding="utf-8") as stream:
        manifest_rows = list(csv.DictReader(stream))

    classifier = DeepfakeImageClassifier(args.image_checkpoint, args.face_detector)
    split_scores: dict[str, dict[str, list[float] | list[int]]] = {}
    for split in ("val", "test"):
        labels, largest, mean = _score_raw_image_split(
            split,
            rows=manifest_rows,
            dataset_root=Path(preparation["dataset_root"]),
            classifier=classifier,
            video_config=video_config,
        )
        split_scores[split] = {"labels": labels, "largest": largest, "mean": mean}

    image_val_labels = split_scores["val"]["labels"]
    image_val_scores = split_scores["val"]["largest"]
    image_low, image_high = choose_review_band(
        image_val_labels,
        image_val_scores,
        target_false_positive_rate=args.target_fpr,
        target_false_negative_rate=args.target_fnr,
    )
    image_test_labels = split_scores["test"]["labels"]
    image_test_scores = split_scores["test"]["largest"]
    image_test_matrix = _triage_confusion(image_test_labels, image_test_scores, image_low, image_high)
    image_metrics = binary_metrics(image_test_labels, image_test_scores, classifier.threshold)
    image_mean_metrics = binary_metrics(
        split_scores["test"]["labels"], split_scores["test"]["mean"], classifier.threshold
    )

    video_val_labels, video_val_scores = _load_video_scores(args.video_reports_dir, "val")
    video_test_labels, video_test_scores = _load_video_scores(args.video_reports_dir, "test")
    selected_method = _read_json(args.video_reports_dir / "video_val_results.json").get("selected_method")
    if selected_method != "mean" or video_config.get("aggregation_method") != "mean":
        raise SystemExit("The stored video evidence does not match the expected mean aggregation.")
    video_low, video_high = choose_review_band(
        video_val_labels,
        video_val_scores,
        target_false_positive_rate=args.target_fpr,
        target_false_negative_rate=args.target_fnr,
    )
    video_test_matrix = _triage_confusion(video_test_labels, video_test_scores, video_low, video_high)
    detector_hash = _sha256(args.face_detector)
    image_fingerprint = {
        "image_checkpoint_sha256": checkpoint_hash,
        "face_detector_sha256": detector_hash,
        "face_aggregation": "largest",
        "face_context_ratio": FACE_CONTEXT_RATIO,
        "maximum_detection_side": MAX_DETECTION_SIDE,
        "padded_rgb_value": 127,
        "preprocessing_mode": classifier.preprocessing_mode,
        "preprocessing_resolution": classifier.preprocessing_resolution,
        "input_size": classifier.input_size,
        "threshold": classifier.threshold,
        "face_detection_threshold": classifier.detection_threshold,
    }
    video_fingerprint = {
        "image_checkpoint_sha256": checkpoint_hash,
        "video_config_sha256": _sha256(args.video_config),
        "face_aggregation": "mean",
        "face_context_ratio": FACE_CONTEXT_RATIO,
        "maximum_detection_side": MAX_DETECTION_SIDE,
        "padded_rgb_value": 127,
        "aggregation_method": video_config["aggregation_method"],
        "sampling_fps": video_config["sampling_fps"],
        "frames_per_video": video_config["frames_per_video"],
        "maximum_frames": video_config["maximum_frames"],
        "minimum_frames": video_config["minimum_frames"],
    }
    target_metadata = {
        "validation_false_positive_rate": args.target_fpr,
        "validation_false_negative_rate": args.target_fnr,
        "dataset": "FaceForensics++ C23",
        "official_split_commit": preparation.get("official_split_commit"),
        "note": "Operating bands selected on validation scores. Scores are not probability-calibrated and this dataset does not represent all real-world media.",
    }
    output = {
        "schema_version": 1,
        "selection_target": target_metadata,
        "image": {
            "likely_authentic_below": image_low,
            "likely_manipulated_at_or_above": image_high,
            "method": "ffpp_c23_validation_review_band",
            "fingerprint": image_fingerprint,
            "validation": {
                "videos": len(image_val_labels),
                "real_videos": int(sum(label == 0 for label in image_val_labels)),
                "manipulated_videos": int(sum(label == 1 for label in image_val_labels)),
                "one_middle_frame_per_video": True,
                "target_false_positive_rate": args.target_fpr,
                "target_false_negative_rate": args.target_fnr,
            },
            "held_out_test": {
                "videos": len(image_test_labels),
                "real_videos": int(sum(label == 0 for label in image_test_labels)),
                "manipulated_videos": int(sum(label == 1 for label in image_test_labels)),
                "largest_face_binary_metrics_at_legacy_threshold": image_metrics,
                "all_face_mean_binary_metrics_at_legacy_threshold": image_mean_metrics,
                "confusion_rows_real_fake_columns_authentic_manipulated_inconclusive": image_test_matrix,
            },
        },
        "video": {
            "likely_authentic_below": video_low,
            "likely_manipulated_at_or_above": video_high,
            "method": "ffpp_c23_validation_review_band",
            "fingerprint": video_fingerprint,
            "validation": {
                "videos": len(video_val_labels),
                "real_videos": int(sum(label == 0 for label in video_val_labels)),
                "manipulated_videos": int(sum(label == 1 for label in video_val_labels)),
                "target_false_positive_rate": args.target_fpr,
                "target_false_negative_rate": args.target_fnr,
            },
            "held_out_test": {
                "videos": len(video_test_labels),
                "real_videos": int(sum(label == 0 for label in video_test_labels)),
                "manipulated_videos": int(sum(label == 1 for label in video_test_labels)),
                "confusion_rows_real_fake_columns_authentic_manipulated_inconclusive": video_test_matrix,
            },
        },
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(output, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"output": str(args.output), "image_cutoffs": [image_low, image_high], "video_cutoffs": [video_low, video_high]}, indent=2))

if __name__ == "__main__":
    main()
