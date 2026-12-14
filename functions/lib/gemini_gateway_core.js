'use strict';
const MAX_REQUEST_BYTES = 8 * 1024 * 1024;
const MAX_QUERY_CHARS = 20000;
function validatePayload(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) return 'The request body must be a JSON object.';
  if (body.operation === 'query') {
    if (typeof body.prompt !== 'string' || body.prompt.trim().length === 0) return 'Enter a question for Gemini.';
    if (body.prompt.length > MAX_QUERY_CHARS) return 'The question is too long. Limit it to 20,000 characters.';
    return null;
  }
  return 'Unsupported operation.';
}
function isTransientUpstreamStatus(status) {
  return status === 502 || status === 503 || status === 504;
}
function backoffDelayMs(attempt, randomValue = Math.random()) {
  const safeAttempt = Math.max(0, Math.min(Number(attempt) || 0, 5));
  const base = Math.min(500 * (2 ** safeAttempt), 6000);
  const jitter = Math.max(0, Math.min(randomValue, 1)) * 350;
  return Math.floor(base + jitter);
}
function retryAfterSeconds(headerValue, nowMs = Date.now()) {
  if (!headerValue) return 30;
  const raw = String(headerValue).trim();
  let seconds = Number(raw);
  if (!Number.isFinite(seconds)) {
    const date = Date.parse(raw);
    if (!Number.isFinite(date)) return 30;
    seconds = Math.ceil((date - nowMs) / 1000);
  }
  return Math.max(1, Math.min(Math.ceil(seconds), 120));
}
module.exports = {
  MAX_QUERY_CHARS, MAX_REQUEST_BYTES, backoffDelayMs,
  isTransientUpstreamStatus, retryAfterSeconds, validatePayload,
};
