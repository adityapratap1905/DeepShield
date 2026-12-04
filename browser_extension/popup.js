const DEFAULT_API_BASE = 'http://127.0.0.1:8000/api/v1';
const IMAGE_LIMIT = 15 * 1024 * 1024;
const VIDEO_LIMIT = 200 * 1024 * 1024;
const PAGE_IMAGE_BATCH_LIMIT = 5;

const elements = Object.fromEntries([
  'api-base', 'email', 'password', 'connect-button', 'connection-panel',
  'account-panel', 'account-name', 'account-email', 'sign-out', 'tools',
  'settings-toggle', 'extract-page', 'page-label', 'claim-text', 'check-claim',
  'review-candidates', 'candidate-panel', 'candidate-list', 'claim-result', 'url-value', 'check-url', 'url-result', 'media-file',
  'selected-file', 'scan-file', 'media-result', 'page-image-action',
  'scan-page-image', 'find-page-images', 'page-image-status', 'page-image-grid',
  'analyze-page-images', 'page-image-results', 'recent-list', 'refresh-history', 'global-status',
].map((id) => [id, document.getElementById(id)]));

let selectedFile = null;
let pendingImageUrl = '';
let pageTitle = '';
let candidateStatements = [];
let pageImages = [];
let pageImageTabId = null;

function setStatus(message) {
  elements['global-status'].textContent = message || '';
}

function errorText(payload, fallback) {
  if (payload && typeof payload === 'object' && typeof payload.detail === 'string') return payload.detail;
  if (payload && typeof payload === 'object' && Array.isArray(payload.detail)) {
    const messages = payload.detail.map((item) => item && typeof item === 'object' && typeof item.msg === 'string' ? item.msg : '').filter(Boolean);
    if (messages.length) return messages.join(' ');
  }
  return fallback;
}

function makeCard(target, title, message, className = '') {
  target.replaceChildren();
  const card = document.createElement('div');
  card.className = `result-card ${className}`.trim();
  const heading = document.createElement('h3');
  heading.textContent = title;
  const body = document.createElement('p');
  body.textContent = message || '';
  card.append(heading, body);
  target.append(card);
  return card;
}

function appendAuthenticityStatus(target) {
  const status = document.createElement('span');
  status.className = 'verification-badge';
  status.textContent = 'Authenticity not verified';
  target.append(status);
}

function safeUrl(value) {
  try {
    const url = new URL(value);
    return ['https:', 'http:'].includes(url.protocol) ? url : null;
  } catch {
    return null;
  }
}

function normalizeApiBase(value) {
  const url = new URL(value.trim());
  if (!['https:', 'http:'].includes(url.protocol) || url.username || url.password || url.search || url.hash) {
    throw new Error('Enter an HTTP(S) API base URL without credentials or query parameters.');
  }
  const isLoopback = ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname.toLowerCase());
  if (url.protocol !== 'https:' && !isLoopback) {
    throw new Error('Remote backend connections must use HTTPS. HTTP is allowed only for localhost development.');
  }
  let path = url.pathname.replace(/\/+$/, '');
  if (!path || path === '/') path = '/api/v1';
  if (!path.endsWith('/api/v1')) throw new Error('The API base URL must end with /api/v1.');
  return `${url.origin}${path}`;
}

async function originPermission(base) {
  const originPattern = `${new URL(base).origin}/*`;
  return chrome.permissions.request({ origins: [originPattern] });
}

async function storedSession() {
  const [settings, session] = await Promise.all([
    chrome.storage.local.get(['apiBaseUrl']),
    chrome.storage.session.get(['accessToken', 'user']),
  ]);
  return { ...settings, ...session };
}

function endpoint(base, path) {
  return `${base.replace(/\/+$/, '')}${path}`;
}

async function parseResponse(response, fallback) {
  const payload = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(errorText(payload, `${fallback} (HTTP ${response.status}).`));
  return payload;
}

async function refreshToken(base, oldToken) {
  const response = await fetch(endpoint(base, '/auth/refresh'), {
    method: 'POST',
    headers: { Authorization: `Bearer ${oldToken}` },
    credentials: 'omit',
  });
  const payload = await parseResponse(response, 'Session refresh failed');
  if (!payload.access_token) throw new Error('The server did not return a refreshed session.');
  await chrome.storage.session.set({ accessToken: payload.access_token, user: payload.user || {} });
  return payload.access_token;
}

