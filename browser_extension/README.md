# DeepShield Chrome extension

This is a Manifest V3 extension that calls the shared FastAPI account APIs. It supports published-claim-review search, URL threat-list checks, local image/video uploads, visible page-text extraction, and user-selected analysis of images found on the active page.

## Load in Chrome

1. Start the FastAPI backend and configure the provider keys described in `../backend/README.md`.
2. Open `chrome://extensions`, enable **Developer mode**, and choose **Load unpacked**.
3. Select this `browser_extension/` directory.
4. Open DeepShield, enter the backend API base URL (default `http://127.0.0.1:8000/api/v1`), and sign in. Remote backend URLs must use HTTPS. Chrome asks for permission to contact only that server origin.

Right-click selected text, a link, or an image to prepare it in the extension. The extension opens its review panel but does not submit the content until you press the relevant check button. For a whole page, click **Extract visible page text**, review the extracted text, then submit it. To inspect page images, click **Find page images**, select up to five, then choose **Analyze selected images**. Chrome requests access to only the selected image origins; denied access means no images are fetched or uploaded. JPG, PNG, WebP, and GIF bytes are analyzed without conversion; animated GIFs use their first frame. Video files are selected from the user's device.

For pasted or extracted text, **Review sentence candidates** shows the sentence boundaries before search. Select up to five statements yourself; the extension does not decide which sentences are factual claims. Each result shows the publisher's matched wording and whether the rating was applied to an exact wording match. Related reviews remain context only.

The access token stays in `chrome.storage.session` and is cleared when the browser session ends or the user signs out. The password is never saved. The API base URL is kept in extension local settings. Backend scan history is account-scoped; URL history stores only the host, not its path or query string. Page-image discovery reads image-element metadata in the active tab; only selected image bytes are sent to the configured backend after permission and a user action.

## Supported API behavior

- Text claim reviews: `POST /api/v1/fact-check/text` (Google Fact Check Tools key configured on the server).
- URL reputation: `POST /api/v1/security/check-url` (Google Web Risk key configured on the server).
- Image signals: `POST /api/v1/scan/image` (JPG/PNG/WebP/GIF, 15 MB limit; animated GIFs use their first frame).
- Video deepfake estimate: `POST /api/v2/detect/video` (MP4/MOV/AVI/MKV/WebM, 200 MB limit).
- Recent account activity: `GET /api/v1/analyses` and `GET /api/v1/fact-check/reports`.

Text fact-checking searches existing publisher reviews. Sentence segmentation is not a factual-claim classifier and a missing review is not a false verdict. URL reputation checks do not fetch or inspect the target page; a missing list match does not prove the URL safe. Image and video findings are separate model signals, not a combined authenticity score. Image metadata hints are shown separately and do not alter the visual model score; metadata may be forged or stripped. The image model may miss AI edits to otherwise real photographs. Page-image discovery is user-triggered, limited to standard image elements, and does not run in the background. OCR, transcription, and automatic video claim extraction are not implemented.

The extension uses `activeTab` and `scripting` only for visible text extraction after a toolbar click. API and image origins are declared as optional host permissions and requested individually from user actions. The extension does not register page-wide content scripts or observe browsing history.
