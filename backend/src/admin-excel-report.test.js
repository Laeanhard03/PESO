import assert from 'node:assert/strict';
import test from 'node:test';

import { buildAdminWorkbookRows, generateAdminWorkbookBuffer } from './admin-excel-report.js';

const profiles = [
  { uid: 'a', role: 'job_seeker', displayName: 'Worker One', email: 'one@example.org', createdAt: '2026-10-20' },
  { uid: 'b', role: 'job_seeker', displayName: '=danger()', email: 'two@example.org', createdAt: '2026-10-19' },
  { uid: 'admin', role: 'admin', displayName: 'Admin', email: 'admin@example.org' },
];

const BASE_MONTHS = [
  'December 2026', 'January 2027', 'February 2027', 'March 2027',
  'April 2027', 'May 2027', 'June 2027', 'July 2027', 'August 2027',
  'September 2027', 'October 2027', 'November 2027', 'December 2027',
];

function column(report, label) {
  return report.headers.indexOf(label);
}

function rowNamed(report, sheet, name) {
  const col = column(report, 'Applicant Name');
  return report.sections[sheet].find((row) => row[col] === name);
}

test('workbook includes all registered seekers and all applications', () => {
  const report = buildAdminWorkbookRows({
    profiles,
    applications: [
      { uid: 'a', jobTitle: 'Data Encoder', status: 'matched', submittedAt: '2026-10-20' },
      { uid: 'a', jobTitle: 'Store Assistant', status: 'rejected', submittedAt: '2026-10-19' },
    ],
  });
  assert.equal(report.sections['All Applicants'].length, 3);
  assert.equal(report.sections['October 2026'].length, 2);
  for (const month of BASE_MONTHS) {
    assert.equal(report.sections[month].length, 0, month + ' should be present and empty');
  }
  assert.ok(report.sections['All Applicants'].some(
    (row) => String(row[column(report, 'Applicant Name')]).startsWith("'="),
  ));
  assert.ok(!report.sections['All Applicants'].some(
    (row) => row[column(report, 'Applicant Name')] === 'Admin',
  ));
});

test('Submitted Date leads the column order and identity columns follow it', () => {
  const report = buildAdminWorkbookRows({ profiles, applications: [] });
  assert.equal(report.headers[0], 'Submitted Date');
  assert.deepEqual(report.headers.slice(1, 7), [
    'Applicant Name', 'Email', 'Barangay / Location', 'AGE', 'DATE OF BIRTH', 'SCHOOL',
  ]);
  assert.equal(report.headers.at(-1), 'Additional screening responses');
});

test('Barangay / Location prefers the saved barangay for applications and registered-only profiles', () => {
  const report = buildAdminWorkbookRows({
    profiles: [
      { uid: 'applicant', role: 'job_seeker', displayName: 'Applicant', barangay: 'San Isidro', location: 'Montalban, Rizal' },
      { uid: 'registered-only', role: 'job_seeker', displayName: 'Registered Only', barangay: 'Mascap', location: 'Rodriguez, Rizal' },
    ],
    applications: [
      { uid: 'applicant', jobTitle: 'Store Assistant', location: 'Employer site', status: 'submitted', answers: { experience: 'New entrant' } },
    ],
  });
  assert.notEqual(column(report, 'Barangay / Location'), -1);
  assert.equal(rowNamed(report, 'All Applicants', 'Applicant')[column(report, 'Barangay / Location')], 'San Isidro');
  assert.equal(rowNamed(report, 'All Applicants', 'Registered Only')[column(report, 'Barangay / Location')], 'Mascap');
});

test('age, birth date and school come from the applicant profile', () => {
  const report = buildAdminWorkbookRows({
    profiles: [{
      uid: 'a', role: 'job_seeker', displayName: 'Worker One',
      age: 24, dateOfBirth: '2001-05-04', educationLevel: 'College',
    }],
    applications: [{ uid: 'a', jobTitle: 'Clerk', status: 'submitted', submittedAt: '2026-12-02' }],
  });
  const row = rowNamed(report, 'All Applicants', 'Worker One');
  assert.equal(row[column(report, 'AGE')], 24);
  assert.equal(row[column(report, 'DATE OF BIRTH')], '2001-05-04');
  assert.equal(row[column(report, 'SCHOOL')], 'College');
});

