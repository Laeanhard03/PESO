import { extractPdfPages } from './public-pdf-ingestion.js';
import { ocrScannedPdfPages } from './public-pdf-extraction.js';

export const APPLICANT_PDF_READER_LIMITS = Object.freeze({
  maxPages: 25,
  minNativeTextChars: 120,
  maxTextCharsPerPage: 14_000,
  maxPromptChars: 70_000,
  minEvidenceChars: 24,
  minOcrConfidence: 65,
});

function normalizeText(value) {
  return String(value || '')
    .replace(/\u0000/g, ' ')
    .replace(/[\t\f\v ]+/g, ' ')
    .replace(/ *\n */g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

function pageText(page) {
  return normalizeText(page?.text).slice(0, APPLICANT_PDF_READER_LIMITS.maxTextCharsPerPage);
}

function totalCharacters(pages) {
  return (Array.isArray(pages) ? pages : []).reduce((sum, page) => sum + pageText(page).length, 0);
}

function nativePdfText(pages) {
  return (Array.isArray(pages) ? pages : []).map(pageText).filter(Boolean)
    .join('\n').slice(0, 100_000);
}

function safeErrorCode(error) {
  const code = String(error?.code || 'pdf_read_failed');
  return /^[a-z0-9_]{1,64}$/i.test(code) ? code : 'pdf_read_failed';
}

function formatPages(pages, method) {
  const sections = [];
  for (const page of Array.isArray(pages) ? pages : []) {
    const text = pageText(page);
    if (!text) continue;
    const pageNumber = Number.isInteger(page?.pageNumber) && page.pageNumber > 0
      ? page.pageNumber
      : sections.length + 1;
    const confidence = Number(page?.ocrConfidence);
    const confidenceLabel = method === 'pdf_ocr' && Number.isFinite(confidence)
      ? `; OCR confidence ${Math.round(confidence)}%`
      : '';
    sections.push({
      pageNumber,
      text,
      confidence: Number.isFinite(confidence) ? confidence : null,
      promptText: `Page ${pageNumber}${confidenceLabel}:\n${text}`,
    });
  }
  return sections;
}

function summarize(pages, method, nativeCharacters, errorCode = null) {
  const sections = formatPages(pages, method);
  const promptText = sections.map((page) => page.promptText).join('\n\n')
    .slice(0, APPLICANT_PDF_READER_LIMITS.maxPromptChars);
  const nativeText = method === 'pdf_text' || method === 'pdf_text_partial';
  const weakOcrPage = method === 'pdf_ocr' && sections.some((page) =>
    page.text.length >= APPLICANT_PDF_READER_LIMITS.minEvidenceChars &&
    (page.confidence === null || page.confidence < APPLICANT_PDF_READER_LIMITS.minOcrConfidence));
  const evidencePages = sections.filter((page) => nativeText ||
    (page.text.length >= APPLICANT_PDF_READER_LIMITS.minEvidenceChars &&
      page.confidence !== null && page.confidence >= APPLICANT_PDF_READER_LIMITS.minOcrConfidence));
  const evidenceText = evidencePages.map((page) =>
    `PDF page ${page.pageNumber}: ${page.text}`).join('\n\n')
    .slice(0, APPLICANT_PDF_READER_LIMITS.maxPromptChars);
  const evidenceCharacters = evidenceText.trim().length;
  const readable = evidenceCharacters >= APPLICANT_PDF_READER_LIMITS.minEvidenceChars;
  const confidencePages = sections.filter((page) => page.confidence !== null);
  return {
    method,
    status: readable ? 'readable' : promptText ? 'low_confidence' : 'unreadable',
    pageCount: Array.isArray(pages) ? pages.length : 0,
    nativeTextCharacters: nativeCharacters,
    textCharacters: promptText.length,
    evidenceCharacters,
    averageOcrConfidence: method === 'pdf_ocr' && confidencePages.length
      ? Math.round(confidencePages.reduce((sum, page) => sum + page.confidence, 0) /
        confidencePages.length)
      : null,
    visualFallback: !readable || weakOcrPage,
    promptText,
    evidenceText,
    verifiedPages: evidencePages.map(({ pageNumber, text }) => ({ pageNumber, text })),
    ...(errorCode ? { errorCode } : {}),
  };
}

/**
 * Read an applicant PDF locally: extract its embedded text first, then OCR
 * scanned or text-poor pages. Raw PDF bytes remain available to the caller for
 * a visual-model fallback when the local text is missing or weak.
 */
export async function readApplicantPdf(pdfBytes, {
  textExtractor = extractPdfPages,
  ocrExtractor = ocrScannedPdfPages,
  maxPages = APPLICANT_PDF_READER_LIMITS.maxPages,
  minNativeTextChars = APPLICANT_PDF_READER_LIMITS.minNativeTextChars,
} = {}) {
  let nativePages = [];
  try {
    nativePages = await textExtractor(pdfBytes, { maxPages });
  } catch (error) {
    return {
      ...summarize([], 'pdf_unreadable', 0, safeErrorCode(error)),
      nativeTextEvidence: '',
    };
  }

  const nativeCharacters = totalCharacters(nativePages);
  const nativeTextEvidence = nativePdfText(nativePages);
  if (nativeCharacters >= minNativeTextChars) {
    const result = summarize(nativePages, 'pdf_text', nativeCharacters);
    return { ...result, nativeTextEvidence };
  }

  try {
    const ocrPages = await ocrExtractor(pdfBytes, { maxPages });
    const result = summarize(ocrPages, 'pdf_ocr', nativeCharacters);
    if (result.promptText || result.evidenceText) {
      return { ...result, nativeTextEvidence };
    }
    const partial = summarize(nativePages, 'pdf_text_partial', nativeCharacters);
    return { ...partial, nativeTextEvidence };
  } catch (error) {
    const partial = summarize(nativePages, 'pdf_text_partial', nativeCharacters, safeErrorCode(error));
    if (partial.promptText || partial.evidenceText) {
      return { ...partial, visualFallback: true, nativeTextEvidence };
    }
    return {
      ...summarize([], 'pdf_unreadable', nativeCharacters, safeErrorCode(error)),
      nativeTextEvidence: '',
    };
  }
}

const JOB_RELEVANT_LABEL = /\b(skill|training|education|educational|course|school|college|university|vocational|tesda|experience|employment|occupation|work history|employment history|certification|certificate|qualification|professional|position held|job title|computer|software|degree|seminar|graduate|previous work)\b/i;
const PRIVATE_LABEL = /\b(first name|last name|middle name|full name|birth|dob|age|gender|sex|civil status|marital|religion|nationality|ethnicity|disability|pwd|email|phone|mobile|contact|address|barangay|postcode|zip code|tin|sss|gsis|philhealth|pag.?ibig|umid|passport|voter|national id|government id|household|father|mother|spouse|license number|licence number|license code|driver.?s? license|bank|account number|password|signature)\b/i;
const PRIVATE_VALUE = /\b\d{8,}\b|(?:\+?\d[\d\s().-]{8,}\d)|[\w.+-]+@[\w.-]+\.[a-z]{2,}/i;

/** Keep only labeled job-related NSRP lines; never return identifying fields. */
export function extractSafeNsrpPdfEvidence(reading) {
  const lines = [];
  const seen = new Set();
  for (const page of Array.isArray(reading?.verifiedPages) ? reading.verifiedPages : []) {
    for (const line of String(page?.text || '').split(/[\r\n]+/)) {
      const separator = line.indexOf(':');
      if (separator <= 0 || separator > 120) continue;
      const label = line.slice(0, separator).trim().replace(/\s+/g, ' ');
      const value = line.slice(separator + 1).trim().replace(/\s+/g, ' ');
      if (!label || !value || value.length > 600 ||
          !JOB_RELEVANT_LABEL.test(label) || PRIVATE_LABEL.test(label) ||
          PRIVATE_LABEL.test(value) || PRIVATE_VALUE.test(value)) continue;
      const evidence = `NSRP PDF page ${page.pageNumber} — ${label}: ${value}`;
      const key = evidence.toLowerCase();
      if (!seen.has(key)) {
        seen.add(key);
        lines.push(evidence);
      }
      if (lines.length >= 40) return lines.join('\n').slice(0, 8_500);
    }
  }
  return lines.join('\n').slice(0, 8_500);
}
