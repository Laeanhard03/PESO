import { TextDecoder } from 'node:util';
import { createCanvas } from '@napi-rs/canvas';
import mammoth from 'mammoth';
import yauzl from 'yauzl';
import WordExtractor from 'word-extractor';

const MAX_DOCUMENT_TEXT_CHARS = 120_000;
const MAX_TEXT_PAGES = 60;
const PAGE_WIDTH = 1240;
const PAGE_HEIGHT = 1600;
const PAGE_MARGIN = 82;

const LINE_HEIGHT = 30;
const PAGE_LINE_COUNT = Math.floor((PAGE_HEIGHT - 2 * PAGE_MARGIN) / LINE_HEIGHT);

export function matchesDocumentExtension(name, mime) {
  const ext = String(name || '').toLowerCase().match(/\.([a-z0-9]+)$/)?.[1];
  const type = {
    pdf: 'application/pdf', doc: 'application/msword', txt: 'text/plain',
    docx: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp',
    gif: 'image/gif', bmp: 'image/bmp', rtf: 'application/rtf',
    heic: 'image/heic', heif: 'image/heif',
  }[ext];
  return Boolean(type && (type === mime || (ext === 'rtf' && mime === 'text/rtf') ||
    (['heic', 'heif'].includes(ext) && ['image/heic', 'image/heif'].includes(mime))));
}

function unreadable() {
  return Object.assign(new Error('unreadable_document'), { code: 'unreadable_document', status: 415 });
}

// Bound expansion before the Office parser opens the package. Validate each
// decompressed size and reject encrypted, macro-enabled and ambiguous entries.
async function validateWordPackage(bytes) {
  const zip = await new Promise((resolve, reject) => {
    yauzl.fromBuffer(bytes, { lazyEntries: true, validateEntrySizes: true },
      (error, file) => error ? reject(error) : resolve(file));
  });
  try {
    if (zip.entryCount > 512) throw unreadable();
    const names = new Set();
    let size = 0;
    for await (const entry of zip.eachEntry()) {
      size += entry.uncompressedSize;
      if (size > 32 * 1024 * 1024 || entry.uncompressedSize > 12 * 1024 * 1024 ||
          entry.isEncrypted() || names.has(entry.fileName) || /vbaProject\.bin$/i.test(entry.fileName)) {
        throw unreadable();
      }
      names.add(entry.fileName);
      const stream = await new Promise((resolve, reject) => {
        zip.openReadStream(entry, (error, input) => error ? reject(error) : resolve(input));
      });
      for await (const chunk of stream) {
        if (!chunk.length) continue;
      }
    }
    if (!names.has('[Content_Types].xml') || !names.has('word/document.xml')) throw unreadable();
  } finally { zip.close(); }
}

function normalizeText(value) {
  if (String(value || '').length > MAX_DOCUMENT_TEXT_CHARS) throw unreadable();
  return String(value || '')
    .replace(/\u0000/g, '')
    .replace(/\r\n?/g, '\n')
    .replace(/[\t\f\v ]+/g, ' ')
    .replace(/\n[ ]+/g, '\n')
    .trim()
    .slice(0, MAX_DOCUMENT_TEXT_CHARS);
}

function decodeTextDocument(bytes) {
  try {
    return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  } catch {
    return new TextDecoder('windows-1252').decode(bytes);
  }
}

