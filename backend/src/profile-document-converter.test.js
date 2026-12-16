import test from 'node:test';
import assert from 'node:assert/strict';
import { createCanvas } from '@napi-rs/canvas';
import { PDFDocument } from 'pdf-lib';
import { artifactMimeMatchesBytes } from '../server.js';
import { convertHeicToJpeg, extractRtfText, matchesDocumentExtension, renderTextDocumentPages } from './profile-document-converter.js';
import { normalizeProfilePageImages } from './jobkonek-profile-mcp.js';
import { reusableArtifact } from './profile-document-scope.js';
import { createHash } from 'node:crypto';
import { isAllowedMimeType } from './security.js';

const wordMime = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
const sample = 'Skills: Microsoft Excel';
const render = (name, bytes, pages = [1]) => renderTextDocumentPages({ fileName: name, bytes, pageNumbers: pages });

// A one-piece Word 97 compound document. Two regular 4096-byte streams
// contain the file information block, plain UTF-16 text and the piece table.
function syntheticDoc() {
  const buffer = Buffer.alloc(19 * 512);
  const header = buffer.subarray(0, 512);
  Buffer.from('d0cf11e0a1b11ae1', 'hex').copy(header);
  for (const [offset, value] of [[24,62],[26,3],[28,65534],[30,9],[32,6]]) header.writeUInt16LE(value, offset);
  header.writeUInt32LE(1, 44);
  header.writeUInt32LE(1, 48);
  header.writeUInt32LE(4096, 56);
  header.writeInt32LE(-2, 60);
  header.writeInt32LE(-2, 68);
  header.fill(255, 80);
  const fat = buffer.subarray(512, 1024);
  fat.fill(255);
  for (let i = 0; i < 18; i++) fat.writeInt32LE(i === 0 ? -3 : [1,9,17].includes(i) ? -2 : i + 1, i * 4);
  for (const [i, name] of ['Root Entry', 'WordDocument', '0Table'].entries()) {
    const entry = buffer.subarray(1024 + i * 128);
    entry.write(name, 'utf16le');
    entry.writeUInt16LE((name.length + 1) * 2, 64);
    entry[66] = i ? 2 : 5;
    entry[67] = 1;
    entry.writeInt32LE(i === 1 ? 2 : -1, 68);
    entry.writeInt32LE(-1, 72);
    entry.writeInt32LE(i ? -1 : 1, 76);
    entry.writeInt32LE([-2, 2, 10][i], 116);
    entry.writeUInt32LE(i ? 4096 : 0, 120);
  }
  const doc = buffer.subarray(1536, 5632);
  const table = buffer.subarray(5632);
  const content = sample + '\r';
  for (const [pos, val] of [[0,0xa5ec],[2,0xc1],[10,4],[32,14],[62,22],[152,93]]) doc.writeUInt16LE(val, pos);
  doc.writeUInt32LE(1024, 24);
  doc.writeUInt32LE(1024 + content.length * 2, 28);
  doc.writeUInt32LE(content.length, 0x4c);
  doc.writeUInt32LE(21, 0x1a6);
  doc.write(content, 1024, 'utf16le');
  table[0] = 2;
  table.writeUInt32LE(16, 1);
  table.writeUInt32LE(content.length, 9);
  table.writeUInt32LE(1024, 15);
  return buffer;
}

