'use strict';
const { BrowserWindow, session } = require('electron');
const { ensureThinkingMode } = require('./thinking-mode.cjs');
const { extractChatGPTMessages } = require('./message-extraction.cjs');
const { composerIsReady } = require('./composer-readiness.cjs');
const { insertTextInChunks } = require('./text-insertion.cjs');

const { prepareComposer, clearGeneratedComposerDraft, submitComposerText } = require('./composer-actions.cjs');
const CHATGPT_URL = 'https://chatgpt.com/';
const PARTITION = 'persist:dsh-chatgpt-provider';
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
  constructor({ onState = () => {} } = {}) {
    this.window = null; this.loading = false; this.inFlight = false; this.lastState = 'starting'; this.onState = onState; this.partition = null;
  }
  async initialize() {
    this.partition = session.fromPartition(PARTITION, { cache: true });
    this.window = new BrowserWindow({
      width: 1240, height: 900, minWidth: 900, minHeight: 650, show: false, skipTaskbar: true,
      title: 'DeepSeek Harness — Background ChatGPT Reasoning Provider', backgroundColor: '#171717',
      webPreferences: { session: this.partition, nodeIntegration: false, contextIsolation: true, sandbox: true, webSecurity: true, backgroundThrottling: false }
    });
    this.window.webContents.setWindowOpenHandler(({ url }) => allowedUrl(url) ? { action: 'allow' } : { action: 'deny' });
    this.window.webContents.on('will-navigate', (event, url) => { if (!allowedUrl(url)) event.preventDefault(); });
    this.window.webContents.on('did-start-loading', () => { this.loading = true; this.setState('loading'); });
    this.window.webContents.on('did-stop-loading', () => { this.loading = false; void this.refreshStatus(); });
    this.window.on('closed', () => { this.window = null; this.setState('window_closed'); });
    await this.window.loadURL(CHATGPT_URL);
    await this.refreshStatus();
    return this;
  }
  setState(state) { this.lastState = state; try { this.onState(state); } catch {} }
  ensureWindow() {
    if (!this.window || this.window.isDestroyed() || this.window.webContents.isDestroyed()) throw new Error('The DSH ChatGPT Electron window is not running.');
  }
  async snapshot() {
    this.ensureWindow();
    if (this.loading || this.window.webContents.isLoading()) return { loaded: false, loggedIn: false, composerFound: false, busy: false, messages: [] };
    const state = await this.window.webContents.executeJavaScript('(' + inspectChatGPTPage.toString() + ')(' + composerIsReady.toString() + ')');
    const extracted = await this.window.webContents.executeJavaScript('(' + extractChatGPTMessages.toString() + ')()');
    return { ...state, messages: extracted.messages, messageDiagnostics: extracted.diagnostics };
  }
  async status() { return this.snapshot(); }
  async refreshStatus() {
    try {
      const state = await this.snapshot();
      if (!state.loaded) this.setState('loading');
      else if (!state.loggedIn) this.setState('login_required');
      else if (state.busy) this.setState('generating');
      else this.setState('ready');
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
    throw new Error('Timed out waiting for ' + description + '. Last state: ' + JSON.stringify({
      loaded: last?.loaded, loggedIn: last?.loggedIn, composerFound: last?.composerFound,
      busy: last?.busy, messageCount: last?.messages?.length, url: last?.url
    }));
  }
  async startFreshChat() {
    let current = await this.snapshot();
    if (!current.loggedIn) throw new Error('Sign in to ChatGPT in the separate DeepSeek Harness window before sending model requests.');
    if (!current.composerFound) current = await this.waitFor((state) => state.loggedIn && state.composerFound && !state.busy,
      { timeoutMs: 20000, intervalMs: 250, description: 'the signed-in ChatGPT composer to become available' });
    if (current.busy) throw new Error('The separate ChatGPT session is still generating another response.');
    const prefix = 'You are the reasoning model called by DeepSeek Harness (DSH).';
    if (normalize(current.composerDraft) && !String(current.composerDraft).trim().startsWith(prefix)) {
      throw new Error('The ChatGPT composer contains a manual draft. It was left untouched; clear it in the separate DSH provider window before retrying.');
    }
    const clicked = await this.window.webContents.executeJavaScript('(' + clickNewChat.toString() + ')()');
    if (!clicked) await this.window.loadURL(CHATGPT_URL);
    current = await this.waitFor((state) => state.loggedIn && state.composerFound && !state.busy && state.messages.length === 0,
      { timeoutMs: 30000, intervalMs: 250, description: 'a fresh authenticated ChatGPT conversation' });
    if (normalize(current.composerDraft)) {
      if (!String(current.composerDraft).trim().startsWith(prefix)) {
        throw new Error('A non-DSH draft appeared in the new ChatGPT conversation; it was left untouched.');
      }
      await sleep(100);
      const cleared = await this.window.webContents.executeJavaScript('(' + clearGeneratedComposerDraft.toString() + ')(' + JSON.stringify(prefix) + ')');
      if (!cleared?.ok) throw new Error('Could not clear the prior DSH-generated draft (' + (cleared?.reason || 'unknown') + '). No prompt was sent.');
      current = await this.waitFor((state) => state.loggedIn && state.composerFound && !state.busy && !normalize(state.composerDraft) && state.messages.length === 0,
        { timeoutMs: 10000, intervalMs: 150, description: 'the new ChatGPT composer to become empty' });
    }
    return current;
  }  async insertAndSubmit(prompt) {
    await sleep(100);
    const prepared = await this.window.webContents.executeJavaScript('(' + prepareComposer.toString() + ')()');
    if (!prepared?.ok) throw new Error('Could not prepare ChatGPT composer (' + (prepared?.reason || 'unknown') + '). Existing draft was left untouched.');
    const insertion = await insertTextInChunks(this.window.webContents, String(prompt), { singleInsert: true, pauseMs: 0, verificationTimeoutMs: 15000, verifyPollMs: 250, stableReads: 3 });
    if (!insertion.verified || insertion.characters !== String(prompt).length) throw new Error('ChatGPT prompt insertion did not pass per-chunk verification. No prompt was submitted.');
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
      const initial = await this.startFreshChat();
      if (!initial.loggedIn) throw new Error('ChatGPT sign-in is required in the separate DSH Electron window.');
      await this.waitFor((state) => state.loggedIn && state.composerFound && !state.busy &&
        (state.thinkControls || []).some((item) => item.tag === 'button' &&
          String(item.text || '').toLowerCase().split(/\s+/).includes('think')),
        { timeoutMs: 15000, intervalMs: 250, description: 'ChatGPT Thinking control to appear' });
      const thinking = await this.window.webContents.executeJavaScript('(' + ensureThinkingMode.toString() + ')()');
      if (!thinking || !thinking.ok) throw new Error('Could not enable and verify ChatGPT Thinking mode (' + (thinking?.reason || 'toggle_not_enabled') + '). No prompt was sent.');
      await this.insertAndSubmit(prompt);
      const startedAt = Date.now();
      const deadline = startedAt + timeoutMs;
      let sawUserTurn = false, sawBusy = false, lastText = '', stablePolls = 0, response = '';
      while (Date.now() < deadline) {
        await sleep(1000);
        const state = await this.snapshot();
        if (!state.loggedIn || !state.composerFound) throw new Error('ChatGPT session lost its signed-in composer while generating.');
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
    } catch (error) { this.setState('error'); throw error; }
    finally { this.inFlight = false; }
  }
}
module.exports = { ChatGPTController, CHATGPT_URL, PARTITION };
