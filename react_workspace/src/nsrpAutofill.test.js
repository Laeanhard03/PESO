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

test('only the form\'s own career choices are accepted from AI suggestions', () => {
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

test('NSRP form fills empty fields only, marks them and requires a review before saving', async () => {
  const autofill = await readFile(new URL('./nsrpAutofill.js', import.meta.url), 'utf8');
  const app = await readFile(new URL('./App.jsx', import.meta.url), 'utf8');
  assert.match(autofill, /if \(current && !fromAccount\) return;/);
  assert.match(autofill, /setAttribute\(AI_FILLED_ATTRIBUTE/);
  assert.match(app, /aiFilledCount > 0 && !aiReviewed/);
  assert.match(app, /data-testid="ai-review-confirm"/);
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

test('height and civil status are filled only when the AI read them', async () => {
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
