'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { EventEmitter } = require('node:events');
const { ChatGPTController } = require('../runtime/provider/hosted-controller.cjs');

function readyState(overrides = {}) {
  return {
    loaded: true,
    loggedIn: true,
    loginRequired: false,
    composerFound: true,
    busy: false,
    thinkControls: [],
    messages: [],
    alerts: [],
    ...overrides,
  };
}

function fakeWindow(snapshots, options = {}) {
  const window = new EventEmitter();
  window.loading = options.loading === true;
  const webContents = new EventEmitter();
  webContents.setWindowOpenHandler = () => {};
  webContents.isDestroyed = () => false;
  webContents.isLoading = () => window.loading;
  webContents.executeJavaScript = async (source) => {
    if (source.includes('ensureThinkingMode')) {
      options.ensureThinkingCalls = (options.ensureThinkingCalls || 0) + 1;
      return options.thinkingResult || { ok: true, enabled: true, changed: false };
    }
    if (source.includes('inspectChatGPTPage')) {
      const value = snapshots.shift();
      if (!value && options.returnUndefinedInspect !== true) throw new Error('No fake inspect snapshot remains.');
      return value;
    }
    if (source.includes('document.readyState')) return options.documentState || null;
    if (source.includes('extractChatGPTMessages')) return { messages: [], diagnostics: {} };
    throw new Error('Unexpected JavaScript execution request.');
  };
  window.webContents = webContents;
  window.loadURL = async (url) => { window.loadedUrl = url; };
  window.isDestroyed = () => false;
  return window;
}

test('controller waits for the Think control before taking its first readiness snapshot', async () => {
  const think = { tag: 'button', text: 'Think', pressed: 'true' };
  const snapshots = [
    readyState(),
    readyState({ thinkControls: [think] }),
    readyState({ thinkControls: [think] }),
  ];
  const window = fakeWindow(snapshots);
  const states = [];
  const controller = new ChatGPTController({
    windowFactory: () => window,
    onState: (state) => states.push(state),
  });

  await controller.initialize();

  assert.equal(window.loadedUrl, 'https://chatgpt.com/');
  assert.equal(controller.lastState, 'ready');
  assert.equal(states.includes('ready'), true);
  assert.equal(snapshots.length, 0, 'initialization re-reads the settled provider state');
});

test('controller reports an explicit login-required state without waiting for a Think control', async () => {
  const snapshots = [
    readyState({ loggedIn: false, loginRequired: true, composerFound: false }),
    readyState({ loggedIn: false, loginRequired: true, composerFound: false }),
  ];
  const window = fakeWindow(snapshots);
  const controller = new ChatGPTController({
    windowFactory: () => window,
  });

  await controller.initialize();

  assert.equal(controller.lastState, 'login_required');
  assert.equal(snapshots.length, 0);
});

test('controller clears both loading flags only after the actual allowed document is complete', async () => {
  const think = { tag: 'button', text: 'Think', pressed: 'true' };
  const window = fakeWindow([
    readyState({ thinkControls: [think] }),
  ], {
    loading: true,
    documentState: { readyState: 'complete', url: 'https://chatgpt.com/' },
  });
  const controller = new ChatGPTController({ windowFactory: () => window });
  controller.window = window;
  controller.loading = true;

  const state = await controller.snapshot();

  assert.equal(state.loggedIn, true);
  assert.equal(state.composerFound, true);
  assert.deepEqual(state.thinkControls, [think]);
  assert.equal(controller.loading, false);
  assert.equal(window.loading, false, 'the underlying Chrome adapter loading flag is also cleared');
});

test('controller keeps both loading flags when the current document is incomplete or disallowed', async () => {
  const window = fakeWindow([], {
    loading: true,
    documentState: { readyState: 'complete', url: 'https://example.invalid/' },
  });
  const controller = new ChatGPTController({ windowFactory: () => window });
  controller.window = window;
  controller.loading = true;

  const state = await controller.snapshot();

  assert.equal(state.loaded, false);
  assert.equal(controller.loading, true);
  assert.equal(window.loading, true);
});

test('initialization actively enables Thinking when its visible control is off', async () => {
  const off = { tag: 'button', text: 'Think', pressed: 'false' };
  const on = { tag: 'button', text: 'Think', pressed: 'true' };
  const options = {};
  const window = fakeWindow([
    readyState({ thinkControls: [off] }),
    readyState({ thinkControls: [on] }),
  ], options);
  const controller = new ChatGPTController({ windowFactory: () => window });

  await controller.initialize();

  assert.equal(options.ensureThinkingCalls, 1);
  assert.equal(controller.lastState, 'ready');
});

test('initialization fails closed when the Thinking control cannot be enabled', async () => {
  const off = { tag: 'button', text: 'Think', pressed: 'false' };
  const options = { thinkingResult: { ok: false, enabled: false } };
  const window = fakeWindow([
    readyState({ thinkControls: [off] }),
    readyState({ thinkControls: [off] }),
  ], options);
  const controller = new ChatGPTController({ windowFactory: () => window });

  await controller.initialize();

  assert.equal(options.ensureThinkingCalls, 1);
  assert.equal(controller.lastState, 'thinking_not_enabled');
});


