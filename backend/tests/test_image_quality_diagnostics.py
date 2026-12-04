"""Tests for non-decisional image-quality diagnostics and FF++ review bands."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np
from PIL import Image

from deepshield_model.decision_bands import DecisionBand, load_compatible_band
from deepshield_model.face_manipulation import classify_face_score_set
from deepshield_model.image_quality import QUALITY_WARNING, assess_image_quality
from deepshield_model.metrics import choose_review_band


class ImageQualityDiagnosticsTests(unittest.TestCase):
    def test_small_dark_photo_warns_without_assigning_a_manipulation_verdict(self) -> None:
        from io import BytesIO

        buffer = BytesIO()
        Image.new("RGB", (128, 128), color=(8, 8, 8)).save(buffer, format="JPEG")

        result = assess_image_quality(buffer.getvalue())

        self.assertEqual(result["status"], "warning")
        self.assertIn("low_resolution", result["warnings"])
        self.assertIn("low_brightness", result["warnings"])
        self.assertEqual(result["warning_message"], QUALITY_WARNING)
        self.assertTrue(result["heuristic_only"])
        self.assertNotIn("prediction", result)

    def test_large_well_lit_detailed_image_has_no_obvious_warning(self) -> None:
        from io import BytesIO

        rng = np.random.default_rng(42)
        pixels = rng.integers(40, 210, size=(512, 512, 3), dtype=np.uint8)
        buffer = BytesIO()
        Image.fromarray(pixels, mode="RGB").save(buffer, format="PNG")

        result = assess_image_quality(buffer.getvalue())

        self.assertEqual(result["status"], "no_obvious_issue")
        self.assertEqual(result["warnings"], [])
        self.assertIsNone(result["warning_message"])


class DecisionBandTests(unittest.TestCase):
    def test_review_band_meets_requested_validation_error_limits(self) -> None:
        labels = [0, 0, 0, 0, 1, 1, 1, 1]
        scores = [0.05, 0.1, 0.9, 0.95, 0.2, 0.4, 0.8, 0.9]
        low, high = choose_review_band(
            labels,
            scores,
            target_false_positive_rate=0.25,
            target_false_negative_rate=0.25,
        )
        self.assertEqual(low, 0.4)
        self.assertEqual(high, 0.95)

    def test_three_way_boundaries(self) -> None:
        band = DecisionBand(0.2, 0.8, "test")
        self.assertEqual(band.classify(0.199), "likely_authentic")
        self.assertEqual(band.classify(0.2), "inconclusive")
        self.assertEqual(band.classify(0.799), "inconclusive")
        self.assertEqual(band.classify(0.8), "likely_manipulated")

    def test_mismatched_fingerprint_disables_band(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "bands.json"
            path.write_text(
                json.dumps({
                    "schema_version": 1,
                    "image": {
                        "likely_authentic_below": 0.2,
                        "likely_manipulated_at_or_above": 0.8,
                        "method": "test",
                        "fingerprint": {"checkpoint": "one"},
                    },
                }),
                encoding="utf-8",
            )

            self.assertIsNone(load_compatible_band(path, "image", {"checkpoint": "two"}))
            self.assertIsNotNone(load_compatible_band(path, "image", {"checkpoint": "one"}))


class GroupFaceDecisionTests(unittest.TestCase):
    def test_one_strong_face_remains_a_signal_for_single_face_photo(self) -> None:
        self.assertEqual(
            classify_face_score_set([0.8]),
            ("face_manipulation_signal", "face_manipulation_signal", 1),
        )

    def test_one_strong_face_in_group_photo_is_inconclusive(self) -> None:
        self.assertEqual(
            classify_face_score_set([0.8, 0.3, 0.2]),
            ("face_manipulation_inconclusive", "face_manipulation_signal", 1),
        )

    def test_two_strong_faces_keep_the_group_signal(self) -> None:
        self.assertEqual(
            classify_face_score_set([0.8, 0.7, 0.2]),
            ("face_manipulation_signal", "face_manipulation_signal", 2),
        )


if __name__ == "__main__":
    unittest.main()
