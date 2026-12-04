"""Opt-in photo corrections collected for offline model review."""

from __future__ import annotations

import hashlib
import os
from datetime import datetime, timezone
from io import BytesIO
from pathlib import Path
from uuid import uuid4

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from PIL import Image, UnidentifiedImageError
from sqlalchemy import select
from sqlalchemy.orm import Session

from .auth import current_user
from .database import get_db
from .models import AnalysisRun, ModelFeedback

router = APIRouter(prefix="/api/v1/analyses", tags=["model feedback"])

BACKEND_ROOT = Path(__file__).resolve().parents[1]
_feedback_dir_setting = os.getenv("DEEPSHIELD_MODEL_FEEDBACK_DIR", "").strip()
_configured_feedback_dir = (
    Path(_feedback_dir_setting).expanduser()
    if _feedback_dir_setting
    else BACKEND_ROOT / "data" / "model_feedback"
)
FEEDBACK_DIR = (
    _configured_feedback_dir.resolve()
    if _configured_feedback_dir.is_absolute()
    else (BACKEND_ROOT / _configured_feedback_dir).resolve()
)
MAX_FEEDBACK_IMAGE_BYTES = 15 * 1024 * 1024
MAX_FEEDBACK_IMAGE_PIXELS = 40_000_000
AI_LABELS = {"unsure", "not_ai_generated", "ai_generated", "ai_edited"}
FACE_LABELS = {"unsure", "not_manipulated", "manipulated"}


def _owned_photo_analysis(db: Session, analysis_id: str, user_id: str) -> AnalysisRun:
    analysis = db.scalar(
        select(AnalysisRun).where(
            AnalysisRun.id == analysis_id,
            AnalysisRun.user_id == user_id,
        )
    )
    if analysis is None:
        raise HTTPException(status_code=404, detail="Photo analysis was not found.")
    if analysis.input_type != "image" or analysis.pipeline != "pretrained_onnx_photo_signals":
        raise HTTPException(status_code=400, detail="Feedback is currently available for photo scans only.")
    return analysis


def _feedback_for_user(db: Session, analysis_id: str, user_id: str) -> ModelFeedback | None:
    return db.scalar(
        select(ModelFeedback).where(
            ModelFeedback.analysis_id == analysis_id,
            ModelFeedback.user_id == user_id,
        )
    )


def delete_feedback_image(path_value: str | None) -> None:
    if not path_value:
        return
    path = Path(path_value).resolve()
    try:
        path.relative_to(FEEDBACK_DIR)
    except ValueError:
        return
    path.unlink(missing_ok=True)


def _read_image(upload: UploadFile) -> tuple[bytes, str]:
    contents = upload.file.read(MAX_FEEDBACK_IMAGE_BYTES + 1)
    if not contents:
        raise HTTPException(status_code=400, detail="The contributed photo is empty.")
    if len(contents) > MAX_FEEDBACK_IMAGE_BYTES:
        raise HTTPException(status_code=413, detail="Contributed photo exceeds the 15 MB limit.")

    try:
        with Image.open(BytesIO(contents)) as image:
            image_format = image.format
            if image_format not in {"JPEG", "PNG"}:
                raise HTTPException(status_code=415, detail="Only JPEG and PNG photos can be contributed.")
            if image.width * image.height > MAX_FEEDBACK_IMAGE_PIXELS:
                raise HTTPException(status_code=413, detail="Contributed photo dimensions are too large.")
            image.verify()
    except HTTPException:
        raise
    except (UnidentifiedImageError, OSError, Image.DecompressionBombError) as exc:
        raise HTTPException(status_code=400, detail="The contributed photo is invalid or unreadable.") from exc

    return contents, ".jpg" if image_format == "JPEG" else ".png"


