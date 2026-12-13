'use strict';

const normalizeDraft = (value) => String(value ?? '')
  .replace(/\u00a0/g, ' ')
  .replace(/[\u200B\u200C\u200D\u2060\uFEFF]/g, '')
  .replace(/\p{Cf}/gu, '')
  .replace(/\r\n?/g, '\n')
  .replace(/\s+/g, ' ')
  .trim();

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function reconcileTextAtDomBoundaries(actualValue, expectedValue, boundaryOffsets) {
  const actual = String(actualValue ?? '');
  const expected = String(expectedValue ?? '');
  const boundaries = new Set((Array.isArray(boundaryOffsets) ? boundaryOffsets : []).filter((v) => Number.isInteger(v) && v >= 0 && v <= actual.length));
  const ws = (v) => /\s/u.test(v || '');
  let ai=0, ei=0, out='', inserted=0, removed=0;
  while (ai < actual.length && ei < expected.length) {
    if (actual[ai] === expected[ei]) { out += actual[ai]; ai++; ei++; continue; }
    if (boundaries.has(ai)) {
      let ee=ei; while (ee < expected.length && ws(expected[ee])) ee++;
      if (ee > ei && ee < expected.length && actual[ai] === expected[ee]) { out += expected.slice(ei,ee); ei=ee; inserted++; continue; }
      let ae=ai; while (ae < actual.length && ws(actual[ae])) ae++;
      if (ae > ai && ae < actual.length && actual[ae] === expected[ei]) { ai=ae; removed++; continue; }
    }
    return {ok:false, reason:'non_boundary_difference', actualIndex:ai, expectedIndex:ei, insertedWhitespaceRuns:inserted, removedWhitespaceRuns:removed};
  }
  if (ai !== actual.length || ei !== expected.length || normalizeDraft(out) !== normalizeDraft(expected)) return {ok:false,reason:'length_or_normalized_difference',actualIndex:ai,expectedIndex:ei,insertedWhitespaceRuns:inserted,removedWhitespaceRuns:removed};
  return {ok:true,text:out,insertedWhitespaceRuns:inserted,removedWhitespaceRuns:removed};
}


function positionComposerCaretAtEndInPage() {
  const selector = '[data-testid="prompt-textarea"], [role="textbox"][aria-label="Ask ChatGPT"], textarea, [contenteditable="true"][role="textbox"]';
  const candidates = Array.from(document.querySelectorAll(selector));
  const visible = (element) => {
    if (!element || element.isConnected === false) return false;
    const rect = element.getBoundingClientRect();
    const style = getComputedStyle(element);
    return rect.width > 2 && rect.height > 2 && style.display !== 'none' && style.visibility !== 'hidden';
  };
  const composer = candidates.find(visible) || candidates.find((element) => element && element.isConnected !== false) || null;
  if (!composer) return { found: false, draft: null };
  composer.focus({ preventScroll: true });
  if (typeof composer.setSelectionRange === 'function' && 'value' in composer) {
    const end = String(composer.value || '').length;
    composer.setSelectionRange(end, end);
  } else {
    const range = document.createRange();
    range.selectNodeContents(composer);
    range.collapse(false);
    const selection = window.getSelection();
    if (!selection) return { found: true, draft: String(composer.textContent || composer.innerText || ''), caretPositioned: false };
    selection.removeAllRanges();
    selection.addRange(range);
  }
  const draft = ('value' in composer) ? String(composer.value || '') : String(composer.textContent || composer.innerText || '');
  return { found: true, draft, caretPositioned: true };
}

