'use strict';

function prepareComposer() {
  const composerSelector = '[data-testid="prompt-textarea"], [role="textbox"][aria-label="Ask ChatGPT"], textarea, [contenteditable="true"][role="textbox"]';
  const composerCandidates = typeof document.querySelectorAll === 'function' ? Array.from(document.querySelectorAll(composerSelector)) : [];
  const composer = composerCandidates.find((candidate) => {
    if (!candidate || candidate.isConnected === false) return false;
    const rect = candidate.getBoundingClientRect();
    const style = getComputedStyle(candidate);
    return style.display !== 'none' && style.visibility !== 'hidden' && rect.width > 2 && rect.height > 2;
  }) || (composerCandidates.length === 0 && typeof document.querySelector === 'function' ? (
    document.querySelector('[data-testid="prompt-textarea"]') ||
    document.querySelector('[role="textbox"][aria-label="Ask ChatGPT"]') ||
    document.querySelector('textarea') || document.querySelector('[contenteditable="true"][role="textbox"]')
  ) : null);
  if (!composer) return { ok: false, reason: 'composer_missing' };
  const draft = ('value' in composer) ? String(composer.value || '') : String(composer.textContent || composer.innerText || '');
  if (draft.trim()) return { ok: false, reason: 'draft_present', draftLength: draft.length };
  composer.focus({ preventScroll: true });
  return { ok: true, focused: true };
}

function clearGeneratedComposerDraft(expectedPrefix) {
  const composerSelector = '[data-testid="prompt-textarea"], [role="textbox"][aria-label="Ask ChatGPT"], textarea, [contenteditable="true"][role="textbox"]';
  const candidates = typeof document.querySelectorAll === 'function' ? Array.from(document.querySelectorAll(composerSelector)) : [];
  const composer = candidates.find((candidate) => {
    if (!candidate || candidate.isConnected === false) return false;
    const rect = candidate.getBoundingClientRect();
    const style = getComputedStyle(candidate);
    return style.display !== 'none' && style.visibility !== 'hidden' && rect.width > 2 && rect.height > 2;
  }) || (candidates.length === 0 && typeof document.querySelector === 'function' ? (
    document.querySelector('[data-testid="prompt-textarea"]') ||
    document.querySelector('[role="textbox"][aria-label="Ask ChatGPT"]') ||
    document.querySelector('textarea') || document.querySelector('[contenteditable="true"][role="textbox"]')
  ) : null);
  if (!composer) return { ok: false, reason: 'composer_missing' };
  const readDraft = () => ('value' in composer) ? String(composer.value || '') : String(composer.textContent || composer.innerText || '');
  const before = readDraft();
  if (!before.trim()) return { ok: true, cleared: false, beforeLength: before.length, afterLength: before.length };
  if (!before.trim().startsWith(String(expectedPrefix || ''))) {
    return { ok: false, reason: 'manual_draft_present', beforeLength: before.length };
  }
  composer.focus({ preventScroll: true });
  let method = 'execCommand';
  try {
    if (typeof document.execCommand === 'function') {
      document.execCommand('selectAll', false, null);
      document.execCommand('delete', false, null);
    }
  } catch {}
  let after = readDraft();
  if (after.trim() && composer.isContentEditable) {
    method = 'range-delete';
    const range = document.createRange();
    range.selectNodeContents(composer);
    range.deleteContents();
    composer.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'deleteContentBackward', data: null }));
    after = readDraft();
  }
  if (after.trim() && typeof composer.setRangeText === 'function') {
    method = 'textarea-clear';
    composer.setRangeText('', 0, String(composer.value || '').length, 'end');
    composer.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'deleteContentBackward', data: null }));
    after = readDraft();
  }
  return { ok: !after.trim(), reason: after.trim() ? 'clear_failed' : null, cleared: true, method, beforeLength: before.length, afterLength: after.length };
}

