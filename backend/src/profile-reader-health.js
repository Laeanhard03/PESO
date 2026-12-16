import { renderPdfPages, normalizeProfilePageImages } from './jobkonek-profile-mcp.js';

// Fixed, non-personal fixture; never reads applicant data or starts a worker.
// Cache a successful check per function instance; failed checks may be retried
// after a short cooldown, without running concurrent native renders.
let check;
let startedAt = 0;
export function profileReaderRuntimeCheck() {
  if (check && Date.now() - startedAt < 60_000) return check;
  startedAt = Date.now();
  check = (async () => {
    let stage = 'fixture';
    try {
      const { PDFDocument, StandardFonts } = await import('pdf-lib');
      const pdf = await PDFDocument.create();
      const page = pdf.addPage([480, 320]);
      page.drawText('Synthetic profile reader health check', {
        x: 24, y: 260, size: 14, font: await pdf.embedFont(StandardFonts.Helvetica),
      });
      stage = 'render';
      const pages = await renderPdfPages(Buffer.from(await pdf.save()), [1, 2, 3]);
      if (pages.length !== 1 || pages[0].pageCount !== 1) throw new Error('invalid_page_count');
      stage = 'normalize';
      const images = await normalizeProfilePageImages(pages.map(item => ({
        bytes: item.image, mimeType: 'image/jpeg',
      })));
      if (images.length !== 1 || images[0].image.readUInt16BE(0) !== 0xffd8) {
        throw new Error('invalid_jpeg');
      }
      return { ok: true, pages: 1, jpeg: true };
    } catch (error) {
      const reason = String(error?.message || '');
      const code = /setting up fake worker failed/i.test(reason) ? 'pdf_worker_setup_failed'
        : /cannot find module|cannot find package/i.test(reason) ? 'dependency_missing'
        : /canvas|Path2D|DOMMatrix/i.test(reason) ? 'canvas_runtime_error'
        : 'reader_runtime_error';
      return { ok: false, stage, code };
    }
  })();
  return check;
}