function readComposerDraftInPage() {
  const selector = '[data-testid="prompt-textarea"], [role="textbox"][aria-label="Ask ChatGPT"], textarea, [contenteditable="true"][role="textbox"]';
  const candidates = Array.from(document.querySelectorAll(selector));
  const visible = (element) => {
    if (!element || element.isConnected === false) return false;
    const rect = element.getBoundingClientRect();
    const style = getComputedStyle(element);
    return rect.width > 2 && rect.height > 2 && style.display !== 'none' && style.visibility !== 'hidden';
  };
  const composer = candidates.find(visible) || candidates.find((element) => element && element.isConnected !== false) || null;
  if (!composer) return null;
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
  const value = ('value' in composer) ? String(composer.value || '') : null;
  const domBoundaryOffsets = [];
  let flattenedDomText = '';
  const collect = (node) => {
    if (!node) return;
    if (node.nodeType === 3) { domBoundaryOffsets.push(flattenedDomText.length); flattenedDomText += String(node.nodeValue || ''); return; }
    if (node.nodeType !== 1 && node.nodeType !== 9 && node.nodeType !== 11) return;
    const children = Array.from(node.childNodes || []);
    for (let i=0;i<children.length;i++) {
      if (i>0) domBoundaryOffsets.push(flattenedDomText.length);
      if (children[i].nodeType === 1 && String(children[i].tagName || '').toUpperCase() === 'BR') domBoundaryOffsets.push(flattenedDomText.length);
      collect(children[i]);
    }
  };
  collect(composer);
  return { value, textContent:String(composer.textContent || ''), innerText:String(composer.innerText || ''), semanticText:value !== null ? value : buildSemanticText(composer), domBoundaryOffsets, flattenedDomMatchesTextContent:flattenedDomText===String(composer.textContent || '') };
}

