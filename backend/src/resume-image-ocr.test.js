import test from 'node:test';
import assert from 'node:assert/strict';

import { extractResumeProfileText } from './resume-profile-extractor.js';
import { extractResumeImageTexts, findSensitiveImageRedactionBoxes, hasUnlocatedSensitiveOcrContent, RESUME_IMAGE_OCR_LIMITS } from './resume-image-ocr.js';

function fakeWorkerFactory(recognize, calls = {}) {
  return async (language, oem, options) => {
    calls.language = language;
    calls.oem = oem;
    calls.options = options;
    return {
      recognize,
      async setParameters(parameters) {
        calls.parameterUpdates = [...(calls.parameterUpdates || []), parameters];
      },
      async terminate() { calls.terminated = true; },
    };
  };
}

test('sensitive OCR text without a reliable bounding box is marked unsafe', () => {
  assert.equal(hasUnlocatedSensitiveOcrContent({
    text: 'Name: Maria Sample',
    lines: [{ text: 'Name: Maria Sample', bbox: { x0: 10, y0: 10, x1: 180, y1: 32 } }],
    words: [],
  }, 300, 200), false);
  assert.equal(hasUnlocatedSensitiveOcrContent({
    text: 'Name: Maria Sample',
    lines: [{ text: 'Name: Maria Sample', bbox: null }],
    words: [],
  }, 300, 200), true);
  assert.equal(hasUnlocatedSensitiveOcrContent({
    text: 'Email: maria@example.com',
    lines: [],
    words: [],
  }, 300, 200), true);
});
test('Tesseract v7 nested blocks paragraphs lines and words are traversed for visual redaction', () => {
  const data = {
    text: 'Name: Maria Sample\nEmail: maria@example.com\nSkills: Microsoft Excel',
    blocks: [{
      paragraphs: [{
        lines: [{
          text: 'Name: Maria Sample',
          bbox: { x0: 10, y0: 10, x1: 190, y1: 32 },
          words: [{
            text: 'Name:',
            bbox: { x0: 10, y0: 10, x1: 55, y1: 32 },
          }, {
            text: 'Maria',
            bbox: { x0: 60, y0: 10, x1: 112, y1: 32 },
          }, {
            text: 'Sample',
            bbox: { x0: 116, y0: 10, x1: 180, y1: 32 },
          }],
        }, {
          text: 'Email: maria@example.com',
          bbox: { x0: 10, y0: 40, x1: 230, y1: 62 },
          words: [{
            text: 'Email:',
            bbox: { x0: 10, y0: 40, x1: 58, y1: 62 },
          }, {
            text: 'maria@example.com',
            bbox: { x0: 64, y0: 40, x1: 220, y1: 62 },
          }],
        }, {
          text: 'Skills: Microsoft Excel',
          bbox: { x0: 10, y0: 70, x1: 210, y1: 92 },
          words: [{
            text: 'Skills:',
            bbox: { x0: 10, y0: 70, x1: 62, y1: 92 },
          }, {
            text: 'Microsoft',
            bbox: { x0: 68, y0: 70, x1: 145, y1: 92 },
          }, {
            text: 'Excel',
            bbox: { x0: 150, y0: 70, x1: 200, y1: 92 },
          }],
        }],
      }],
    }],
  };

  assert.equal(hasUnlocatedSensitiveOcrContent(data, 300, 200), false);
  const boxes = findSensitiveImageRedactionBoxes(data, 300, 200);
  assert.ok(boxes.length >= 2);
  assert.ok(boxes.some((box) => box.x0 <= 7 && box.y0 <= 7 && box.y1 >= 35));
  assert.ok(boxes.every((box) =>
    box.x0 >= 0 && box.y0 >= 0 && box.x1 <= 300 && box.y1 <= 200));
  assert.equal(boxes.some((box) => box.y0 < 92 && box.y1 > 70), false);
});

test('Tesseract nested sensitive lines without bounding boxes fail closed', () => {
  const unsafe = {
    text: 'Name: Maria Sample\nSkills: Microsoft Excel',
    blocks: [{
      paragraphs: [{
        lines: [{
          text: 'Name: Maria Sample',
          bbox: null,
          words: [{ text: 'Maria', bbox: null }],
        }, {
          text: 'Skills: Microsoft Excel',
          bbox: { x0: 10, y0: 40, x1: 200, y1: 62 },
          words: [],
        }],
      }],
    }],
  };
  assert.equal(hasUnlocatedSensitiveOcrContent(unsafe, 300, 200), true);
  assert.deepEqual(findSensitiveImageRedactionBoxes(unsafe, 300, 200), []);
});
test('sensitive OCR labels and values produce bounded visual redaction boxes', () => {
  const boxes = findSensitiveImageRedactionBoxes({
    lines: [{
      text: 'Name: Maria Sample',
      bbox: { x0: 10, y0: 10, x1: 180, y1: 32 },
    }, {
      text: 'Email: maria@example.com',
      bbox: { x0: 10, y0: 40, x1: 210, y1: 62 },
    }],
    words: [{
      text: '09171234567',
      bbox: { x0: 20, y0: 75, x1: 110, y1: 91 },
    }],
  }, 300, 200);

  assert.equal(boxes.length, 3);
  assert.ok(boxes.every((box) =>
    box.x0 >= 0 && box.y0 >= 0 && box.x1 <= 300 && box.y1 <= 200 &&
    box.x1 > box.x0 && box.y1 > box.y0));
  assert.ok(boxes.some((box) => box.x0 <= 7 && box.y0 <= 7 && box.x1 >= 183));
});