/** Convert common RTF controls and escaped bytes into safe plain text. */
export function extractRtfText(input) {
  const source = Buffer.isBuffer(input) ? input.toString('latin1') : String(input || '');
  if (!/^\s*\{\\rtf\d/i.test(source)) throw unreadable();
  const groupStack = [];
  let skipGroup = false;
  let hidden = false;
  let unicodeFallback = 1;
  let skipFallback = 0;
  let output = '';
  const append = (value) => {
    if (!skipGroup && !hidden && skipFallback <= 0) output += value;
  };
  const destinations = new Set([
    'fonttbl', 'colortbl', 'stylesheet', 'info', 'pict', 'object', 'header',
    'headerl', 'headerr', 'footer', 'footerl', 'footerr', 'annotation',
    'xmlnstbl', 'listtable', 'listoverridetable', 'generator', 'datastore',
  ]);

  for (let i = 0; i < source.length && output.length < MAX_DOCUMENT_TEXT_CHARS; i += 1) {
    const char = source[i];
    if (char === '{') {
      if (groupStack.length >= 128) throw unreadable();
      groupStack.push({ skipGroup, hidden, unicodeFallback });
      continue;
    }
    if (char === '}') {
      const previous = groupStack.pop();
      if (!previous) throw unreadable();
      ({ skipGroup, hidden, unicodeFallback } = previous);
      continue;
    }
    if (char !== '\\') {
      if (skipFallback > 0) { skipFallback -= 1; continue; }
      if (!skipGroup && !hidden && (char === '\n' || char === '\r')) continue;
      append(char);
      continue;
    }

    const next = source[i + 1];
    if (next === undefined) break;
    if (['\\', '{', '}'].includes(next)) {
      append(next);
      i += 1;
      if (skipFallback > 0) skipFallback -= 1;
      continue;
    }
    if (next === "'") {
      const hex = source.slice(i + 2, i + 4);
      if (/^[0-9a-f]{2}$/i.test(hex)) {
        const byte = Buffer.from([parseInt(hex, 16)]);
        append(new TextDecoder('windows-1252').decode(byte));
        i += 3;
        if (skipFallback > 0) skipFallback -= 1;
      } else i += 1;
      continue;
    }
    if (!/[a-z]/i.test(next)) {
      if (next === '*') {
        skipGroup = true;
        i += 1;
      } else if (next === '~') { append('\u00a0'); i += 1; }
      else if (next === '_') { append('\u2011'); i += 1; }
      else if (next === '-') { i += 1; }
      else if (next === '\n' || next === '\r') { i += 1; }
      else { i += 1; }
      continue;
    }

    let end = i + 1;
    while (end < source.length && /[a-z]/i.test(source[end])) end += 1;
    const word = source.slice(i + 1, end).toLowerCase();
    const numberStart = end;
    if (source[end] === '-') end += 1;
    while (end < source.length && /\d/.test(source[end])) end += 1;
    const hasNumber = end > numberStart;
    const numeric = hasNumber ? Number(source.slice(numberStart, end)) : null;
    if (source[end] === ' ') end += 1;
    i = end - 1;

    if (destinations.has(word)) { skipGroup = true; continue; }
    if (word === 'v') { hidden = numeric !== 0; continue; }
    if (word === 'uc' && Number.isInteger(numeric) && numeric >= 0 && numeric <= 16) {
      unicodeFallback = numeric;
      continue;
    }
    if (word === 'u' && Number.isInteger(numeric)) {
      append(String.fromCharCode(numeric & 0xffff));
      skipFallback = unicodeFallback;
      continue;
    }
    if (word === 'bin' && Number.isInteger(numeric) && numeric > 0) {
      i = Math.min(source.length - 1, i + numeric);
      continue;
    }
    if (['par', 'line', 'row', 'page'].includes(word)) { append('\n'); continue; }
    if (word === 'tab') { append('\t'); continue; }
    if (word === 'emdash') { append('\u2014'); continue; }
    if (word === 'endash') { append('\u2013'); continue; }
    if (word === 'bullet') { append('\u2022'); continue; }
  }
  if (groupStack.length || output.length >= MAX_DOCUMENT_TEXT_CHARS) throw unreadable();
  return normalizeText(output);
}

function wrapTextLines(text, context, maxWidth) {
  const lines = [];
  for (const paragraph of String(text || '').split('\n')) {
    if (!paragraph) { lines.push(''); continue; }
    let line = '';
    for (const word of paragraph.split(/\s+/)) {
      const candidate = line ? line + ' ' + word : word;
      if (line && context.measureText(candidate).width > maxWidth) {
        lines.push(line);
        line = '';
      }
      if (context.measureText(word).width <= maxWidth) {
        line = line ? line + ' ' + word : word;
        continue;
      }
      let part = '';
      for (const character of word) {
        if (part && context.measureText(part + character).width > maxWidth) {
          lines.push(part);
          part = '';
        }
        part += character;
      }
      line = part;
    }
    if (line) lines.push(line);
  }
  return lines;
}

async function extractText(bytes, extension) {
  if (extension === '.txt') {
    const text = decodeTextDocument(bytes);
    if (/[\x00-\x08\x0b\x0e-\x1f]/.test(text)) throw unreadable();
    return text;
  }
  if (extension === '.rtf') return extractRtfText(bytes);
  if (extension === '.docx') {
    await validateWordPackage(bytes);
    const result = await mammoth.extractRawText({ buffer: bytes }, { externalFileAccess: false });
    return result.value;
  }
  if (extension === '.doc') {
    const document = await new WordExtractor().extract(bytes);
    return document.getBody();
  }
  throw Object.assign(new Error('unsupported_profile_document_type'), { code: 'unsupported_profile_document_type' });
}

export async function renderTextDocumentPages({ bytes, fileName, pageNumbers } = {}) {
  if (!Buffer.isBuffer(bytes) || !Array.isArray(pageNumbers) || pageNumbers.length < 1 || pageNumbers.length > 3) {
    throw new TypeError('Document bytes and one to three page numbers are required.');
  }
  const extension = String(fileName || '').split('.').at(-1)?.toLowerCase();
  const normalizedExtension = extension ? '.' + extension : '';
  if (!bytes.length || bytes.length > 20 * 1024 * 1024) throw unreadable();
  let text;
  try { text = normalizeText(await extractText(bytes, normalizedExtension)); }
  catch (error) {
    if (error.code === 'unsupported_profile_document_type') throw error;
    throw unreadable();
  }
  if (!text) throw Object.assign(new Error('unreadable_document'), { code: 'unreadable_document' });

  const measuring = createCanvas(2, 2).getContext('2d');
  measuring.font = '22px Arial';
  const lines = wrapTextLines(text, measuring, PAGE_WIDTH - 2 * PAGE_MARGIN);
  const pageCount = Math.max(1, Math.ceil(lines.length / PAGE_LINE_COUNT));
  if (pageCount > MAX_TEXT_PAGES) {
    throw Object.assign(new Error('page_limit_reached'), { code: 'page_limit_reached' });
  }

  if (pageNumbers.some(number => !Number.isInteger(number) || number < 1 || number > MAX_TEXT_PAGES) ||
      pageNumbers[0] > pageCount) {
    throw Object.assign(new Error('page_out_of_range'), { code: 'page_out_of_range' });
  }
  const pages = [];
  for (const pageNumber of pageNumbers.filter(number => number <= pageCount)) {
    const canvas = createCanvas(PAGE_WIDTH, PAGE_HEIGHT);
    const context = canvas.getContext('2d');
    context.fillStyle = '#fff';
    context.fillRect(0, 0, PAGE_WIDTH, PAGE_HEIGHT);
    context.fillStyle = '#17212b';
    context.font = '22px Arial';
    context.textBaseline = 'top';
    const start = (pageNumber - 1) * PAGE_LINE_COUNT;
    const pageLines = lines.slice(start, start + PAGE_LINE_COUNT);
    pageLines.forEach((line, index) => {
      context.fillText(line, PAGE_MARGIN, PAGE_MARGIN + index * LINE_HEIGHT, PAGE_WIDTH - 2 * PAGE_MARGIN);
    });
    context.fillStyle = '#687785';
    context.font = '16px Arial';
    context.fillText('Converted document page ' + pageNumber + ' of ' + pageCount, PAGE_MARGIN, PAGE_HEIGHT - PAGE_MARGIN + 10);
    pages.push({ pageNumber, pageCount, image: canvas.toBuffer('image/jpeg', 88), mimeType: 'image/jpeg' });
  }
  return { pageCount, pages, sourceFormat: normalizedExtension.slice(1) };
}

export async function convertHeicToJpeg(bytes) {
  if (!Buffer.isBuffer(bytes) || bytes.length < 16 ||
      bytes.subarray(4, 8).toString('ascii') !== 'ftyp') {
    throw Object.assign(new Error('invalid_heic_file'), { code: 'invalid_heic_file' });
  }
  const module = await import('heic-convert');
  const convert = module.default || module;
  try {
    const jpeg = await convert({ buffer: bytes, format: 'JPEG', quality: 0.88 });
    return Buffer.from(jpeg);
  } catch { throw unreadable(); }
}

export const PROFILE_DOCUMENT_CONVERTER_LIMITS = Object.freeze({
  maxDocumentTextChars: MAX_DOCUMENT_TEXT_CHARS,
  maxTextPages: MAX_TEXT_PAGES,
  pageLineCount: PAGE_LINE_COUNT,
});
