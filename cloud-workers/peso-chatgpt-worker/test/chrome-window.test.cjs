'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { EventEmitter } = require('node:events');
const { BrowserWindow, allowedUrl } = require('../runtime/provider/chrome-window.cjs');

class FakePage extends EventEmitter {
  constructor() {
    super();
    this.currentUrl = 'about:blank';
    this.composerEmpty = true;
    this.closed = false;
    this.interception = false;
    this.inserted = '';
    this.frame = {};
    this.keyboard = { type: async (value) => { this.inserted += value; } };
  }
  url() { return this.currentUrl; }
  isClosed() { return this.closed; }
  async setRequestInterception(value) { this.interception = value; }
  mainFrame() { return this.frame; }
  async goto(url) {
    this.currentUrl = url;
    this.emit('framenavigated', this.frame);
    this.emit('domcontentloaded');
    this.emit('load');
  }
  async bringToFront() { this.front = true; }
  async close() { this.closed = true; this.emit('close'); }
  async evaluate(fn, value) {
    if (String(fn).includes('querySelectorAll(selector)')) return this.composerEmpty;
    return fn(value);
  }
}
class FakeBrowser extends EventEmitter {
  constructor(page) { super(); this.pageList = Array.isArray(page) ? page : page ? [page] : []; this.page = this.pageList.at(-1) || null; this.connected = true; this.disconnected = false; }
  isConnected() { return this.connected; }
  async pages() { return this.pageList; }
  async newPage() { this.page = new FakePage(); this.pageList.push(this.page); return this.page; }
  disconnect() { this.disconnected = true; this.connected = false; }
}

test('launches Chrome with a persistent profile and DevTools bound only to loopback', async () => {
  const page = new FakePage();
  const browser = new FakeBrowser(page);
  let connections = 0;
  const puppeteerImpl = {
    async connect(options) {
      assert.equal(options.browserURL, 'http://127.0.0.1:9222');
      connections += 1;
      if (connections === 1) throw new Error('No browser yet');
      return browser;
    },
  };
  let spawnCall;
  const spawnImpl = (executable, args, options) => {
    spawnCall = { executable, args, options };
    const child = new EventEmitter();
    child.unref = () => { child.unrefCalled = true; };
    return child;
  };
  const window = new BrowserWindow({
    puppeteerImpl,
    spawnImpl,
    chromeExecutable: 'google-chrome-stable',
    profileDir: '/persistent/profile/chrome-user-data',
  });

  await window.loadURL('https://chatgpt.com/');
  assert.equal(spawnCall.executable, 'google-chrome-stable');
  assert.ok(spawnCall.args.includes('--remote-debugging-address=127.0.0.1'));
  assert.ok(spawnCall.args.includes('--remote-debugging-port=9222'));
  assert.ok(spawnCall.args.includes('--user-data-dir=/persistent/profile/chrome-user-data'));
  assert.equal(spawnCall.args.some((arg) => arg.startsWith('--user-agent=')), false);
  assert.equal(spawnCall.options.detached, true);
  assert.equal(spawnCall.child, undefined);
  assert.equal(window.page.interception, true);
  assert.equal(window.page.url(), 'https://chatgpt.com/');
  assert.equal(window.loading, false);
  window.page.emit('framenavigated', window.page.mainFrame());
  assert.equal(window.loading, false, 'SPA history transitions do not leave the document stuck in loading state');
  assert.equal(window.isDestroyed(), false);

  await window.webContents.insertText('sample');
  assert.equal(window.page.inserted, 'sample');
  assert.equal(await window.webContents.executeJavaScript('40 + 2'), 42);

  window.destroy();
  assert.equal(browser.disconnected, true);
});

