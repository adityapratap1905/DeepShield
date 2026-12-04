"""Heuristic image-quality diagnostics; these are not manipulation evidence."""

from __future__ import annotations

from io import BytesIO

import cv2
import numpy as np
from PIL import Image, ImageOps


QUALITY_WARNING = (
    "Image quality or lighting conditions may affect detection reliability. "
    "Consider uploading a clearer image."
)


def assess_image_quality(image_bytes: bytes) -> dict[str, object]:
    """Report coarse resolution, exposure, and blur flags for an uploaded image."""
    with Image.open(BytesIO(image_bytes)) as source:
        image = ImageOps.exif_transpose(source).convert("RGB")
        width, height = image.size
        image.thumbnail((1024, 1024), Image.Resampling.LANCZOS)
        rgb = np.asarray(image)

    gray = cv2.cvtColor(rgb, cv2.COLOR_RGB2GRAY)
    mean_luminance = float(np.mean(gray))
    laplacian_variance = float(cv2.Laplacian(gray, cv2.CV_32F).var())
    warnings: list[str] = []
    if min(width, height) < 256:
        warnings.append("low_resolution")
    if mean_luminance < 40:
        warnings.append("low_brightness")
    elif mean_luminance > 215:
        warnings.append("high_brightness")
    if laplacian_variance < 35:
        warnings.append("possible_blur_or_low_detail")

    return {
        "status": "warning" if warnings else "no_obvious_issue",
        "warnings": warnings,
        "warning_message": QUALITY_WARNING if warnings else None,
        "width": width,
        "height": height,
        "mean_luminance": round(mean_luminance, 2),
        "laplacian_variance": round(laplacian_variance, 2),
        "heuristic_only": True,
    }