async function apiRequest(path, options = {}, retry = true) {
  const session = await storedSession();
  const base = normalizeApiBase(session.apiBaseUrl || DEFAULT_API_BASE);
  const token = session.accessToken;
  if (!token) throw new Error('Sign in to your DeepShield account first.');
  const headers = new Headers(options.headers || {});
  headers.set('Authorization', `Bearer ${token}`);
  const requestUrl = path.startsWith('/api/v2/')
    ? `${new URL(base).origin}${path}`
    : endpoint(base, path);
  const response = await fetch(requestUrl, {
    ...options,
    headers,
    credentials: 'omit',
  });
  if (response.status === 401 && retry) {
    try {
      await refreshToken(base, token);
      return apiRequest(path, options, false);
    } catch {
      await chrome.storage.session.remove(['accessToken', 'user']);
      renderSession(null);
      throw new Error('Your session expired. Sign in again.');
    }
  }
  return parseResponse(response, 'DeepShield could not complete the request');
}

function renderSession(session) {
  const signedIn = Boolean(session?.accessToken);
  elements['connection-panel'].hidden = signedIn;
  elements['account-panel'].hidden = !signedIn;
  elements.tools.hidden = !signedIn;
  if (signedIn) {
    const user = session.user || {};
    elements['account-name'].textContent = user.name || 'Signed in';
    elements['account-email'].textContent = user.email || '';
  }
}

async function signIn() {
  let base;
  try {
    base = normalizeApiBase(elements['api-base'].value || DEFAULT_API_BASE);
  } catch (error) {
    setStatus(error.message);
    return;
  }
  const allowed = await originPermission(base);
  if (!allowed) {
    setStatus('Server access was not granted. Approve the requested backend origin to continue.');
    return;
  }
  const previous = await storedSession();
  let changedServer = false;
  try { changedServer = Boolean(previous.apiBaseUrl) && normalizeApiBase(previous.apiBaseUrl) !== base; }
  catch { changedServer = true; }
  if (changedServer) {
    await chrome.storage.session.remove(['accessToken', 'user']);
    renderSession(null);
  }
  await chrome.storage.local.set({ apiBaseUrl: base });
  const email = elements.email.value.trim();
  const password = elements.password.value;
  if (!email || !password) {
    setStatus('Enter your account email and password to sign in.');
    return;
  }
  elements['connect-button'].disabled = true;
  elements['connect-button'].textContent = 'Signing in…';
  try {
    const response = await fetch(endpoint(base, '/auth/login'), {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify({ email, password }),
      credentials: 'omit',
    });
    const payload = await parseResponse(response, 'Sign-in failed');
    if (!payload.access_token) throw new Error('The server did not return an access token.');
    await chrome.storage.session.set({ accessToken: payload.access_token, user: payload.user || {} });
    elements.password.value = '';
    renderSession({ accessToken: payload.access_token, user: payload.user });
    elements['connection-panel'].hidden = true;
    setStatus('Signed in. Scans run only after you press an analysis button.');
    await loadRecent();
  } catch (error) {
    setStatus(error instanceof Error ? error.message : 'Sign-in failed.');
  } finally {
    elements['connect-button'].disabled = false;
    elements['connect-button'].textContent = 'Allow server access and sign in';
  }
}

async function signOut() {
  const session = await storedSession();
  if (session.accessToken) {
    try {
      await apiRequest('/auth/logout', { method: 'POST' });
    } catch {
      // Clear this extension's token even if the backend is offline.
    }
  }
  await chrome.storage.session.remove(['accessToken', 'user']);
  renderSession(null);
  setStatus('Signed out.');
}

async function extractVisibleText() {
  const [tab] = await chrome.tabs.query({ active: true, lastFocusedWindow: true });
  if (!tab?.id) throw new Error('Open a webpage, then try extracting its text again.');
  const [result] = await chrome.scripting.executeScript({
    target: { tabId: tab.id },
    func: () => ({
      title: document.title || '',
      url: location.href,
      text: (document.body?.innerText || '').slice(0, 20000),
    }),
  });
  if (!result?.result?.text?.trim()) throw new Error('No visible page text was available to extract.');
  elements['claim-text'].value = result.result.text;
  pageTitle = result.result.title;
  elements['page-label'].textContent = pageTitle || new URL(result.result.url).hostname;
  setStatus('Visible text is ready. It stays in this extension until you submit it.');
}

