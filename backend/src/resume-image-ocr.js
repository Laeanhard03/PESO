import os from 'node:os';
import path from 'node:path';
import { mkdir } from 'node:fs/promises';
import { extractResumeProfileText } from './resume-profile-extractor.js';

export const RESUME_IMAGE_OCR_LIMITS = Object.freeze({
  maxImages: 8,
  maxImageBytes: 20 * 1024 * 1024,
  maxSourcePixels: 48_000_000,
  maxPixels: 8_000_000,
  maxEdge: 2_800,
  maxTextCharsPerImage: 35_000,
  minTextChars: 24,
  minConfidence: 65,
});

function imageBytes(value) {
  const bytes = value?.bytes ?? value;
  return Buffer.isBuffer(bytes) ? bytes : Buffer.from(bytes || []);
}

const PRIVATE_LABEL_TEXT = /\bname\b|\b(first|last|middle|full|applicant|candidate|personal)\s+name\b|\b(email|e-mail|phone|mobile|contact|address|date of birth|birth date|dob|gender|sex|religion|nationality|ethnicity|sss|gsis|tin|philhealth|pag.?ibig|umid|passport|national id|voter|signature|password|bank account)\b/i;
const PRIVATE_VALUE_TEXT = /[\w.+-]+@[\w.-]+\.[a-z]{2,}|\b\d{8,}\b|(?:\+?63[\s.-]?)?0?9\d{2}[\s.-]?\d{3}[\s.-]?\d{4}/i;

function validBox(value, width, height) {
  const bbox = value?.bbox;
  if (!bbox) return null;
  const x0 = Number(bbox.x0);
  const y0 = Number(bbox.y0);
  const x1 = Number(bbox.x1);
  const y1 = Number(bbox.y1);
  if (![x0, y0, x1, y1].every(Number.isFinite) || x1 <= x0 || y1 <= y0) return null;
  return {
    x0: Math.max(0, Math.floor(x0 - 3)),
    y0: Math.max(0, Math.floor(y0 - 3)),
    x1: Math.min(width, Math.ceil(x1 + 3)),
    y1: Math.min(height, Math.ceil(y1 + 3)),
  };
}

function collectOcrGeometry(data = {}) {
  const lines = [];
  const words = [];
  const seenLines = new Set();
  const seenWords = new Set();
  const addLine = (line) => {
    if (line && typeof line === 'object' && !seenLines.has(line)) {
      seenLines.add(line);
      lines.push(line);
    }
  };
  const addWord = (word) => {
    if (word && typeof word === 'object' && !seenWords.has(word)) {
      seenWords.add(word);
      words.push(word);
    }
  };

  // Keep the simple adapter form supported for tests and alternative OCR engines.
  for (const line of Array.isArray(data.lines) ? data.lines : []) {
    addLine(line);
    for (const word of Array.isArray(line?.words) ? line.words : []) addWord(word);
  }
  for (const word of Array.isArray(data.words) ? data.words : []) addWord(word);

  // Tesseract.js v7 RecognizeResult.data follows:
  // blocks[] -> paragraphs[] -> lines[] -> words[].
  for (const block of Array.isArray(data.blocks) ? data.blocks : []) {
    for (const paragraph of Array.isArray(block?.paragraphs) ? block.paragraphs : []) {
      for (const line of Array.isArray(paragraph?.lines) ? paragraph.lines : []) {
        addLine(line);
        for (const word of Array.isArray(line?.words) ? line.words : []) addWord(word);
      }
    }
  }
  return { lines, words };
}

function normalizeOcrMatchText(value) {
  return String(value || '').normalize('NFKD').toLowerCase()
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^a-z0-9@.+-]+/g, ' ')
    .replace(/\s+/g, ' ').trim();
}

export function hasUnlocatedSensitiveOcrContent(data = {}, width, height) {
  const { lines, words } = collectOcrGeometry(data);
  const sensitiveNodes = [
    ...lines.map((node) => ({ node, text: String(node?.text || '') })),
    ...words.map((node) => ({ node, text: String(node?.text || '') })),
  ].filter(({ text }) => PRIVATE_LABEL_TEXT.test(text) || PRIVATE_VALUE_TEXT.test(text));

  for (const { node } of sensitiveNodes) {
    if (!validBox(node, width, height)) return true;
  }

  const fullText = String(data.text || '');
  const sensitiveTextLines = fullText.split(/[\r\n]+/)
    .map((line) => line.trim())
    .filter((line) => line && (PRIVATE_LABEL_TEXT.test(line) || PRIVATE_VALUE_TEXT.test(line)));
  if (sensitiveTextLines.length) {
    if (!sensitiveNodes.length) return true;
    const locatedTexts = sensitiveNodes.map(({ text }) => normalizeOcrMatchText(text));
    for (const sensitiveLine of sensitiveTextLines) {
      const normalizedLine = normalizeOcrMatchText(sensitiveLine);
      const covered = locatedTexts.some((located) =>
        located && (normalizedLine.includes(located) || located.includes(normalizedLine)));
      if (!covered) return true;
    }
  }
  return false;
}

