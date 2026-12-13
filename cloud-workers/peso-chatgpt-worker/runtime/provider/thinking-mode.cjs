'use strict';

async function ensureThinkingMode(options = {}) {
  const pollMs = Math.max(10, Number(options.pollMs) || 100);
  const findTimeoutMs = Math.max(pollMs, Number(options.findTimeoutMs) || 15000);
  const verifyTimeoutMs = Math.max(pollMs, Number(options.verifyTimeoutMs) || 3000);
  const visible = (el) => {
    if (!el) return false;
    const rect = el.getBoundingClientRect();
    const style = getComputedStyle(el);
    return rect.width > 2 && rect.height > 2 && style.display !== 'none' && style.visibility !== 'hidden';
  };
  const findThinkButton = () => Array.from(document.querySelectorAll('button, [role="button"]'))
    .filter(visible)
    .find((el) => {
      const label = [el.innerText, el.textContent, el.getAttribute('aria-label'), el.getAttribute('title')]
        .filter(Boolean).join(' ').replace(/\s+/g, ' ').trim().toLowerCase();
      return label.split(' ').includes('think');
    });
  let button = null;
  const findDeadline = Date.now() + findTimeoutMs;
  while (Date.now() < findDeadline) {
    button = findThinkButton();
    if (button) break;
    await new Promise((resolve) => setTimeout(resolve, pollMs));
  }
  if (!button) return { ok: false, reason: 'think_toggle_missing' };
  let pressed = button.getAttribute('aria-pressed');
  if (pressed === 'true') return { ok: true, enabled: true, changed: false };
  if (pressed !== 'false') return { ok: false, reason: 'think_toggle_state_unverifiable', pressed };
  button.click();
  const verifyDeadline = Date.now() + verifyTimeoutMs;
  while (Date.now() < verifyDeadline) {
    button = findThinkButton();
    pressed = button ? button.getAttribute('aria-pressed') : null;
    if (pressed === 'true') return { ok: true, enabled: true, changed: true, pressed: 'true' };
    if (pressed !== 'false' && pressed !== null) return { ok: false, reason: 'think_toggle_state_unverifiable', pressed };
    await new Promise((resolve) => setTimeout(resolve, pollMs));
  }
  return { ok: false, reason: 'toggle_not_enabled', enabled: false, changed: true, pressed };
}

module.exports = { ensureThinkingMode };