// Fills the NSRP Form 1 with suggestions extracted from the applicant's resume
// (sent as `autofill` in the "nsrp-prefill" message).
// Rules: only EMPTY fields are filled (a name that only came from the account
// may be replaced by the resume's name), nothing typed is overwritten, and every
// filled control gets a review mark so the applicant checks it before saving.

import { educationChoices, experienceChoices, skillsChoices } from './applicantEssentials.js';

export const AI_FILLED_ATTRIBUTE = 'data-ai-filled';
// Set on name/contact boxes filled from the account (not typed by the applicant).
export const ACCOUNT_PREFILL_ATTRIBUTE = 'data-account-prefill';

const clean = (value, max = 500) =>
  String(value ?? '').replace(/\s+/g, ' ').trim().slice(0, max);

const cleanList = (value, max) => (Array.isArray(value) ? value : [])
  .map(item => clean(item))
  .filter(Boolean)
  .slice(0, max);

// NSRP "Other skills" checkboxes and words that clearly name them.
const SKILL_CHECKBOXES = Object.freeze([
  ['AUTO MECHANIC', /mechanic/],
  ['ELECTRICIAN', /electric/],
  ['PHOTOGRAPHY', /photograph/],
  ['BEAUTICIAN', /beautic|cosmetolog|hair ?(cut|dress|styl)|make-?up|nail/],
  ['EMBROIDERY', /embroider/],
  ['PLUMBING', /plumb/],
  ['CARPENTRY WORK', /carpent/],
  ['GARDENING', /garden|landscap/],
  ['SEWING DRESSES', /sewing|dressmak/],
  ['COMPUTER LITERATE', /computer|ms office|microsoft (office|word|excel)|\bexcel\b|word process|encod/],
  ['MASONRY', /mason/],
  ['STENOGRAPHY', /stenograph|shorthand/],
  ['DOMESTIC CHORES', /housekeep|domestic|household chores|laundry/],
  ['PAINTER/ARTIST', /\bartist\b|illustrat|drawing/],
  ['TAILORING', /tailor/],
  ['DRIVER', /\bdriv(er|ing)\b/],
  ['PAINTING JOBS', /house painting|painting job|\bpainter\b/],
]);

/** NSRP checkbox labels that a list of skills clearly names. */
export function matchSkillCheckboxes(skills) {
  const text = cleanList(skills, 20).map(skill => skill.toLowerCase());
  return SKILL_CHECKBOXES
    .filter(([, pattern]) => text.some(skill => pattern.test(skill)))
    .map(([label]) => label);
}

/**
 * Row of the NSRP education table for one education line:
 * 0 Elementary, 1 Secondary, 2 Tertiary, 3 Graduate Studies, -1 unknown.
 */
export function educationRowFor(line) {
  const text = clean(line).toLowerCase();
  if (/master|doctor|\bph\.?d|\bmba\b|postgraduate|graduate studies/.test(text)) return 3;
  if (/bachelor|college|university|\bb\.\s?s|\bbs[a-z]{0,4}\b|\bb\.\s?a\b|\bab\b/.test(text)) return 2;
  if (/high school|secondary|senior high|junior high|\bshs\b|grade 1[0-2]/.test(text)) return 1;
  if (/elementary|grade school|primary/.test(text)) return 0;
  return -1;
}

const setControlValue = (input, value) => {
  const proto = input instanceof HTMLTextAreaElement
    ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
  const setter = Object.getOwnPropertyDescriptor(proto, 'value')?.set;
  if (setter) setter.call(input, value);
  else input.value = value;
  input.dispatchEvent(new Event('input', { bubbles: true }));
  input.dispatchEvent(new Event('change', { bubbles: true }));
};

/**
 * Applies resume suggestions to the printable NSRP controls in `root`.
 * Returns how many controls were filled.
 */