async function insertTextInChunks(webContents, value, options = {}) {
  if (!webContents || typeof webContents.insertText !== 'function' || typeof webContents.executeJavaScript !== 'function') {
    throw new TypeError('Verified chunk insertion requires Electron webContents insertText and executeJavaScript methods.');
  }
  const text = String(value ?? '');
  const chunkSize = options.singleInsert ? Math.max(1, text.length) : Math.max(256, Math.min(8192, Number(options.chunkSize) || 2048));
  const pauseMs = Math.max(0, Math.min(250, Number(options.pauseMs) ?? 25));
  const verificationTimeoutMs = Math.max(500, Math.min(15000, Number(options.verificationTimeoutMs) || 8000));
  const verifyPollMs = Math.max(20, Math.min(500, Number(options.verifyPollMs) || 75));
  const stableReadsRequired = Math.max(1, Math.min(4, Number(options.stableReads) || 2));
  let offset = 0;
  let chunks = 0;
  while (offset < text.length) {
    let end = Math.min(text.length, offset + chunkSize);
    if (end < text.length) {
      const before = text.charCodeAt(end - 1);
      const after = text.charCodeAt(end);
      if (before >= 0xD800 && before <= 0xDBFF && after >= 0xDC00 && after <= 0xDFFF) end -= 1;
    }
    if (end <= offset) throw new Error('Could not advance text insertion chunk boundary.');
    const beforeInsert = await webContents.executeJavaScript('(' + positionComposerCaretAtEndInPage.toString() + ')()');
    if (!beforeInsert?.found || normalizeDraft(beforeInsert.draft) !== normalizeDraft(text.slice(0, offset)) || !beforeInsert.caretPositioned) {
      throw new Error('Could not position the ChatGPT composer caret at the verified end offset ' + String(offset) + '. No further chunks were inserted.');
    }
    const nextChunk = text.slice(offset, end);
    await webContents.insertText(nextChunk);
    chunks += 1;
    const expectedPrefix = text.slice(0, end);
    const expectedNormalized = normalizeDraft(expectedPrefix);
    const deadline = Date.now() + verificationTimeoutMs;
    let stableReads = 0;
    let lastActual = null;
    let lastSource = null;
    let actual = null;
    let source = null;
    let readback = null;
    while (Date.now() < deadline) {
      readback = await webContents.executeJavaScript('(' + readComposerDraftInPage.toString() + ')()');
      if (readback === null) throw new Error('ChatGPT composer disappeared during chunked insertion at offset ' + String(end) + '.');
      let candidates;
      if (typeof readback === 'string') candidates = [{ source:'string', value:readback }];
      else if (readback.value !== null && readback.value !== undefined) candidates = [{ source:'value', value:readback.value }];
      else {
        const rawText=String(readback.textContent || '');
        candidates=[{source:'textContent',value:rawText}];
        if (normalizeDraft(rawText)!==expectedNormalized) {
          const repaired=reconcileTextAtDomBoundaries(rawText,expectedPrefix,readback.domBoundaryOffsets);
          if (repaired.ok) candidates.push({source:'domBoundaryReconciled',value:repaired.text});
        }
        candidates.push({source:'semanticText',value:String(readback.semanticText || '')},{source:'innerText',value:String(readback.innerText || '')});
      }
      const match = candidates.find((candidate) => normalizeDraft(candidate.value) === expectedNormalized);
      const selected = match || candidates[0];
      source = selected?.source || 'unknown';
      actual = selected?.value ?? '';
      if (match) {
        stableReads = source === lastSource && actual === lastActual ? stableReads + 1 : 1;
        if (stableReads >= stableReadsRequired) break;
      } else {
        stableReads = 0;
      }
      lastSource = source;
      lastActual = actual;
      await sleep(verifyPollMs);
    }
    if (actual === null || normalizeDraft(actual) !== expectedNormalized || stableReads < stableReadsRequired) {
      const normalizedActual = normalizeDraft(actual ?? '');
      let mismatchIndex = 0;
      const limit = Math.min(normalizedActual.length, expectedNormalized.length);
      while (mismatchIndex < limit && normalizedActual[mismatchIndex] === expectedNormalized[mismatchIndex]) mismatchIndex += 1;
      const contextStart = Math.max(0, mismatchIndex - 72);
      const contextEnd = Math.min(expectedNormalized.length, mismatchIndex + 120);
      const actualContext = normalizedActual.slice(contextStart, Math.min(normalizedActual.length, mismatchIndex + 120));
      const expectedContext = expectedNormalized.slice(contextStart, contextEnd);
      const rendered = typeof readback === 'object' && readback ? String(readback.innerText || '') : '';
      const renderedNormalized = normalizeDraft(rendered);
      let renderedMismatch = 0;
      const renderedLimit = Math.min(renderedNormalized.length, expectedNormalized.length);
      while (renderedMismatch < renderedLimit && renderedNormalized[renderedMismatch] === expectedNormalized[renderedMismatch]) renderedMismatch += 1;
      const renderedContext = renderedNormalized.slice(Math.max(0, renderedMismatch - 40), Math.min(renderedNormalized.length, renderedMismatch + 80));
      const diagnostic = {
        source,
        chunk: chunks,
        offset: end,
        actualLength: String(actual ?? '').length,
        normalizedActualLength: normalizedActual.length,
        expectedPrefixLength: expectedPrefix.length,
        normalizedExpectedLength: expectedNormalized.length,
        mismatchIndex,
        stableReads,
        stableReadsRequired,
        renderedLength: rendered.length,
        renderedNormalizedLength: renderedNormalized.length,
        renderedMismatchIndex: renderedMismatch,
        domBoundaryCount: Array.isArray(readback?.domBoundaryOffsets) ? readback.domBoundaryOffsets.length : 0,
        flattenedDomMatchesTextContent: readback?.flattenedDomMatchesTextContent === true,
      };
      const error = new Error('ChatGPT composer verification failed. Further chunks were not inserted and the prompt was not submitted.');
      error.code = 'chatgpt_prompt_insert_verification_failed';
      error.insertDiagnostic = diagnostic;
      throw error;
    }
    offset = end;
    if (offset < text.length && pauseMs > 0) await sleep(pauseMs);
  }
  return { characters: text.length, chunks, verified: true };
}
module.exports = { insertTextInChunks, normalizeDraft, readComposerDraftInPage, positionComposerCaretAtEndInPage, reconcileTextAtDomBoundaries };