async function checkClaim() {
  const text = elements['claim-text'].value.trim();
  if (!text) { setStatus('Enter text or extract visible page text first.'); return; }
  const selectedClaims = [...elements['candidate-list'].querySelectorAll('input[type="checkbox"]:checked')]
    .map((input) => candidateStatements[Number(input.value)])
    .filter((claim) => typeof claim === 'string');
  if (selectedClaims.some((claim) => claim.length > 1000)) {
    setStatus('Each selected statement must be 1,000 characters or fewer. Select a shorter sentence.');
    return;
  }
  elements['check-claim'].disabled = true;
  elements['claim-result'].replaceChildren();
  makeCard(elements['claim-result'], 'Searching published reviews', 'Waiting for the configured fact-check provider…');
  try {
    const report = await apiRequest('/fact-check/text', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(selectedClaims.length
        ? { claims: selectedClaims, language_code: 'en' }
        : { text, language_code: 'en' }),
    });
    renderFactCheck(report);
    await loadRecent();
  } catch (error) {
    makeCard(elements['claim-result'], 'Fact-check unavailable', error.message, 'bad');
  } finally {
    elements['check-claim'].disabled = false;
  }
}

function reviewSentenceCandidates() {
  const text = elements['claim-text'].value.trim();
  if (!text) { setStatus('Paste text or extract visible page text before reviewing candidates.'); return; }
  const sentences = text.split(/(?<=[.!?])\s+|\n+/u)
    .map((item) => item.trim().replace(/^[-•*\s"']+|[-•*\s"']+$/gu, ''))
    .filter(Boolean);
  candidateStatements = sentences.slice(0, 20);
  const list = elements['candidate-list'];
  list.replaceChildren();
  if (!candidateStatements.length) {
    setStatus('No sentence candidates were found.');
    return;
  }
  candidateStatements.forEach((statement, index) => {
    const row = document.createElement('label');
    row.className = 'candidate-row';
    const checkbox = document.createElement('input');
    checkbox.type = 'checkbox';
    checkbox.value = String(index);
    checkbox.disabled = statement.length > 1000;
    checkbox.addEventListener('change', () => {
      const selected = [...list.querySelectorAll('input[type="checkbox"]:checked')];
      for (const option of list.querySelectorAll('input[type="checkbox"]')) {
        option.disabled = Number(option.value) !== index && !option.checked && selected.length >= 5
          ? true
          : candidateStatements[Number(option.value)].length > 1000;
      }
      const checkedCount = list.querySelectorAll('input[type="checkbox"]:checked').length;
      elements['check-claim'].textContent = checkedCount ? `Search selected statements (${checkedCount})` : 'Search claim reviews';
    });
    const copy = document.createElement('span');
    copy.textContent = statement;
    row.append(checkbox, copy);
    if (statement.length > 1000) {
      const note = document.createElement('small');
      note.textContent = 'Too long: 1,000 character limit';
      row.append(note);
    }
    list.append(row);
  });
  elements['candidate-panel'].hidden = false;
  const omitted = Math.max(0, sentences.length - candidateStatements.length);
  setStatus(`${candidateStatements.length} sentence candidate${candidateStatements.length === 1 ? '' : 's'} ready${omitted ? `; ${omitted} more omitted` : ''}. Select up to five to search.`);
}

function renderFactCheck(report) {
  const root = elements['claim-result'];
  root.replaceChildren();
  const summary = makeCard(root, `Report: ${String(report.verdict || 'unverified').replaceAll('_', ' ')}`, report.extraction_note || 'Publisher reviews are citations, not independent verification.');
  for (const claim of report.claims || []) {
    const article = document.createElement('div');
    article.className = 'result-card';
    const heading = document.createElement('h3');
    heading.textContent = `${String(claim.verdict || 'unverified').replaceAll('_', ' ')} — ${claim.text || 'Candidate claim'}`;
    const explanation = document.createElement('p');
    explanation.textContent = claim.explanation || '';
    article.append(heading, explanation);
    for (const source of claim.sources || []) {
      const row = document.createElement('p');
      const link = document.createElement('a');
      const target = safeUrl(source.url);
      link.textContent = source.title || source.publisher || 'Published review';
      if (target) { link.href = target.href; link.target = '_blank'; link.rel = 'noopener noreferrer'; }
      else link.removeAttribute('href');
      row.append(link);
      const meta = document.createElement('span');
      meta.textContent = ` — ${source.publisher || 'Publisher'}${source.rating ? ` · ${source.rating}` : ''}${source.exact_match ? ' · exact wording' : ' · related wording'}`;
      row.append(meta);
      article.append(row);
      if (source.matched_claim) {
        const matchedText = document.createElement('p');
        matchedText.className = 'matched-claim';
        matchedText.textContent = `Publisher claim: “${source.matched_claim}”`;
        article.append(matchedText);
      }
      if (source.match_rationale) {
        const rationale = document.createElement('p');
        rationale.className = 'match-rationale';
        rationale.textContent = source.match_rationale;
        article.append(rationale);
      }
      if (source.review_date) {
        const date = document.createElement('p');
        date.className = 'source-date';
        date.textContent = `Review date: ${source.review_date}`;
        article.append(date);
      }
    }
    summary.append(article);
  }
  if (!(report.claims || []).length) {
    const note = document.createElement('p');
    note.textContent = 'No candidate claims were returned.';
    summary.append(note);
  }
}

function normalizedSubmittedUrl() {
  const value = elements['url-value'].value.trim();
  if (!value) throw new Error('Enter a URL to check.');
  const url = safeUrl(value.includes('://') ? value : `https://${value}`);
  if (!url || !url.hostname) throw new Error('Enter a valid http or https URL.');
  return url.href;
}

async function checkUrl() {
  let url;
  try { url = normalizedSubmittedUrl(); }
  catch (error) { makeCard(elements['url-result'], 'URL not checked', error.message, 'bad'); return; }
  elements['check-url'].disabled = true;
  elements['url-result'].replaceChildren();
  try {
    const report = await apiRequest('/security/check-url', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ url }),
    });
    const card = makeCard(
      elements['url-result'],
      report.verdict === 'listed_threat' ? 'Threat list match' : 'No list match returned',
      report.explanation || 'No result explanation was returned.',
      report.verdict === 'listed_threat' ? 'bad' : '',
    );
    if (report.threat_types?.length) {
      const detail = document.createElement('p');
      detail.textContent = `Matched lists: ${report.threat_types.join(', ')}`;
      card.append(detail);
    }
    await loadRecent();
  } catch (error) {
    makeCard(elements['url-result'], 'URL check unavailable', error.message, 'bad');
  } finally {
    elements['check-url'].disabled = false;
  }
}

