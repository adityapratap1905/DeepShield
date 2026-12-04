"""Authenticated claim-review search and evidence report APIs."""

from __future__ import annotations

import asyncio
import re
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from pydantic import BaseModel, Field, field_validator, model_validator
from sqlalchemy import select
from sqlalchemy import func
from sqlalchemy.orm import Session
from starlette.concurrency import run_in_threadpool

try:
    from .auth import current_user
    from .database import get_db
    from .models import EvidenceSource, FactCheckClaim, FactCheckReport
    from .services.fact_check import (
        FactCheckProviderError,
        GoogleFactCheckProvider,
        evaluate_reviews,
        match_rationale,
    )
    from .social import _enforce_rate_limit
except ImportError:  # Support importing when the app folder is on sys.path.
    from auth import current_user
    from database import get_db
    from models import EvidenceSource, FactCheckClaim, FactCheckReport
    from services.fact_check import FactCheckProviderError, GoogleFactCheckProvider, evaluate_reviews, match_rationale
    from social import _enforce_rate_limit

router = APIRouter(prefix="/api/v1/fact-check", tags=["fact checking"])
provider = GoogleFactCheckProvider()
MAX_CLAIMS = 5


class TextFactCheckRequest(BaseModel):
    text: str = Field(default="", max_length=20_000)
    claims: list[str] = Field(default_factory=list, max_length=MAX_CLAIMS)
    language_code: str = Field(default="en", min_length=2, max_length=20)

    @field_validator("claims")
    @classmethod
    def validate_claims(cls, values: list[str]) -> list[str]:
        cleaned = [item.strip() for item in values]
        if any(not item or len(item) > 1000 for item in cleaned):
            raise ValueError("Each claim must contain between 1 and 1000 characters.")
        return cleaned

    @field_validator("language_code")
    @classmethod
    def validate_language_code(cls, value: str) -> str:
        value = value.strip()
        if not re.fullmatch(r"[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*", value):
            raise ValueError("Use a valid language code such as en or en-US.")
        return value

    @model_validator(mode="after")
    def require_text_or_claims(self) -> "TextFactCheckRequest":
        self.text = self.text.strip()
        if not self.text and not self.claims:
            raise ValueError("Provide text or at least one claim to check.")
        return self


def _candidate_claims(text: str) -> tuple[list[str], bool]:
    """Split submitted text into visible candidates; this does not classify truth."""
    sentences = [
        item.strip(" \t\r\n-•*\"'")
        for item in re.split(r"(?<=[.!?])\s+|\n+", text)
        if item.strip(" \t\r\n-•*\"'")
    ]
    if not sentences and text.strip():
        sentences = [text.strip()]
    return sentences[:MAX_CLAIMS], len(sentences) > MAX_CLAIMS


def _report_payload(report: FactCheckReport, db: Session) -> dict[str, object]:
    claims_out: list[dict[str, object]] = []
    claims = db.scalars(
        select(FactCheckClaim)
        .where(FactCheckClaim.report_id == report.id)
        .order_by(FactCheckClaim.id)
    )
    for claim in claims:
        sources = db.scalars(
            select(EvidenceSource)
            .where(EvidenceSource.claim_id == claim.id)
            .order_by(EvidenceSource.publisher, EvidenceSource.id)
        )
        claims_out.append({
            "id": claim.id,
            "text": claim.claim_text,
            "verdict": claim.verdict,
            "explanation": claim.explanation,
            "sources": [
                {
                    "publisher": source.publisher,
                    "publisher_site": source.publisher_site,
                    "url": source.source_url,
                    "title": source.title,
                    "rating": source.source_rating,
                    "review_date": source.review_date,
                    "language": source.source_language,
                    "matched_claim": source.matched_claim,
                    "exact_match": source.exact_match,
                    "match_rationale": match_rationale(source.exact_match),
                }
                for source in sources
            ],
        })
    return {
        "id": report.id,
        "provider": report.provider,
        "extraction_method": report.extraction_method,
        "submitted_text": report.submitted_text,
        "verdict": report.verdict,
        "created_at": report.created_at.isoformat() if report.created_at else None,
        "claims": claims_out,
        "is_demo": False,
    }


