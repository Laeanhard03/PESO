'use strict';

function composerIsReady(composer) {
  if (!composer || composer.isConnected === false) return false;
  const style = getComputedStyle(composer);
  const rect = composer.getBoundingClientRect();
  // Ignore opacity: ChatGPT animates the composer during route transitions.
  return style.display !== 'none' &&
    style.visibility !== 'hidden' &&
    rect.width > 2 &&
    rect.height > 2;
}

module.exports = { composerIsReady };