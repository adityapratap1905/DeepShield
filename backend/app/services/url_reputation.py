"""URL reputation lookup adapter. This module never fetches a submitted URL."""

from __future__ import annotations

import ipaddress
import json
import os
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, urlopen


WEB_RISK_LOOKUP_URL = "https://webrisk.googleapis.com/v1/uris:search"
THREAT_TYPES = ("MALWARE", "SOCIAL_ENGINEERING", "UNWANTED_SOFTWARE")


class UrlReputationError(RuntimeError):
    """A configured reputation provider could not complete a lookup."""


def normalize_public_url(value: str) -> tuple[str, str]:
    candidate = value.strip()
    if not candidate or len(candidate) > 2048 or any(char.isspace() for char in candidate):
        raise ValueError("Enter a valid public http or https URL up to 2048 characters.")
    try:
        parsed = urlsplit(candidate)
        hostname = parsed.hostname
        _ = parsed.port  # Validate malformed ports before sending the URL upstream.
    except ValueError:
        raise ValueError("Enter a valid public http or https URL.") from None
    if parsed.scheme.lower() not in {"http", "https"} or not hostname:
        raise ValueError("Only absolute http and https URLs can be checked.")
    if parsed.username is not None or parsed.password is not None:
        raise ValueError("URLs containing embedded credentials cannot be checked.")
    try:
        ascii_host = hostname.encode("idna").decode("ascii").lower().rstrip(".")
    except UnicodeError:
        raise ValueError("The URL host name is invalid.") from None
    if not ascii_host or len(ascii_host) > 253:
        raise ValueError("The URL host name is invalid.")
    if (
        ascii_host == "localhost"
        or ascii_host.endswith((".localhost", ".local", ".internal"))
        or ("." not in ascii_host and ":" not in ascii_host)
    ):
        raise ValueError("Local or single-label network hosts cannot be checked.")
    try:
        ip_address = ipaddress.ip_address(ascii_host.strip("[]"))
    except ValueError:
        ip_address = None
    if ip_address is not None and not ip_address.is_global:
        raise ValueError("Private or local network addresses cannot be checked.")
    host_part = f"[{ascii_host}]" if ":" in ascii_host else ascii_host
    authority = f"{host_part}:{parsed.port}" if parsed.port is not None else host_part
    normalized = parsed._replace(
        scheme=parsed.scheme.lower(), netloc=authority
    ).geturl()
    return normalized, ascii_host


class GoogleWebRiskProvider:
    """Query Google Web Risk's URI Lookup API using a server-side key."""

    provider_name = "google_web_risk_lookup"

    @staticmethod
    def is_configured() -> bool:
        return bool(os.getenv("DEEPSHIELD_WEB_RISK_API_KEY", "").strip())

    def lookup(self, url: str) -> dict[str, object]:
        api_key = os.getenv("DEEPSHIELD_WEB_RISK_API_KEY", "").strip()
        if not api_key:
            raise UrlReputationError(
                "Website reputation checks are not configured. Set DEEPSHIELD_WEB_RISK_API_KEY."
            )
        params = [("uri", url), ("key", api_key)]
        params.extend(("threatTypes", threat_type) for threat_type in THREAT_TYPES)
        request = Request(
            f"{WEB_RISK_LOOKUP_URL}?{urlencode(params)}",
            headers={"Accept": "application/json", "User-Agent": "DeepShield/1.0"},
        )
        try:
            with urlopen(request, timeout=10) as response:
                payload = json.loads(response.read(256_001))
        except HTTPError as error:
            if error.code in {401, 403}:
                raise UrlReputationError(
                    "The configured website reputation provider rejected its credentials."
                ) from None
            if error.code == 429:
                raise UrlReputationError(
                    "The website reputation provider rate limit was reached. Try again later."
                ) from None
            raise UrlReputationError("The website reputation lookup could not be completed.") from None
        except (URLError, TimeoutError, OSError, json.JSONDecodeError):
            raise UrlReputationError(
                "The website reputation provider could not be reached or returned invalid data."
            ) from None
        if not isinstance(payload, dict):
            raise UrlReputationError("The website reputation provider returned invalid data.")
        threat = payload.get("threat")
        threat = threat if isinstance(threat, dict) else {}
        found = threat.get("threatTypes", [])
        if not isinstance(found, list):
            found = []
        matches = sorted({str(item) for item in found if str(item) in THREAT_TYPES})
        return {
            "provider": self.provider_name,
            "verdict": "listed_threat" if matches else "no_list_match",
            "threat_types": matches,
            "match_expires_at": threat.get("expireTime"),
            "explanation": (
                "The submitted URL matched one or more queried Web Risk threat lists. Do not visit it."
                if matches
                else "No match was returned from the queried threat lists. This is not proof that the URL is safe."
            ),
        }