export function applyNsrpAutofill(autofill, root = document) {
  if (!autofill || typeof autofill !== 'object') return 0;
  let filled = 0;
  const fillText = (input, value, { overAccount = false } = {}) => {
    const text = clean(value);
    if (!input || !text) return;
    const current = String(input.value || '').trim();
    // The resume's name replaces a name that only came from the account.
    const fromAccount = overAccount && current &&
      input.getAttribute(ACCOUNT_PREFILL_ATTRIBUTE) === String(input.value || '');
    if (current && !fromAccount) return;
    if (fromAccount && current.toUpperCase() === text.toUpperCase()) return;
    input.removeAttribute(ACCOUNT_PREFILL_ATTRIBUTE);
    setControlValue(input, text);
    input.setAttribute(AI_FILLED_ATTRIBUTE, '');
    filled++;
  };
  const fields = autofill.fields && typeof autofill.fields === 'object' ? autofill.fields : {};
  const q = selector => root.querySelector(selector);
  fillText(q('[data-prefill="lastName"]'), fields.lastName, { overAccount: true });
  fillText(q('[data-prefill="firstName"]'), fields.firstName, { overAccount: true });
  fillText(q('[data-prefill="middleName"]'), fields.middleName, { overAccount: true });
  fillText(q('[data-applicant-field="email"]'), fields.email);
  fillText(q('[data-applicant-field="phone"]'), fields.phone);
  // The first present-address box is "House No./Street": the extractor gives one line.
  fillText(q('[data-nsrp-group="presentAddress"]'), fields.address);
  fillText(q('[data-applicant-field="city"]'), fields.city);
  fillText(q('[data-applicant-field="preferredOccupation"]'), fields.preferredOccupation);
  const personal = autofill.personal && typeof autofill.personal === 'object' ? autofill.personal : {};
  fillText(q('[data-nsrp-required="placeOfBirth"]'), personal.placeOfBirth);
  fillText(q('[data-nsrp-required="height"]'), personal.height);

  // Civil status: tick the stated box only when no box is ticked yet.
  const civilStatus = clean(personal.civilStatus, 20).toUpperCase();
  const civilBoxes = Array.from(root.querySelectorAll('[data-nsrp-group="civilStatus"]'));
  if (civilStatus && !civilBoxes.some(box => box.checked)) {
    const box = civilBoxes.find(item =>
      clean(item.closest('label')?.textContent).toUpperCase() === civilStatus);
    if (box) {
      box.checked = true;
      box.dispatchEvent(new Event('change', { bubbles: true }));
      box.setAttribute(AI_FILLED_ATTRIBUTE, '');
      filled++;
    }
  }

  // Education table: target the actual course cell for each level. The NSRP
  // has six schooling rows before its separate training and licensing tables;
  // treating every five controls as a schooling row put college degrees under
  // Secondary (K-12).
  const educationBoxes = Array.from(root.querySelectorAll('[data-nsrp-group="educationBackground"]'));
  const educationCourses = Array.from(root.querySelectorAll(
    '[data-nsrp-group="educationBackground"][aria-label$=" course"]',
  ));
  const courseCellFor = line => {
    const category = educationRowFor(line);
    if (category < 0) return null;
    const text = clean(line).toLowerCase();
    const level = category === 3 ? 'graduate studies'
      : category === 2 ? 'tertiary'
        : category === 1 && /senior high|grade 12|\bshs\b/.test(text) ? 'senior high strand'
          : category === 1 ? 'secondary (k-12)' : 'elementary';
    return educationCourses.find(input =>
      clean(input.getAttribute('aria-label')).toLowerCase().startsWith(level),
    ) || null;
  };
  for (const line of cleanList(autofill.education, 4)) {
    const target = courseCellFor(line);
    if (target) fillText(target, line);
    else {
      // Retain compatibility with older embedded NSRP form builds.
      const row = educationRowFor(line);
      fillText(educationBoxes[(row < 0 ? 2 : row) * 5], line);
    }
  }

  // Work experience table: 5 boxes per row, first box is the company.
  const workBoxes = Array.from(root.querySelectorAll('[data-nsrp-group="workExperience"]'));
  cleanList(autofill.work, 3).forEach((line, row) => fillText(workBoxes[row * 5], line));

  // Other skills checkboxes that the resume clearly names.
  const wanted = new Set(matchSkillCheckboxes(autofill.skills));
  root.querySelectorAll('[data-nsrp-group="otherSkills"]').forEach(box => {
    const label = clean(box.closest('label')?.textContent).toUpperCase();
    if (!wanted.has(label) || box.checked) return;
    box.checked = true;
    box.dispatchEvent(new Event('change', { bubbles: true }));
    box.setAttribute(AI_FILLED_ATTRIBUTE, '');
    filled++;
  });
  return filled;
}

// The NSRP religion list; anything else stated on a resume becomes "Other".
const RELIGION_CHOICES = Object.freeze([
  ['Roman Catholic', /catholic/],
  ['Islam', /islam|muslim/],
  ['Iglesia ni Cristo', /iglesia ni cristo|\binc\b/],
  ['Born Again Christian', /born[- ]again/],
  ['Protestant', /protestant|baptist|methodist|evangelical|adventist|pentecostal|lutheran|presbyterian/],
  ['None', /^(none|no religion|atheist|agnostic)$/],
]);

/** The NSRP religion option for a religion written on a resume. */
export function religionChoice(text) {
  const value = clean(text, 80).toLowerCase();
  if (!value) return '';
  const found = RELIGION_CHOICES.find(([, pattern]) => pattern.test(value));
  return found ? found[0] : 'Other';
}

/** Birthday, sex and religion suggested from the resume (only when stated). */
export function autofillPersonal(autofill) {
  const raw = autofill?.personal && typeof autofill.personal === 'object'
    ? autofill.personal : {};
  const date = clean(raw.dateOfBirth, 10);
  return {
    dateOfBirth: /^\d{4}-\d{2}-\d{2}$/.test(date) ? date : '',
    sex: ['Male', 'Female'].includes(raw.sex) ? raw.sex : '',
    religion: religionChoice(raw.religion),
  };
}

/** Career answers suggested from the resume, limited to the form's own choices. */
export function autofillEssentials(autofill) {
  const raw = autofill?.essentials && typeof autofill.essentials === 'object'
    ? autofill.essentials : {};
  const stage = skillsChoices.includes(raw.skillsStage) ? raw.skillsStage : '';
  return {
    education: educationChoices.includes(raw.education) ? raw.education : '',
    experience: experienceChoices.includes(raw.experience) ? raw.experience : '',
    skillsStage: stage,
    skills: stage === skillsChoices[0] ? clean(raw.skills, 5000) : '',
  };
}