@router.get("/{analysis_id}/feedback")
def get_photo_feedback(
    analysis_id: str,
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> dict[str, object]:
    user_id = user["id"]
    if not user_id:
        raise HTTPException(status_code=401, detail="Account information is unavailable.")
    _owned_photo_analysis(db, analysis_id, user_id)
    feedback = _feedback_for_user(db, analysis_id, user_id)
    if feedback is None:
        return {"submitted": False, "image_retained": False}
    return {
        "submitted": True,
        "feedback_id": feedback.id,
        "ai_generation_label": feedback.ai_generation_label,
        "face_manipulation_label": feedback.face_manipulation_label,
        "image_retained": feedback.image_path is not None,
        "review_status": feedback.review_status,
    }


@router.post("/{analysis_id}/feedback")
def submit_photo_feedback(
    analysis_id: str,
    ai_generation_label: str = Form(...),
    face_manipulation_label: str = Form(...),
    include_photo_for_training: bool = Form(False),
    image: UploadFile | None = File(default=None),
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> dict[str, object]:
    user_id = user["id"]
    if not user_id:
        raise HTTPException(status_code=401, detail="Account information is unavailable.")
    _owned_photo_analysis(db, analysis_id, user_id)

    if ai_generation_label not in AI_LABELS:
        raise HTTPException(status_code=422, detail="Choose a valid AI-image-status correction.")
    if face_manipulation_label not in FACE_LABELS:
        raise HTTPException(status_code=422, detail="Choose a valid face-manipulation correction.")
    if ai_generation_label == "unsure" and face_manipulation_label == "unsure":
        raise HTTPException(status_code=422, detail="Choose at least one correction you are confident about.")
    feedback = _feedback_for_user(db, analysis_id, user_id)
    if include_photo_for_training and image is None and not (
        feedback is not None and feedback.image_path is not None
    ):
        raise HTTPException(status_code=400, detail="Select the original photo to contribute it.")

    contents: bytes | None = None
    extension: str | None = None
    if include_photo_for_training and image is not None:
        contents, extension = _read_image(image)

    if feedback is None:
        feedback = ModelFeedback(
            id=str(uuid4()),
            analysis_id=analysis_id,
            user_id=user_id,
            ai_generation_label=ai_generation_label,
            face_manipulation_label=face_manipulation_label,
            review_status="pending_review",
        )
        db.add(feedback)
    else:
        feedback.ai_generation_label = ai_generation_label
        feedback.face_manipulation_label = face_manipulation_label
        feedback.review_status = "pending_review"
        feedback.reviewed_at = None
        feedback.review_notes = None

    old_image_path = feedback.image_path
    new_image_path: Path | None = None
    if contents is not None and extension is not None:
        user_folder = hashlib.sha256(user_id.encode("utf-8")).hexdigest()[:24]
        destination_dir = FEEDBACK_DIR / user_folder
        destination_dir.mkdir(parents=True, exist_ok=True)
        new_image_path = destination_dir / f"{uuid4()}{extension}"
        temporary_path = new_image_path.with_name(new_image_path.name + ".tmp")
        temporary_path.write_bytes(contents)
        temporary_path.replace(new_image_path)
        feedback.image_path = str(new_image_path.resolve())
        feedback.image_sha256 = hashlib.sha256(contents).hexdigest()
        feedback.image_consent_at = datetime.now(timezone.utc)
    elif not include_photo_for_training:
        feedback.image_path = None
        feedback.image_sha256 = None
        feedback.image_consent_at = None

    try:
        db.commit()
    except Exception:
        db.rollback()
        if new_image_path is not None:
            new_image_path.unlink(missing_ok=True)
        raise

    if old_image_path and old_image_path != feedback.image_path:
        delete_feedback_image(old_image_path)

    return {
        "submitted": True,
        "feedback_id": feedback.id,
        "review_status": feedback.review_status,
        "image_retained": feedback.image_path is not None,
        "message": "Correction saved for review. Model weights are not updated automatically.",
    }


@router.delete("/{analysis_id}/feedback")
def delete_photo_feedback(
    analysis_id: str,
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> dict[str, bool]:
    user_id = user["id"]
    if not user_id:
        raise HTTPException(status_code=401, detail="Account information is unavailable.")
    _owned_photo_analysis(db, analysis_id, user_id)
    feedback = _feedback_for_user(db, analysis_id, user_id)
    if feedback is None:
        return {"deleted": False}
    image_path = feedback.image_path
    db.delete(feedback)
    db.commit()
    delete_feedback_image(image_path)
    return {"deleted": True}