function insertComposerText(expectedText) {
  const composerSelector = '[data-testid="prompt-textarea"], [role="textbox"][aria-label="Ask ChatGPT"], textarea, [contenteditable="true"][role="textbox"]';
  const composerCandidates = typeof document.querySelectorAll === 'function' ? Array.from(document.querySelectorAll(composerSelector)) : [];
  const composer = composerCandidates.find((candidate) => {
    if (!candidate || candidate.isConnected === false) return false;
    const rect = candidate.getBoundingClientRect();
    const style = getComputedStyle(candidate);
    return style.display !== 'none' && style.visibility !== 'hidden' && rect.width > 2 && rect.height > 2;
  }) || (composerCandidates.length === 0 && typeof document.querySelector === 'function' ? (
    document.querySelector('[data-testid="prompt-textarea"]') ||
    document.querySelector('[role="textbox"][aria-label="Ask ChatGPT"]') ||
    document.querySelector('textarea') || document.querySelector('[contenteditable="true"][role="textbox"]')
  ) : null);
  if (!composer) return { ok: false, reason: 'composer_missing' };
  const readDraft = () => ('value' in composer) ? String(composer.value || '') : String(composer.textContent || composer.innerText || '');
  if (readDraft().trim()) return { ok: false, reason: 'draft_present', draftLength: readDraft().length };
  composer.focus({ preventScroll: true });
  const text = String(expectedText || '');
  let method = 'execCommand';
  let inserted = false;
  try {
    if (typeof document.execCommand === 'function') inserted = document.execCommand('insertText', false, text);
  } catch {}
  if (!inserted && typeof composer.setRangeText === 'function') {
    method = 'textarea-setter';
    composer.setRangeText(text, 0, String(composer.value || '').length, 'end');
    composer.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: text }));
  }
  const normalize = (value) => String(value || '')
    .replace(/\u00a0/g, ' ')
    .replace(/[\u200B\u200C\u200D\u2060\uFEFF]/g, '')
    .replace(/\p{Cf}/gu, '')
    .replace(/\r\n?/g, '\n')
    .replace(/\s+/g, ' ')
    .trim();
  const actual = readDraft();
  const matches = normalize(actual) === normalize(text);
  return {
    ok: matches,
    reason: matches ? null : 'insert_mismatch',
    method,
    execCommandAccepted: inserted,
    draftLength: actual.length,
    expectedLength: text.length
  };
}
async function submitComposerText(expectedText) {
  const normalize = (value) => String(value || '')
    .replace(/\u00a0/g, ' ')
    .replace(/[\u200B\u200C\u200D\u2060\uFEFF]/g, '')
    .replace(/\p{Cf}/gu, '')
    .replace(/\r\n?/g, '\n')
    .replace(/\s+/g, ' ')
    .trim();
  const expected = normalize(expectedText);
  const selector = '[data-testid="prompt-textarea"], [role="textbox"][aria-label="Ask ChatGPT"], textarea, [contenteditable="true"][role="textbox"]';
  const findComposer = () => {
    const candidates = typeof document.querySelectorAll === 'function' ? Array.from(document.querySelectorAll(selector)) : [];
    return candidates.find((candidate) => {
      if (!candidate || candidate.isConnected === false) return false;
      const rect = candidate.getBoundingClientRect();
      const style = getComputedStyle(candidate);
      return rect.width > 2 && rect.height > 2 && style.display !== 'none' && style.visibility !== 'hidden';
    }) || (candidates.length === 0 && typeof document.querySelector === 'function' ? (
      document.querySelector('[data-testid="prompt-textarea"]') ||
      document.querySelector('[role="textbox"][aria-label="Ask ChatGPT"]') ||
      document.querySelector('textarea') || document.querySelector('[contenteditable="true"][role="textbox"]')
    ) : null);
  };
  const readCandidates = (element, expected) => {
    if ('value' in element) return [{ source: 'value', value: String(element.value || '') }];
    const rawText = String(element.textContent || '');
    const boundaries = [];
    let flattened = '';
    const collect = (node) => {
      if (!node) return;
      if (node.nodeType === 3) { boundaries.push(flattened.length); flattened += String(node.nodeValue || ''); return; }
      if (node.nodeType !== 1 && node.nodeType !== 9 && node.nodeType !== 11) return;
      const children = Array.from(node.childNodes || []);
      for (let i=0;i<children.length;i++) {
        if (i>0) boundaries.push(flattened.length);
        if (children[i].nodeType === 1 && String(children[i].tagName || '').toUpperCase() === 'BR') boundaries.push(flattened.length);
        collect(children[i]);
      }
    };
    collect(element);
    const ws=(v)=>/\s/u.test(v || '');
    if (expected !== undefined && normalize(rawText) !== expected) {
      const set=new Set(boundaries);let ai=0,ei=0,out='',valid=true;
      while(ai<rawText.length && ei<expected.length){
        if(rawText[ai]===expected[ei]){out+=rawText[ai];ai++;ei++;continue;}
        if(set.has(ai)){
          let ee=ei;while(ee<expected.length && ws(expected[ee]))ee++;
          if(ee>ei && ee<expected.length && rawText[ai]===expected[ee]){out+=expected.slice(ei,ee);ei=ee;continue;}
          let ae=ai;while(ae<rawText.length && ws(rawText[ae]))ae++;
          if(ae>ai && ae<rawText.length && rawText[ae]===expected[ei]){ai=ae;continue;}
        }
        valid=false;break;
      }
      if(valid && ai===rawText.length && ei===expected.length && normalize(out)===expected){
        return [{source:'domBoundaryReconciled',value:out},{source:'textContent',value:rawText}];
      }
    }
    const buildSemanticText = (node) => {
      if (!node) return '';
      if (node.nodeType === 3) return String(node.nodeValue || '');
      if (node.nodeType !== 1 && node.nodeType !== 9 && node.nodeType !== 11) return '';
      if (node.nodeType === 1 && String(node.tagName || '').toUpperCase() === 'BR') return '\n';
      const tag = node.nodeType === 1 ? String(node.tagName || '').toLowerCase() : '';
      const blockTags = new Set(['address','article','aside','blockquote','div','dl','dt','dd','fieldset','figcaption','figure','footer','form','h1','h2','h3','h4','h5','h6','header','hr','li','main','nav','ol','p','pre','section','table','tbody','td','tfoot','th','thead','tr','ul']);
      const style = node.nodeType === 1 ? getComputedStyle(node) : null;
      const display = style?.display || '';
      const isBlock = blockTags.has(tag) || display === 'block' || display === 'list-item' || display === 'table' || display === 'table-row' || display === 'table-cell';
      let content = '';
      for (const child of Array.from(node.childNodes || [])) content += buildSemanticText(child);
      return isBlock ? '\n' + content + '\n' : content;
    };
    return [
      { source: 'textContent', value: rawText },
      { source: 'semanticText', value: buildSemanticText(element) },
      { source: 'innerText', value: String(element.innerText || '') }
    ];
  };
  let actual = '';
  let source = '';
  let stableReads = 0;
  let stableMismatchReads = 0;
  let previousActual = null;
  let previousSource = null;
  let normalizedActual = '';
  for (let attempt = 0; attempt < 60; attempt += 1) {
    const composer = findComposer();
    if (!composer) return { ok: false, reason: 'composer_missing' };
    const candidates = readCandidates(composer, expected);
    const match = candidates.find((candidate) => normalize(candidate.value) === expected);
    const selected = match || candidates[0];
    actual = selected.value;
    source = selected.source;
    normalizedActual = normalize(actual);
    if (match) {
      stableReads = source === previousSource && actual === previousActual ? stableReads + 1 : 1;
      stableMismatchReads = 0;
      if (stableReads >= 3) break;
    } else {
      stableReads = 0;
      stableMismatchReads = source === previousSource && actual === previousActual ? stableMismatchReads + 1 : 0;
      if (stableMismatchReads >= 5) break;
    }
    previousActual = actual;
    previousSource = source;
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  if (normalizedActual !== expected || stableReads < 3) {
    let mismatchIndex = 0;
    const limit = Math.min(normalizedActual.length, expected.length);
    while (mismatchIndex < limit && normalizedActual[mismatchIndex] === expected[mismatchIndex]) mismatchIndex += 1;
    return {
      ok: false, reason: 'draft_mismatch', source,
      draftLength: actual.length, expectedLength: String(expectedText || '').length,
      normalizedDraftLength: normalizedActual.length, normalizedExpectedLength: expected.length,
      mismatchIndex, mismatchKind: 'content-difference', stableReads
    };
  }
  const finalComposer = findComposer();
  if (!finalComposer) return { ok: false, reason: 'composer_missing' };
  const finalCandidate = readCandidates(finalComposer, expected).find((candidate) => candidate.source === source);
  const finalActual = finalCandidate?.value;
  if (finalActual === undefined || normalize(finalActual) !== expected || finalActual !== actual) {
    return { ok: false, reason: 'draft_changed_before_send', source, draftLength: String(finalActual || '').length, expectedLength: String(expectedText || '').length };
  }
  const visible = (el) => {
    const rect = el.getBoundingClientRect();
    const style = getComputedStyle(el);
    return rect.width > 2 && rect.height > 2 && style.display !== 'none' && style.visibility !== 'hidden' && Number(style.opacity || 1) > 0;
  };
  const controls = Array.from(document.querySelectorAll('button, [role="button"]')).filter(visible);
  const send = controls.find((control) => {
    const label = [control.getAttribute('aria-label'), control.getAttribute('title'), control.getAttribute('data-testid'), control.innerText, control.textContent]
      .filter(Boolean).join(' ').replace(/\s+/g, ' ').trim().toLowerCase();
    return (control.getAttribute('data-testid') === 'send-button' || /\b(send|submit)(\b|[-_ ])/i.test(label)) && !/stop|cancel|voice|dictate/i.test(label);
  });
  if (!send) return { ok: false, reason: 'send_button_missing', draftLength: actual.length };
  if (send.disabled || String(send.getAttribute('aria-disabled')).toLowerCase() === 'true') return { ok: false, reason: 'send_button_disabled', draftLength: actual.length };
  send.click();
  return { ok: true, draftLength: actual.length, stableReads, source };
}

module.exports = { prepareComposer, clearGeneratedComposerDraft, insertComposerText, submitComposerText };