// Fixed single-paragraph .docx package, generated from the same synthetic text.
const docx = Buffer.from('UEsDBBQAAAAIAANDkF2sbhJangAAANwAAAATAAAAW0NvbnRlbnRfVHlwZXNdLnhtbF2PsQ7CMBBDf6XKitqrGBhQ24UdGPiBU3JtI5pLlBwF/p4EpA6Mlu1nubu9A6Xq5RZOvZpFwhEg6ZkcpsYH4uyMPjqULOMEAfUdJ4J92x5AexZiqaUw1NBdVorRGqquGOWMjnoFTx8NGK8fLiebTFPV6Vcry73CEBarUaxnWNn8bdZ+HK2mrV9oIXpNKVme3NJsjkPLu4KHoYPvqeEDUEsDBBQAAAAIAANDkF1hey9DiQAAAPIAAAALAAAAX3JlbHMvLnJlbHONzzsOAiEQBuCrEA6ws1pYGKCy2dZ4AQLDIy6PDBj19lJYrMbCcuaffH9GnHHVPZbcQqyNPdKam+Sh93oEaCZg0m0qFfNIXKGk+xjJQ9Xmqj3Cfp4PQFuDK7E12WIlp8XuOLs8K/5jF+eiwVMxt4S5/6j4uhiyJo9d8nshC/a9ngbLQQn4eFG9AFBLAwQUAAAACAADQ5BdbJWATIIAAACpAAAAEQAAAHdvcmQvZG9jdW1lbnQueG1sRc4xDsIwDAXQq0Q9AK4YGKKQjZGJE5QkbSPiOLKDUm5PUwaW92V96cumaU/ujSFXtWHKott1WGstGkDcGnCSE5WQ924mxqnuJy/QiH1hckEk5gUTnMfxAjjFPFjT9JP8p2fpcKfaxyumJFrdo2MSmqu6bS4kA73s8mE5/A3A/zn7BVBLAQIUAxQAAAAIAANDkF2sbhJangAAANwAAAATAAAAAAAAAAAAAACAAQAAAABbQ29udGVudF9UeXBlc10ueG1sUEsBAhQDFAAAAAgAA0OQXWF7L0OJAAAA8gAAAAsAAAAAAAAAAAAAAIABzwAAAF9yZWxzLy5yZWxzUEsBAhQDFAAAAAgAA0OQXWyVgEyCAAAAqQAAABEAAAAAAAAAAAAAAIABgQEAAHdvcmQvZG9jdW1lbnQueG1sUEsFBgAAAAADAAMAuQAAADICAAAAAA==', 'base64');
// Synthetic HEVC image containing only the word NSRP.
const heic = Buffer.from('AAAAGGZ0eXBoZWljAAAAAG1pZjFoZWljAAABK21ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAHBpY3QAAAAAAAAAAAAAAAAAAAAADnBpdG0AAAAAAAEAAAAeaWxvYwAAAABEAAABAAEAAAABAAABSwAAAYoAAAAjaWluZgAAAAAAAQAAABVpbmZlAgAAAAABAABodmMxAAAAAK9pcHJwAAAAkmlwY28AAAB2aHZjQwEBYAAAAJAAAAAAAB7wAPz9+PgAAA8DoAABABhAAQwB//8BYAAAAwCQAAADAAADAB6VmAmhAAEAKUIBAQFgAAADAJAAAAMAAAMAHqAQIFFllZpJMrwFoCAAAAMAIAAAAwMhogABAAdEAcFytCJAAAAAFGlzcGUAAAAAAAAAgAAAAFAAAAAVaXBtYQAAAAAAAAABAAECgQIAAAGSbWRhdAAAAYYoAa8dgGIdfzZSE/uODzGaGvxx1dUJfnlKVHw5JHOiIwpjLb4WX7AfCV4xqDBl7n/nKxbFGCASkaUHmNC0j+2MGyfLDjzwaztAvidiQlBd0sMwUMFfGMm06U7qOkMTGclPX0nKTjSA9B3mgAe6r3V73iNB+BIte4XHRPVxAv4XiGaDUIIhZskjt+qE7kSockS8XRUmCapyt38MhCuhSgB+LIwGhzDOb2qYrf5L2ZZoREZDPtz14TsSZCM0N7U8itndCTR3jKfxkMKgEPLoFLwjKX8IIw/OXxOAmZiWzlcaUjFvTiuDCBO/wVOnQQUNZQwY+FBdFYxQqaNhbH8Dg6yLIQ3vOpP7KyPjCGfHaxPqw2T7dtYDwpYBWI/s4wePEiuvCTtkmJt0q+xjSH3FEU7zTTBhegKkIwyNDUYQCRMBns+4qsAdeoxm/tzZlOB/FE1OCyArIpuc5Rxv6Qi/DVL3Mtq4tKef5jCSPgMsZdO2xIMIIN9FlHNezlR77MiEOQnTpiVzHeE=', 'base64');

test('each text/Office format yields a readable page image', async t => {
  for (const [name, mime, bytes] of [
    ['resume.txt', 'text/plain', Buffer.from(sample)],
    ['resume.RTF', 'application/rtf', Buffer.from('{\\rtf1 ' + sample + '}')],
    ['resume.docx', wordMime, docx],
    ['resume.doc', 'application/msword', syntheticDoc()],
  ]) await t.test(name, async () => {
    assert.ok(matchesDocumentExtension(name, mime));
    assert.ok(artifactMimeMatchesBytes(bytes, mime));
    const result = await render(name, bytes, [1, 2, 3]);
    assert.equal(result.pages.length, 1);
    assert.equal(result.pageCount, 1);
    assert.equal(result.pages[0].image.readUInt16BE(0), 0xffd8);
  });
});