export function findSensitiveImageRedactionBoxes(data = {}, width, height) {
  if (!Number.isFinite(width) || !Number.isFinite(height) || width < 1 || height < 1) return [];
  const boxes = [];
  const { lines, words } = collectOcrGeometry(data);
  const wordsOnSensitiveLines = new Set();
  for (const line of lines) {
    const text = String(line?.text || '');
    if (!PRIVATE_LABEL_TEXT.test(text) && !PRIVATE_VALUE_TEXT.test(text)) continue;
    const box = validBox(line, width, height);
    if (box) {
      boxes.push(box);
      // Tesseract already groups every word into its source line. The line
      // rectangle covers the private label and value; do not expand each label
      // word using a vertical-distance heuristic that can swallow adjacent rows.
      for (const word of Array.isArray(line?.words) ? line.words : []) {
        wordsOnSensitiveLines.add(word);
      }
    }
  }
  for (const word of words) {
    const text = String(word?.text || '');
    const box = validBox(word, width, height);
    if (!box) continue;
    if (PRIVATE_VALUE_TEXT.test(text)) boxes.push(box);
    if (PRIVATE_LABEL_TEXT.test(text) && !wordsOnSensitiveLines.has(word)) {
      // Fallback for OCR adapters that expose word geometry without line groups.
      const centerY = (box.y0 + box.y1) / 2;
      const labelHeight = Math.max(8, box.y1 - box.y0);
      const sameLine = words.map((candidate) => validBox(candidate, width, height))
        .filter((candidate) => candidate &&
          Math.abs(((candidate.y0 + candidate.y1) / 2) - centerY) <= labelHeight);
      const y0 = Math.max(0, Math.min(box.y0, ...sameLine.map((item) => item.y0)) - 2);
      const y1 = Math.min(height, Math.max(box.y1, ...sameLine.map((item) => item.y1)) + 2);
      boxes.push({ x0: box.x0, y0, x1: width, y1 });
    }
  }
  const unique = new Map();
  for (const box of boxes.slice(0, 200)) {
    unique.set([box.x0, box.y0, box.x1, box.y1].join(':'), box);
  }
  return [...unique.values()].slice(0, 200);
}
async function redactPreparedImage(preparedBytes, boxes, width, height, {
  decode, canvasApi, imageRedactor,
}) {
  if (!boxes.length) return { bytes: preparedBytes, redactionCount: 0 };
  if (typeof imageRedactor === 'function') {
    const bytes = await imageRedactor(preparedBytes, boxes, width, height);
    if (!Buffer.isBuffer(bytes) || !bytes.length) throw new Error('resume_ocr_redaction_failed');
    return { bytes, redactionCount: boxes.length };
  }
  if (!canvasApi?.createCanvas || typeof decode !== 'function') {
    throw new Error('resume_ocr_redaction_unavailable');
  }
  const image = await decode(preparedBytes);
  const canvas = canvasApi.createCanvas(width, height);
  try {
    const context = canvas.getContext('2d');
    context.drawImage(image, 0, 0, width, height);
    context.fillStyle = '#ffffff';
    for (const box of boxes) {
      context.fillRect(box.x0, box.y0, box.x1 - box.x0, box.y1 - box.y0);
    }
    return { bytes: canvas.toBuffer('image/jpeg', 90), redactionCount: boxes.length };
  } finally {
    canvas.width = 0;
    canvas.height = 0;
  }
}
function confidenceValue(value) {
  const confidence = Number(value);
  return Number.isFinite(confidence) ? Math.max(0, Math.min(100, confidence)) : null;
}

async function defaultImageEncoder(image, width, height, canvasApi, crop = null) {
  const canvas = canvasApi.createCanvas(width, height);
  try {
    const context = canvas.getContext('2d');
    context.fillStyle = '#ffffff';
    context.fillRect(0, 0, width, height);
    if (crop) {
      context.drawImage(
        image,
        crop.left, crop.top, crop.width, crop.height,
        0, 0, width, height,
      );
    } else {
      context.drawImage(image, 0, 0, width, height);
    }
    return canvas.toBuffer('image/jpeg', 90);
  } finally {
    canvas.width = 0;
    canvas.height = 0;
  }
}

