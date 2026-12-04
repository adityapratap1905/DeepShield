"""Export explicitly contributed, human-approved images as a review dataset."""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import shutil
import sys
from pathlib import Path

REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPOSITORY_ROOT / "backend"))

LABELS = {
    "ai_generation": {
        "ai_generated": "ai_generated",
        "not_ai_generated": "not_ai_generated",
    },
    "ai_edit_detection": {
        "ai_edited": "ai_edited",
    },
    "face_manipulation": {
        "manipulated": "manipulated",
        "not_manipulated": "not_manipulated",
    },
}


def _manifest_value(value: object) -> str:
    return "" if value is None else str(value)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output-dir", type=Path, required=True,
        help="New or empty directory to receive copied approved images and manifest.csv.",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    output_dir = args.output_dir.expanduser().resolve()
    if output_dir.exists() and (not output_dir.is_dir() or any(output_dir.iterdir())):
        raise SystemExit(f"Output directory must be new or empty: {output_dir}")

    from sqlalchemy import select

    from app.database import SessionLocal
    from app.models import AnalysisRun, ModelFeedback

    with SessionLocal() as db:
        rows = db.execute(
            select(ModelFeedback, AnalysisRun)
            .join(AnalysisRun, AnalysisRun.id == ModelFeedback.analysis_id)
            .where(ModelFeedback.review_status == "approved")
            .order_by(ModelFeedback.created_at.asc(), ModelFeedback.id.asc())
        ).all()

        records: list[dict[str, str]] = []
        skipped = 0
        seen_examples: dict[tuple[str, str], str] = {}
        for feedback, analysis in rows:
            if not feedback.image_path or not feedback.image_consent_at:
                skipped += 1
                continue
            source = Path(feedback.image_path).resolve()
            if not source.is_file():
                skipped += 1
                print(f"Skipping missing contributed image for feedback {feedback.id}.")
                continue
            actual_hash = hashlib.sha256(source.read_bytes()).hexdigest()
            if actual_hash != feedback.image_sha256:
                skipped += 1
                print(f"Skipping image with a hash mismatch for feedback {feedback.id}.")
                continue

            result = json.loads(analysis.result_json)
            extra = result.get("extra_data") or {}
            examples = (
                ("ai_generation", feedback.ai_generation_label, "prediction", "ai_generated_probability", "model_version"),
                ("ai_edit_detection", feedback.ai_generation_label, "prediction", "ai_generated_probability", "model_version"),
                (
                    "face_manipulation", feedback.face_manipulation_label,
                    "face_manipulation_prediction", "face_manipulation_probability",
                    "face_model_version",
                ),
            )
            copied_domains = 0
            for domain, submitted_label, prediction_key, score_key, version_key in examples:
                label = LABELS[domain].get(submitted_label)
                if label is None:
                    continue
                example_key = (domain, actual_hash)
                previous_label = seen_examples.get(example_key)
                if previous_label is not None:
                    if previous_label != label:
                        raise SystemExit(
                            f"Conflicting reviewed labels for duplicate image {actual_hash} in {domain}; "
                            "resolve the feedback before exporting."
                        )
                    skipped += 1
                    continue
                seen_examples[example_key] = label
                relative_path = Path(domain) / label / f"feedback-{feedback.id}{source.suffix.lower()}"
                destination = output_dir / relative_path
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source, destination)
                records.append(
                    {
                        "feedback_id": feedback.id,
                        "analysis_id": analysis.id,
                        "domain": domain,
                        "label": label,
                        "image": relative_path.as_posix(),
                        "sha256": actual_hash,
                        "source_model_version": _manifest_value(extra.get(version_key)),
                        "source_prediction": _manifest_value(extra.get(prediction_key)),
                        "source_score": _manifest_value(extra.get(score_key)),
                    }
                )
                copied_domains += 1
            if copied_domains == 0:
                skipped += 1

    if not records:
        raise SystemExit("No approved, consented, hash-verified images with known labels were available.")
    output_dir.mkdir(parents=True, exist_ok=True)
    manifest_path = output_dir / "manifest.csv"
    with manifest_path.open("w", encoding="utf-8-sig", newline="") as manifest_file:
        writer = csv.DictWriter(manifest_file, fieldnames=list(records[0]))
        writer.writeheader()
        writer.writerows(records)
    print(
        f"Exported {len(records)} labeled domain examples to {output_dir}; "
        f"skipped {skipped} entries. Review the dataset and split by source image before training."
    )
    print("These examples are not directly compatible with the active mobile ONNX model's training pipeline.")


if __name__ == "__main__":
    main()
