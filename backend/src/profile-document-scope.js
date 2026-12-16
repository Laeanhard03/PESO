export const RESUME_CATEGORIES = ['resume_upload', 'resume_pdf', 'resume', 'legacy_resume'];
export const NSRP_CATEGORIES = ['nsrp_form', 'nsrp_pdf', 'nsrp', 'peso_form', 'employment_form', 'legacy_nsrp_form'];
export const PROFILE_CATEGORIES = [...RESUME_CATEGORIES, ...NSRP_CATEGORIES];
export const ACTIVE_OWNER = {
  deleted: { $ne: true }, disabled: { $ne: true }, deletionPending: { $ne: true },
};

export async function latestProfileFiles(db, uid) {
  const files = db.collection('profileArtifacts.files');
  // Independent indexed lookups so a long history of one kind cannot hide the other.
  const pair = await Promise.all([RESUME_CATEGORIES, NSRP_CATEGORIES].map(categories =>
    files.findOne({ 'metadata.ownerUid': uid, 'metadata.category': { $in: categories } },
      { sort: { uploadDate: -1, _id: -1 } })));
  return pair.filter(Boolean);
}

// Reuse a retry of the current file. Selecting A after A -> B is a real
// replacement and needs a fresh ID so late drafts for A cannot win.
export async function reusableArtifact(files, uid, category, hash, length) {
  const family = RESUME_CATEGORIES.includes(category) ? RESUME_CATEGORIES
    : NSRP_CATEGORIES.includes(category) ? NSRP_CATEGORIES : null;
  const current = await files.findOne({
    'metadata.ownerUid': uid,
    'metadata.category': family ? { $in: family } : category,
    ...(family ? {} : { 'metadata.contentSha256': hash }),
  }, { sort: { uploadDate: -1, _id: -1 } });
  return current?.metadata?.contentSha256 === hash && current.length === length ? current : null;
}

export async function hasProcessingConsent(db, uid) {
  const user = await db.collection('users').findOne({ uid, ...ACTIVE_OWNER },
    { projection: { profileDocumentProcessingConsentAt: 1 } });
  return Boolean(user?.profileDocumentProcessingConsentAt);
}

export async function checkJobScope(db, job) {
  if (!job.processingConsentAt) return 'processing_consent_required';
  const user = await db.collection('users').findOne({ uid: job.uid, ...ACTIVE_OWNER },
    { projection: { profileDocumentProcessingConsentAt: 1 } });
  if (!user || (job.persist && !user.profileDocumentProcessingConsentAt)) return 'processing_consent_required';
  if (job.persist && job.documentIds.length) {
    const latest = await latestProfileFiles(db, job.uid);
    if (latest.length !== job.documentIds.length ||
        latest.some((file, i) => String(file._id) !== job.documentIds[i])) return 'documents_changed';
  }
  return null;
}
