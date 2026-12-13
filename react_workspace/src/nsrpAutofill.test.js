import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { applyNsrpAutofill, autofillEssentials, educationRowFor, matchSkillCheckboxes } from './nsrpAutofill.js';

test('resume skills tick only the NSRP skill boxes they clearly name', () => {
  assert.deepEqual(
    matchSkillCheckboxes(['MS Excel', 'Driving (non-pro license)', 'Customer service']),
    ['COMPUTER LITERATE', 'DRIVER'],
  );
  assert.deepEqual(matchSkillCheckboxes(['Teamwork']), []);
  assert.deepEqual(matchSkillCheckboxes(null), []);
});

test('education lines go to the matching NSRP education row', () => {
  assert.equal(educationRowFor('BS Information Technology, PUP, 2020'), 2);
  assert.equal(educationRowFor('Senior High School - ABM, 2016'), 1);
  assert.equal(educationRowFor('Elementary, Balite Elementary School'), 0);
  assert.equal(educationRowFor('Master in Public Administration'), 3);
  assert.equal(educationRowFor('Basic Life Support seminar'), -1);
});

test('college and graduate suggestions target the official NSRP course cells', () => {
  globalThis.HTMLTextAreaElement ??= class {};
  globalThis.HTMLInputElement ??= class {};
  const cell = label => {
    const attributes = new Map([['aria-label', label]]);
    return {
      value: '',
      getAttribute: key => attributes.get(key) ?? null,
      setAttribute: (key, value) => attributes.set(key, value),
      removeAttribute: key => attributes.delete(key),
      hasAttribute: key => attributes.has(key),
      dispatchEvent() {},
    };
  };
  const secondary = cell('Secondary (K-12) course');
  const tertiary = cell('Tertiary course');
  const graduate = cell('Graduate Studies/Post-graduate course');
  const courses = [secondary, tertiary, graduate];
  const root = {
    querySelector: () => null,
    querySelectorAll: selector => selector.includes('educationBackground')
      ? courses : [],
  };

  const count = applyNsrpAutofill({ education: [
    'Bachelor of Science in Information Systems',
    'Master of Public Administration',
  ] }, root);

  assert.equal(count, 2);
  assert.equal(secondary.value, '');
  assert.equal(tertiary.value, 'Bachelor of Science in Information Systems');
  assert.equal(graduate.value, 'Master of Public Administration');
});

test('only the form\'s own career choices are accepted from resume suggestions', () => {
  assert.deepEqual(autofillEssentials({ essentials: {
    education: 'College Graduate', experience: 'Has work experience',
    skillsStage: 'Has skills or training to list', skills: 'Excel, driving',
  } }), {
    education: 'College Graduate', experience: 'Has work experience',
    skillsStage: 'Has skills or training to list', skills: 'Excel, driving',
  });
  assert.deepEqual(autofillEssentials({ essentials: { education: 'PhD in hacking' } }),
    { education: '', experience: '', skillsStage: '', skills: '' });
  assert.deepEqual(autofillEssentials(undefined),
    { education: '', experience: '', skillsStage: '', skills: '' });
});

