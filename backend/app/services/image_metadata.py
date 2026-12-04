"""Small, privacy-conscious metadata hints for uploaded image files."""

from __future__ import annotations

import re
from io import BytesIO

from PIL import ExifTags, Image


AI_TOOL_MARKERS = (
    "Adobe Firefly",
    "Midjourney",
    "Stable Diffusion",
    "ComfyUI",
    "AUTOMATIC1111",
    "DALL-E",
    "OpenAI",
    "Gemini",
    "Imagen",
    "Canva Magic",
    "Leonardo AI",
    "Ideogram",
)


def _short_text(value: object, limit: int = 180) -> str | None:
    if isinstance(value, bytes):
        value = value.decode("utf-8", errors="replace")
    if not isinstance(value, (str, int, float)):
        return None
    cleaned = re.sub(r"\s+", " ", str(value)).strip(" \x00")
    return cleaned[:limit] or None


def analyze_image_metadata(image_bytes: bytes) -> dict[str, object]:
    """Return selected metadata hints without treating them as model evidence.

    GPS coordinates, serial numbers, author names, and arbitrary metadata are
    deliberately not returned or stored. Metadata is editable and often removed
    by social sites, so missing fields are always neutral.
    """
    try:
        with Image.open(BytesIO(image_bytes)) as image:
            exif = image.getexif()
            software = _short_text(exif.get(305) or image.info.get("software"))
            camera_make = _short_text(exif.get(271))
            camera_model = _short_text(exif.get(272))
            capture_time = _short_text(exif.get(36867) or exif.get(306))
            xmp_parts: list[str] = []
            for key, value in image.info.items():
                if "xmp" in str(key).casefold():
                    text_value = _short_text(value, limit=16_000)
                    if text_value:
                        xmp_parts.append(text_value)
            xmp_text = " ".join(xmp_parts)
            image_format = str(image.format or "unknown").upper()
    except Exception:
        return {
            "status": "unavailable",
            "image_format": "unknown",
            "software_present": False,
            "software_application_hint": None,
            "camera_metadata_present": False,
            "capture_time_present": False,
            "ai_tool_hint": None,
            "content_credentials_marker_found": False,
            "interpretation": "Image metadata could not be read; no conclusion about image editing can be drawn.",
        }

    combined_metadata = " ".join(part for part in (software, xmp_text) if part).casefold()
    ai_tool_hint = next(
        (marker for marker in AI_TOOL_MARKERS if marker.casefold() in combined_metadata),
        None,
    )
    metadata_present = bool(software or camera_make or camera_model or capture_time or xmp_text)
    c2pa_marker_found = "c2pa" in xmp_text.casefold() or "contentcredentials" in xmp_text.casefold()
    application_hint = next(
        (marker for marker in (*AI_TOOL_MARKERS, "Adobe Photoshop", "Lightroom", "GIMP", "Canva", "Snapseed") if marker.casefold() in (software or "").casefold()),
        None,
    )
    return {
        "status": "metadata_found" if metadata_present else "missing_or_stripped",
        "image_format": image_format,
        "software_present": bool(software),
        "software_application_hint": application_hint,
        "camera_metadata_present": bool(camera_make or camera_model),
        "capture_time_present": bool(capture_time),
        "ai_tool_hint": ai_tool_hint,
        "content_credentials_marker_found": c2pa_marker_found,
        "interpretation": (
            "Metadata contains a possible AI-tool declaration. It is self-reported and unverified; it did not affect the visual model score."
            if ai_tool_hint
            else "Metadata is an optional provenance clue, not proof. Missing metadata does not mean an image is authentic or unedited."
        ),
        "privacy_note": "Location, serial numbers, and creator identity are not returned.",
        "content_credentials_note": (
            "A Content Credentials marker was found, but its signature and claim were not verified."
            if c2pa_marker_found
            else "No Content Credentials marker was recognized in the metadata that this reader inspected; metadata may be stripped or stored elsewhere."
        ),
    }
