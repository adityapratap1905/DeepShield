"""Evidence retrieval adapters for claim-review based fact-checking."""

from __future__ import annotations

import json
import os
import re
import unicodedata
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode, urlparse
from urllib.request import Request, urlopen


GOOGLE_CLAIM_SEARCH_URL = "https://factchecktools.googleapis.com/v1alpha1/claims:search"


class FactCheckProviderError(RuntimeError):
    """A configured evidence provider could not complete a search."""


def normalize_claim(text: str) -> str:
    normalized = unicodedata.normalize("NFKC", text).casefold()
    return " ".join(re.findall(r"[\w]+", normalized, flags=re.UNICODE))


def match_rationale(exact_match: bool) -> str:
    if exact_match:
        return "The publisher's claim matches after ignoring case, punctuation, and spacing. The rating is still the publisher's assessment, not an independent DeepShield verification."
    return "The provider returned this review for the search, but its claim wording differs. Its rating is shown as context and was not applied to the submitted claim."


def normalize_rating(rating: str | None) -> str | None:
    """Map a small set of exact English rating labels; leave others unmapped."""
    if not rating:
        return None
    key = " ".join(re.findall(r"[a-z]+", rating.casefold()))
    labels = {
        "supported": {"true", "mostly true", "accurate", "mostly accurate", "correct"},
        "contradicted": {
            "false", "mostly false", "incorrect", "not true", "pants on fire",
            "fake", "fabricated",
        },
        "partially_supported": {
            "partly true", "partially true", "half true", "halfly true",
            "mixture", "mixed", "mostly true with caveats",
        },
        "misleading": {"misleading", "missing context", "out of context"},
    }
    return next((verdict for verdict, values in labels.items() if key in values), None)


class GoogleFactCheckProvider:
    """Search the Google Fact Check Claim Search API for existing reviews."""

    provider_name = "google_fact_check_tools"

    @staticmethod
    def is_configured() -> bool:
        return bool(os.getenv("DEEPSHIELD_FACT_CHECK_API_KEY", "").strip())

    def search(self, query: str, *, language_code: str = "en") -> list[dict[str, object]]:
        api_key = os.getenv("DEEPSHIELD_FACT_CHECK_API_KEY", "").strip()
        if not api_key:
            raise FactCheckProviderError(
                "Fact-check search is not configured. Set DEEPSHIELD_FACT_CHECK_API_KEY."
            )
        params = urlencode({
            "query": query,
            "languageCode": language_code,
            "pageSize": 10,
            "key": api_key,
        })
        request = Request(
            f"{GOOGLE_CLAIM_SEARCH_URL}?{params}",
            headers={"Accept": "application/json", "User-Agent": "DeepShield/1.0"},
        )
        try:
            with urlopen(request, timeout=12) as response:
                payload = json.loads(response.read(2_000_001))
        except HTTPError as error:
            # Avoid returning the upstream URL, which includes the private API key.
            if error.code in {401, 403}:
                raise FactCheckProviderError(
                    "The configured fact-check provider rejected its credentials."
                ) from None
            if error.code == 429:
                raise FactCheckProviderError(
                    "The fact-check provider rate limit was reached. Try again later."
                ) from None
            raise FactCheckProviderError(
                "The external fact-check search could not be completed."
            ) from None
        except (URLError, TimeoutError, OSError, json.JSONDecodeError):
            raise FactCheckProviderError(
                "The external fact-check search could not be reached or returned invalid data."
            ) from None

        if not isinstance(payload, dict):
            raise FactCheckProviderError("The external fact-check provider returned invalid data.")
        claims = payload.get("claims", [])
        if not isinstance(claims, list):
            return []

        requested = normalize_claim(query)
        sources: list[dict[str, object]] = []
        for claim in claims:
            if not isinstance(claim, dict):
                continue
            matched_claim = claim.get("text")
            reviews = claim.get("claimReview", [])
            if not isinstance(reviews, list):
                continue
            publisher_claim = str(matched_claim or "")[:4000]
            exact_match = bool(publisher_claim and normalize_claim(publisher_claim) == requested)
            for review in reviews:
                if not isinstance(review, dict):
                    continue
                url = str(review.get("url") or "")
                parsed = urlparse(url)
                if parsed.scheme not in {"http", "https"} or not parsed.hostname:
                    continue
                publisher = review.get("publisher")
                publisher = publisher if isinstance(publisher, dict) else {}
                sources.append({
                    "publisher": str(publisher.get("name") or "Unknown publisher")[:255],
                    "publisher_site": str(publisher.get("site") or "")[:255] or None,
                    "url": url[:1000],
                    "title": str(review.get("title") or "")[:500] or None,
                    "rating": str(review.get("textualRating") or "")[:200] or None,
                    "review_date": str(review.get("reviewDate") or "")[:40] or None,
                    "language": str(review.get("languageCode") or "")[:20] or None,
                    "matched_claim": publisher_claim or None,
                    "exact_match": exact_match,
                    "match_rationale": match_rationale(exact_match),
                })
        return sources


def evaluate_reviews(
    submitted_claim: str,
    sources: list[dict[str, object]],
) -> tuple[str, str]:
    """Return a cautious verdict based only on exact-text publisher reviews."""
    if not sources:
        return (
            "insufficient_evidence",
            "No claim reviews were returned for this query. This is insufficient evidence to label the claim true or false.",
        )
    requested = normalize_claim(submitted_claim)
    exact_sources = [
        item
        for item in sources
        if isinstance(item.get("matched_claim"), str)
        and normalize_claim(str(item["matched_claim"])) == requested
    ]
    if not exact_sources:
        return (
            "unverified",
            "Related claim reviews were found, but none matched the submitted wording exactly. Their ratings are shown as context and were not applied as this claim's verdict.",
        )
    ratings = {normalize_rating(str(item.get("rating") or "")) for item in exact_sources}
    if None in ratings or len(ratings) != 1:
        return (
            "unverified",
            "Exact-text reviews were found, but their ratings were unrecognized or conflicting. Review the cited publishers before drawing a conclusion.",
        )
    verdict = next(iter(ratings))
    return (
        str(verdict),
        "The verdict reflects matching claim-review rating(s) returned for this exact wording. DeepShield has not independently reproduced the publishers' research; review the cited articles and ratings.",
    )