test('NSRP resume suggestions fill empty fields, mark them, and require review before saving', async () => {
  const autofill = await readFile(new URL('./nsrpAutofill.js', import.meta.url), 'utf8');
  const app = await readFile(new URL('./App.jsx', import.meta.url), 'utf8');
  assert.match(autofill, /if \(current && !fromAccount\) return;/);
  assert.match(autofill, /setAttribute\(AI_FILLED_ATTRIBUTE/);
  assert.match(app, /aiFilledCount > 0 && !aiReviewed/);
  assert.match(app, /data-testid="ai-review-confirm"/);
  const reviewGuard = app.indexOf('if (aiFilledCount > 0 && !aiReviewed)');
  const reviewReturn = app.indexOf('return;', reviewGuard);
  const formRead = app.indexOf('const readField = key', reviewGuard);
  assert.ok(reviewGuard >= 0 && reviewReturn > reviewGuard && formRead > reviewReturn,
    'saving must stop at the review gate before reading and submitting form data');
  assert.match(app, /I reviewed the blue fields filled from my resume and corrected any mistakes\./);
  assert.match(app, /filled in from your resume/);
  assert.match(app, /readNsrpApplicantEssentials\(document\)/);
  assert.doesNotMatch(app, /id="applicant-essentials"|Additional career details|applicantCareerEntries/);
  assert.doesNotMatch(app, /filled in by AI from your resume|AI-filled fields|“AI” tag/);
});

test('birthday, sex and religion are suggested only in the form\'s own formats', async () => {
  const { autofillPersonal, religionChoice } = await import('./nsrpAutofill.js');
  assert.deepEqual(autofillPersonal({ personal: { dateOfBirth: '1999-04-12', sex: 'Female', religion: 'Roman Catholic' } }),
    { dateOfBirth: '1999-04-12', sex: 'Female', religion: 'Roman Catholic' });
  assert.deepEqual(autofillPersonal({ personal: { dateOfBirth: 'April 1999', sex: 'F', religion: '' } }),
    { dateOfBirth: '', sex: '', religion: '' });
  assert.equal(religionChoice('Catholic'), 'Roman Catholic');
  assert.equal(religionChoice('INC'), 'Iglesia ni Cristo');
  assert.equal(religionChoice('Muslim'), 'Islam');
  assert.equal(religionChoice('Baptist'), 'Protestant');
  assert.equal(religionChoice('Buddhist'), 'Other');
  assert.equal(religionChoice(undefined), '');
});

test('height and civil status are filled only when the resume reader found them', async () => {
  const source = await readFile(new URL('./nsrpAutofill.js', import.meta.url), 'utf8');
  assert.match(source, /fillText\(q\('\[data-nsrp-required="height"\]'\), personal\.height\)/);
  // Civil status is ticked only when no box is ticked yet.
  assert.match(source, /civilStatus && !civilBoxes\.some\(box => box\.checked\)/);
});

test('the resume name replaces a name that only came from the account', () => {
  globalThis.HTMLTextAreaElement ??= class {};
  globalThis.HTMLInputElement ??= class {};
  const box = (value, fromAccount) => {
    const attrs = new Map(fromAccount ? [['data-account-prefill', value]] : []);
    return { value, setAttribute: (k, v) => attrs.set(k, v), getAttribute: (k) => attrs.get(k) ?? null,
      removeAttribute: (k) => attrs.delete(k), hasAttribute: (k) => attrs.has(k), dispatchEvent() {} };
  };
  const last = box('ACCOUNT', true);
  const first = box('Typed By Me', false);
  const middle = box('', false);
  const root = {
    querySelector: (s) => ({ '[data-prefill="lastName"]': last, '[data-prefill="firstName"]': first,
      '[data-prefill="middleName"]': middle })[s] ?? null,
    querySelectorAll: () => [],
  };
  applyNsrpAutofill({ fields: { lastName: 'Dela Cruz', firstName: 'Juan', middleName: 'Santos' } }, root);
  assert.equal(last.value, 'Dela Cruz');
  assert.equal(last.hasAttribute('data-ai-filled'), true);
  assert.equal(first.value, 'Typed By Me');
  assert.equal(middle.value, 'Santos');
});

test('resume suggestions never overwrite fields the applicant already entered', () => {
  globalThis.HTMLTextAreaElement ??= class {};
  globalThis.HTMLInputElement ??= class {};
  const box = value => {
    const attrs = new Map();
    return { value, setAttribute: (k, v) => attrs.set(k, v), getAttribute: k => attrs.get(k) ?? null,
      removeAttribute: k => attrs.delete(k), hasAttribute: k => attrs.has(k), dispatchEvent() {} };
  };
  const controls = new Map([
    ['[data-prefill="lastName"]', box('Typed surname')],
    ['[data-prefill="firstName"]', box('Typed first name')],
    ['[data-prefill="middleName"]', box('Typed middle name')],
    ['[data-applicant-field="email"]', box('typed@example.test')],
    ['[data-applicant-field="phone"]', box('09170000000')],
    ['[data-nsrp-group="presentAddress"]', box('Typed street address')],
    ['[data-applicant-field="city"]', box('Typed municipality')],
    ['[data-applicant-field="preferredOccupation"]', box('Typed occupation')],
    ['[data-nsrp-required="placeOfBirth"]', box('Typed birthplace')],
    ['[data-nsrp-required="height"]', box('Typed height')],
  ]);
  const root = {
    querySelector: selector => controls.get(selector) ?? null,
    querySelectorAll: () => [],
  };

  applyNsrpAutofill({
    fields: {
      lastName: 'Resume surname', firstName: 'Resume first', middleName: 'Resume middle',
      email: 'resume@example.test', phone: '09990000000', address: 'Resume street',
      city: 'Resume municipality', preferredOccupation: 'Resume occupation',
    },
    personal: { placeOfBirth: 'Resume birthplace', height: 'Resume height' },
  }, root);

  for (const [selector, control] of controls) {
    assert.match(selector, /\[data-/);
    assert.equal(control.hasAttribute('data-ai-filled'), false, `${selector} must not be marked as changed`);
  }
  assert.deepEqual(Array.from(controls.values(), control => control.value), [
    'Typed surname', 'Typed first name', 'Typed middle name', 'typed@example.test',
    '09170000000', 'Typed street address', 'Typed municipality', 'Typed occupation',
    'Typed birthplace', 'Typed height',
  ]);
});
