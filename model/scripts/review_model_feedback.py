"""Review user-submitted photo corrections before considering them for training."""

from __future__ import annotations

import argparse
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPOSITORY_ROOT / "backend"))


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)

    listing = commands.add_parser("list", help="List corrections awaiting review")
    listing.add_argument(
        "--status", choices=("pending_review", "approved", "rejected", "all"),
        default="pending_review",
    )

    for name, help_text in (
        ("approve", "Approve one correction after reviewing its label"),
        ("reject", "Reject one correction after reviewing its label"),
    ):
        command = commands.add_parser(name, help=help_text)
        command.add_argument("feedback_id")
        command.add_argument("--notes", default="")
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    from sqlalchemy import select

    from app.database import SessionLocal
    from app.models import AnalysisRun, ModelFeedback

    with SessionLocal() as db:
        if args.command == "list":
            query = select(ModelFeedback, AnalysisRun).join(
                AnalysisRun, AnalysisRun.id == ModelFeedback.analysis_id
            )
            if args.status != "all":
                query = query.where(ModelFeedback.review_status == args.status)
            rows = db.execute(
                query.order_by(ModelFeedback.created_at.asc(), ModelFeedback.id.asc())
            ).all()
            if not rows:
                print("No matching model feedback.")
                return
            for feedback, analysis in rows:
                result = json.loads(analysis.result_json)
                extra = result.get("extra_data") or {}
                print(
                    f"id={feedback.id} status={feedback.review_status} "
                    f"ai_label={feedback.ai_generation_label} "
                    f"face_label={feedback.face_manipulation_label} "
                    f"image_retained={feedback.image_path is not None} "
                    f"target={analysis.target!r}"
                )
                print(
                    "  original_outputs="
                    f"ai:{extra.get('prediction')} ({extra.get('ai_generated_probability')}) "
                    f"face:{extra.get('face_manipulation_prediction')} "
                    f"({extra.get('face_manipulation_probability')})"
                )
                if feedback.image_path:
                    print(f"  contributed_image={feedback.image_path}")
            return

        if len(args.notes) > 500:
            raise SystemExit("--notes must be 500 characters or fewer.")
        feedback = db.scalar(
            select(ModelFeedback).where(ModelFeedback.id == args.feedback_id)
        )
        if feedback is None:
            raise SystemExit(f"Feedback {args.feedback_id!r} was not found.")
        feedback.review_status = "approved" if args.command == "approve" else "rejected"
        feedback.reviewed_at = datetime.now(timezone.utc)
        feedback.review_notes = args.notes.strip() or None
        db.commit()
        if args.command == "approve" and not feedback.image_path:
            print("Approved the labels; no photo was retained, so this entry cannot be exported as an image.")
        else:
            print(f"Feedback {feedback.id} marked {feedback.review_status}.")


if __name__ == "__main__":
    main()
