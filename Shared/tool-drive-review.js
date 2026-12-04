// Async function body run by iTool inside the dedicated Tool Drive account browser.
// The first-party session cookie stays in that browser. Return only this recording's review.
const origin = 'https://tooldriveproject.net';
const error = message => ({state: 'error', message});
const signedOut = message => ({state: 'signedOut', message});
const validId = value => Number.isSafeInteger(value) && value > 0;
const validScore = value => Number.isInteger(value) && value >= 1 && value <= 10;
if (location.origin !== origin || window.top !== window.self) return error('Open your Tool Drive account again.');
if (!request || !validId(request.showId) || !validId(request.sourceId) ||
    !['read', 'submit'].includes(request.action)) return error('Select a recording to review.');

const submitting = request.action === 'submit';
const text = submitting && typeof request.review === 'string' ? request.review.trim() : '';
if (submitting && !(validScore(request.rating) && text && typeof request.account === 'string' && request.account)) {
  return error('Choose a rating from 1 to 10 and write a review.');
}
const messages = {
  recording_not_found: 'This recording is no longer available.',
  invalid_rating: 'Choose a rating from 1 to 10.',
  rate_limited: 'Tool Drive is receiving too many requests. Try again in a little while.',
  unsupported_character: 'Tool Drive could not save one of the characters in your review.',
  insert_failed: 'Tool Drive could not save your review. Please try again.'
};
function rejected(payload) {
  const code = payload && payload.error;
  if (code === 'not_logged_in') return signedOut('Sign in to Tool Drive to continue.');
  if (code === 'display_name_not_set_yet') return signedOut('Finish setting up your Tool Drive account to continue.');
  return error(Object.prototype.hasOwnProperty.call(messages, code) ? messages[code] : 'Tool Drive declined this request.');
}

const controller = new AbortController();
const timer = setTimeout(() => controller.abort(), 30000);
function fetchOptions() {
  return {credentials: 'same-origin', mode: 'same-origin', cache: 'no-store',
    redirect: 'error', signal: controller.signal};
}
async function readJSON(path) {
  const response = await fetch(path, fetchOptions());
  const payload = await response.json();
  if (payload && payload.ok === false) throw rejected(payload);
  if (!response.ok || !payload || payload.ok !== true || !payload.data) throw error('Couldn’t read your Tool Drive account.');
  return payload.data;
}
async function account() {
  const session = await readJSON('/api/auth/session.php');
  if (session.loggedIn === false) throw signedOut('Sign in to Tool Drive to review this recording.');
  if (session.loggedIn !== true || !session.user || typeof session.user.username !== 'string' || !session.user.username) {
    throw error('Couldn’t verify your Tool Drive account.');
  }
  if (session.user.displayNameIsPlaceholder) throw signedOut('Finish setting your display name in your Tool Drive account.');
  return session.user.username;
}

// The public snapshot is a JS constant holding JSON. Parse the object without running downloaded JS.
function sourcesIn(script) {
  const declarations = [...script.matchAll(/^\s*const\s+SOURCES_DATA\s*=\s*/gm)];
  if (declarations.length !== 1) return null;
  const start = declarations[0].index + declarations[0][0].length;
  if (script[start] !== '{') return null;
  let depth = 0, quoted = false, escaped = false;
  for (let i = start; i < script.length; i++) {
    const ch = script[i];
    if (quoted) {
      if (escaped) escaped = false;
      else if (ch === '\\') escaped = true;
      else if (ch === '"') quoted = false;
    } else if (ch === '"') quoted = true;
    else if (ch === '{') depth++;
    else if (ch === '}' && --depth === 0) {
      if (!/^\s*(?:;|$)/.test(script.slice(i + 1))) return null;
      return JSON.parse(script.slice(start, i + 1));
    }
  }
  return null;
}
async function checkRecording() {
  const response = await fetch('/data/02-sources.js', fetchOptions());
  const limit = 4 * 1024 * 1024;
  if (!response.ok || Number(response.headers.get('Content-Length')) > limit) throw error('Couldn’t verify this recording.');
  const script = await response.text();
  const catalog = script.length <= limit && sourcesIn(script);
  if (!catalog) throw error('Couldn’t verify this recording.');
  let found = false;
  for (const [show, rows] of Object.entries(catalog)) {
    if (!Array.isArray(rows)) throw error('The Tool Drive source catalog could not be read.');
    for (const row of rows) {
      if (!row || row.id !== request.sourceId) continue;
      if (found || show !== String(request.showId) || row.status !== 'OTD') {
        throw error('This recording could not be matched to the selected show.');
      }
      found = true;
    }
  }
  if (!found) throw error('This recording is no longer on the drive.');
}

function ownRow(rows) {
  if (!Array.isArray(rows)) throw error('Couldn’t read your previous rating and review.');
  const selected = rows.filter(row => row && (row.recordingId === request.sourceId || row.recordingId === String(request.sourceId)));
  if (selected.length > 1) throw error('Tool Drive returned more than one entry for this recording.');
  return selected[0];
}
let sent = false;
try {
  if (!submitting) {
    const username = await account();
    const [reviews, ratings] = await Promise.all([readJSON('/api/reviews/mine.php'), readJSON('/api/ratings/mine.php')]);
    const review = ownRow(reviews.reviews), rating = ownRow(ratings.ratings);
    if (await account() !== username) return signedOut('Your Tool Drive account changed. Reopen the review.');
    const value = Number((review && review.rating) || (rating && rating.rating));
    return {state: 'ready', account: username, review: (review && typeof review.text === 'string') ? review.text : '',
      ...(validScore(value) ? {rating: value} : {})};
  }
  await checkRecording();
  if (await account() !== request.account) return signedOut('Your Tool Drive account changed. Reopen the review before saving.');
  const options = {...fetchOptions(), method: 'POST', headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({recordingId: request.sourceId, rating: request.rating, text})};
  sent = true;
  const response = await fetch('/api/reviews/submit.php', options);
  const result = await response.json();
  if (result && result.ok === false) return rejected(result);
  if (!response.ok || !result || result.ok !== true) throw new Error('unconfirmed');
  return {state: 'saved', account: request.account, rating: request.rating, review: text};
} catch (failure) {
  if (sent) return {state: 'unknown', message: 'Tool Drive didn’t confirm the save. Check your saved review before submitting again.'};
  if (failure && ['error', 'signedOut'].includes(failure.state)) return failure;
  return error('Couldn’t reach Tool Drive to check this recording. Try again when you’re online.');
} finally {
  clearTimeout(timer);
}
