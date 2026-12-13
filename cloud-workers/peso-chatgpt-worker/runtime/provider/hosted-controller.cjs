'use strict';
const { BrowserWindow, session } = require('./chrome-window.cjs');
const { ensureThinkingMode } = require('./thinking-mode.cjs');
const { extractChatGPTMessages } = require('./message-extraction.cjs');
const { composerIsReady } = require('./composer-readiness.cjs');
const { insertTextInChunks } = require('./text-insertion.cjs');

const { prepareComposer, clearGeneratedComposerDraft, submitComposerText } = require('./composer-actions.cjs');
const CHATGPT_URL = 'https://chatgpt.com/';
const PARTITION = 'persist:peso-jobkonek-chatgpt';
const ALLOWED_HOSTS = new Set(['chatgpt.com','www.chatgpt.com','auth.openai.com','auth0.openai.com','accounts.google.com','appleid.apple.com','microsoftonline.com','login.microsoftonline.com']);
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const normalize = (value) => String(value || '').replace(/\s+/g, ' ').trim();

function allowedUrl(raw) {
  try {
    const url = new URL(raw);
    return url.protocol === 'https:' && (ALLOWED_HOSTS.has(url.hostname) || url.hostname.endsWith('.auth0.com') || url.hostname.endsWith('.openai.com'));
  } catch { return false; }
}
function inspectChatGPTPage(isComposerReady) {
  const visible = (el) => {
    if (!el) return false;
    const style = getComputedStyle(el);
    const rect = el.getBoundingClientRect();
    return style.display !== 'none' && style.visibility !== 'hidden' && Number(style.opacity || 1) > 0 && rect.width > 2 && rect.height > 2;
  };
  const composerSelector = '[data-testid="prompt-textarea"], [role="textbox"][aria-label="Ask ChatGPT"], textarea, [contenteditable="true"][role="textbox"]';
  const composerCandidates = typeof document.querySelectorAll === 'function' ? Array.from(document.querySelectorAll(composerSelector)) : [];
  const composer = composerCandidates.find((candidate) => {
    if (!candidate || candidate.isConnected === false) return false;
    const rect = candidate.getBoundingClientRect();
    const style = getComputedStyle(candidate);
    return style.display !== 'none' && style.visibility !== 'hidden' && rect.width > 2 && rect.height > 2;
  }) || composerCandidates.find((candidate) => candidate && candidate.isConnected !== false) || null;
  const nodes = Array.from(document.querySelectorAll('[data-message-author-role]'));
  const mainRoot = document.querySelector('main') || document.body;
  const markerTerms = ['MESSAGE_SELECTOR_CHECK_OK', 'THINK_GUARD_OK', 'PROVIDER_API_OK', 'DSH_HARNESS_OK', 'You are the reasoning model called by DeepSeek Harness'];
  const markerNodes = Array.from(mainRoot.querySelectorAll('*')).filter((el) => {
    const text = String(el.innerText || el.textContent || '');
    return markerTerms.some((term) => text.includes(term)) && text.length < 6000;
  }).slice(-20).map((el) => ({
    tag: el.tagName.toLowerCase(),
    role: el.getAttribute('role') || '',
    ariaLabel: el.getAttribute('aria-label') || '',
    testId: el.getAttribute('data-testid') || '',
    className: String(el.className || '').slice(0, 100),
    textLength: String(el.innerText || el.textContent || '').length,
    childCount: el.children.length,
    dataAttributes: Array.from(el.attributes).filter((attr) => attr.name.startsWith('data-')).map((attr) => attr.name)
  }));
  const roleElements = Array.from(mainRoot.querySelectorAll('[role], [aria-label], [data-testid]')).slice(-40).map((el) => ({
    tag: el.tagName.toLowerCase(),
    role: el.getAttribute('role') || '',
    ariaLabel: el.getAttribute('aria-label') || '',
    testId: el.getAttribute('data-testid') || '',
    className: String(el.className || '').slice(0, 80),
    textLength: String(el.innerText || el.textContent || '').length,
    childCount: el.children.length
  }));
  const messageDiagnostics = {
    roleNodeCount: nodes.length,
    roleValues: nodes.map((node) => node.getAttribute('data-message-author-role') || '').slice(-8),
    articleCount: document.querySelectorAll('main article').length,
    mainExists: !!document.querySelector('main'),
    messageTestIdCount: document.querySelectorAll('[data-testid*="conversation"], [data-testid*="message"], [data-testid*="turn"]').length,
    markerNodes,
    roleElements
  };
  const messages = nodes.map((node) => {
    const role = node.getAttribute('data-message-author-role') || '';
    const body = node.querySelector('.markdown') || node.querySelector('[class*="markdown"]') || node;
    return { role, text: String(body.innerText || body.textContent || '').trim(), id: node.getAttribute('data-message-id') || node.id || null };
  }).filter((item) => item.role === 'user' || item.role === 'assistant');
  const stop = Array.from(document.querySelectorAll('button')).some((button) => {
    if (!visible(button)) return false;
    const label = [button.getAttribute('aria-label'),button.getAttribute('title'),button.getAttribute('data-testid'),button.innerText].filter(Boolean).join(' ').toLowerCase();
    return /stop generating|stop response|stop streaming|stop-button/.test(label);
  });
  const loginForm = !!document.querySelector('input[type="email"], input[name="email"]') && /auth|login|log-in|sign-in/i.test(location.href);
  const visiblePageText = String(document.body ? document.body.innerText || '' : '');
  const authLabels = Array.from(document.querySelectorAll('button, a, [role="button"]'))
    .filter(visible)
    .map((el) => [el.getAttribute('aria-label'), el.getAttribute('title'), el.innerText, el.textContent]
      .filter(Boolean).join(' ').split(String.fromCharCode(10)).join(' ').trim().toLowerCase())
    .filter(Boolean)
    .slice(0, 24);
  const loginWords = new Set(['log in', 'login', 'sign up', 'sign in']);
  const loginTextPresent = visiblePageText.split(String.fromCharCode(10))
    .map((line) => line.trim().toLowerCase())
    .some((line) => loginWords.has(line));
  const loginControl = authLabels.some((label) => loginWords.has(label));
  const draft = composer ? (('value' in composer) ? String(composer.value || '') : String(composer.textContent || composer.innerText || '')) : '';
  const thinkControls = Array.from(document.querySelectorAll('button, [role="button"], [data-testid], [aria-label]')).filter(visible).map((el) => ({
    tag: el.tagName.toLowerCase(),
    text: String(el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim().slice(0,80),
    ariaLabel: el.getAttribute('aria-label') || '',
    title: el.getAttribute('title') || '',
    pressed: el.getAttribute('aria-pressed'),
    expanded: el.getAttribute('aria-expanded'),
    testId: el.getAttribute('data-testid') || ''
  })).filter((item) => /think|reason|instant/i.test([item.text,item.ariaLabel,item.title,item.testId].join(' '))).slice(0,20);
  const alerts = Array.from(document.querySelectorAll('[role="alert"]')).filter(visible).map((el) => String(el.innerText || '').trim()).filter(Boolean).slice(-3);
  const loginRequired = loginForm || loginControl || loginTextPresent;
  const loginDiagnostics = { loginForm: loginForm, loginTextPresent: loginTextPresent, loginControl: loginControl, authLabels: authLabels, bodyTextLength: visiblePageText.length };
  return { loaded: document.readyState === 'complete' || document.readyState === 'interactive', url: location.href, title: document.title, loggedIn: !loginRequired && (!!composer || authLabels.some((label) => /new chat/.test(label))), loginRequired: loginRequired, loginDiagnostics: loginDiagnostics, thinkControls: thinkControls, composerFound: typeof isComposerReady === 'function' && isComposerReady(composer), composerDraft: draft, busy: stop, messages, messageDiagnostics, alerts };
}
function clickNewChat() {
  const visible = (el) => {
    if (!el) return false;
    const r = el.getBoundingClientRect();
    const s = getComputedStyle(el);
    return r.width > 2 && r.height > 2 && s.display !== 'none' && s.visibility !== 'hidden';
  };
  const buttons = Array.from(document.querySelectorAll('button')).filter(visible);
  const button = buttons.find((item) => {
    const label = [item.getAttribute('aria-label'),item.getAttribute('title'),item.getAttribute('data-testid'),item.innerText].filter(Boolean).join(' ').toLowerCase();
    return /new chat|new conversation|create new chat/.test(label);
  });
  if (!button) return false;
  button.click();
  return true;
}
class ChatGPTController {
  constructor({ onState = () => {}, windowFactory = (options) => new BrowserWindow(options) } = {}) {
    this.window = null; this.loading = false; this.inFlight = false; this.lastState = 'starting'; this.onState = onState; this.partition = null;
    this.windowFactory = windowFactory;
    this.lastSnapshotDiagnostic = null;
    this.lastStatusSnapshot = null;
    this.thinkingEnableFlight = null;
    this.lastThinkingEnableAttemptAt = 0;
  }
  async initialize() {
    this.partition = session.fromPartition(PARTITION, { cache: true });
    this.window = this.windowFactory({
      width: 1240, height: 900, minWidth: 900, minHeight: 650, show: false, skipTaskbar: true,
      title: 'PESO JobKonek — Background ChatGPT Document Worker', backgroundColor: '#171717',
      webPreferences: { session: this.partition, nodeIntegration: false, contextIsolation: true, sandbox: true, webSecurity: true, backgroundThrottling: false }
    });
    this.window.webContents.setWindowOpenHandler(({ url }) => allowedUrl(url) ? { action: 'allow' } : { action: 'deny' });
    this.window.webContents.on('will-navigate', (event, url) => { if (!allowedUrl(url)) event.preventDefault(); });
    this.window.webContents.on('did-start-loading', () => { this.loading = true; this.setState('loading'); });
    this.window.webContents.on('did-stop-loading', () => { this.loading = false; void this.refreshStatus(); });
    this.window.on('closed', () => { this.window = null; this.setState('window_closed'); });
    await this.window.loadURL(CHATGPT_URL);
    // The initial document can reach DOMContentLoaded before React has rendered
    // the composer and Thinking control. Do not cache an incomplete first sample.
    // An explicit login-required state is stable enough to report immediately.
    const initial = await this.waitFor((state) => {
      if (!state.loaded) return false;
      if (state.loginRequired === true) return true;
      return state.loggedIn === true && state.composerFound === true &&
        Array.isArray(state.thinkControls) && state.thinkControls.some((item) =>
          item && item.tag === 'button' &&
          String(item.text || '').toLowerCase().split(/\s+/).includes('think'));
    }, { timeoutMs: 30000, intervalMs: 250, description: 'ChatGPT composer and Thinking control to finish rendering' }).catch(() => null);
    if (initial?.loggedIn === true && initial?.composerFound === true) {
      try {
        const thinking = await this.window.webContents.executeJavaScript(
          '(' + ensureThinkingMode.toString() + ')()'
        );
        if (!thinking?.ok || thinking.enabled !== true) {
          this.lastThinkingEnableAttemptAt = Date.now();
          this.setState('thinking_not_enabled');
        }
      } catch {
        this.lastThinkingEnableAttemptAt = Date.now();
        this.setState('thinking_not_enabled');
      }
    }
    await this.refreshStatus();
    return this;
  }
  setState(state) { this.lastState = state; try { this.onState(state); } catch {} }
  ensureWindow() {
    if (!this.window || this.window.isDestroyed() || this.window.webContents.isDestroyed()) throw new Error('The DSH ChatGPT Electron window is not running.');
  }
  async snapshot() {
    this.lastCompletionStage = 'snapshot_ensure_window';
    this.lastCompletionStage = 'snapshot_ensure_window';
    this.ensureWindow();
    this.lastCompletionStage = 'snapshot_check_loading';
    const windowLoadingBeforeProbe = this.window.webContents.isLoading() === true;
    let documentState = null;
    if (this.loading || windowLoadingBeforeProbe) {
      // Chromium can leave either wrapper loading flag set after an SPA/frame
      // transition. Trust the real document only while it is complete and allowed.
      try {
        this.lastCompletionStage = 'snapshot_read_document_state';
        documentState = await this.window.webContents.executeJavaScript(
          '({ readyState: document.readyState, url: location.href })'
        );
      } catch {}
      if (documentState?.readyState !== 'complete' || !allowedUrl(documentState.url)) {
        const diagnostic = {
          controllerLoading: this.loading === true,
          windowLoading: windowLoadingBeforeProbe,
          documentReadyState: String(documentState?.readyState || 'unknown'),
          allowedDocument: allowedUrl(documentState?.url),
          authenticated: false,
          composerFound: false,
          busy: false,
        };
        this.lastSafeSnapshotState = {
          loaded: false,
          loggedIn: false,
          composerFound: false,
          busy: false,
          controllerLoading: diagnostic.controllerLoading,
          windowLoading: diagnostic.windowLoading,
          documentReadyState: ['complete', 'interactive', 'loading'].includes(diagnostic.documentReadyState)
            ? diagnostic.documentReadyState : 'unknown',
          allowedDocument: diagnostic.allowedDocument,
        };
        const signature = JSON.stringify(diagnostic);
        if (signature !== this.lastUnreadySnapshotDiagnostic) {
          this.lastUnreadySnapshotDiagnostic = signature;
          process.stdout.write(JSON.stringify({ event: 'chatgpt_provider_snapshot_unready', ...diagnostic }) + '\n');
        }
        this.lastCompletionStage = 'snapshot_document_not_ready';
        const unreadyState = { loaded: false, loggedIn: false, composerFound: false, busy: false, messages: [] };
        this.lastStatusSnapshot = unreadyState;
        return unreadyState;
      }
      // Clear both the controller flag and the underlying Chrome adapter flag.
      this.loading = false;
      this.window.loading = false;
    }
    this.lastCompletionStage = 'snapshot_inspect_page';
    const state = await this.window.webContents.executeJavaScript('(' + inspectChatGPTPage.toString() + ')(' + composerIsReady.toString() + ')');
    this.lastCompletionStage = 'snapshot_extract_messages';
    const extracted = await this.window.webContents.executeJavaScript('(' + extractChatGPTMessages.toString() + ')()');
    this.lastCompletionStage = 'snapshot_complete';
    const isRecord = (value) => value !== null && typeof value === 'object' && !Array.isArray(value);
    const snapshotShape = {
      stateType: state === null ? 'null' : Array.isArray(state) ? 'array' : typeof state,
      stateHasThinkControls: isRecord(state) && Array.isArray(state.thinkControls),
      extractedType: extracted === null ? 'null' : Array.isArray(extracted) ? 'array' : typeof extracted,
      extractedHasMessages: isRecord(extracted) && Array.isArray(extracted.messages),
    };
    if (!isRecord(state) || !isRecord(extracted) || !Array.isArray(extracted.messages)) {
      process.stdout.write(JSON.stringify({ event: 'chatgpt_provider_snapshot_invalid', ...snapshotShape }) + '\n');
      const error = new Error('ChatGPT page inspection returned an invalid snapshot shape.');
      error.code = 'chatgpt_snapshot_invalid';
      throw error;
    }
    const controls = Array.isArray(state.thinkControls) ? state.thinkControls : [];
    const diagnostic = {
      controllerLoading: this.loading === true,
      windowLoading: this.window.webContents.isLoading() === true,
      documentReadyState: documentState?.readyState || (state.loaded ? 'complete_or_interactive' : 'unknown'),
      allowedDocument: documentState ? allowedUrl(documentState.url) : allowedUrl(state.url),
      authenticated: state.loggedIn === true,
      composerFound: state.composerFound === true,
      busy: state.busy === true,
      thinkControlCount: controls.length,
      thinkEnabled: controls.some((item) => item && item.tag === 'button' &&
        String(item.pressed).toLowerCase() === 'true' &&
        String(item.text || '').toLowerCase().split(/\s+/).includes('think')),
    };
    this.lastSafeSnapshotState = {
      loaded: state.loaded === true,
      loggedIn: state.loggedIn === true,
      composerFound: state.composerFound === true,
      busy: state.busy === true,
      controllerLoading: diagnostic.controllerLoading,
      windowLoading: diagnostic.windowLoading,
      documentReadyState: ['complete', 'interactive', 'loading'].includes(String(diagnostic.documentReadyState))
        ? String(diagnostic.documentReadyState) : 'unknown',
      allowedDocument: diagnostic.allowedDocument === true,
    };
    const signature = JSON.stringify(diagnostic);
    if (signature !== this.lastSnapshotDiagnostic) {
      this.lastSnapshotDiagnostic = signature;
      process.stdout.write(JSON.stringify({ event: 'chatgpt_provider_snapshot', ...diagnostic }) + '\n');
    }
    const snapshot = { ...state, messages: extracted.messages, messageDiagnostics: extracted.diagnostics };
    this.lastStatusSnapshot = snapshot;
    return snapshot;
  }
async status() {
    if (this.inFlight) {
      const cached = this.lastStatusSnapshot || this.lastSafeSnapshotState || { loaded: false, loggedIn: false, composerFound: false };
      return { ...cached, busy: true };
    }
    const state = await this.snapshot();
    const thinkControl = (state.thinkControls || []).find((item) => item && item.tag === 'button' &&
      String(item.text || '').toLowerCase().split(/\s+/).includes('think'));
    // Enable Thinking only when the authenticated, usable composer and an explicit off state are present.
    // An unknown/missing control state is not safe to click.
    if (state.loggedIn !== true || state.composerFound !== true || !thinkControl ||
        String(thinkControl.pressed).toLowerCase() !== 'false') return state;

    if (this.thinkingEnableFlight) return this.thinkingEnableFlight;
    if (Date.now() - this.lastThinkingEnableAttemptAt < 15000) return state;
    this.lastThinkingEnableAttemptAt = Date.now();
    const flight = (async () => {
      try {
        const thinking = await this.window.webContents.executeJavaScript(
          '(' + ensureThinkingMode.toString() + ')()'
        );
        const refreshed = await this.snapshot();
        if (!thinking?.ok || thinking.enabled !== true) {
          this.setState('thinking_not_enabled');
          return refreshed;
        }
        return refreshed;
      } catch {
        this.setState('thinking_not_enabled');
        try { return await this.snapshot(); } catch { return state; }
      }
    })();
    this.thinkingEnableFlight = flight;
    try {
      return await flight;
    } finally {
      if (this.thinkingEnableFlight === flight) this.thinkingEnableFlight = null;
    }
  }
  async refreshStatus() {
    if (this.inFlight) {
      const cached = this.lastStatusSnapshot || this.lastSafeSnapshotState || { loaded: false, loggedIn: false, composerFound: false };
      this.setState('generating');
      return { ...cached, busy: true };
    }
    try {
      const state = await this.snapshot();
      if (!state.loaded) this.setState('loading');
      else if (!state.loggedIn) this.setState('login_required');
      else if (state.busy) this.setState('generating');
      else if (!(state.thinkControls || []).some((item) => item && item.tag === 'button' &&
        String(item.pressed).toLowerCase() === 'true' &&
        String(item.text || '').toLowerCase().split(/\s+/).includes('think'))) {
        this.setState('thinking_not_enabled');
      } else this.setState('ready');
      return state;
    } catch (error) { this.setState('error'); return { loaded: false, loggedIn: false, error: error.message }; }
  }
  async waitFor(predicate, options = {}) {
    const timeoutMs = options.timeoutMs || 20000;
    const intervalMs = options.intervalMs || 500;
    const description = options.description || 'ChatGPT page state';
    const deadline = Date.now() + timeoutMs;
    let last;
    while (Date.now() < deadline) {
      last = await this.snapshot();
      if (predicate(last)) return last;
      await sleep(intervalMs);
    }
    const error = new Error('Timed out waiting for ' + description + '.');
    error.providerObservation = this.lastSafeSnapshotState || {
      loaded: last?.loaded === true,
      loggedIn: last?.loggedIn === true,
      composerFound: last?.composerFound === true,
      busy: last?.busy === true,
      controllerLoading: false,
      windowLoading: false,
      documentReadyState: 'unknown',
      allowedDocument: false,
    };
    throw error;
  }
  async startFreshChat() {
    this.lastCompletionStage = 'fresh_chat_initial_snapshot';
    let current = await this.snapshot();
    if (!current.loggedIn) {
      this.lastCompletionStage = 'fresh_chat_wait_auth_ready';
      try {
        current = await this.waitFor((state) => state.loggedIn && state.composerFound && !state.busy,
          { timeoutMs: 20000, intervalMs: 250, description: 'the authenticated ChatGPT composer to become available' });
      } catch (error) {
        this.lastCompletionStage = 'fresh_chat_wait_auth_timeout';
        const failure = new Error('The signed-in ChatGPT composer did not become verifiably ready.');
        failure.providerStage = 'fresh_chat_wait_auth_timeout';
        failure.providerObservation = error?.providerObservation || this.lastSafeSnapshotState || null;
        throw failure;
      }
    }
    this.lastCompletionStage = 'fresh_chat_validate_signed_in';
    if (!current.loggedIn) throw new Error('Complete ChatGPT sign-in in the protected PESO JobKonek remote desktop before processing documents.');
    if (!current.composerFound) this.lastCompletionStage = 'fresh_chat_wait_composer';
    if (!current.composerFound) current = await this.waitFor((state) => state.loggedIn && state.composerFound && !state.busy,
      { timeoutMs: 20000, intervalMs: 250, description: 'the signed-in ChatGPT composer to become available' });
    if (current.busy) throw new Error('The separate ChatGPT session is still generating another response.');
    const prefix = 'You are the document interpretation model for PESO JobKonek.';
    const hasManualDraft = normalize(current.composerDraft) && !String(current.composerDraft).trim().startsWith(prefix);
    if (hasManualDraft) {
      if (typeof this.window.openFreshPage !== 'function') {
        throw new Error('The ChatGPT composer contains an unrelated draft. It was left untouched; an isolated tab is unavailable.');
      }
      this.lastCompletionStage = 'fresh_chat_new_chat_action';
      await this.window.openFreshPage();
      await this.window.loadURL(CHATGPT_URL);
      this.lastCompletionStage = 'fresh_chat_wait_empty_conversation';
      current = await this.waitFor((state) => state.loggedIn && state.composerFound && !state.busy && state.messages.length === 0,
        { timeoutMs: 30000, intervalMs: 250, description: 'a separate authenticated ChatGPT tab' });
      if (normalize(current.composerDraft)) {
        throw Object.assign(new Error('The new ChatGPT tab contains a synchronized draft. It was left untouched; no prompt was submitted.'), { code: 'chatgpt_shared_draft_conflict' });
      }
    } else {
      this.lastCompletionStage = 'fresh_chat_new_chat_action';
      const clicked = await this.window.webContents.executeJavaScript('(' + clickNewChat.toString() + ')()');
      if (!clicked) await this.window.loadURL(CHATGPT_URL);
      this.lastCompletionStage = 'fresh_chat_wait_empty_conversation';
      current = await this.waitFor((state) => state.loggedIn && state.composerFound && !state.busy && state.messages.length === 0,
        { timeoutMs: 30000, intervalMs: 250, description: 'a fresh authenticated ChatGPT conversation' });
    }
    if (normalize(current.composerDraft)) {
      if (!String(current.composerDraft).trim().startsWith(prefix)) {
        throw new Error('A non-DSH draft appeared in the new ChatGPT conversation; it was left untouched.');
      }
      await sleep(100);
      this.lastCompletionStage = 'fresh_chat_clear_prior_draft';
      const cleared = await this.window.webContents.executeJavaScript('(' + clearGeneratedComposerDraft.toString() + ')(' + JSON.stringify(prefix) + ')');
      if (!cleared?.ok) throw new Error('Could not clear the prior DSH-generated draft (' + (cleared?.reason || 'unknown') + '). No prompt was sent.');
      this.lastCompletionStage = 'fresh_chat_wait_empty_composer';
      current = await this.waitFor((state) => state.loggedIn && state.composerFound && !state.busy && !normalize(state.composerDraft) && state.messages.length === 0,
        { timeoutMs: 10000, intervalMs: 150, description: 'the new ChatGPT composer to become empty' });
    }
    return current;
  }  async insertAndSubmit(prompt) {
    await sleep(100);
    this.lastCompletionStage = 'prepare_composer';
    const prepared = await this.window.webContents.executeJavaScript('(' + prepareComposer.toString() + ')()');
    if (!prepared?.ok) throw new Error('Could not prepare ChatGPT composer (' + (prepared?.reason || 'unknown') + '). Existing draft was left untouched.');
    this.lastCompletionStage = 'insert_prompt_text';
    const insertion = await insertTextInChunks(this.window.webContents, String(prompt), { singleInsert: true, pauseMs: 0, verificationTimeoutMs: 15000, verifyPollMs: 250, stableReads: 3 });
    if (!insertion.verified || insertion.characters !== String(prompt).length) throw new Error('ChatGPT prompt insertion did not pass per-chunk verification. No prompt was submitted.');
    this.lastCompletionStage = 'send_prompt';
    const submitted = await this.window.webContents.executeJavaScript('(' + submitComposerText.toString() + ')(' + JSON.stringify(String(prompt)) + ')');
    if (!submitted?.ok) {
      const details = submitted.reason === 'draft_mismatch'
        ? ' [actual=' + submitted.draftLength + ', expected=' + submitted.expectedLength + ', normalizedActual=' + submitted.normalizedDraftLength + ', normalizedExpected=' + submitted.normalizedExpectedLength + ', mismatchAt=' + submitted.mismatchIndex + ', mismatchKind=' + submitted.mismatchKind + ', actualCodePoint=' + JSON.stringify(submitted.actualAtMismatch) + ', expectedCodePoint=' + JSON.stringify(submitted.expectedAtMismatch) + ']'
        : '';
      throw new Error('Could not submit ChatGPT prompt (' + (submitted?.reason || 'unknown') + ')' + details + '. The prompt remains as an unsent draft in the separate provider window.');
    }
  }
  async complete(prompt, options = {}) {
    if (this.inFlight) throw new Error('The isolated ChatGPT provider is already handling a request.');
    this.inFlight = true;
    const timeoutMs = options.timeoutMs || 480000;
    const onDelta = options.onDelta || (() => {});
    try {
      this.lastCompletionStage = 'fresh_chat';
      const initial = await this.startFreshChat();
      if (!initial.loggedIn) throw new Error('ChatGPT sign-in is required in the protected PESO JobKonek worker desktop.');
      this.lastCompletionStage = 'wait_thinking_control';
      await this.waitFor((state) => state.loggedIn && state.composerFound && !state.busy &&
        (state.thinkControls || []).some((item) => item.tag === 'button' &&
          String(item.text || '').toLowerCase().split(/\s+/).includes('think')),
        { timeoutMs: 15000, intervalMs: 250, description: 'ChatGPT Thinking control to appear' });
      this.lastCompletionStage = 'verify_thinking_mode';
      const thinking = await this.window.webContents.executeJavaScript('(' + ensureThinkingMode.toString() + ')()');
      if (!thinking || !thinking.ok) throw new Error('Could not enable and verify ChatGPT Thinking mode (' + (thinking?.reason || 'toggle_not_enabled') + '). No prompt was sent.');
      this.lastCompletionStage = 'submit_prompt';
      await this.insertAndSubmit(prompt);
      const startedAt = Date.now();
      this.lastCompletionStage = 'poll_chatgpt_response';
      const deadline = startedAt + timeoutMs;
      let sawUserTurn = false, sawBusy = false, lastText = '', stablePolls = 0, response = '';
      while (Date.now() < deadline) {
        await sleep(1000);
        const state = await this.snapshot();
        if (!state.loggedIn || !state.composerFound) {
          const error = new Error('ChatGPT session lost its signed-in composer while generating.');
          error.code = 'chatgpt_login_required';
          throw error;
        }
        if (state.busy) sawBusy = true;
        const latestUser = state.messages.filter((item) => item.role === 'user').at(-1);
        if (latestUser && normalize(latestUser.text).startsWith(normalize(prompt).slice(0, 160))) sawUserTurn = true;
        const latestAssistant = state.messages.filter((item) => item.role === 'assistant').at(-1);
        const text = latestAssistant?.text || '';
        if (sawUserTurn && text && text !== response) { response = text; onDelta(response); }
        if (sawUserTurn && response) {
          if (!state.busy && response === lastText) stablePolls += 1;
          else stablePolls = 0;
          lastText = response;
          if (!state.busy && stablePolls >= (sawBusy ? 2 : 4)) {
            this.setState('ready');
            const completed = { text: response, elapsedMs: Date.now() - startedAt, messageCount: state.messages.length };
            return completed;
          }
        }
        const alertText = (state.alerts || []).join(' ');
        if (/network error|something went wrong|unable to load/i.test(alertText) && !state.busy) {
          throw new Error('ChatGPT reported a page error: ' + alertText.slice(0, 400));
        }
      }
      throw new Error('ChatGPT did not produce a stable response within ' + timeoutMs + ' ms.');
    } catch (error) {
      if (error?.insertDiagnostic && typeof error.insertDiagnostic === 'object') {
        process.stdout.write(JSON.stringify({ event: 'chatgpt_prompt_insert_verification_failed', ...error.insertDiagnostic }) + '\n');
      }
      const allowedStages = new Set([
        'snapshot_document_not_ready', 'fresh_chat_wait_auth_timeout', 'snapshot_ensure_window', 'snapshot_check_loading', 'snapshot_read_document_state', 'snapshot_inspect_page', 'snapshot_extract_messages', 'snapshot_complete', 'fresh_chat_validate_signed_in',
        'fresh_chat_wait_auth_ready', 'fresh_chat', 'fresh_chat_initial_snapshot', 'fresh_chat_wait_composer',
        'fresh_chat_new_chat_action', 'fresh_chat_wait_empty_conversation',
        'fresh_chat_clear_prior_draft', 'fresh_chat_wait_empty_composer',
        'wait_thinking_control', 'verify_thinking_mode', 'prepare_composer',
        'insert_prompt_text', 'send_prompt', 'submit_prompt', 'poll_chatgpt_response',
      ]);
      if (error && typeof error === 'object' && allowedStages.has(this.lastCompletionStage)) {
        error.providerStage = this.lastCompletionStage;
      }
      this.setState('error');
      throw error;
    }
    finally { this.inFlight = false; }
  }
}
module.exports = { ChatGPTController, CHATGPT_URL, PARTITION };
