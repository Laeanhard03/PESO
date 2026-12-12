/**
 * Sends a structured React workspace result back to Flutter.
 * Native WebViews expose window.FlutterBridge. Flutter Web hosts this app in
 * an iframe, so it receives the same payload via postMessage instead.
 */
export function sendToFlutter(payload) {
  const message = {
    ...payload,
    source: 'peso-react-workspace',
  };

  if (window.FlutterBridge && typeof window.FlutterBridge.postMessage === 'function') {
    window.FlutterBridge.postMessage(JSON.stringify(message));
    return true;
  }

  if (window.parent && window.parent !== window) {
    // The Flutter parent validates the sender origin and payload source.
    window.parent.postMessage(JSON.stringify(message), '*');
    return true;
  }

  return false;
}

/** True when the page runs inside the JobKonek app (WebView or iframe). */
export const isEmbeddedInApp = () => Boolean(
  (typeof window !== 'undefined') &&
  ((window.FlutterBridge && typeof window.FlutterBridge.postMessage === 'function') ||
    (window.parent && window.parent !== window)),
);

/** How long to wait for the app's saved answers before unlocking the form. */
export const PREFILL_WAIT_MS = 6000;

/**
 * A <select> fires `input` and then `change` for one choice. A React state
 * update made during that `input` event re-renders the controlled select
 * with its old value before React's onChange sees the choice, so the first
 * pick is lost and the applicant has to choose again. Document-level
 * listeners that update state must skip that `input` and react to `change`.
 */
export const isSelectInputEvent = event =>
  event?.type === 'input' && event.target?.tagName === 'SELECT';