function mediaEndpoint(file) {
  const isVideo = file.type.startsWith('video/') || /\.(mp4|mov|avi|mkv|webm)$/i.test(file.name);
  if (isVideo) return { path: '/api/v2/detect/video', limit: VIDEO_LIMIT, kind: 'video' };
  return { path: '/scan/image', limit: IMAGE_LIMIT, kind: 'image' };
}

async function scanMediaFile(file) {
  const route = mediaEndpoint(file);
  if (file.size <= 0 || file.size > route.limit) {
    throw new Error(`${route.kind === 'video' ? 'Video' : 'Image'} must be between 1 byte and ${route.limit / (1024 * 1024)} MB.`);
  }
  const form = new FormData();
  form.append('file', file, file.name || `selected.${route.kind === 'video' ? 'mp4' : 'png'}`);
  const report = await apiRequest(route.path, { method: 'POST', body: form });
  renderMedia(route.kind, report);
  await loadRecent();
}

function renderMedia(kind, report) {
  const root = elements['media-result'];
  root.replaceChildren();
  if (kind === 'video') {
    const card = makeCard(root, `Video detector: ${report.prediction || 'result returned'}`, `Fake score: ${Number.isFinite(Number(report.fake_probability)) ? `${(Number(report.fake_probability) * 100).toFixed(1)}%` : 'not returned'} · confidence is uncalibrated.`, report.prediction === 'FAKE' ? 'bad' : '');
    const detail = document.createElement('p');
    detail.textContent = `${report.frames_analyzed ?? 0} sampled frames · ${report.model_version || 'model version unknown'} · a REAL label does not prove authenticity.`;
    card.append(detail);
    return;
  }
  const extra = report.extra_data || {};
  const prediction = String(extra.prediction || 'inconclusive');
  const title = prediction === 'ai_generated' ? 'AI-generation signal found'
    : prediction === 'no_ai_generation_signal' || prediction === 'real' ? 'No strong AI-generation signal'
      : 'Image result needs review';
  const card = makeCard(root, title, `AI-generation model score: ${Number.isFinite(Number(extra.ai_generated_probability)) ? `${(Number(extra.ai_generated_probability) * 100).toFixed(1)}% (uncalibrated)` : 'not returned'}. The detector can miss AI edits to real photos.`);
  appendAuthenticityStatus(card);
  const face = document.createElement('p');
  face.textContent = `Face-manipulation signal: ${extra.face_manipulation_prediction || 'not returned'} · ${extra.faces_analyzed ?? 0} faces analyzed. These are separate signals, not an authenticity score.`;
  card.append(face);
  appendMetadataNote(card, report.metadata_analysis || extra.metadata_analysis);
}

