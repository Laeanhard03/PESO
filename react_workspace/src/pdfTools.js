// The PDF libraries are only needed when the applicant finishes a form, so
// they load on demand (and are warmed up while the browser is idle) instead
// of slowing down the first screen.
let htmlToImagePromise;
let jsPdfPromise;

export const loadHtmlToImage = () => {
  htmlToImagePromise ||= import('html-to-image');
  return htmlToImagePromise;
};

export const loadJsPdf = () => {
  jsPdfPromise ||= import('jspdf').then(module => module.jsPDF);
  return jsPdfPromise;
};

export function warmUpPdfTools() {
  const start = () => { loadHtmlToImage().catch(() => {}); loadJsPdf().catch(() => {}); };
  if (typeof window.requestIdleCallback === 'function') window.requestIdleCallback(start, { timeout: 4000 });
  else window.setTimeout(start, 1500);
}