test('controller marks the fresh-chat boundary when a new conversation cannot be opened', async () => {
  const controller = new ChatGPTController({ windowFactory: () => fakeWindow([]) });
  controller.startFreshChat = async () => { throw new Error('private fresh-chat failure'); };
  await assert.rejects(controller.complete('synthetic prompt only'), (error) => {
    assert.equal(error.providerStage, 'fresh_chat');
    assert.match(error.message, /private fresh-chat failure/);
    return true;
  });
});

test('controller marks prompt submission separately from Thinking verification', async () => {
  const think = { tag: 'button', text: 'Think', pressed: 'true' };
  const controller = new ChatGPTController({ windowFactory: () => fakeWindow([]) });
  controller.startFreshChat = async () => readyState({ thinkControls: [think] });
  controller.waitFor = async () => readyState({ thinkControls: [think] });
  controller.window = {
    webContents: {
      executeJavaScript: async () => ({ ok: true, enabled: true }),
    },
  };
  controller.insertAndSubmit = async () => { throw new Error('private prompt submission failure'); };
  await assert.rejects(controller.complete('synthetic prompt only'), (error) => {
    assert.equal(error.providerStage, 'submit_prompt');
    return true;
  });
});

test('controller marks response polling after the prompt has been submitted', async () => {
  const think = { tag: 'button', text: 'Think', pressed: 'true' };
  const controller = new ChatGPTController({ windowFactory: () => fakeWindow([]) });
  controller.startFreshChat = async () => readyState({ thinkControls: [think] });
  controller.waitFor = async () => readyState({ thinkControls: [think] });
  controller.window = {
    webContents: {
      executeJavaScript: async () => ({ ok: true, enabled: true }),
    },
  };
  controller.insertAndSubmit = async () => {};
  controller.snapshot = async () => { throw new Error('private response polling failure'); };
  await assert.rejects(controller.complete('synthetic prompt only'), (error) => {
    assert.equal(error.providerStage, 'poll_chatgpt_response');
    return true;
  });
});
test('snapshot reports a safe inspection stage when the page probe throws', async () => {
  const window = fakeWindow([]);
  const controller = new ChatGPTController({ windowFactory: () => window });
  controller.window = window;
  await assert.rejects(controller.snapshot(), /No fake inspect snapshot remains/);
  assert.equal(controller.lastCompletionStage, 'snapshot_inspect_page');
});
test('fresh-chat startup waits for an authenticated composer after a transient unready snapshot', async () => {
  const controller = new ChatGPTController({ windowFactory: () => fakeWindow([]) });
  controller.ensureWindow = () => {};
  const signedIn = readyState({
    loggedIn: true,
    composerFound: true,
    busy: false,
    composerDraft: '',
    messages: [],
    thinkControls: [{ tag: 'button', text: 'Think', pressed: 'true' }],
  });
  let snapshotCalls = 0;
  let waitCalls = 0;
  controller.snapshot = async () => {
    snapshotCalls += 1;
    return {
      loggedIn: false,
      composerFound: false,
      busy: false,
      composerDraft: '',
      messages: [],
      thinkControls: [],
    };
  };
  controller.waitFor = async () => {
    waitCalls += 1;
    return signedIn;
  };
  controller.window = {
    webContents: {
      executeJavaScript: async () => ({ ok: true, clicked: true }),
    },
  };
  const result = await controller.startFreshChat();
  assert.equal(snapshotCalls, 1);
  assert.equal(waitCalls, 2);
  assert.equal(result.loggedIn, true);
  assert.equal(result.composerFound, true);
});

test('health status reuses the last page snapshot while a document job is active', async () => {
  const controller = new ChatGPTController({ windowFactory: () => fakeWindow([]) });
  controller.inFlight = true;
  controller.lastStatusSnapshot = readyState({ thinkControls: [{ tag: 'button', text: 'Think', pressed: 'true' }] });
  let snapshotCalls = 0;
  controller.snapshot = async () => { snapshotCalls += 1; throw new Error('background snapshot must not race the active job'); };

  const state = await controller.status();

  assert.equal(snapshotCalls, 0);
  assert.equal(state.loggedIn, true);
  assert.equal(state.composerFound, true);
  assert.equal(state.busy, true);
});

test('load-event refresh does not start a competing page snapshot during extraction', async () => {
  const controller = new ChatGPTController({ windowFactory: () => fakeWindow([]) });
  controller.inFlight = true;
  controller.lastStatusSnapshot = readyState();
  let snapshotCalls = 0;
  controller.snapshot = async () => { snapshotCalls += 1; throw new Error('refresh must use cached state'); };

  const state = await controller.refreshStatus();

  assert.equal(snapshotCalls, 0);
  assert.equal(state.busy, true);
  assert.equal(controller.lastState, 'generating');
});