function verticalOcrTiles(sourceWidth, sourceHeight) {
  const maxTileHeight = Math.max(1, Math.floor(Math.min(
    RESUME_IMAGE_OCR_LIMITS.maxEdge,
    RESUME_IMAGE_OCR_LIMITS.maxPixels / sourceWidth,
  )));
  if (sourceHeight <= maxTileHeight || sourceHeight / sourceWidth < 1.65) return [];
  const overlap = Math.min(96, Math.floor(maxTileHeight * 0.04));
  const stride = Math.max(1, maxTileHeight - overlap);
  const tiles = [];
  for (let top = 0; top < sourceHeight; top += stride) {
    const height = Math.min(maxTileHeight, sourceHeight - top);
    tiles.push({ left: 0, top, width: sourceWidth, height });
    if (top + height >= sourceHeight) break;
  }
  return tiles;
}

function mergeTileTexts(texts) {
  const merged = [];
  const normalizeLine = line => line.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '');
  for (const text of texts) {
    const lines = String(text || '').split(/\r?\n/).map(line => line.trim()).filter(Boolean);
    if (!lines.length) continue;
    let overlap = 0;
    const maxOverlap = Math.min(10, merged.length, lines.length);
    for (let size = maxOverlap; size > 0; size--) {
      const previous = merged.slice(-size).map(normalizeLine);
      const next = lines.slice(0, size).map(normalizeLine);
      if (previous.every((line, index) => line && line === next[index])) {
        overlap = size;
        break;
      }
    }
    merged.push(...lines.slice(overlap));
  }
  return merged.join('\n\n');
}

async function createOcrWorker(workerFactory, language, cachePath) {
  const options = { cachePath, logger: () => {}, errorHandler: () => {} };
  try {
    return await workerFactory(language, 1, options);
  } catch {
    if (language === 'eng') throw new Error('resume_ocr_language_data_unavailable');
    try {
      return await workerFactory('eng', 1, options);
    } catch {
      throw new Error('resume_ocr_language_data_unavailable');
    }
  }
}

/**
 * Independently transcribes uploaded resume photographs on the PESO server.
 * OCR text is returned only to the extraction pipeline; callers should persist
 * verified facts and aggregate status, never the raw transcription.
 */