@router.post("/text", status_code=status.HTTP_201_CREATED)
async def fact_check_text(
    body: TextFactCheckRequest,
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> dict[str, object]:
    user_id = user["id"]
    if not user_id:
        raise HTTPException(status_code=401, detail="Account information is unavailable.")
    _enforce_rate_limit(db, user_id, "fact-check-text", limit=10, window_seconds=3600)
    if not provider.is_configured():
        raise HTTPException(
            status_code=503,
            detail="Fact-check search is not configured. Set DEEPSHIELD_FACT_CHECK_API_KEY.",
        )

    if body.claims:
        candidates, truncated = body.claims, False
        extraction_method = "user_submitted_claims"
    else:
        candidates, truncated = _candidate_claims(body.text)
        extraction_method = "sentence_segmentation_candidates"
    if not candidates:
        raise HTTPException(status_code=422, detail="No candidate statements were found in the submitted text.")

    try:
        retrieved = await asyncio.gather(*(
            run_in_threadpool(provider.search, claim, language_code=body.language_code)
            for claim in candidates
        ))
    except FactCheckProviderError as error:
        error_status = 503 if not provider.is_configured() else 502
        raise HTTPException(status_code=error_status, detail=str(error)) from None

    report_id = str(uuid4())
    report_claims: list[FactCheckClaim] = []
    report_sources: list[EvidenceSource] = []
    response_claims: list[dict[str, object]] = []
    verdicts: list[str] = []
    for claim_text, sources in zip(candidates, retrieved, strict=True):
        verdict, explanation = evaluate_reviews(claim_text, sources)
        verdicts.append(verdict)
        claim_id = str(uuid4())
        report_claims.append(FactCheckClaim(
            id=claim_id,
            report_id=report_id,
            claim_text=claim_text,
            verdict=verdict,
            explanation=explanation,
        ))
        claim_sources: list[dict[str, object]] = []
        for source in sources:
            source_id = str(uuid4())
            report_sources.append(EvidenceSource(
                id=source_id,
                claim_id=claim_id,
                publisher=str(source["publisher"]),
                publisher_site=source.get("publisher_site"),
                source_url=str(source["url"]),
                title=source.get("title"),
                source_rating=source.get("rating"),
                review_date=source.get("review_date"),
                source_language=source.get("language"),
                matched_claim=source.get("matched_claim"),
                exact_match=bool(source.get("exact_match")),
            ))
            claim_sources.append({
                "publisher": source["publisher"],
                "publisher_site": source.get("publisher_site"),
                "url": source["url"],
                "title": source.get("title"),
                "rating": source.get("rating"),
                "review_date": source.get("review_date"),
                "language": source.get("language"),
                "matched_claim": source.get("matched_claim"),
                "exact_match": source.get("exact_match", False),
                "match_rationale": source.get("match_rationale") or match_rationale(bool(source.get("exact_match"))),
            })
        response_claims.append({
            "id": claim_id,
            "text": claim_text,
            "verdict": verdict,
            "explanation": explanation,
            "sources": claim_sources,
        })

    report_verdict = (
        verdicts[0]
        if len(set(verdicts)) == 1
        else "multiple_claim_results"
    )
    report = FactCheckReport(
        id=report_id,
        user_id=user_id,
        provider=provider.provider_name,
        extraction_method=extraction_method,
        submitted_text=body.text,
        verdict=report_verdict,
    )
    db.add(report)
    db.add_all(report_claims)
    db.add_all(report_sources)
    try:
        db.commit()
    except Exception:
        db.rollback()
        raise
    db.refresh(report)
    return {
        "id": report_id,
        "provider": provider.provider_name,
        "extraction_method": extraction_method,
        "submitted_text": body.text,
        "created_at": report.created_at.isoformat() if report.created_at else None,
        "extraction_note": (
            "Sentence segmentation produced candidates, not verified factual claims. Review the candidates before relying on their results."
            if extraction_method == "sentence_segmentation_candidates"
            else "The submitted claim text was checked directly."
        ),
        "candidates_truncated": truncated,
        "verdict": report_verdict,
        "claims": response_claims,
        "is_demo": False,
    }


@router.get("/reports")
def list_fact_check_reports(
    limit: int = Query(default=20, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> dict[str, object]:
    query = select(FactCheckReport).where(FactCheckReport.user_id == user["id"])
    total = db.scalar(
        select(func.count(FactCheckReport.id)).where(FactCheckReport.user_id == user["id"])
    ) or 0
    reports = db.scalars(
        query.order_by(FactCheckReport.created_at.desc(), FactCheckReport.id.desc())
        .offset(offset)
        .limit(limit)
    )
    return {
        "total": total,
        "limit": limit,
        "offset": offset,
        "items": [_report_payload(report, db) for report in reports],
    }


@router.get("/reports/{report_id}")
def get_fact_check_report(
    report_id: str,
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> dict[str, object]:
    report = db.scalar(
        select(FactCheckReport).where(
            FactCheckReport.id == report_id,
            FactCheckReport.user_id == user["id"],
        )
    )
    if report is None:
        raise HTTPException(status_code=404, detail="Fact-check report was not found.")
    return _report_payload(report, db)


@router.delete("/reports/{report_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_fact_check_report(
    report_id: str,
    user: dict[str, str | None] = Depends(current_user),
    db: Session = Depends(get_db),
) -> Response:
    report = db.scalar(
        select(FactCheckReport).where(
            FactCheckReport.id == report_id,
            FactCheckReport.user_id == user["id"],
        )
    )
    if report is None:
        raise HTTPException(status_code=404, detail="Fact-check report was not found.")
    claim_ids = select(FactCheckClaim.id).where(FactCheckClaim.report_id == report_id)
    db.query(EvidenceSource).filter(EvidenceSource.claim_id.in_(claim_ids)).delete(
        synchronize_session=False
    )
    db.query(FactCheckClaim).filter(FactCheckClaim.report_id == report_id).delete(
        synchronize_session=False
    )
    db.delete(report)
    db.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)
