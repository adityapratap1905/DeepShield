"""Authenticated website reputation checks and account-owned scan history."""

from __future__ import annotations

from datetime import datetime, timezone
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session
from starlette.concurrency import run_in_threadpool

try:
    from .auth import current_user
    from .database import get_db
    from .services.analysis_store import finding, persist_analysis
    from .services.url_reputation import (
        GoogleWebRiskProvider,
        UrlReputationError,
        normalize_public_url,
    )
    from .social import _enforce_rate_limit
except ImportError:  # Support importing when the app folder is on sys.path.
    from auth import current_user
    from database import get_db
    from services.analysis_store import finding, persist_analysis
    from services.url_reputation import GoogleWebRiskProvider, UrlReputationError, normalize_public_url
    from social import _enforce_rate_limit


router = APIRouter(prefix="/api/v1/security", tags=["website security"])
provider = GoogleWebRiskProvider()


class UrlCheckRequest(BaseModel):
    url: str = Field(min_length=1, max_length=2048)


@router.post("/check-url")
async def check_url(
    body: UrlCheckRequest,
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> dict[str, object]:
    user_id = user["id"]
    if not user_id:
        raise HTTPException(status_code=401, detail="Account information is unavailable.")
    try:
        submitted_url, host = normalize_public_url(body.url)
    except ValueError as error:
        raise HTTPException(status_code=422, detail=str(error)) from error
    _enforce_rate_limit(db, user_id, "website-security-url", limit=30, window_seconds=3600)
    if not provider.is_configured():
        raise HTTPException(
            status_code=503,
            detail="Website reputation checks are unavailable. Configure DEEPSHIELD_WEB_RISK_API_KEY on the server.",
        )
    try:
        result = await run_in_threadpool(provider.lookup, submitted_url)
    except UrlReputationError as error:
        raise HTTPException(status_code=502, detail=str(error)) from error

    analysis_id = str(uuid4())
    created_at = datetime.now(timezone.utc).isoformat()
    result.update({
        "id": analysis_id,
        "analysis_id": analysis_id,
        "input_type": "url",
        "scan_type": "url",
        "pipeline": "web_risk_lookup",
        "target": host,
        "target_host": host,
        "threat_level": "high" if result["verdict"] == "listed_threat" else "unknown",
        "confidence_score": None,
        "is_safe": False,
        "reasons": [result["explanation"]],
        "recommendation": (
            "Avoid opening this URL until you verify it through a trusted source."
            if result["verdict"] == "listed_threat"
            else "A missing list match is not proof of safety. Verify the source before sharing or entering sensitive information."
        ),
        "extra_data": {
            key: result[key]
            for key in ("provider", "verdict", "threat_types", "match_expires_at", "explanation")
        },
        "created_at": created_at,
        "scanned_at": created_at,
        "is_demo": False,
    })
    matched = result["verdict"] == "listed_threat"
    persist_analysis(
        db,
        analysis_id=analysis_id,
        user_id=user_id,
        input_type="url",
        pipeline="web_risk_lookup",
        # Store only the host in account history; full paths and query strings can contain private tokens.
        target=host,
        result=result,
        findings=[finding(
            analysis_id=analysis_id,
            domain="website_security",
            detector=provider.provider_name,
            verdict=str(result["verdict"]),
            positive=matched,
            score=None,
            model_version=None,
            score_semantics="threat_list_match",
            calibrated=False,
            details={
                "threat_types": result["threat_types"],
                "match_expires_at": result["match_expires_at"],
            },
        )],
    )
    # The submitted path/query is intentionally omitted from the response and persisted report.
    return result
