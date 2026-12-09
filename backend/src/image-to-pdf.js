// Turns an uploaded resume photo (JPG/PNG) into a one-page PDF, so every
// uploaded resume is stored and shown as a PDF. The image is re-encoded as
// JPEG on a white background and placed on an A4 page (portrait or landscape
// to match the photo), keeping its aspect ratio.

const A4_SHORT = 595.28;
const A4_LONG = 841.89;
const MARGIN = 18;
const MAX_SIDE = 2400;

async function toRgbJpeg(bytes) {
  const { createCanvas, loadImage } = await import('@napi-rs/canvas');
  const image = await loadImage(bytes);
  if (!image.width || !image.height) throw new Error('image_has_no_size');
  const scale = Math.min(1, MAX_SIDE / Math.max(image.width, image.height));
  const width = Math.max(1, Math.round(image.width * scale));
  const height = Math.max(1, Math.round(image.height * scale));
  const canvas = createCanvas(width, height);
  const context = canvas.getContext('2d');
  context.fillStyle = '#ffffff';
  context.fillRect(0, 0, width, height);
  context.drawImage(image, 0, 0, width, height);
  return { jpeg: canvas.toBuffer('image/jpeg', 90), width, height };
}

/** Builds a minimal valid PDF with one page showing a JPEG image. */
export function jpegToPdf(jpeg, width, height) {
  const landscape = width > height;
  const pageWidth = landscape ? A4_LONG : A4_SHORT;
  const pageHeight = landscape ? A4_SHORT : A4_LONG;
  const fit = Math.min(
    (pageWidth - MARGIN * 2) / width,
    (pageHeight - MARGIN * 2) / height,
  );
  const drawWidth = width * fit;
  const drawHeight = height * fit;
  const x = (pageWidth - drawWidth) / 2;
  const y = (pageHeight - drawHeight) / 2;
  const n = value => Number(value.toFixed(2));
  const content = Buffer.from(
    `q ${n(drawWidth)} 0 0 ${n(drawHeight)} ${n(x)} ${n(y)} cm /Im0 Do Q\n`,
    'latin1',
  );

  const objects = [
    Buffer.from('<< /Type /Catalog /Pages 2 0 R >>', 'latin1'),
    Buffer.from('<< /Type /Pages /Kids [3 0 R] /Count 1 >>', 'latin1'),
    Buffer.from(
      `<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${n(pageWidth)} ${n(pageHeight)}] ` +
      '/Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >>',
      'latin1',
    ),
    Buffer.concat([
      Buffer.from(
        `<< /Type /XObject /Subtype /Image /Width ${width} /Height ${height} ` +
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode ' +
        `/Length ${jpeg.length} >>\nstream\n`,
        'latin1',
      ),
      jpeg,
      Buffer.from('\nendstream', 'latin1'),
    ]),
    Buffer.concat([
      Buffer.from(`<< /Length ${content.length} >>\nstream\n`, 'latin1'),
      content,
      Buffer.from('endstream', 'latin1'),
    ]),
  ];

  const chunks = [Buffer.from('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n', 'latin1')];
  let offset = chunks[0].length;
  const offsets = [];
  objects.forEach((body, index) => {
    offsets.push(offset);
    const chunk = Buffer.concat([
      Buffer.from(`${index + 1} 0 obj\n`, 'latin1'),
      body,
      Buffer.from('\nendobj\n', 'latin1'),
    ]);
    chunks.push(chunk);
    offset += chunk.length;
  });
  const xref = [
    'xref',
    `0 ${objects.length + 1}`,
    '0000000000 65535 f ',
    ...offsets.map(value => `${String(value).padStart(10, '0')} 00000 n `),
    'trailer',
    `<< /Size ${objects.length + 1} /Root 1 0 R >>`,
    'startxref',
    String(offset),
    '%%EOF',
    '',
  ].join('\n');
  chunks.push(Buffer.from(xref, 'latin1'));
  return Buffer.concat(chunks);
}

/** JPG/PNG bytes → one-page PDF bytes. */
export async function imageToPdf(bytes) {
  const { jpeg, width, height } = await toRgbJpeg(bytes);
  return jpegToPdf(jpeg, width, height);
}

/** "My Resume.png" → "My Resume.pdf". */
export function pdfFileName(fileName) {
  const base = String(fileName || 'resume').replace(/\.[A-Za-z0-9]{1,5}$/, '');
  return (base || 'resume') + '.pdf';
}