async function chooseLocalFile() {
  selectedFile = elements['media-file'].files?.[0] || null;
  elements['selected-file'].textContent = selectedFile
    ? `${selectedFile.name} · ${(selectedFile.size / (1024 * 1024)).toFixed(2)} MB`
    : 'No file selected';
  elements['scan-file'].disabled = !selectedFile;
}

async function scanSelectedFile() {
  if (!selectedFile) return;
  elements['scan-file'].disabled = true;
  elements['media-result'].replaceChildren();
  makeCard(elements['media-result'], 'Analysis running', 'Waiting for the configured media detector…');
  try { await scanMediaFile(selectedFile); }
  catch (error) { makeCard(elements['media-result'], 'Media scan unavailable', error.message, 'bad'); }
  finally { elements['scan-file'].disabled = !selectedFile; }
}

async function scanPageImage() {
  const parsed = safeUrl(pendingImageUrl);
  if (!parsed) { setStatus('The selected page image must have an http or https URL.'); return; }
  elements['scan-page-image'].disabled = true;
  elements['media-result'].replaceChildren();
  makeCard(elements['media-result'], 'Preparing selected image', 'The image will be fetched only after your confirmation.');
  try {
    const originPattern = `${parsed.origin}/*`;
    if (!await chrome.permissions.request({ origins: [originPattern] })) {
      throw new Error('Permission to fetch this image origin was not granted.');
    }
    const response = await fetch(parsed.href, { credentials: 'omit', redirect: 'error', signal: AbortSignal.timeout(15000) });
    if (!response.ok) throw new Error(`The image server returned HTTP ${response.status}.`);
    const declaredLength = Number(response.headers.get('content-length') || 0);
    if (declaredLength > IMAGE_LIMIT) throw new Error('The selected image is larger than 15 MB.');
    const blob = await response.blob();
    if (blob.size <= 0 || blob.size > IMAGE_LIMIT) throw new Error('The selected image is empty or larger than 15 MB.');
    if (!['image/jpeg', 'image/png'].includes(blob.type.split(';')[0].toLowerCase())) {
      throw new Error('Only JPG and PNG page images can be scanned.');
    }
    const basename = decodeURIComponent(parsed.pathname.split('/').pop() || 'page-image').replace(/[^\w.-]/g, '_').slice(0, 120);
    const file = new File([blob], basename || 'page-image', { type: blob.type });
    await scanMediaFile(file);
    pendingImageUrl = '';
    elements['page-image-action'].hidden = true;
  } catch (error) {
    makeCard(elements['media-result'], 'Selected image could not be scanned', error.message, 'bad');
  } finally {
    elements['scan-page-image'].disabled = false;
  }
}

async function findPageImages() {
  const button = elements['find-page-images'];
  const grid = elements['page-image-grid'];
  button.disabled = true;
  elements['analyze-page-images'].disabled = true;
  elements['analyze-page-images'].textContent = 'Analyze selected images';
  elements['page-image-status'].textContent = 'Reading image elements from the active page…';
  grid.replaceChildren();
  elements['page-image-results'].replaceChildren();
  pageImages = [];
  try {
    const [tab] = await chrome.tabs.query({ active: true, lastFocusedWindow: true });
    if (!tab?.id) throw new Error('Open the webpage you want to inspect, then try again.');
    pageImageTabId = tab.id;
    const [result] = await chrome.scripting.executeScript({
      target: { tabId: tab.id },
      func: () => {
        const seen = new Set();
        return [...document.images].flatMap((image) => {
          const rect = image.getBoundingClientRect();
          const style = getComputedStyle(image);
          const rawUrl = image.currentSrc || image.src || image.getAttribute('data-src') || '';
          if (!rawUrl || rect.width < 32 || rect.height < 32 || style.display === 'none' || style.visibility === 'hidden' || Number(style.opacity) === 0) return [];
          try {
            const url = new URL(rawUrl, location.href);
            if (!['http:', 'https:'].includes(url.protocol) || url.username || url.password || seen.has(url.href)) return [];
            seen.add(url.href);
            return [{ url: url.href, alt: (image.alt || image.title || '').slice(0, 180), width: image.naturalWidth || Math.round(rect.width), height: image.naturalHeight || Math.round(rect.height) }];
          } catch { return []; }
        }).slice(0, 60);
      },
    });
    const images = Array.isArray(result?.result) ? result.result : [];
    pageImages = images.filter((image) => image && typeof image.url === 'string' && safeUrl(image.url));
    if (!pageImages.length) {
      elements['page-image-status'].textContent = 'No visible image elements were found on this page.';
      return;
    }
    renderPageImageChoices();
    elements['page-image-status'].textContent = `${pageImages.length} image${pageImages.length === 1 ? '' : 's'} found. Choose up to ${PAGE_IMAGE_BATCH_LIMIT} to analyze.`;
  } catch (error) {
    elements['page-image-status'].textContent = error instanceof Error ? error.message : 'The page images could not be read.';
  } finally {
    button.disabled = false;
  }
}

