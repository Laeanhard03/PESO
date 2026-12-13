import test from 'node:test';
import assert from 'node:assert/strict';

import { extractResumeProfileText } from './resume-profile-extractor.js';

test('the synthetic QA resume keeps only usable, explicitly labeled facts', () => {
  const text = [
    'Alex Test Candidate',
    'DATA ENCODER',
    'Email: alex.test@example.com',
    'Phone: 000-000-0000',
    'Address: 123 Test Street, Test City',
    'Education: Sample University',
    'Employment History: Sample Employer — Sample Worker',
    'Skills: Data Entry, MS Excel',
  ].join('\n');

  const profile = extractResumeProfileText(text);

  assert.equal(profile.fullName, '');
  assert.equal(profile.email, 'alex.test@example.com');
  assert.equal(profile.phoneNumber, '');
  assert.equal(profile.address, '');
  assert.equal(profile.professionalTitle, '');
  assert.deepEqual(profile.education, []);
  assert.deepEqual(profile.employmentHistory, []);
  assert.deepEqual(profile.skills, ['Data Entry', 'MS Excel']);
});

test('explicitly labeled personal facts are validated and normalized without inference', () => {
  const profile = extractResumeProfileText([
    'Full Name: Maricel Dela Cruz',
    'Email: maricel.cruz@example.test',
    'Phone: +63 (917) 555-1234',
    'Address: 123 Rizal Street, San Jose, Montalban',
    'City: Montalban',
    'Professional Title: Office Administrator',
    'Date of Birth: 5 May 1995',
    'Sex: Female',
    'Religion: Catholic',
    'Place of Birth: Marikina City',
    'Height: 160 cm',
    'Civil Status: Single',
  ].join('\n'));

  assert.equal(profile.fullName, 'Maricel Dela Cruz');
  assert.equal(profile.firstName, 'Maricel');
  assert.equal(profile.middleName, 'Dela');
  assert.equal(profile.lastName, 'Cruz');
  assert.equal(profile.email, 'maricel.cruz@example.test');
  assert.equal(profile.phoneNumber, '+639175551234');
  assert.equal(profile.address, '123 Rizal Street, San Jose, Montalban');
  assert.equal(profile.city, 'Montalban');
  assert.equal(profile.professionalTitle, 'Office Administrator');
  assert.equal(profile.dateOfBirth, '1995-05-05');
  assert.equal(profile.sex, 'Female');
  assert.equal(profile.sexSourceQuote, 'Sex: Female');
  assert.equal(profile.religion, 'Catholic');
  assert.equal(profile.placeOfBirth, 'Marikina City');
  assert.equal(profile.height, '160 cm');
  assert.equal(profile.civilStatus, 'Single');
});

test('section headings and clear top-line names yield bounded career facts, not an inferred title', () => {
  const profile = extractResumeProfileText([
    'Maria Santos',
    'DATA ENCODER',
    'Education',
    'Bachelor of Science in Information Technology — Montalban State University (2022)',
    '',
    'Employment History',
    'Office Clerk — ABC Services (2023–2025)',
    '',
    'Skills',
    'Data Entry, MS Excel',
    'Written communication',
    '',
    'Certifications',
    'TESDA NC II',
    'Years of Experience: 2 years',
  ].join('\n'));

  assert.equal(profile.fullName, 'Maria Santos');
  assert.equal(profile.firstName, 'Maria');
  assert.equal(profile.lastName, 'Santos');
  assert.equal(profile.professionalTitle, '');
  assert.deepEqual(profile.education, [
    'Bachelor of Science in Information Technology — Montalban State University (2022)',
  ]);
  assert.deepEqual(profile.employmentHistory, ['Office Clerk — ABC Services (2023–2025)']);
  assert.deepEqual(profile.skills, ['Data Entry', 'MS Excel', 'Written communication']);
  assert.deepEqual(profile.certifications, ['TESDA NC II']);
  assert.equal(profile.yearsExperience, 2);
});

test('unlabeled resume headers expose contact, title, and uppercase name lines', () => {
  const profile = extractResumeProfileText([
    'FICTIONAL DEMO RESUME',
    'JOSH LANDER FERRERA',
    'Business Operations Analyst | Data Analytics | Process Improvement',
    'Mandaluyong City, Metro Manila, Philippines',
    'josh.ferrera@example.com | +63 900 000 0000',
  ].join('\n'));

  assert.equal(profile.fullName, 'JOSH LANDER FERRERA');
  assert.equal(profile.email, 'josh.ferrera@example.com');
  assert.equal(profile.phoneNumber, '+639000000000');
  assert.equal(profile.professionalTitle, 'Business Operations Analyst');
});

test('career fact limits apply across every line in long resume sections', () => {
  const profile = extractResumeProfileText([
    'Experience',
    ...Array.from({ length: 16 }, (_, index) => `Office role ${index + 1} at Fictional Company`),
    'Skills',
    ...Array.from({ length: 30 }, (_, index) => `Skill category ${index + 1}`),
  ].join('\n'));

  assert.equal(profile.employmentHistory.length, 8);
  assert.equal(profile.skills.length, 20);
});

test('the common Experience heading maps its entries to employment history', () => {
  const profile = extractResumeProfileText([
    'Liza Mercado',
    'Experience',
    'Cashier — Rizal Retail Center (2022–2024)',
    'Skills',
    'Cash handling, customer service',
  ].join('\n'));

  assert.deepEqual(profile.employmentHistory, ['Cashier — Rizal Retail Center (2022–2024)']);
  assert.deepEqual(profile.skills, ['Cash handling', 'customer service']);
});

test('malformed, ambiguous, and template values stay empty', () => {
  const profile = extractResumeProfileText([
    'CURRICULUM VITAE',
    'BACHELOR OF SCIENCE',
    'Full Name: Not Available',
    'Gender: Female or Male',
    'Date of Birth: 13/13/1990',
    'Phone: 000-000-0000',
    'Email: alex@',
    'Professional Title: Lorem ipsum',
    'Education: Sample School',
    'Skills: ███ ???',
    'Years of Experience: 99 years',
  ].join('\n'));

  assert.equal(profile.fullName, '');
  assert.equal(profile.sex, '');
  assert.equal(profile.sexSourceQuote, '');
  assert.equal(profile.dateOfBirth, '');
  assert.equal(profile.phoneNumber, '');
  assert.equal(profile.email, '');
  assert.equal(profile.professionalTitle, '');
  assert.deepEqual(profile.education, []);
  assert.deepEqual(profile.skills, []);
  assert.equal(profile.yearsExperience, 0);
});

test('government identifiers and ID-like number strings never enter extracted facts', () => {
  const profile = extractResumeProfileText([
    'Name: Ana Lopez',
    'SSS No.: 1234567890',
    'TIN: 123-456-789-000',
    'National ID Number: 9876543210987654',
    'Skills: Data Entry, 123456789012',
    'Education',
    'Senior High School',
  ].join('\n'));

  assert.equal(profile.fullName, 'Ana Lopez');
  assert.deepEqual(profile.skills, ['Data Entry']);
  assert.deepEqual(profile.education, ['Senior High School']);
  const serialized = JSON.stringify(profile);
  assert.equal(serialized.includes('1234567890'), false);
  assert.equal(serialized.includes('123-456-789-000'), false);
  assert.equal(serialized.includes('9876543210987654'), false);
});
