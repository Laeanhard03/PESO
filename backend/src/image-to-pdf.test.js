import test from 'node:test';
import assert from 'node:assert/strict';
import { createCanvas } from '@napi-rs/canvas';
import { imageToPdf, pdfFileName } from './image-to-pdf.js';

test('a PNG resume photo becomes a one-page PDF that pdf.js can open', async () => {
  const canvas = createCanvas(300, 420);
  const context = canvas.getContext('2d');
  context.fillStyle = '#123456';
  context.fillRect(10, 10, 200, 100);
  const pdf = await imageToPdf(canvas.toBuffer('image/png'));
  assert.equal(pdf.subarray(0, 5).toString('latin1'), '%PDF-');
  const pdfjs = await import('pdfjs-dist/legacy/build/pdf.mjs');
  const doc = await pdfjs.getDocument({ data: new Uint8Array(pdf), isEvalSupported: false }).promise;
  assert.equal(doc.numPages, 1);
  const page = await doc.getPage(1);
  const [, , width, height] = page.view;
  assert.ok(height > width, 'portrait photo gives a portrait page');
  await doc.destroy();
});

test('a JPEG landscape photo gives a landscape page; names end in .pdf', async () => {
  const canvas = createCanvas(800, 400);
  const pdf = await imageToPdf(canvas.toBuffer('image/jpeg', 90));
  const pdfjs = await import('pdfjs-dist/legacy/build/pdf.mjs');
  const doc = await pdfjs.getDocument({ data: new Uint8Array(pdf), isEvalSupported: false }).promise;
  const [, , width, height] = (await doc.getPage(1)).view;
  assert.ok(width > height);
  await doc.destroy();
  assert.equal(pdfFileName('My Resume.PNG'), 'My Resume.pdf');
  assert.equal(pdfFileName(''), 'resume.pdf');
});

test('bytes that are not an image are rejected', async () => {
  await assert.rejects(() => imageToPdf(Buffer.from('not an image')));
});