function renderPageImageChoices() {
  const grid = elements['page-image-grid'];
  grid.replaceChildren();
  pageImages.forEach((image, index) => {
    const card = document.createElement('label');
    card.className = 'page-image-option';
    const checkbox = document.createElement('input');
    checkbox.type = 'checkbox';
    checkbox.value = String(index);
    checkbox.setAttribute('aria-label', `Select image ${index + 1}`);
    checkbox.addEventListener('change', () => {
      const selected = grid.querySelectorAll('input[type="checkbox"]:checked').length;
      for (const option of grid.querySelectorAll('input[type="checkbox"]')) {
        option.disabled = option.dataset.tooLarge === 'true' || (Number(option.value) !== index && !option.checked && selected >= PAGE_IMAGE_BATCH_LIMIT);
      }
      elements['analyze-page-images'].textContent = selected ? `Analyze selected images (${selected}/${PAGE_IMAGE_BATCH_LIMIT})` : 'Analyze selected images';
      elements['analyze-page-images'].disabled = selected === 0;
    });
    const copy = document.createElement('span');
    copy.className = 'page-image-copy';
    const details = document.createElement('small');
    const url = new URL(image.url);
    const encodedName = url.pathname.split('/').filter(Boolean).pop() || '';
    let pathName = encodedName;
    try { pathName = decodeURIComponent(encodedName); } catch { /* Keep the encoded path segment. */ }
    const name = document.createElement('strong');
    name.textContent = image.alt || pathName || `Image ${index + 1}`;
    details.textContent = `${url.hostname} · ${image.width} × ${image.height}`;
    copy.append(name, details);
    card.append(checkbox, copy);
    grid.append(card);
  });
}

function imageFormat(blob, signature) {
  if (signature[0] === 0xff && signature[1] === 0xd8 && signature[2] === 0xff) return 'image/jpeg';
  if (signature[0] === 0x89 && signature[1] === 0x50 && signature[2] === 0x4e && signature[3] === 0x47) return 'image/png';
  if (String.fromCharCode(...signature.slice(0, 4)) === 'RIFF' && String.fromCharCode(...signature.slice(8, 12)) === 'WEBP') return 'image/webp';
  if (String.fromCharCode(...signature.slice(0, 4)) === 'GIF8') return 'image/gif';
  return ['image/jpeg', 'image/png', 'image/webp', 'image/gif'].includes(blob.type.toLowerCase()) ? blob.type.toLowerCase() : '';
}

async function fetchPageImageFile(image, index) {
  const response = await fetch(image.url, {
    credentials: 'omit',
    referrerPolicy: 'no-referrer',
    redirect: 'error',
    signal: AbortSignal.timeout(15000),
  });
  if (!response.ok) throw new Error(`Image server returned HTTP ${response.status}.`);
  const contentLength = Number(response.headers.get('content-length') || 0);
  if (contentLength > IMAGE_LIMIT) throw new Error('Image exceeds the 15 MB limit.');
  const blob = await response.blob();
  if (!blob.size || blob.size > IMAGE_LIMIT) throw new Error('Image is empty or exceeds the 15 MB limit.');
  const signature = new Uint8Array(await blob.slice(0, 12).arrayBuffer());
  const format = imageFormat(blob, signature);
  if (!format) throw new Error('This image format is not supported. Use JPG, PNG, WebP, or GIF.');
  const bitmap = await createImageBitmap(blob);
  if (bitmap.width * bitmap.height > 25_000_000) {
    bitmap.close();
    throw new Error('Image dimensions are too large to analyze safely.');
  }
  bitmap.close();
  const extension = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp', 'image/gif': 'gif' }[format];
  return new File([blob], `page-image-${index + 1}.${extension}`, { type: format });
}