export async function extractResumeImageTexts(images, {
  language = process.env.PESO_RESUME_OCR_LANGS || process.env.PESO_PUBLIC_PDF_OCR_LANGS || 'eng+fil',
  workerFactory,
  imageDecoder,
  imageEncoder,
  imageRedactor,
  cachePath = path.join(os.tmpdir(), 'peso-public-pdf-tesseract-cache'),
  maxImages = RESUME_IMAGE_OCR_LIMITS.maxImages,
} = {}) {
  const candidates = (Array.isArray(images) ? images : []).slice(0, maxImages).map((image) => ({
    bytes: imageBytes(image),
    mimeType: String(image?.mimeType || '').toLowerCase(),
  }));
  if (candidates.length === 0) return [];

  if (candidates.some(({ bytes }) => bytes.length === 0 || bytes.length > RESUME_IMAGE_OCR_LIMITS.maxImageBytes)) {
    throw new Error('resume_ocr_image_size_invalid');
  }

  let canvasApi;
  if (!imageDecoder || !imageEncoder) {
    try {
      canvasApi = await import('@napi-rs/canvas');
    } catch {
      throw new Error('resume_ocr_image_decoder_unavailable');
    }
  }
  let makeWorker = workerFactory;
  if (!makeWorker) {
    try {
      ({ createWorker: makeWorker } = await import('tesseract.js'));
    } catch {
      throw new Error('resume_ocr_dependencies_unavailable');
    }
  }
  const decode = imageDecoder || canvasApi.loadImage;
  const encode = imageEncoder || ((image, width, height) =>
    defaultImageEncoder(image, width, height, canvasApi));
  const encodeCrop = imageEncoder || ((image, width, height, crop) =>
    defaultImageEncoder(image, width, height, canvasApi, crop));

  await mkdir(cachePath, { recursive: true });
  const worker = await createOcrWorker(makeWorker, language, cachePath);
  const results = [];
  try {
    for (const candidate of candidates) {
      let decoded;
      let preparedBytes;
      try {
        decoded = await decode(candidate.bytes);
        const sourceWidth = Number(decoded?.naturalWidth || decoded?.width);
        const sourceHeight = Number(decoded?.naturalHeight || decoded?.height);
        const sourcePixels = sourceWidth * sourceHeight;
        if (!Number.isFinite(sourceWidth) || !Number.isFinite(sourceHeight) ||
            sourceWidth < 1 || sourceHeight < 1 ||
            !Number.isFinite(sourcePixels) || sourcePixels > RESUME_IMAGE_OCR_LIMITS.maxSourcePixels) {
          results.push({ status: 'invalid_dimensions', text: '', confidence: null });
          continue;
        }

        const scale = Math.min(
          1,
          RESUME_IMAGE_OCR_LIMITS.maxEdge / Math.max(sourceWidth, sourceHeight),
          Math.sqrt(RESUME_IMAGE_OCR_LIMITS.maxPixels / sourcePixels),
        );
        const width = Math.max(1, Math.round(sourceWidth * scale));
        const height = Math.max(1, Math.round(sourceHeight * scale));
        preparedBytes = await encode(decoded, width, height);
        const tiles = verticalOcrTiles(sourceWidth, sourceHeight);
        const tileResults = [];
        const tileInputs = [];
        let pageGeometry = null;
        for (const tile of tiles.length ? tiles : [null]) {
          let inputBytes = preparedBytes;
          if (tile) {
            const tileScale = Math.min(
              1,
              RESUME_IMAGE_OCR_LIMITS.maxEdge / Math.max(tile.width, tile.height),
              Math.sqrt(RESUME_IMAGE_OCR_LIMITS.maxPixels / (tile.width * tile.height)),
            );
            const tileWidth = Math.max(1, Math.round(tile.width * tileScale));
            const tileHeight = Math.max(1, Math.round(tile.height * tileScale));
            inputBytes = await encodeCrop(decoded, tileWidth, tileHeight, tile);
          }
          tileInputs.push(inputBytes);
          const recognized = await worker.recognize(inputBytes, {}, {
            text: true,
            blocks: true,
          });
          if (!tile) pageGeometry = recognized?.data || null;
          tileResults.push({
            text: String(recognized?.data?.text || '').trim(),
            confidence: confidenceValue(recognized?.data?.confidence),
          });
        }
        let text = mergeTileTexts(tileResults.map(result => result.text))
          .slice(0, RESUME_IMAGE_OCR_LIMITS.maxTextCharsPerImage);
        // When the page was split into vertical reading tiles, run one full-page
        // pass to locate private name/contact lines in the original image frame.
        // Tile OCR geometry is crop-relative and cannot safely mask the full page.
        if (!pageGeometry) {
          const located = await worker.recognize(preparedBytes, {}, {
            text: true,
            blocks: true,
          });
          pageGeometry = located?.data || null;
        }
        const firstTileText = tileResults[0]?.text || '';
        if (!extractResumeProfileText(text).fullName &&
            /\b(?:resume|curriculum vitae|cv)\b/i.test(firstTileText.slice(0, 800)) &&
            typeof worker.setParameters === 'function') {
          // Sparse-text segmentation catches large, isolated names that the
          // normal page layout can skip when a resume header includes a photo.
          let headerText = '';
          try {
            await worker.setParameters({ tessedit_pageseg_mode: '11' });
            const header = await worker.recognize(tileInputs[0]);
            headerText = String(header?.data?.text || '').trim();
          } catch {
            // Keep the primary OCR result if the optional header pass fails.
          } finally {
            try {
              await worker.setParameters({ tessedit_pageseg_mode: '3' });
            } catch {
              // A failed reset is cleaned up with the worker below.
            }
          }
          const headerName = extractResumeProfileText(headerText).fullName;
          if (headerName) text = `Full Name: ${headerName}\n\n${text}`;
        }
        const confidenceWeight = tileResults.reduce((sum, result) => sum + result.text.length, 0);
        const confidence = confidenceWeight
          ? confidenceValue(tileResults.reduce((sum, result) =>
            sum + (result.confidence || 0) * result.text.length, 0) / confidenceWeight)
          : confidenceValue(tileResults.reduce((sum, result) => sum + (result.confidence || 0), 0) /
            Math.max(1, tileResults.length));
        const readable = text.length >= RESUME_IMAGE_OCR_LIMITS.minTextChars &&
          confidence !== null && confidence >= RESUME_IMAGE_OCR_LIMITS.minConfidence;
        if (hasUnlocatedSensitiveOcrContent(pageGeometry || {}, width, height)) {
          throw new Error('resume_ocr_sensitive_region_unlocated');
        }
        const redactionBoxes = findSensitiveImageRedactionBoxes(pageGeometry || {}, width, height);
        const redacted = await redactPreparedImage(preparedBytes, redactionBoxes, width, height, {
          decode, canvasApi, imageRedactor,
        });
        preparedBytes = redacted.bytes;
        results.push({
          status: readable ? 'readable' : text ? 'low_confidence' : 'no_text',
          text,
          confidence,
          width,
          height,
          redactionCount: redacted.redactionCount,
          preparedBytes,
        });
      } catch {
        results.push({ status: 'image_ocr_failed', text: '', confidence: null });
      }
    }
    return results;
  } finally {
    try {
      await worker.terminate();
    } catch {
      // OCR output is already complete; worker cleanup must not hide it.
    }
  }
}