test('inserts multiline prompt text literally through CDP without key-based Enter events', async () => {
  const page = new FakePage();
  const browser = new FakeBrowser(page);
  const commands = [];
  let keyboardTypeCalls = 0;
  page.keyboard.type = async (value) => { keyboardTypeCalls += 1; page.inserted += value; };
  page.createCDPSession = async () => ({
    async send(method, params) {
      commands.push({ method, params });
      if (method === 'Input.insertText') page.inserted += String(params.text);
    },
    async detach() {},
  });
  const window = new BrowserWindow({ puppeteerImpl: { async connect() { return browser; } } });
  await window.ensureConnected();

  const prompt = 'first prompt line\nsecond prompt line';
  await window.webContents.insertText(prompt);

  assert.equal(commands.length, 1);
  assert.equal(commands[0].method, 'Input.insertText');
  assert.equal(commands[0].params.text, prompt);
  assert.equal(page.inserted, prompt);
  assert.equal(keyboardTypeCalls, 0, 'multiline prompt insertion must not synthesize Enter key events');
  window.destroy();
});
test('allows ChatGPT and Google sign-in navigation but blocks unrelated navigation', () => {
  assert.equal(allowedUrl('https://chatgpt.com/'), true);
  assert.equal(allowedUrl('https://accounts.google.com/'), true);
  assert.equal(allowedUrl('https://consent.google.com/'), true);
  assert.equal(allowedUrl('https://example.invalid/'), false);
  assert.equal(allowedUrl('http://accounts.google.com/'), false);
});
test('only main-frame navigation affects the ChatGPT window loading state', async () => {
  const page = new FakePage();
  const browser = new FakeBrowser(page);
  const window = new BrowserWindow({ puppeteerImpl: { async connect() { return browser; } } });
  await window.ensureConnected();

  page.emit('request', {
    isNavigationRequest: () => true,
    frame: () => page.mainFrame(),
    url: () => 'https://chatgpt.com/',
    continue: async () => {},
  });
  assert.equal(window.loading, true, 'the main frame starts a loading transition');

  page.emit('request', {
    isNavigationRequest: () => true,
    frame: () => ({}),
    url: () => 'https://chatgpt.com/iframe',
    continue: async () => {},
  });
  assert.equal(window.loading, true, 'a subframe cannot replace the main-frame loading state');

  page.emit('domcontentloaded');
  assert.equal(window.loading, false, 'main-frame DOM readiness clears the loading state');

  const popup = new FakePage();
  await window.guardPage(popup);
  popup.emit('request', {
    isNavigationRequest: () => true,
    frame: () => popup.mainFrame(),
    url: () => 'https://chatgpt.com/popup',
    continue: async () => {},
  });
  assert.equal(window.loading, false, 'popup navigation cannot mark the primary ChatGPT page as loading');
  window.destroy();
});


test('openFreshPage preserves the old ChatGPT tab and routes the controller to the new tab', async () => {
  const original = new FakePage();
  original.currentUrl = 'https://chatgpt.com/';
  const browser = new FakeBrowser(original);
  const window = new BrowserWindow({ puppeteerImpl: { async connect() { return browser; } } });
  let closedEvents = 0;
  window.on('closed', () => { closedEvents += 1; });

  await window.ensureConnected();
  const fresh = await window.openFreshPage();
  await window.loadURL('https://chatgpt.com/');

  assert.equal(window.page, fresh);
  assert.equal(browser.pageList.length, 2);
  assert.equal(original.isClosed(), false);
  assert.equal(original.url(), 'https://chatgpt.com/');
  assert.equal(fresh.url(), 'https://chatgpt.com/');
  assert.equal(fresh.interception, true);

  await original.close();
  assert.equal(closedEvents, 0, 'closing the preserved original tab does not close the active worker window');
  await fresh.close();
  assert.equal(closedEvents, 1, 'closing the active worker tab signals window closure');
  window.destroy();
});

test('reconnect selects the newest ChatGPT tab rather than an older tab with a manual draft', async () => {
  const original = new FakePage();
  original.currentUrl = 'https://chatgpt.com/';
  const fresh = new FakePage();
  fresh.currentUrl = 'https://chatgpt.com/';
  const browser = new FakeBrowser([original, fresh]);
  const window = new BrowserWindow({ puppeteerImpl: { async connect() { return browser; } } });

  await window.ensureConnected();

  assert.equal(window.page, fresh);
  assert.equal(original.isClosed(), false);
  assert.equal(fresh.isClosed(), false);
  window.destroy();
});