test('applications are grouped into month sheets by submitted date with auto-added months', () => {
  const report = buildAdminWorkbookRows({
    profiles: [{ uid: 'a', role: 'job_seeker', displayName: 'Worker One' }],
    applications: [
      { uid: 'a', jobTitle: 'Dec Job', status: 'submitted', submittedAt: '2026-12-15' },
      { uid: 'a', jobTitle: 'Jan Job', status: 'submitted', submittedAt: '2027-01-05' },
      { uid: 'a', jobTitle: 'Far Job', status: 'submitted', submittedAt: '2028-03-09' },
    ],
  });
  assert.equal(Object.keys(report.sections)[0], 'All Applicants');
  assert.equal(report.sections['All Applicants'].length, 3);
  assert.equal(report.sections['December 2026'].length, 1);
  assert.equal(report.sections['January 2027'].length, 1);
  assert.equal(report.sections['March 2028'].length, 1);
  assert.ok(report.sections['November 2027']);
});

test('xlsx contains All Applicants plus the base month sheets', async () => {
  const buffer = await generateAdminWorkbookBuffer({ profiles, applications: [] });
  assert.ok(Buffer.isBuffer(buffer));
  const xlsx = await import('xlsx');
  const parsed = xlsx.read(buffer, { type: 'buffer' });
  assert.equal(parsed.SheetNames[0], 'All Applicants');
  for (const month of BASE_MONTHS) {
    assert.ok(parsed.SheetNames.includes(month), month + ' sheet missing');
  }
  assert.equal(parsed.SheetNames.length, 1 + BASE_MONTHS.length);
  assert.equal(xlsx.utils.sheet_to_json(parsed.Sheets['All Applicants']).length, 2);
});

test('PESO Excel export includes all ten post-AI MRQ answers separately from model inputs', () => {
  const answers = {
    experience: 'Training experience',
    workLocation: 'Local jobs',
    availability: 'Immediately',
    schedule: 'Daytime work',
    skills: 'Basic task familiarity',
    support: 'Interview coaching',
    preference: 'Stable hours',
    roleRequirements: 'Need employer clarification',
    workArrangement: 'Full-time on-site',
    learning: 'Short training',
  };
  const report = buildAdminWorkbookRows({ profiles, applications: [
    { uid: 'a', jobTitle: 'QA Construction Assistant',
      status: 'submitted', answers, submittedAt: '2026-10-21' },
  ] });
  const row = rowNamed(report, 'All Applicants', 'Worker One');
  for (const [label, value] of Object.entries({
    'Experience': answers.experience,
    'Work location preference': answers.workLocation,
    'Availability': answers.availability,
    'Work schedule preference': answers.schedule,
    'Task familiarity': answers.skills,
    'Requested PESO support': answers.support,
    'Job priorities': answers.preference,
    'Role requirements reviewed': answers.roleRequirements,
    'Preferred work arrangement': answers.workArrangement,
    'Interest in additional training': answers.learning,
  })) {
    const col = column(report, label);
    assert.notEqual(col, -1, label + ' header absent');
    assert.equal(row[col], value, label + ' was not exported');
  }
});

test('Excel preserves unexpected questionnaire answers and readable ongoing status', () => {
  const report = buildAdminWorkbookRows({
    profiles: [{ uid: 'a', role: 'job_seeker', displayName: 'Applicant A', barangay: 'San Isidro' }],
    applications: [{
      uid: 'a', jobTitle: 'Office Associate', status: 'ongoing',
      answers: { interviewWilling: 'Yes', companySpecificTraining: 'Willing to attend' },
    }],
  });
  const row = rowNamed(report, 'All Applicants', 'Applicant A');
  assert.equal(row[column(report, 'Application Status')], 'Ongoing');
  assert.equal(row[column(report, 'Interview willingness')], 'Yes');
  assert.equal(row[column(report, 'Barangay / Location')], 'San Isidro');
  assert.equal(
    row[column(report, 'Additional screening responses')],
    'companySpecificTraining: Willing to attend',
  );
  assert.equal(row.length, report.headers.length);
});