test('RTF strips hidden text, rejects truncated inputs and limits requested pages', async () => {
  assert.equal(extractRtfText('{\\rtf1{\\fonttbl hidden}{\\v private}Jos\\u233?}'), 'José');
  for (const name of ['bad.rtf', 'bad.doc', 'bad.docx', 'bad.txt']) {
    await assert.rejects(render(name, Buffer.from([0, 1, 2, 3])), { code: 'unreadable_document' });
  }
  await assert.rejects(render('bad.pdf', Buffer.from('txt')), { code: 'unsupported_profile_document_type' });
  await assert.rejects(render('resume.txt', Buffer.from(sample), [2]), { code: 'page_out_of_range' });
  await assert.rejects(render('resume.txt', Buffer.from(sample), [1, 2, 3, 4]), TypeError);
  const result = await render('resume.txt', Buffer.from((sample + '\n').repeat(90)), [1, 2]);
  assert.equal(result.pages.length, 2);
});

test('synthetic HEIC retains the original hash and converts only for reading', async () => {
  const stored = Buffer.from(heic);
  for (const extension of ['heic', 'heif']) {
    assert.ok(artifactMimeMatchesBytes(heic, 'image/' + extension));
    assert.ok(matchesDocumentExtension('scan.' + extension, 'image/heic'));
  }
  const converted = await convertHeicToJpeg(heic);
  assert.equal(converted.readUInt16BE(0), 0xffd8);
  assert.deepEqual(heic, stored);
  for (let length = 0; length < 16; length++) {
    const truncated = heic.subarray(0, length);
    assert.equal(artifactMimeMatchesBytes(truncated, 'image/heic'), false);
    await assert.rejects(convertHeicToJpeg(truncated), { code: 'invalid_heic_file' });
  }
});

test('PDF and image signatures agree with accepted file types', async () => {
  const pdf = await PDFDocument.create();
  pdf.addPage();
  assert.ok(artifactMimeMatchesBytes(Buffer.from(await pdf.save()), 'application/pdf'));
  assert.ok(matchesDocumentExtension('resume.PDF', 'application/pdf'));
  const canvas = createCanvas(360, 160);
  canvas.getContext('2d').fillText(sample, 15, 80);
  for (const ext of ['png', 'jpg', 'jpeg', 'webp']) {
    const mimeType = 'image/' + (ext === 'jpg' ? 'jpeg' : ext);
    const bytes = canvas.toBuffer(mimeType);
    assert.ok(isAllowedMimeType(mimeType));
    assert.ok(matchesDocumentExtension('scan.' + ext, mimeType));
    assert.ok(artifactMimeMatchesBytes(bytes, mimeType));
    const [page] = await normalizeProfilePageImages([{ bytes, mimeType }]);
    assert.equal(page.image.readUInt16BE(0), 0xffd8);
    assert.equal(artifactMimeMatchesBytes(bytes, 'application/pdf'), false);
    assert.equal(matchesDocumentExtension('scan.pdf', mimeType), false);
  }
  assert.equal(matchesDocumentExtension('resume.pdf.exe', 'application/pdf'), false);
  assert.equal(artifactMimeMatchesBytes(Buffer.from('%PDF-1.4'), 'text/plain'), false);
});

test('HEIC retries reuse only the latest owner-scoped original in the same document family', async () => {
  const hash = createHash('sha256').update(heic).digest('hex');
  let recent = { _id: 'a', metadata: { contentSha256: hash }, length: heic.length };
  const files = { findOne: async (filter, { sort }) => {
    assert.equal(filter['metadata.ownerUid'], 'owner');
    assert.ok(filter['metadata.category'].$in.includes('resume_upload'));
    assert.ok(!filter['metadata.category'].$in.includes('nsrp_form'));
    assert.deepEqual(sort, { uploadDate: -1, _id: -1 });
    return recent;
  } };
  const retry = () => reusableArtifact(files, 'owner', 'resume_upload', hash, heic.length);
  assert.equal((await retry())._id, 'a');
  recent = { ...recent, length: heic.length + 50 };
  assert.equal(await retry(), null);
  recent = { _id: 'b', metadata: { contentSha256: 'different' }, length: heic.length };
  assert.equal(await retry(), null);
});
