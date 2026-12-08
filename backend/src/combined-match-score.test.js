import assert from 'node:assert/strict';
import { test } from 'node:test';
import { combinedMatchScore, meaningWords } from './combined-match-score.js';

const applicant = { skills: ['Computer literate', 'MS Office', 'Data encoding'], educationLevel: 'College Graduate', yearsExperience: 0 };
const job = (title, requirements = ['At least high school graduate']) => ({ title, requirements, description: title + ' opening.' });

test('same career field but different titles get different %', () => {
  const clerk = combinedMatchScore({ row: { score: 98, matchedTitleClues: ['data_entry'], skillsToExplore: [] }, job: job('OFFICE CLERK / ENCODER'), applicant });
  const leasing = combinedMatchScore({ row: { score: 98, matchedTitleClues: [], skillsToExplore: ['leasing'] }, job: job('LEASING MANAGER'), applicant });
  assert.ok(clerk.score > leasing.score, `${clerk.score} > ${leasing.score}`);
  assert.notEqual(clerk.score, leasing.score);
});

test('meeting only the education rule does not make an unrelated job a match', () => {
  const rigger = combinedMatchScore({ row: { score: 1, matchedTitleClues: [], skillsToExplore: [] }, job: job('RIGGER'), applicant });
  assert.ok(rigger.score < 50, String(rigger.score));
});

test('missing education lowers the qualifications part', () => {
  const need = job('OFFICE CLERK', ['College graduate']);
  const row = { score: 92, matchedTitleClues: [], skillsToExplore: [] };
  const graduate = combinedMatchScore({ row, job: need, applicant });
  const highSchool = combinedMatchScore({ row, job: need, applicant: { ...applicant, educationLevel: 'High School Graduate' } });
  assert.ok(graduate.breakdown.qualifications > highSchool.breakdown.qualifications);
});

test('the % is always 1 to 100 and words with the same meaning match', () => {
  const none = combinedMatchScore({ row: { score: 0 }, job: job('X'), applicant: {} });
  assert.ok(none.score >= 1 && none.score <= 100);
  assert.ok(meaningWords('Driver').has('driv'));
  assert.ok(meaningWords('Delivery Rider / Courier').has('driv'));
});

test('the NSRP preferred occupation raises jobs with that name or qualifications', () => {
  const row = { score: 98, matchedTitleClues: [], skillsToExplore: [] };
  const building = job('BUILDING ADMIN OFFICER');
  const without = combinedMatchScore({ row, job: building, applicant });
  const wanted = combinedMatchScore({ row, job: building, applicant, preferred: ['Building Administrator'] });
  const other = combinedMatchScore({ row, job: building, applicant, preferred: ['Delivery Rider'] });
  assert.equal(wanted.breakdown.preferredOccupation, 100);
  assert.ok(wanted.score > other.score, `${wanted.score} > ${other.score}`);
  assert.equal(without.breakdown.preferredOccupation, null);
});

test('Match reasons come from the job name, not a qualification line', () => {
  const row = { score: 5, matchedTitleClues: [], skillsToExplore: [] };
  const analyst = { title: 'BUSINESS ANALYST (I.T.)', requirements: ['Experienced in the administration of Oracle NetSuite', 'Computer Science degree'] };
  const result = combinedMatchScore({ row, job: analyst, applicant, preferred: ['Building Administrator'],
    checkedSkills: [{ label: 'COMPUTER LITERATE', phrases: ['Computer literate', 'MS Office'] }] });
  assert.deepEqual(result.matchReasons, { preferredOccupations: [], checkedSkills: [] });
  const rider = combinedMatchScore({ row, job: job('DELIVERY RIDER / COURIER'), applicant,
    checkedSkills: [{ label: 'DRIVER', phrases: ['Driver', 'Driving'] }] });
  assert.deepEqual(rider.matchReasons.checkedSkills, ['DRIVER']);
});
