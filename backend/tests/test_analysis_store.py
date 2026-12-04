"""Tests for atomic analysis-history persistence."""

from __future__ import annotations

import asyncio
import json
import os
import unittest
from dataclasses import dataclass
from datetime import datetime, timezone
from io import BytesIO
from types import SimpleNamespace
from unittest.mock import patch

import numpy as np
from fastapi import UploadFile
from PIL import Image
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session
from fastapi import HTTPException

from app.analysis_history import get_analysis, get_analysis_summary, list_analyses
from app.fact_checking import (
    TextFactCheckRequest,
    delete_fact_check_report,
    fact_check_text,
    get_fact_check_report,
)
from app.website_security import check_url, UrlCheckRequest
from app.database import Base
from app.models import AnalysisFinding, AnalysisRun, EvidenceSource, FactCheckReport, User
from app.services.analysis_store import finding, persist_analysis
from app.services.fact_check import FactCheckProviderError, GoogleFactCheckProvider, evaluate_reviews
from app.services.url_reputation import (
    GoogleWebRiskProvider,
    UrlReputationError,
    normalize_public_url,
)
from app.main import app, detect_ffpp_image, scan_image


@dataclass
class _FFPPImagePrediction:
    media_type: str = "image"
    prediction: str = "FAKE"
    fake_probability: float = 0.95
    confidence: float = 0.95
    threshold: float = 0.18
    faces_detected: int = 1
    faces_analyzed: int = 1
    preprocessing_mode: str = "face_crop"
    face_aggregation: str = "largest"
    assessment: str = "likely_manipulated"
    assessment_method: str = "ffpp_validation_review_band"


