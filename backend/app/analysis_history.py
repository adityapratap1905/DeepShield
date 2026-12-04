"""Authenticated access to a user's persisted analysis history."""

from __future__ import annotations

import json

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from sqlalchemy import func, select
from sqlalchemy.orm import Session

try:
    from .auth import current_user
    from .database import get_db
    from .models import AnalysisFinding, AnalysisRun, FactCheckClaim, FactCheckReport, ModelFeedback
    from .model_feedback import delete_feedback_image
    from .services.fact_check import GoogleFactCheckProvider
    from .services.url_reputation import GoogleWebRiskProvider
except ImportError:  # Support importing when the app folder is on sys.path.
    from auth import current_user
    from database import get_db
    from models import AnalysisFinding, AnalysisRun, FactCheckClaim, FactCheckReport, ModelFeedback
    from model_feedback import delete_feedback_image
    from services.fact_check import GoogleFactCheckProvider
    from services.url_reputation import GoogleWebRiskProvider

router = APIRouter(prefix="/api/v1/analyses", tags=["analysis history"])


def _finding_payload(item: AnalysisFinding) -> dict[str, object]:
    return {
        "id": item.id,
        "domain": item.domain,
        "detector": item.detector,
        "model_version": item.model_version,
        "verdict": item.verdict,
        "positive": item.positive,
        "score": item.score,
        "score_semantics": item.score_semantics,
        "threshold": item.threshold,
        "calibrated": item.calibrated,
        "details": json.loads(item.details_json),
    }


def _run_payload(run: AnalysisRun, db: Session) -> dict[str, object]:
    result = json.loads(run.result_json)
    extra = result.get("extra_data")
    extra = extra if isinstance(extra, dict) else {}
    no_strong_image_signals = (
        run.pipeline == "pretrained_onnx_photo_signals"
        and extra.get("prediction") == "no_ai_generation_signal"
        and extra.get("face_manipulation_prediction") == "no_face_manipulation_signal"
        and int(extra.get("faces_analyzed", 0) or 0) > 0
    )
    scanned_at = result.get("scanned_at") or (
        run.created_at.isoformat() if run.created_at else None
    )
    return {
        "id": run.id,
        "analysis_id": run.id,
        "input_type": run.input_type,
        "pipeline": run.pipeline,
        "target": run.target,
        "scan_type": "file" if run.input_type == "image" else run.input_type,
        "scanned_at": scanned_at,
        "created_at": scanned_at,
        "threat_level": result.get("threat_level", "medium"),
        # This legacy field drives the UI's "No strong signal" filter; it is
        # never set for the FF++ REAL label or used as proof of authenticity.
        "is_safe": no_strong_image_signals,
        "confidence_score": result.get("confidence_score", result.get("fake_probability", 0.0)),
        "result": result,
        "result_data": result,
        "findings": [
            _finding_payload(item)
            for item in db.scalars(
                select(AnalysisFinding)
                .where(AnalysisFinding.analysis_id == run.id)
                .order_by(AnalysisFinding.created_at, AnalysisFinding.id)
            )
        ],
    }