test('OCR image bytes are masked before they are returned to a downstream reader', async () => {
  let redactorCalled = false;
  const result = await extractResumeImageTexts([
    { bytes: Buffer.from('original-image'), mimeType: 'image/jpeg' },
  ], {
    cachePath: 'unused-test-cache',
    imageDecoder: async () => ({ width: 1000, height: 1200 }),
    imageEncoder: async () => Buffer.from('prepared-image'),
    imageRedactor: async (bytes, boxes, width, height) => {
      redactorCalled = true;
      assert.equal(bytes.toString(), 'prepared-image');

      assert.ok(boxes.length > 0);
      assert.equal(width, 1000);
      assert.equal(height, 1200);
      return Buffer.from('masked-image');
    },
    workerFactory: fakeWorkerFactory(async () => ({
      data: {
        text: 'Professional summary includes customer service, retail work and Microsoft Excel experience.',
        confidence: 94,
        lines: [{
          text: 'Name: Maria Sample',
          bbox: { x0: 10, y0: 10, x1: 200, y1: 32 },
        }],
        words: [],
      },
    })),
  });

  assert.equal(redactorCalled, true);
  assert.equal(result[0].status, 'readable');
  assert.equal(result[0].redactionCount, 1);
  assert.equal(result[0].preparedBytes.toString(), 'masked-image');
});

test('OCR fails closed when a private field is detected but no image redactor is available', async () => {
  const result = await extractResumeImageTexts([
    { bytes: Buffer.from('original-image'), mimeType: 'image/jpeg' },
  ], {
    cachePath: 'unused-test-cache',
    imageDecoder: async () => ({ width: 1000, height: 1200 }),
    imageEncoder: async () => Buffer.from('prepared-image'),
    workerFactory: fakeWorkerFactory(async () => ({
      data: {
        text: 'Professional summary includes customer service, retail work and Microsoft Excel experience.',
        confidence: 94,
        lines: [{
          text: 'Name: Maria Sample',
          bbox: { x0: 10, y0: 10, x1: 200, y1: 32 },
        }],
      },
    })),
  });

  assert.equal(result[0].status, 'image_ocr_failed');
  assert.equal(result[0].preparedBytes, undefined);
});
test('resume image OCR returns independently transcribed text and confidence', async () => {
  const calls = {};
  const result = await extractResumeImageTexts([
    { bytes: Buffer.from('synthetic-image'), mimeType: 'image/jpeg' },
  ], {
    cachePath: 'unused-test-cache',
    imageDecoder: async () => ({ width: 2400, height: 3200 }),
    imageEncoder: async (_image, width, height) => {
      assert.equal(width, 2100);
      assert.equal(height, 2800);
      return Buffer.from('prepared-image');
    },
    workerFactory: fakeWorkerFactory(async (bytes, options, output) => {
      assert.equal(bytes.toString(), 'prepared-image');
      assert.deepEqual(options, {});
      assert.equal(output.text, true);
      return { data: { text: 'Data Entry, MS Excel, Bachelor of Science in Information Technology', confidence: 94.5 } };
    }, calls),
  });

  assert.equal(result.length, 1);
  assert.equal(result[0].status, 'readable');
  assert.equal(result[0].confidence, 94.5);
  assert.equal(result[0].preparedBytes.toString(), 'prepared-image');
  assert.match(result[0].text, /MS Excel/);
  assert.equal(calls.language, 'eng+fil');
  assert.equal(calls.terminated, true);
});

test('low-confidence and empty OCR results are never promoted as readable evidence', async () => {
  const result = await extractResumeImageTexts([
    { bytes: Buffer.from('image-one'), mimeType: 'image/jpeg' },
    { bytes: Buffer.from('image-two'), mimeType: 'image/png' },
  ], {
    cachePath: 'unused-test-cache',
    imageDecoder: async () => ({ width: 1000, height: 1000 }),
    imageEncoder: async () => Buffer.from('prepared'),
    workerFactory: fakeWorkerFactory(async () => {
      const current = resultIndex++;
      return current === 0
        ? { data: { text: 'This is readable text from the document.', confidence: 31 } }
        : { data: { text: '', confidence: 0 } };
    }),
  });
  assert.equal(result[0].status, 'low_confidence');
  assert.equal(result[1].status, 'no_text');
});