function appendMetadataNote(target, metadata) {
  const note = document.createElement('p');
  note.className = 'metadata-note';
  if (!metadata || metadata.status === 'unavailable') {
    note.textContent = 'Metadata check unavailable. This does not change the visual model result.';
  } else if (metadata.status === 'missing_or_stripped') {
    note.textContent = 'No recognized metadata was found. Metadata is often stripped; this does not mean the image is unedited.';
  } else {
    const details = [`Metadata present (${metadata.image_format || 'image'})`];
    if (metadata.software_application_hint) details.push(`software hint: ${metadata.software_application_hint}`);
    else if (metadata.software_present) details.push('software field present');
    if (metadata.camera_metadata_present) details.push('camera tags present');
    if (metadata.capture_time_present) details.push('capture-time tag present');
    if (metadata.ai_tool_hint) details.push(`possible AI-tool declaration: ${metadata.ai_tool_hint}`);
    if (metadata.content_credentials_marker_found) details.push('Content Credentials marker found, signature not verified');
    note.textContent = `${details.join(' · ')}. Metadata is unverified and does not affect the visual model score.`;
  }
  target.append(note);
}

function renderPageImageFinding(card, image, file, report, index) {
  card.replaceChildren();
  card.classList.remove('bad');
  card.classList.add('page-image-finding');
  const extra = report.extra_data || {};
  const prediction = String(extra.prediction || 'inconclusive');
  const probability = Number(extra.ai_generated_probability);
  const generated = prediction === 'ai_generated';
  const noGenerationSignal = prediction === 'no_ai_generation_signal' || prediction === 'real';
  const headline = document.createElement('h3');
  headline.textContent = generated ? 'AI-generation signal found' : noGenerationSignal ? 'No strong AI-generation signal' : 'Image result needs review';
  if (generated) headline.classList.add('signal-found');
  const verificationStatus = document.createElement('span');
  verificationStatus.className = 'verification-badge';
  verificationStatus.textContent = 'Authenticity not verified';
  const layout = document.createElement('div');
  layout.className = 'page-image-result-layout';
  const preview = document.createElement('img');
  preview.alt = image.alt || `Analyzed page image ${index + 1}`;
  preview.src = URL.createObjectURL(file);
  const details = document.createElement('div');
  const name = document.createElement('strong');
  name.className = 'result-filename';
  name.textContent = image.alt || `Page image ${index + 1}`;
  const score = document.createElement('p');
  score.textContent = Number.isFinite(probability) ? `AI-generation model score: ${(probability * 100).toFixed(1)}% (uncalibrated).` : 'The model did not return an AI-generation score.';
  const model = document.createElement('p');
  model.textContent = `${extra.model_version || 'Model version unavailable'} · ${extra.faces_analyzed ?? 0} faces analyzed. This model can miss AI edits to real photos.`;
  const caveat = document.createElement('p');
  caveat.className = 'result-caveat';
  caveat.textContent = report.recommendation || 'This is an automated model estimate, not proof of authenticity.';
  details.append(name, score, model, caveat);
  layout.append(preview, details);
  card.append(headline, verificationStatus, layout);
  appendMetadataNote(card, report.metadata_analysis || extra.metadata_analysis);
}

async function analyzeSelectedPageImages() {
  const selectedIndices = [...elements['page-image-grid'].querySelectorAll('input[type="checkbox"]:checked')].map((input) => Number(input.value));
  const selected = selectedIndices.map((index) => pageImages[index]).filter(Boolean);
  if (!selected.length) return;
  if (selected.length > PAGE_IMAGE_BATCH_LIMIT) { setStatus(`Choose no more than ${PAGE_IMAGE_BATCH_LIMIT} images per batch.`); return; }
  const origins = [...new Set(selected.map((image) => new URL(image.url).origin))].map((origin) => `${origin}/*`);
  if (!await chrome.permissions.request({ origins })) {
    setStatus('Image access was not granted. DeepShield did not fetch or upload the selected images.');
    return;
  }
  const [activeTab] = await chrome.tabs.query({ active: true, lastFocusedWindow: true });
  if (!activeTab?.id || activeTab.id !== pageImageTabId) {
    setStatus('Return to the page you scanned, then find its images again.');
    return;
  }
  const button = elements['analyze-page-images'];
  const findButton = elements['find-page-images'];
  button.disabled = true;
  findButton.disabled = true;
  const root = elements['page-image-results'];
  root.replaceChildren();
  let completed = 0;
  for (const [offset, image] of selected.entries()) {
    const card = document.createElement('article');
    card.className = 'result-card page-image-finding';
    const heading = document.createElement('h3');
    heading.textContent = `Image ${offset + 1} of ${selected.length}`;
    const status = document.createElement('p');
    status.textContent = 'Fetching the selected image and waiting for DeepShield…';
    card.append(heading, status);
    root.append(card);
    if (offset === 0) root.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
    try {
      const file = await fetchPageImageFile(image, selectedIndices[offset]);
      const form = new FormData();
      form.append('file', file, file.name);
      const report = await apiRequest('/scan/image', { method: 'POST', body: form });
      renderPageImageFinding(card, image, file, report, offset);
      completed += 1;
    } catch (error) {
      card.classList.add('bad');
      status.textContent = error instanceof Error ? error.message : 'This image could not be analyzed.';
    }
    elements['page-image-status'].textContent = `Processed ${offset + 1} of ${selected.length} selected image${selected.length === 1 ? '' : 's'}.`;
  }
  if (completed) await loadRecent();
  findButton.disabled = false;
  button.disabled = false;
}