test('reconnect prefers an existing empty ChatGPT composer and leaves draft-bearing tabs alone', async () => {
  const firstDraft = new FakePage();
  firstDraft.currentUrl = 'https://chatgpt.com/';
  firstDraft.composerEmpty = false;
  const clean = new FakePage();
  clean.currentUrl = 'https://chatgpt.com/';
  clean.composerEmpty = true;
  const newestDraft = new FakePage();
  newestDraft.currentUrl = 'https://chatgpt.com/';
  newestDraft.composerEmpty = false;
  const browser = new FakeBrowser([firstDraft, clean, newestDraft]);
  const window = new BrowserWindow({ puppeteerImpl: { async connect() { return browser; } } });

  await window.ensureConnected();

  assert.equal(window.page, clean);
  assert.equal(firstDraft.isClosed(), false);
  assert.equal(clean.isClosed(), false);
  assert.equal(newestDraft.isClosed(), false);
  window.destroy();
});

test('reconnect creates a separate tab when every existing composer is occupied', async () => {
  const firstDraft = new FakePage();
  firstDraft.currentUrl = 'https://chatgpt.com/c/first';
  firstDraft.composerEmpty = false;
  const secondDraft = new FakePage();
  secondDraft.currentUrl = 'https://chatgpt.com/c/second';
  secondDraft.composerEmpty = false;
  const browser = new FakeBrowser([firstDraft, secondDraft]);
  const window = new BrowserWindow({ puppeteerImpl: { async connect() { return browser; } } });

  await window.ensureConnected();
  const workerPage = window.page;
  await window.loadURL('https://chatgpt.com/');

  assert.notEqual(workerPage, firstDraft);
  assert.notEqual(workerPage, secondDraft);
  assert.equal(browser.pageList.length, 3);
  assert.equal(firstDraft.isClosed(), false);
  assert.equal(secondDraft.isClosed(), false);
  assert.equal(firstDraft.url(), 'https://chatgpt.com/c/first');
  assert.equal(secondDraft.url(), 'https://chatgpt.com/c/second');
  assert.equal(workerPage.url(), 'https://chatgpt.com/');
  window.destroy();
});
test('only the approved JobKonek and Firebase authorization paths can open in the Sandbox', () => {
  const firebase = 'capstone-4th-year-peso-ai.firebaseapp.com';
  assert.ok(allowedUrl('https://peso-jobkonek.vercel.app/api/mcp/oauth/authorize?state=test'));
  assert.ok(allowedUrl('https://' + firebase + '/__/auth/handler?authType=signInViaPopup'));
  assert.ok(allowedUrl('https://' + firebase + '/__/auth/iframe'));
  for (const url of [
    'https://peso-jobkonek.vercel.app/api/admin/users', 'https://other.firebaseapp.com/__/auth/handler',
    'https://' + firebase + '.invalid/__/auth/handler', 'https://' + firebase + '/unrelated',
    'https://user@' + firebase + '/__/auth/handler', 'https://' + firebase + ':444/__/auth/handler',
    'http://' + firebase + '/__/auth/handler',
  ]) assert.equal(allowedUrl(url), false);
});


test('regional Google session callback remains narrowly scoped', () => {
  assert.equal(allowedUrl('https://accounts.google.com.ph/accounts/SetSID'), true);
  assert.equal(allowedUrl('https://accounts.google.com.ph/accounts/SetSID?test=1'), true);
  assert.equal(allowedUrl('https://accounts.google.com.ph/other'), false);
  assert.equal(allowedUrl('https://accounts.google.com.ph.evil.test/accounts/SetSID'), false);
  assert.equal(allowedUrl('http://accounts.google.com.ph/accounts/SetSID'), false);
  assert.equal(allowedUrl('https://user@accounts.google.com.ph/accounts/SetSID'), false);
});