test('refuses a synchronized draft in a new tab without clearing either composer', async () => {
  const manualDraft = 'synthetic user-authored draft that must remain untouched';
  const originalTabState = readyState({ composerDraft: manualDraft, messages: [] });
  const synchronizedNewTabState = readyState({ composerDraft: manualDraft, messages: [] });
  const window = fakeWindow([]);
  let freshTabOpened = 0;
  window.openFreshPage = async () => { freshTabOpened += 1; };
  const controller = new ChatGPTController({ windowFactory: () => window });
  controller.window = window;
  controller.ensureWindow = () => {};
  controller.snapshot = async () => originalTabState;
  controller.waitFor = async () => synchronizedNewTabState;

  await assert.rejects(controller.startFreshChat(), { code: 'chatgpt_shared_draft_conflict' });

  assert.equal(freshTabOpened, 1);
  assert.equal(window.loadedUrl, 'https://chatgpt.com/');
  assert.equal(originalTabState.composerDraft, manualDraft, 'the original user-authored draft remains unchanged');
  assert.equal(synchronizedNewTabState.composerDraft, manualDraft, 'the synchronized draft remains untouched in the new tab');
});

test('snapshot rejects malformed browser evaluation return values safely', async (t) => {
  await t.test('page inspection result is missing', async () => {
    const window = fakeWindow([undefined], { returnUndefinedInspect: true });
    const controller = new ChatGPTController({ windowFactory: () => window });
    controller.window = window;
    await assert.rejects(controller.snapshot(), (error) => {
      assert.equal(error.code, 'chatgpt_snapshot_invalid');
      assert.match(error.message, /invalid snapshot shape/);
      return true;
    });
    assert.equal(controller.lastCompletionStage, 'snapshot_complete');
  });

  await t.test('message extraction result is missing', async () => {
    const window = fakeWindow([readyState()]);
    const originalExecute = window.webContents.executeJavaScript;
    window.webContents.executeJavaScript = async (source) => {
      if (source.includes('extractChatGPTMessages')) return undefined;
      return originalExecute(source);
    };
    const controller = new ChatGPTController({ windowFactory: () => window });
    controller.window = window;
    await assert.rejects(controller.snapshot(), (error) => {
      assert.equal(error.code, 'chatgpt_snapshot_invalid');
      assert.match(error.message, /invalid snapshot shape/);
      return true;
    });
    assert.equal(controller.lastCompletionStage, 'snapshot_complete');
  });
});
test('status automatically enables Thinking only from a verified authenticated off state', async (t) => {
  await t.test('authenticated ready composer with an explicit off toggle is enabled', async () => {
    const off = { tag: 'button', text: 'Think', pressed: 'false' };
    const on = { tag: 'button', text: 'Think', pressed: 'true' };
    const options = {};
    const window = fakeWindow([
      readyState({ thinkControls: [off] }),
      readyState({ thinkControls: [on] }),
    ], options);
    const controller = new ChatGPTController({ windowFactory: () => window });
    controller.window = window;

    const state = await controller.status();

    assert.equal(options.ensureThinkingCalls, 1);
    assert.equal(state.loggedIn, true);
    assert.equal(state.composerFound, true);
    assert.equal(state.thinkControls[0].pressed, 'true');
  });

  await t.test('logged-out state does not click a visible Think control', async () => {
    const off = { tag: 'button', text: 'Think', pressed: 'false' };
    const options = {};
    const window = fakeWindow([
      readyState({ loggedIn: false, loginRequired: true, composerFound: false, thinkControls: [off] }),
    ], options);
    const controller = new ChatGPTController({ windowFactory: () => window });
    controller.window = window;

    const state = await controller.status();

    assert.equal(options.ensureThinkingCalls || 0, 0);
    assert.equal(state.loggedIn, false);
  });

  await t.test('unverifiable toggle state is never clicked', async () => {
    const unknown = { tag: 'button', text: 'Think', pressed: null };
    const options = {};
    const window = fakeWindow([
      readyState({ thinkControls: [unknown] }),
    ], options);
    const controller = new ChatGPTController({ windowFactory: () => window });
    controller.window = window;

    const state = await controller.status();

    assert.equal(options.ensureThinkingCalls || 0, 0);
    assert.equal(state.thinkControls[0].pressed, null);
  });
});
test('a failed Thinking enable is not retried on every health poll', async () => {
  const off = { tag: 'button', text: 'Think', pressed: 'false' };
  const options = { thinkingResult: { ok: false, enabled: false, reason: 'toggle_not_enabled' } };
  const window = fakeWindow([
    readyState({ thinkControls: [off] }),
    readyState({ thinkControls: [off] }),
    readyState({ thinkControls: [off] }),
  ], options);
  const controller = new ChatGPTController({ windowFactory: () => window });
  controller.window = window;

  await controller.status();
  await controller.status();

  assert.equal(options.ensureThinkingCalls, 1);
});