@router.get("/summary")
def get_analysis_summary(
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> dict[str, object]:
    user_id = user["id"]
    total_scans = db.scalar(
        select(func.count(AnalysisRun.id)).where(AnalysisRun.user_id == user_id)
    ) or 0
    grouped = db.execute(
        select(AnalysisFinding.domain, func.count(AnalysisFinding.id))
        .join(AnalysisRun, AnalysisRun.id == AnalysisFinding.analysis_id)
        .where(AnalysisRun.user_id == user_id, AnalysisFinding.positive.is_(True))
        .group_by(AnalysisFinding.domain)
    ).all()
    positives = {domain: count for domain, count in grouped}
    fact_check_rows = db.execute(
        select(FactCheckClaim.verdict, func.count(FactCheckClaim.id))
        .join(FactCheckReport, FactCheckReport.id == FactCheckClaim.report_id)
        .where(FactCheckReport.user_id == user_id)
        .group_by(FactCheckClaim.verdict)
    ).all()
    fact_check_counts = {verdict: count for verdict, count in fact_check_rows}
    return {
        "total_scans": total_scans,
        "ai_generated_detected": positives.get("ai_generation", 0),
        "manipulation_signals_detected": positives.get("manipulation", 0),
        "deepfakes_suspected": positives.get("deepfake", 0),
        "fact_checking": {
            "available": GoogleFactCheckProvider.is_configured(),
            "supported_claims": fact_check_counts.get("supported", 0),
            "contradicted_claims": fact_check_counts.get("contradicted", 0),
            "partially_supported_claims": fact_check_counts.get("partially_supported", 0),
            "misleading_claims": fact_check_counts.get("misleading", 0),
            "unverified_claims": fact_check_counts.get("unverified", 0),
            "insufficient_evidence_claims": fact_check_counts.get("insufficient_evidence", 0),
        },
        "website_security": {
            "available": GoogleWebRiskProvider.is_configured(),
            "threat_list_matches": positives.get("website_security", 0),
        },
    }


@router.get("")
def list_analyses(
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> dict[str, object]:
    user_id = user["id"]
    query = select(AnalysisRun).where(AnalysisRun.user_id == user_id)
    total = db.scalar(select(func.count(AnalysisRun.id)).where(AnalysisRun.user_id == user_id)) or 0
    items = db.scalars(
        query.order_by(AnalysisRun.created_at.desc(), AnalysisRun.id.desc())
        .offset(offset)
        .limit(limit)
    )
    return {
        "total": total,
        "limit": limit,
        "offset": offset,
        "items": [_run_payload(item, db) for item in items],
    }


@router.get("/{analysis_id}")
def get_analysis(
    analysis_id: str,
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> dict[str, object]:
    run = db.scalar(
        select(AnalysisRun).where(
            AnalysisRun.id == analysis_id,
            AnalysisRun.user_id == user["id"],
        )
    )
    if run is None:
        raise HTTPException(status_code=404, detail="Analysis was not found.")
    return _run_payload(run, db)


@router.delete("/{analysis_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_analysis(
    analysis_id: str,
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> Response:
    run = db.scalar(
        select(AnalysisRun).where(
            AnalysisRun.id == analysis_id,
            AnalysisRun.user_id == user["id"],
        )
    )
    if run is None:
        raise HTTPException(status_code=404, detail="Analysis was not found.")
    feedback_rows = db.scalars(
        select(ModelFeedback).where(ModelFeedback.analysis_id == analysis_id)
    ).all()
    feedback_images = [item.image_path for item in feedback_rows]
    for item in feedback_rows:
        db.delete(item)
    db.query(AnalysisFinding).filter(AnalysisFinding.analysis_id == analysis_id).delete(
        synchronize_session=False
    )
    db.delete(run)
    db.commit()
    for image_path in feedback_images:
        delete_feedback_image(image_path)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.delete("", status_code=status.HTTP_204_NO_CONTENT)
def clear_analysis_history(
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> Response:
    user_runs = select(AnalysisRun.id).where(AnalysisRun.user_id == user["id"])
    feedback_rows = db.scalars(
        select(ModelFeedback).where(ModelFeedback.user_id == user["id"])
    ).all()
    feedback_images = [item.image_path for item in feedback_rows]
    for item in feedback_rows:
        db.delete(item)
    db.query(AnalysisFinding).filter(AnalysisFinding.analysis_id.in_(user_runs)).delete(
        synchronize_session=False
    )
    db.query(AnalysisRun).filter(AnalysisRun.user_id == user["id"]).delete(
        synchronize_session=False
    )
    db.commit()
    for image_path in feedback_images:
        delete_feedback_image(image_path)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