function addRecentRow(container, title, detail) {
  const row = document.createElement('div');
  row.className = 'recent-item';
  const strong = document.createElement('strong');
  strong.textContent = title;
  const description = document.createElement('div');
  description.textContent = detail;
  row.append(strong, description);
  container.append(row);
}

async function loadRecent() {
  const container = elements['recent-list'];
  container.replaceChildren();
  try {
    const [analyses, factChecks] = await Promise.allSettled([
      apiRequest('/analyses?limit=5&offset=0'),
      apiRequest('/fact-check/reports?limit=5&offset=0'),
    ]);
    if (analyses.status === 'fulfilled') {
      for (const row of analyses.value.items || []) {
        const result = row.result || {};
        const detail = row.input_type === 'url'
          ? result.verdict || 'URL reputation result'
          : `${row.input_type || 'media'} · ${row.pipeline || 'analysis'}`;
        addRecentRow(container, row.target || 'Analysis', detail);
      }
    }
    if (factChecks.status === 'fulfilled') {
      for (const report of factChecks.value.items || []) {
        addRecentRow(container, report.claims?.[0]?.text || report.submitted_text || 'Fact-check report', `Fact check · ${report.verdict || 'unverified'}`);
      }
    }
    if (!container.childElementCount) {
      const empty = document.createElement('span');
      empty.className = 'muted';
      empty.textContent = 'No recent activity is available.';
      container.append(empty);
    }
  } catch {
    const error = document.createElement('span');
    error.className = 'muted';
    error.textContent = 'Account history could not be loaded.';
    container.append(error);
  }
}

async function consumeContextAction() {
  const { deepshieldPending } = await chrome.storage.session.get('deepshieldPending');
  if (!deepshieldPending) return;
  await chrome.storage.session.remove('deepshieldPending');
  if (deepshieldPending.text) elements['claim-text'].value = deepshieldPending.text;
  if (deepshieldPending.url) elements['url-value'].value = deepshieldPending.url;
  if (deepshieldPending.imageUrl) {
    pendingImageUrl = deepshieldPending.imageUrl;
    elements['page-image-action'].hidden = false;
  }
  if (deepshieldPending.pageUrl) {
    const source = safeUrl(deepshieldPending.pageUrl);
    elements['page-label'].textContent = source?.hostname || '';
  }
}

elements['connect-button'].addEventListener('click', () => void signIn());
elements['sign-out'].addEventListener('click', () => void signOut());
elements['settings-toggle'].addEventListener('click', () => {
  elements['connection-panel'].hidden = !elements['connection-panel'].hidden;
});
elements['extract-page'].addEventListener('click', () => void extractVisibleText().catch((error) => setStatus(error.message)));
elements['check-claim'].addEventListener('click', () => void checkClaim());
elements['review-candidates'].addEventListener('click', reviewSentenceCandidates);
elements['claim-text'].addEventListener('input', () => {
  candidateStatements = [];
  elements['candidate-list'].replaceChildren();
  elements['candidate-panel'].hidden = true;
  elements['check-claim'].textContent = 'Search claim reviews';
});
elements['check-url'].addEventListener('click', () => void checkUrl());
elements['find-page-images'].addEventListener('click', () => void findPageImages());
elements['analyze-page-images'].addEventListener('click', () => void analyzeSelectedPageImages());
elements['media-file'].addEventListener('change', () => void chooseLocalFile());
elements['scan-file'].addEventListener('click', () => void scanSelectedFile());
elements['scan-page-image'].addEventListener('click', () => void scanPageImage());
elements['refresh-history'].addEventListener('click', () => void loadRecent());

async function initialize() {
  const session = await storedSession();
  elements['api-base'].value = session.apiBaseUrl || DEFAULT_API_BASE;
  renderSession(session);
  await consumeContextAction();
  if (session.accessToken) await loadRecent();
}

void initialize();
