import assert from 'node:assert/strict';
import test from 'node:test';
import { sanitizeLandingSiteContent } from './landing-site-content.js';

test('accepts safe HTTPS gallery and partner items and returns only allowed fields', () => {
  const result = sanitizeLandingSiteContent({
    gallery: [{ id: 'job-fair-1', title: 'Job Fair', imageUrl: 'https://cdn.example.org/job-fair.jpg', caption: 'PESO activity', ignored: 'drop me' }],
    partners: [{ id: 'partner-1', name: 'Example Employer', logoUrl: 'https://cdn.example.org/logo.png', websiteUrl: 'https://employer.example.org', ignored: true }],
  });
  assert.deepEqual(result.gallery[0], {
    id: 'job-fair-1', title: 'Job Fair',
    imageUrl: 'https://cdn.example.org/job-fair.jpg', caption: 'PESO activity',
  });
  assert.deepEqual(result.partners[0], {
    id: 'partner-1', name: 'Example Employer',
    logoUrl: 'https://cdn.example.org/logo.png',
    websiteUrl: 'https://employer.example.org/',
  });
});

test('rejects HTTP, data URLs, credentials and invalid website URLs', () => {
  for (const imageUrl of [
    'http://cdn.example.org/photo.jpg',
    'data:image/png;base64,AAAA',
    'javascript:alert(1)',
    'https://user:pass@cdn.example.org/photo.jpg',
    'not a url',
  ]) {
    assert.throws(() => sanitizeLandingSiteContent({
      gallery: [{ title: 'Bad', imageUrl }], partners: [],
    }), /HTTPS/);
  }
  assert.throws(() => sanitizeLandingSiteContent({
    gallery: [], partners: [{ name: 'Partner', logoUrl: 'https://cdn.example.org/logo.png', websiteUrl: 'http://example.org' }],
  }), /website URLs/);
});

test('rejects missing labels, malformed lists and item counts above the limit', () => {
  assert.throws(() => sanitizeLandingSiteContent({ gallery: 'not a list', partners: [] }), /must be a list/);
  assert.throws(() => sanitizeLandingSiteContent({
    gallery: [{ title: '', imageUrl: 'https://cdn.example.org/photo.jpg' }], partners: [],
  }), /needs a title/);
  assert.throws(() => sanitizeLandingSiteContent({
    gallery: Array.from({ length: 31 }, (_, i) => ({ title: String(i), imageUrl: 'https://cdn.example.org/photo.jpg' })),
    partners: [],
  }), /at most 30/);
});

test('empty lists intentionally restore the bundled public content', () => {
  assert.deepEqual(sanitizeLandingSiteContent({ gallery: [], partners: [] }), { gallery: [], partners: [], events: [], galleryConfigured: false, partnersConfigured: false });
});

test('bundled gallery photo links are accepted and deleting all can remain empty', () => {
  const gallery = [{id:'bundled-0', title:'Recruitment', imageUrl:'asset:lib/assets/peso_gallery/peso_local_recruitment_one.jpg', caption:''}];
  assert.deepEqual(sanitizeLandingSiteContent({gallery,partners:[]}).gallery[0],gallery[0]);
  assert.equal(sanitizeLandingSiteContent({gallery:[],partners:[],galleryConfigured:true}).galleryConfigured,true);
  assert.throws(() => sanitizeLandingSiteContent({gallery:[{title:'Unsafe',imageUrl:'asset:lib/assets/secret.jpg'}],partners:[]}),/URLs/);
});


test('bundled employer logos support individual edits and deletion without restoring defaults', () => {
  const logoUrl = 'asset:lib/assets/peso_partners/JOLLIBEE LOGO.png';
  const entry = { id: 'bundled-partner-0', name: 'Jollibee', logoUrl, websiteUrl: '' };
  const result = sanitizeLandingSiteContent({ gallery: [], partners: [entry] });
  assert.deepEqual(result.partners[0], entry);
  assert.equal(result.partnersConfigured, true);
  const cleared = sanitizeLandingSiteContent({
    gallery: [], partners: [], partnersConfigured: true,
  });
  assert.equal(cleared.partnersConfigured, true);
  assert.deepEqual(cleared.partners, []);
  for (const bad of ['asset:lib/assets/secret.jpg', 'asset:lib/assets/peso_partners/../secrets.png']) {
    assert.throws(() => sanitizeLandingSiteContent({
      gallery: [], partners: [{ name: 'Invalid', logoUrl: bad }],
    }), /HTTPS/);
  }
});

test('accepts and sanitizes PESO events with valid calendar dates', () => {
  const result = sanitizeLandingSiteContent({
    gallery: [],
    partners: [],
    events: [{
      id: 'job-fair-2026',
      title: 'Community Job Fair',
      date: '2026-12-04',
      time: '8:00 AM - 5:00 PM',
      venue: 'Municipal Covered Court',
      description: 'Bring an updated resume.',
      ignored: 'drop me',
    }],
  });
  assert.deepEqual(result.events[0], {
    id: 'job-fair-2026',
    title: 'Community Job Fair',
    date: '2026-12-04',
    time: '8:00 AM - 5:00 PM',
    venue: 'Municipal Covered Court',
    description: 'Bring an updated resume.',
  });
});

test('rejects events without a title, valid date, or within the allowed count', () => {
  assert.throws(() => sanitizeLandingSiteContent({
    gallery: [], partners: [], events: [{ title: 'Job Fair', date: '2026-02-30' }],
  }), /valid YYYY-MM-DD date/);
  assert.throws(() => sanitizeLandingSiteContent({
    gallery: [], partners: [], events: [{ title: '', date: '2026-02-28' }],
  }), /needs a title/);
  assert.throws(() => sanitizeLandingSiteContent({
    gallery: [], partners: [], events: Array.from({ length: 201 }, (_, index) => ({
      title: `Event ${index}`, date: '2026-02-28',
    })),
  }), /at most 200/);
});
