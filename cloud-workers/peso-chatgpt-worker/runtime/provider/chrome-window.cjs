'use strict';
const { spawn } = require('node:child_process');
const { EventEmitter } = require('node:events');
const fs = require('node:fs/promises');
const puppeteerDefault = require('puppeteer-core');
const CDP_PORT = 9222;
const PROFILE_DIR = String(process.env.PESO_CHATGPT_USER_DATA_DIR || '/vercel/sandbox/peso-chatgpt-profile/chrome-user-data');
const CHROME = String(process.env.PESO_CHROME_EXECUTABLE || 'google-chrome-stable');
const ALLOWED_HOSTS = new Set(['chatgpt.com','www.chatgpt.com','auth.openai.com','auth0.openai.com','accounts.google.com','google.com','appleid.apple.com','microsoftonline.com','login.microsoftonline.com']);
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
function allowedUrl(raw) {
  try {
    const url = new URL(raw);
    if (url.protocol !== 'https:' || url.username || url.password || url.port) return false;
    // Only this project's connector and its Firebase Auth endpoints participate
    // in operator sign-in. Never grant arbitrary Vercel or Firebase tenants.
    // Google regional account session callback used after successful verification.
    if (url.hostname === 'accounts.google.com.ph') return url.pathname === '/accounts/SetSID';
    if (url.hostname === 'peso-jobkonek.vercel.app') {
      return /^\/api\/mcp\/oauth\/(?:authorize|approve)\/?$/.test(url.pathname);
    }
    if (url.hostname === 'capstone-4th-year-peso-ai.firebaseapp.com') {
      return /^\/__\/auth\/(?:handler|iframe)\/?$/.test(url.pathname);
    }
    return (ALLOWED_HOSTS.has(url.hostname) || url.hostname.endsWith('.google.com') || url.hostname.endsWith('.auth0.com') || url.hostname.endsWith('.openai.com')); }
  catch { return false; }
}
class ChromeWebContents {
  constructor(window) { this.window = window; }
  setWindowOpenHandler(handler) { this.window.openHandler = handler; }
  isDestroyed() { return this.window.destroyed || !this.window.page || this.window.page.isClosed(); }
  isLoading() { return this.window.loading; }
  on(event, listener) { this.window.webContentsEvents.on(event, listener); }
  async executeJavaScript(source) {
    this.window.ensurePage();
    return this.window.page.evaluate((text) => (0, eval)(text), String(source));
  }
  async insertText(text) {
    this.window.ensurePage();
    const page = this.window.page;
    const keyboard = page.keyboard;
    const value = String(text);
    // Use Chromium's literal-text insertion for Puppeteer. Keyboard.type() emits
    // key events for embedded newlines, which can activate ChatGPT's Enter-to-send
    // behavior while a multiline prompt is still being inserted.
    if (page && typeof page.createCDPSession === 'function') {
      const client = await page.createCDPSession();
      try {
        await client.send('Input.insertText', { text: value });
      } finally {
        try { await client.detach?.(); } catch {}
      }
      return;
    }
    // Playwright-style adapters can expose a literal insertText method.
    if (keyboard && typeof keyboard.insertText === 'function') {
      return keyboard.insertText(value);
    }
    if (keyboard && typeof keyboard.type === 'function') {
      return keyboard.type(value);
    }
    throw new TypeError('The connected browser does not expose a supported literal text-entry method.');
  }
}
class ChromeBrowserWindow extends EventEmitter {
  constructor(options = {}) {
    super();
    this.options = options; this.browser = null; this.page = null; this.loading = false; this.destroyed = false;
    this.openHandler = null; this.webContentsEvents = new EventEmitter(); this.webContents = new ChromeWebContents(this);
    this.puppeteer = options.puppeteerImpl || puppeteerDefault; this.spawn = options.spawnImpl || spawn;
    this.profileDir = options.profileDir || PROFILE_DIR; this.chrome = options.chromeExecutable || CHROME;
    this.cdpPort = options.cdpPort || CDP_PORT; this.launchError = null; this.guardedPages = new WeakSet();
  }
  async connect() {
    return this.puppeteer.connect({ browserURL: 'http://127.0.0.1:' + this.cdpPort, defaultViewport: null, protocolTimeout: 30000 });
  }
  async connectOrLaunch() {
    try { return await this.connect(); } catch {}
    await fs.mkdir(this.profileDir, { recursive: true, mode: 0o700 });
    const args = [
      '--remote-debugging-address=127.0.0.1','--remote-debugging-port=' + this.cdpPort,'--remote-allow-origins=*',
      '--user-data-dir=' + this.profileDir,'--no-first-run','--no-default-browser-check','--disable-dev-shm-usage',
      '--disable-background-timer-throttling','--disable-renderer-backgrounding','--disable-backgrounding-occluded-windows',
      '--disable-features=TranslateUI','--password-store=basic','--no-sandbox','--window-size=1240,900','about:blank',
    ];
    const child = this.spawn(this.chrome, args, { detached: true, stdio: 'ignore', env: { ...process.env, DISPLAY: process.env.DISPLAY || ':99' } });
    child.on?.('error', (error) => { this.launchError = error; }); child.unref?.();
    const deadline = Date.now() + 60000; let lastError;
    while (Date.now() < deadline) {
      try { return await this.connect(); }
      catch (error) { lastError = error; if (this.launchError) break; await sleep(500); }
    }
    const error = new Error('Standalone Chrome did not expose its loopback DevTools endpoint.');
    error.code = 'chrome_cdp_unavailable'; if (lastError) error.cause = lastError; throw error;
  }
  async guardPage(page) {
    if (!page || this.guardedPages.has(page)) return;
    this.guardedPages.add(page); await page.setRequestInterception(true);
    page.on('request', (request) => {
      const navigation = request.isNavigationRequest();
      const permitted = !navigation || allowedUrl(request.url());
      let mainFrameNavigation = false;
      if (navigation && page === this.page && typeof request.frame === 'function') {
        try { mainFrameNavigation = request.frame() === page.mainFrame(); } catch {}
      }
      if (mainFrameNavigation && permitted) {
        this.loading = true;
        this.webContentsEvents.emit('did-start-loading');
      }
      const action = permitted ? request.continue() : request.abort('blockedbyclient');
      void Promise.resolve(action).catch(() => {});
    });
  }
  async attachPopup(target) {
    if (target.type() !== 'page') return;
    try { const page = await target.page(); if (page) await this.guardPage(page); if (page && !allowedUrl(page.url()) && page.url() !== 'about:blank') await page.close(); } catch {}
  }
  async pageHasEmptyComposer(page) {
    try {
      return await page.evaluate(() => {
        const selector = '[data-testid=\"prompt-textarea\"], [role=\"textbox\"][aria-label=\"Ask ChatGPT\"], textarea, [contenteditable=\"true\"][role=\"textbox\"]';
        const visible = (element) => {
          if (!element || element.isConnected === false) return false;
          const rect = element.getBoundingClientRect();
          const style = getComputedStyle(element);
          return rect.width > 2 && rect.height > 2 && style.display !== 'none' && style.visibility !== 'hidden';
        };
        const composer = Array.from(document.querySelectorAll(selector)).find(visible);
        if (!composer || composer.disabled || composer.getAttribute('aria-disabled') === 'true') return false;
        const draft = ('value' in composer) ? String(composer.value || '') : String(composer.textContent || composer.innerText || '');
        return !draft.trim();
      });
    } catch { return false; }
  }
  async ensureConnected() {
    if (this.destroyed) throw new Error('The standalone Chrome window has been destroyed.');
    if (this.browser?.connected === true && this.page && !this.page.isClosed()) return;
    this.browser = await this.connectOrLaunch();
    this.browser.on('disconnected', () => this.webContentsEvents.emit('destroyed'));
    this.browser.on('targetcreated', (target) => { void this.attachPopup(target); });
    const pages = await this.browser.pages();
    const chatGPTPages = pages.filter((page) => { try { return new URL(page.url()).hostname === 'chatgpt.com'; } catch { return false; } });
    const allowedPages = pages.filter((page) => { try { return allowedUrl(page.url()); } catch { return false; } });
    let emptyComposerPage = null;
    for (const candidate of chatGPTPages.slice().reverse()) {
      if (await this.pageHasEmptyComposer(candidate)) { emptyComposerPage = candidate; break; }
    }
    if (emptyComposerPage) {
      this.page = emptyComposerPage;
    } else {
      // Never navigate an existing tab when its composer is non-empty or cannot be verified.
      // A separate page shares the authenticated Chrome profile while preserving every existing tab.
      const blankPage = pages.find((page) => { try { return page.url() === 'about:blank'; } catch { return false; } });
      this.page = blankPage || await this.browser.newPage();
    }
    await this.guardPage(this.page);
    this.watchPage(this.page);
    return this;
  }
  ensurePage() {
    if (this.destroyed || this.browser?.connected !== true || !this.page || this.page.isClosed()) throw new Error('The standalone PESO JobKonek Chrome page is not running.');
  }
  watchPage(page) {
    page.on('domcontentloaded', () => { if (this.page === page) { this.loading = false; this.webContentsEvents.emit('did-stop-loading'); } });
    page.on('load', () => { if (this.page === page) { this.loading = false; this.webContentsEvents.emit('did-stop-loading'); } });
    page.on('close', () => { if (this.page === page) this.emit('closed'); });
  }
  async openFreshPage() {
    await this.ensureConnected();
    const page = await this.browser.newPage();
    this.page = page;
    await this.guardPage(page);
    this.watchPage(page);
    return page;
  }
  async loadURL(url) {
    if (!allowedUrl(url)) throw new Error('Navigation to this host is not permitted.');
    await this.ensureConnected(); this.loading = true; this.webContentsEvents.emit('did-start-loading');
    try { await this.page.goto(url, { waitUntil: 'domcontentloaded', timeout: 60000 }); }
    finally { this.loading = false; this.webContentsEvents.emit('did-stop-loading'); }
  }
  async show() { await this.ensureConnected(); await this.page.bringToFront(); }
  isDestroyed() { return this.destroyed || !this.page || this.page.isClosed(); }
  destroy() {
    if (this.destroyed) return; this.destroyed = true;
    if (this.browser?.connected === true) this.browser.disconnect();
    this.browser = null; this.page = null; this.emit('closed');
  }
}
const session = Object.freeze({ fromPartition() { return Object.freeze({}); } });
module.exports = { BrowserWindow: ChromeBrowserWindow, session, allowedUrl };