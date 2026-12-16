import test from 'node:test';
import assert from 'node:assert/strict';

import { persistHostedChatGptProfileDraft, state } from '../server.js';

function makeDatabase({ updatedAt, matchedCount = 1, replaced = false } = {}) {
  const writes = [];
  const existing = {
    uid: 'profile-owner-a',
    email: 'owner@example.test',
    firstName: 'Alex',
    lastName: 'Applicant',
    displayName: 'Alex Applicant',
    disabled: false,
    deleted: false,
    deletionPending: false,
    updatedAt,
    aiProfile: {
      skills: ['Customer service'],
      employmentHistory: ['Store assistant'],
    },
    aiMatchingExtraction: {
      status: 'verified',
      skills: ['Customer service'],
      education: ['Senior High School'],
      employmentHistory: ['Store assistant'],
      certifications: [],
      occupationCategories: [],
      rejectedCount: 0,
      sourceEvidenceTypes: ['applicant_form_text'],
    },
  };

  const db = {
    collection(name) {
      if (name === 'profileArtifacts.files') {
        return { async findOne(filter, { sort }) {
          assert.equal(filter['metadata.ownerUid'], existing.uid);
          assert.deepEqual(sort, { uploadDate: -1, _id: -1 });
          return filter['metadata.category'].$in.includes('resume_upload')
            ? { _id: replaced ? '64b000000000000000000003' : '64b000000000000000000001' } : null;
        } };
      }
      if (name === 'users') {
        return {
          async findOne(filter) {
            assert.deepEqual(filter, { uid: 'profile-owner-a' });
            return existing;
          },
          async updateOne(filter, update) {
            writes.push({ filter, update });
            if (matchedCount === 1) {
              Object.assign(existing, update.$set || {});
            }
            return { matchedCount };
          },
        };
      }
      if (name === 'jobPostings') {
        return {
          find(filter) {
            assert.deepEqual(filter, { status: 'active' });
            return {
              sort(order) {
                assert.deepEqual(order, { createdAt: -1 });
                return this;
              },
              limit(maximum) {
                assert.equal(maximum, 1000);
                return this;
              },
              async toArray() {
                return [];
              },
            };
          },
        };
      }
      throw new Error('unexpected_collection:' + name);
    },
  };

  return { db, existing, writes };
}

const sourceText = [
  'Skills: Microsoft Excel',
  'Experience: Retail cashier at ABC Market',
].join('\n');

const draft = {
  profile: {
    fullName: 'Alex Applicant',
    professionalTitle: 'Retail cashier',
    skills: ['Microsoft Excel'],
    education: ['Senior High School'],
    employmentHistory: ['Retail cashier at ABC Market'],
    certifications: [],
    occupationCategories: [],
    yearsExperience: 0,
  },
  fieldEvidence: [{
    field: 'employment history',
    documentId: '64b000000000000000000001',
    pageNumber: 1,
    quote: 'Experience: Retail cashier at ABC Market',
  }],
  conflicts: [],
};

test('profile draft and Go match are committed together against the source profile version', async () => {
  const previousDb = state.db;
  const updatedAt = new Date('2026-12-08T00:00:00.000Z');
  const fixture = makeDatabase({ updatedAt });
  state.db = fixture.db;

  try {
    const result = await persistHostedChatGptProfileDraft({
      job: {
        uid: 'profile-owner-a',
        persist: true,
        supplementalText: sourceText,
        documentIds: ['64b000000000000000000001'],
      },
      draft,
    });

    assert.equal(result.saved, true);
    assert.equal(result.jobMatching.status, 'no_live_jobs');
    assert.equal(fixture.writes.length, 1);
    assert.deepEqual(fixture.writes[0].filter, {
      uid: 'profile-owner-a',
      deleted: { $ne: true },
      disabled: { $ne: true },
      deletionPending: { $ne: true },
      updatedAt,
    });
    assert.deepEqual(
      fixture.writes[0].update.$set.aiMatchingExtraction.employmentHistory,
      ['Store assistant', 'Retail cashier at ABC Market'],
    );
    assert.equal(
      fixture.writes[0].update.$set.latestAiJobMatch.status,
      'no_live_jobs',
    );
    assert.deepEqual(
      fixture.writes[0].update.$set.aiProfile.employmentHistory,
      ['Store assistant', 'Retail cashier at ABC Market'],
    );
  } finally {
    state.db = previousDb;
  }
});

test('stale profile version returns a reviewable draft without saving or attaching a stale match', async () => {
  const previousDb = state.db;
  const updatedAt = new Date('2026-12-08T00:00:00.000Z');
  const fixture = makeDatabase({ updatedAt, matchedCount: 0 });
  state.db = fixture.db;

  try {
    const result = await persistHostedChatGptProfileDraft({
      job: {
        uid: 'profile-owner-a',
        persist: true,
        supplementalText: sourceText,
        documentIds: ['64b000000000000000000001'],
      },
      draft,
    });

    assert.equal(result.saved, false);
    assert.equal(result.jobMatching.status, 'not_saved_profile_changed');
    assert.ok(result.conflicts.some((item) => item.includes('profile changed')));
    assert.equal(fixture.writes.length, 1);
    assert.equal(fixture.writes[0].update.$set.aiProfile !== undefined, true);
    assert.deepEqual(fixture.existing.aiProfile.employmentHistory, ['Store assistant']);
  } finally {
    state.db = previousDb;
  }
});

test('replaced artifact prevents an outdated profile and match write', async t => {
  const previous = state.db;
  t.after(() => { state.db = previous; });
  const fixture = makeDatabase({ replaced: true });
  state.db = fixture.db;
  const result = await persistHostedChatGptProfileDraft({
    job: { uid: fixture.existing.uid, persist: true, documentIds: ['64b000000000000000000001'] }, draft,
  });
  assert.equal(result.saved, false);
  assert.equal(result.jobMatching.status, 'not_saved_documents_changed');
  assert.deepEqual(fixture.writes, []);
});

test('unsupported draft claims cannot enter Go through the NSRP form', async t => {
  const previous = state.db;
  t.after(() => { state.db = previous; });
  const fixture = makeDatabase();
  state.db = fixture.db;
  await persistHostedChatGptProfileDraft({
    job: { uid: fixture.existing.uid, persist: true, documentIds: ['64b000000000000000000001'] },
    draft: { ...draft, profile: { skills: ['Quantum optics'], professionalTitle: 'Surgeon' } },
  });
  assert.equal(fixture.existing.pesoFormData.applicantEssentials.skills, undefined);
  assert.equal(fixture.existing.pesoFormData.applicantEssentials.preferredOccupation, undefined);
});