class AnalysisStoreTests(unittest.TestCase):
    def setUp(self) -> None:
        self.engine = create_engine("sqlite:///:memory:")
        Base.metadata.create_all(self.engine)
        self.session = Session(self.engine)
        self.user_id = "user-1"
        self.session.add(
            User(
                id=self.user_id,
                name="Test User",
                email="test@example.com",
                password_hash="hash",
                password_salt="salt",
                created_at=datetime.now(timezone.utc).isoformat(),
            )
        )
        self.session.commit()

    def tearDown(self) -> None:
        self.session.close()
        self.engine.dispose()

    def test_persists_result_and_independent_findings(self) -> None:
        analysis_id = "analysis-1"
        result = {
            "id": analysis_id,
            "analysis_id": analysis_id,
            "scanned_at": "2026-11-06T00:00:00+00:00",
            "extra_data": {"ai_generated_probability": 0.73},
        }
        findings = [
            finding(
                analysis_id=analysis_id,
                domain="ai_generation",
                detector="community_forensics_onnx",
                verdict="ai_generated",
                positive=True,
                score=0.73,
                model_version="test-model-a",
            ),
            finding(
                analysis_id=analysis_id,
                domain="manipulation",
                detector="face_manipulation_onnx",
                verdict="not_run",
                positive=None,
                score=None,
                model_version="test-model-b",
            ),
        ]

        persist_analysis(
            self.session,
            analysis_id=analysis_id,
            user_id=self.user_id,
            input_type="image",
            pipeline="test_pipeline",
            target="sample.png",
            result=result,
            findings=findings,
        )

        saved = self.session.get(AnalysisRun, analysis_id)
        self.assertIsNotNone(saved)
        self.assertEqual(json.loads(saved.result_json), result)
        stored_findings = list(
            self.session.scalars(
                select(AnalysisFinding)
                .where(AnalysisFinding.analysis_id == analysis_id)
                .order_by(AnalysisFinding.domain)
            )
        )
        self.assertEqual([item.domain for item in stored_findings], ["ai_generation", "manipulation"])
        self.assertEqual(stored_findings[0].score, 0.73)
        self.assertIsNone(stored_findings[1].positive)

    def test_history_and_summary_are_scoped_to_the_account(self) -> None:
        analysis_id = "analysis-private"
        persist_analysis(
            self.session,
            analysis_id=analysis_id,
            user_id=self.user_id,
            input_type="image",
            pipeline="test_pipeline",
            target="private.png",
            result={"id": analysis_id, "scanned_at": "2026-11-06T00:00:00+00:00"},
            findings=[
                finding(
                    analysis_id=analysis_id,
                    domain="ai_generation",
                    detector="test_detector",
                    verdict="ai_generated",
                    positive=True,
                    score=0.8,
                    model_version="test-model",
                )
            ],
        )
        other_id = "user-2"
        self.session.add(
            User(
                id=other_id,
                name="Other User",
                email="other@example.com",
                password_hash="hash",
                password_salt="salt",
                created_at=datetime.now(timezone.utc).isoformat(),
            )
        )
        self.session.commit()

        own_history = list_analyses(50, 0, {"id": self.user_id}, self.session)
        other_history = list_analyses(50, 0, {"id": other_id}, self.session)
        with patch.object(GoogleFactCheckProvider, "is_configured", return_value=False):
            summary = get_analysis_summary({"id": self.user_id}, self.session)
        self.assertEqual([row["id"] for row in own_history["items"]], [analysis_id])
        self.assertEqual(other_history["items"], [])
        self.assertEqual(summary["total_scans"], 1)
        self.assertEqual(summary["ai_generated_detected"], 1)
        self.assertFalse(summary["fact_checking"]["available"])
        self.assertEqual(summary["fact_checking"]["supported_claims"], 0)
        with self.assertRaises(HTTPException) as error:
            get_analysis(analysis_id, {"id": other_id}, self.session)
        self.assertEqual(error.exception.status_code, 404)

    def test_authenticated_photo_route_returns_and_stores_one_shared_id(self) -> None:
        output = BytesIO()
        Image.new("RGB", (2, 2), color="white").save(output, format="PNG")
        upload = UploadFile(filename="sample.png", file=BytesIO(output.getvalue()))
        app.state.classifier = SimpleNamespace(
            predict=lambda _data: SimpleNamespace(
                prediction="ai_generated",
                ai_generated_probability=0.7,
                threshold=0.5,
                model_version="test-image-model",
            )
        )
        app.state.face_classifier = SimpleNamespace(
            predict=lambda _data: SimpleNamespace(
                prediction="face_manipulation_signal",
                manipulation_probability=0.8,
                faces_analyzed=1,
                face_count=1,
                model_version="test-face-model",
                raw_prediction="face_manipulation_signal",
                per_face_scores=(0.8,),
                supporting_faces=1,
            ),
            detection_threshold=0.65,
            threshold=0.5,
            review_margin=0.05,
        )

        response = asyncio.run(scan_image(upload, {"id": self.user_id}, self.session))

        self.assertEqual(response["id"], response["analysis_id"])
        saved = self.session.get(AnalysisRun, response["analysis_id"])
        self.assertIsNotNone(saved)
        stored_findings = list(
            self.session.scalars(
                select(AnalysisFinding).where(
                    AnalysisFinding.analysis_id == response["analysis_id"]
                )
            )
        )
        self.assertEqual({item.domain for item in stored_findings}, {"ai_generation", "manipulation"})
        self.assertEqual(response["extra_data"]["model_version"], "test-image-model")
        self.assertEqual(response["extra_data"]["ai_generation_assessment"], "inconclusive")
        self.assertEqual(response["quality_assessment"]["status"], "warning")
        self.assertTrue(any("Image quality or lighting" in reason for reason in response["reasons"]))
        self.assertTrue(all(item.positive is None for item in stored_findings))

    def test_ffpp_image_quality_warning_makes_finding_inconclusive_but_keeps_raw_score(self) -> None:
        output = BytesIO()
        Image.new("RGB", (128, 128), color=(8, 8, 8)).save(output, format="PNG")
        upload = UploadFile(filename="dark-photo.png", file=BytesIO(output.getvalue()))
        previous_classifier = getattr(app.state, "deepfake_image_classifier", None)
        app.state.deepfake_image_classifier = SimpleNamespace(
            predict_image_bytes=lambda _data: _FFPPImagePrediction(),
            model_version="test-ffpp-model",
        )
        self.addCleanup(setattr, app.state, "deepfake_image_classifier", previous_classifier)

        response = asyncio.run(detect_ffpp_image(upload, {"id": self.user_id}, self.session))

        self.assertEqual(response["prediction"], "FAKE")
        self.assertEqual(response["assessment"], "inconclusive")
        self.assertEqual(response["assessment_method"], "image_quality_limited")
        finding_row = self.session.scalar(
            select(AnalysisFinding).where(
                AnalysisFinding.analysis_id == response["analysis_id"]
            )
        )
        self.assertIsNotNone(finding_row)
        self.assertEqual(finding_row.verdict, "inconclusive")
        self.assertIsNone(finding_row.positive)
        details = json.loads(finding_row.details_json)
        self.assertEqual(details["raw_prediction"], "FAKE")
        self.assertEqual(details["raw_assessment"], "likely_manipulated")
        self.assertTrue(details["quality_limited"])

    def test_ffpp_image_without_quality_warning_keeps_model_assessment(self) -> None:
        rng = np.random.default_rng(43)
        pixels = rng.integers(40, 210, size=(512, 512, 3), dtype=np.uint8)
        output = BytesIO()
        Image.fromarray(pixels, mode="RGB").save(output, format="PNG")
        upload = UploadFile(filename="clear-photo.png", file=BytesIO(output.getvalue()))
        previous_classifier = getattr(app.state, "deepfake_image_classifier", None)
        app.state.deepfake_image_classifier = SimpleNamespace(
            predict_image_bytes=lambda _data: _FFPPImagePrediction(),
            model_version="test-ffpp-model",
        )
        self.addCleanup(setattr, app.state, "deepfake_image_classifier", previous_classifier)

        response = asyncio.run(detect_ffpp_image(upload, {"id": self.user_id}, self.session))

        self.assertEqual(response["prediction"], "FAKE")
        self.assertEqual(response["assessment"], "likely_manipulated")
        finding_row = self.session.scalar(
            select(AnalysisFinding).where(
                AnalysisFinding.analysis_id == response["analysis_id"]
            )
        )
        self.assertIsNotNone(finding_row)
        self.assertEqual(finding_row.verdict, "FAKE")
        self.assertIs(finding_row.positive, True)

    def test_fact_check_requires_api_key_and_preserves_provider_sources(self) -> None:
        provider = GoogleFactCheckProvider()
        with patch.dict(os.environ, {}, clear=True):
            with self.assertRaises(FactCheckProviderError):
                provider.search("A test claim")

        sources = [{
            "publisher": "Example Fact Check",
            "publisher_site": "fact.example",
            "url": "https://fact.example/review/1",
            "title": "Review of a claim",
            "rating": "Mostly false",
            "review_date": "2026-11-01T00:00:00Z",
            "language": "en",
            "matched_claim": "This is a claim.",
            "exact_match": True,
        }]
        verdict, explanation = evaluate_reviews("This is a claim.", sources)
        self.assertEqual(verdict, "contradicted")
        self.assertIn("matching claim-review", explanation)
        self.assertEqual(evaluate_reviews("different claim", sources)[0], "unverified")
        self.assertEqual(evaluate_reviews("claim", [])[0], "insufficient_evidence")

    def test_fact_check_text_report_is_owned_and_deletable(self) -> None:
        report_source = {
            "publisher": "Example Fact Check",
            "publisher_site": "fact.example",
            "url": "https://fact.example/review/claim",
            "title": "Claim review",
            "rating": "True",
            "review_date": "2026-11-01T00:00:00Z",
            "language": "en",
            "matched_claim": "A supplied claim.",
            "exact_match": True,
        }
        request = TextFactCheckRequest(claims=["A supplied claim."])
        with patch.dict(os.environ, {"DEEPSHIELD_FACT_CHECK_API_KEY": "test-key"}), patch(
            "app.fact_checking.provider.search", return_value=[report_source]
        ):
            response = asyncio.run(fact_check_text(request, {"id": self.user_id}, self.session))
        report_id = response["id"]
        self.assertEqual(response["verdict"], "supported")
        self.assertEqual(response["claims"][0]["sources"][0]["url"], report_source["url"])
        self.assertIsNotNone(self.session.get(FactCheckReport, report_id))
        self.assertEqual(self.session.query(EvidenceSource).count(), 1)
        with self.assertRaises(HTTPException) as error:
            get_fact_check_report(report_id, {"id": "another-user"}, self.session)
        self.assertEqual(error.exception.status_code, 404)
        deletion = delete_fact_check_report(report_id, {"id": self.user_id}, self.session)
        self.assertEqual(deletion.status_code, 204)
        self.assertIsNone(self.session.get(FactCheckReport, report_id))

    def test_url_reputation_validation_and_account_owned_check(self) -> None:
        normalized, host = normalize_public_url(" HTTPS://Example.COM/path?token=private ")
        self.assertEqual(host, "example.com")
        self.assertEqual(normalized, "https://example.com/path?token=private")
        with self.assertRaises(ValueError):
            normalize_public_url("http://127.0.0.1/admin")
        with self.assertRaises(ValueError):
            normalize_public_url("http://localhost/admin")
        with self.assertRaises(ValueError):
            normalize_public_url("http://intranet/admin")
        with self.assertRaises(ValueError):
            normalize_public_url("file:///etc/passwd")

        provider_result = {
            "provider": "google_web_risk_lookup",
            "verdict": "no_list_match",
            "threat_types": [],
            "match_expires_at": None,
            "explanation": "No match was returned; this is not proof of safety.",
        }
        with patch.dict(os.environ, {"DEEPSHIELD_WEB_RISK_API_KEY": "test-key"}), patch(
            "app.website_security.provider.lookup", return_value=provider_result
        ):
            response = asyncio.run(
                check_url(UrlCheckRequest(url="https://example.com/private?token=secret"),
                          {"id": self.user_id}, self.session)
            )
        self.assertEqual(response["verdict"], "no_list_match")
        self.assertEqual(response["target_host"], "example.com")
        saved = self.session.get(AnalysisRun, response["id"])
        self.assertEqual(saved.target, "example.com")
        self.assertNotIn("secret", saved.result_json)

    def test_url_reputation_provider_requires_server_side_key(self) -> None:
        with patch.dict(os.environ, {}, clear=True):
            with self.assertRaises(UrlReputationError):
                GoogleWebRiskProvider().lookup("https://example.com")


if __name__ == "__main__":
    unittest.main()