let resultIndex = 0;

test('image OCR rejects empty and oversized images before starting a worker', async () => {
  let workerStarted = false;
  await assert.rejects(() => extractResumeImageTexts([
    { bytes: Buffer.alloc(0), mimeType: 'image/jpeg' },
  ], { workerFactory: async () => { workerStarted = true; } }), /resume_ocr_image_size_invalid/);
  await assert.rejects(() => extractResumeImageTexts([
    { bytes: Buffer.alloc(RESUME_IMAGE_OCR_LIMITS.maxImageBytes + 1), mimeType: 'image/jpeg' },
  ], { workerFactory: async () => { workerStarted = true; } }), /resume_ocr_image_size_invalid/);
  assert.equal(workerStarted, false);
});

test('a single malformed image does not prevent OCR of other uploaded pages', async () => {
  let recognized = 0;
  const result = await extractResumeImageTexts([
    { bytes: Buffer.from('bad-image'), mimeType: 'image/jpeg' },
    { bytes: Buffer.from('good-image'), mimeType: 'image/jpeg' },
  ], {
    cachePath: 'unused-test-cache',
    imageDecoder: async (bytes) => {
      if (bytes.toString() === 'bad-image') throw new Error('invalid image');
      return { width: 1200, height: 1600 };
    },
    imageEncoder: async () => Buffer.from('prepared'),
    workerFactory: fakeWorkerFactory(async () => {
      recognized++;
      return { data: { text: 'Employment history and office administration experience.', confidence: 88 } };
    }),
  });
  assert.equal(result[0].status, 'image_ocr_failed');
  assert.equal(result[1].status, 'readable');
  assert.equal(recognized, 1);
});

test('very tall resume photos are OCRd in vertical crops and overlapping text is joined once', async () => {
  const cropSizes = [];
  const outputs = new Map([
    ['tile-0', 'JOSH LANDER FERRERA\nEXPERIENCE\nNorthstar Loop Technologies\nEDUCATION'],
    ['tile-2704', 'EDUCATION\nBachelor of Science\nSKILLS'],
    ['tile-5408', 'SKILLS\nMicrosoft Excel'],
  ]);
  const [result] = await extractResumeImageTexts([
    { bytes: Buffer.from('two-page-image'), mimeType: 'image/png' },
  ], {
    cachePath: 'unused-test-cache',
    imageDecoder: async () => ({ width: 2480, height: 7116 }),
    imageEncoder: async (_image, width, height, crop) => {
      if (!crop) return Buffer.from('preview');
      cropSizes.push({ width, height, ...crop });
      return Buffer.from('tile-' + crop.top);
    },
    workerFactory: fakeWorkerFactory(async bytes => ({
      data: { text: outputs.get(bytes.toString()) || '', confidence: 92 },
    })),
  });

  assert.equal(result.status, 'readable');
  assert.equal(cropSizes.length, 3);
  assert.ok(cropSizes.every(crop => crop.width === 2480 && crop.height <= 2800));
  assert.equal(result.preparedBytes.toString(), 'preview');
  assert.equal((result.text.match(/Northstar Loop Technologies/g) || []).length, 1);
  assert.equal((result.text.match(/EDUCATION/g) || []).length, 1);
  assert.equal((result.text.match(/SKILLS/g) || []).length, 1);
  assert.match(result.text, /Microsoft Excel/);
});

test('sparse header OCR recovers an all-caps resume name missed by normal layout OCR', async () => {
  const calls = {};
  let recognizeCount = 0;
  const [result] = await extractResumeImageTexts([
    { bytes: Buffer.from('resume-header'), mimeType: 'image/png' },
  ], {
    cachePath: 'unused-test-cache',
    imageDecoder: async () => ({ width: 2480, height: 3200 }),
    imageEncoder: async () => Buffer.from('prepared'),
    imageRedactor: async (bytes) => bytes,
    workerFactory: fakeWorkerFactory(async () => {
      recognizeCount++;
      return {
        data: recognizeCount === 1
          ? {
            text: 'FICTIONAL DEMO RESUME\nBusiness Operations Analyst | Analytics\nname@example.com',
            confidence: 94,
            lines: [{
              text: 'name@example.com',
              bbox: { x0: 50, y0: 220, x1: 360, y1: 260 },
            }],
          }
          : {
            text: 'FICTIONAL DEMO RESUME\nJOSH LANDER FERRERA\nBusiness Operations Analyst',
            confidence: 94,
          },
      };
    }, calls),
  });

  assert.equal(recognizeCount, 2);
  assert.deepEqual(calls.parameterUpdates, [
    { tessedit_pageseg_mode: '11' },
    { tessedit_pageseg_mode: '3' },
  ]);
  assert.equal(extractResumeProfileText(result.text).fullName, 'JOSH LANDER FERRERA');
});
