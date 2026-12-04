"""Persistence helpers for account-owned analysis history."""

from __future__ import annotations

import json
import math
from typing import Any

from sqlalchemy.orm import Session

try:
    from ..models import AnalysisFinding, AnalysisRun
except ImportError:  # Support importing when the app folder is on sys.path.
    from models import AnalysisFinding, AnalysisRun


def _json(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), allow_nan=False)


def persist_analysis(
    db: Session,
    *,
    analysis_id: str,
    user_id: str,
    input_type: str,
    pipeline: str,
    target: str,
    result: dict[str, Any],
    findings: list[dict[str, Any]],
) -> None:
    """Store a completed result and its independent detector findings atomically."""
    run = AnalysisRun(
        id=analysis_id,
        user_id=user_id,
        input_type=input_type,
        pipeline=pipeline,
        target=target,
        result_json=_json(result),
    )
    db.add(run)
    for finding in findings:
        score = finding.get("score")
        threshold = finding.get("threshold")
        if score is not None and not math.isfinite(float(score)):
            score = None
        if threshold is not None and not math.isfinite(float(threshold)):
            threshold = None
        db.add(
            AnalysisFinding(
                id=finding["id"],
                analysis_id=analysis_id,
                domain=finding["domain"],
                detector=finding["detector"],
                model_version=finding.get("model_version"),
                verdict=finding["verdict"],
                positive=finding.get("positive"),
                score=float(score) if score is not None else None,
                score_semantics=finding.get("score_semantics", "not_applicable"),
                threshold=float(threshold) if threshold is not None else None,
                calibrated=bool(finding.get("calibrated", False)),
                details_json=_json(finding.get("details", {})),
            )
        )
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise


def finding(
    *,
    analysis_id: str,
    domain: str,
    detector: str,
    verdict: str,
    positive: bool | None,
    score: float | None,
    model_version: str | None,
    threshold: float | None = None,
    calibrated: bool = False,
    score_semantics: str = "uncalibrated_model_score",
    details: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Build a normalized finding while retaining model-specific detail."""
    from uuid import uuid4

    return {
        "id": str(uuid4()),
        "analysis_id": analysis_id,
        "domain": domain,
        "detector": detector,
        "model_version": model_version,
        "verdict": verdict,
        "positive": positive,
        "score": score,
        "score_semantics": score_semantics,
        "threshold": threshold,
        "calibrated": calibrated,
        "details": details or {},
    }
