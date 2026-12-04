"""Validation-selected three-way operating bands for FF++ inference."""

from __future__ import annotations

import json
import math
from dataclasses import dataclass
from pathlib import Path
from typing import Any


@dataclass(frozen=True)
class DecisionBand:
    likely_authentic_below: float
    likely_manipulated_at_or_above: float
    method: str

    def __post_init__(self) -> None:
        low = self.likely_authentic_below
        high = self.likely_manipulated_at_or_above
        if not (math.isfinite(low) and math.isfinite(high) and 0.0 <= low < high <= 1.0):
            raise ValueError("A decision band must have ordered finite cutoffs in [0, 1].")

    def classify(self, probability: float) -> str:
        if not math.isfinite(probability) or not 0.0 <= probability <= 1.0:
            raise ValueError("The fake score must be finite and between zero and one.")
        if probability < self.likely_authentic_below:
            return "likely_authentic"
        if probability >= self.likely_manipulated_at_or_above:
            return "likely_manipulated"
        return "inconclusive"


def load_compatible_band(
    config_path: Path,
    section: str,
    expected_fingerprint: dict[str, Any],
) -> DecisionBand | None:
    """Load a band only when its recorded model and inference fingerprint matches."""
    try:
        document = json.loads(config_path.read_text(encoding="utf-8"))
        entry = document[section]
        if document.get("schema_version") != 1 or entry.get("fingerprint") != expected_fingerprint:
            return None
        return DecisionBand(
            likely_authentic_below=float(entry["likely_authentic_below"]),
            likely_manipulated_at_or_above=float(entry["likely_manipulated_at_or_above"]),
            method=str(entry["method"]),
        )
    except (OSError, ValueError, TypeError, KeyError, json.JSONDecodeError):
        return None
