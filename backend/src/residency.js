// Rodriguez (Montalban), Rizal - PSA PSGC 2026, municipality code 0405808.
// This is the authoritative backend allowlist; the UI must fetch/reuse it.
export const RODRIGUEZ_BARANGAYS = Object.freeze([
  'Balite', 'Burgos', 'Geronimo', 'Macabud', 'Manggahan', 'Mascap',
  'Puray', 'Rosario', 'San Isidro', 'San Jose', 'San Rafael',
]);
export const RESIDENCY_STATES = Object.freeze([
  'pending', 'verified', 'needs_review', 'rejected',
]);

export function normalizeMunicipality(value) {
  const key = String(value ?? '').trim().toLowerCase()
    .replace(/\s+/g, ' ').replace(/[(),.]/g, '');
  if (['rodriguez', 'montalban', 'rodriguez rizal', 'montalban rizal',
       'rodriguez montalban', 'rodriguez montalban rizal'].includes(key)) {
    return 'Rodriguez';
  }
  return '';
}

export function normalizeBarangay(value) {
  const key = String(value ?? '').trim().toLowerCase()
    .replace(/^(?:barangay|brgy\.?|bgy\.?)\s*/i, '')
    .replace(/\s+/g, ' ');
  return RODRIGUEZ_BARANGAYS.find((name) => name.toLowerCase() === key) || '';
}

export function validateResidency(input, { requireComplete = true } = {}) {
  if (!input || typeof input !== 'object' || Array.isArray(input)) {
    return { error: 'invalid_residency' };
  }
  for (const name of ['municipality', 'barangay', 'address']) {
    if (input[name] !== undefined && typeof input[name] !== 'string') {
      return { error: 'invalid_' + name };
    }
  }
  const rawMunicipality = String(input.municipality || '').trim();
  const rawBarangay = String(input.barangay || '').trim();
  const address = String(input.address || '').trim();
  const municipality = normalizeMunicipality(rawMunicipality);
  const barangay = normalizeBarangay(rawBarangay);
  if (rawMunicipality && !municipality) return { error: 'municipality_not_eligible' };
  if (rawBarangay && !barangay) return { error: 'invalid_rodriguez_barangay' };
  if (address.length > 500) return { error: 'address_too_long' };
  if (requireComplete && (!municipality || !barangay || address.length < 5)) {
    return { error: 'residency_address_incomplete' };
  }
  return { municipality, barangay, address };
}

export function residencyStatus(profile) {
  const status = profile?.residency?.status;
  return RESIDENCY_STATES.includes(status) ? status : 'needs_review';
}

// "Montalban" or "Rodriguez, Rizal" written in the applicant's own address.
// "Rodriguez" alone is not enough: it is also a common surname.
const MONTALBAN_PATTERN = /\bmontalban\b|\brodriguez\s*,?\s*rizal\b/i;

/**
 * PESO rule (2026-12-08): an applicant whose resume gives a Montalban
 * (Rodriguez, Rizal) address qualifies as a resident without waiting for an
 * admin. Read from the AI reading of the resume (home address and city only,
 * never an employer or school address) and from the address lines of a
 * Resume Builder resume.
 */
export function resumeShowsMontalban(profile) {
  const ai = profile?.aiProfile && typeof profile.aiProfile === 'object' ? profile.aiProfile : {};
  if (MONTALBAN_PATTERN.test([ai.address, ai.city, ai.location].filter(Boolean).join(' '))) return true;
  // The AI reading of an uploaded resume only repeats what the resume says,
  // so "Montalban" anywhere in it also counts.
  let aiText = '';
  try { aiText = JSON.stringify(ai).slice(0, 200000); } catch { aiText = ''; }
  if (MONTALBAN_PATTERN.test(aiText)) return true;
  // PESO rule (2026-12-09): "Montalban" anywhere in the applicant's resume
  // text is enough; the applicant no longer has to put it in an address line.
  const resume = profile?.resumeData && typeof profile.resumeData === 'object' ? profile.resumeData : {};
  if (MONTALBAN_PATTERN.test(String(resume.plainText || resume.aiText || ''))) return true;
  const fields = Array.isArray(resume.fields) ? resume.fields : [];
  return fields.some((field) => field && typeof field === 'object' &&
    MONTALBAN_PATTERN.test(String(field.value || '')));
}

/**
 * PESO rule (2026-12-09): an applicant who saved a complete Montalban address
 * in My Account (one of the 11 Rodriguez barangays plus a street address of
 * at least 5 characters) also qualifies without waiting for an admin.
 */
export function profileShowsMontalban(profile) {
  const municipality = normalizeMunicipality(profile?.municipality || profile?.residency?.municipality);
  const barangay = normalizeBarangay(profile?.barangay || profile?.residency?.barangay);
  const address = String(profile?.address || profile?.residency?.address || '').trim();
  return municipality === 'Rodriguez' && Boolean(barangay) && address.length >= 5;
}

/**
 * The status shown to the applicant and admin: an admin decision wins;
 * otherwise a Montalban address on the resume or in My Account makes the
 * applicant verified.
 */
export function effectiveResidencyStatus(profile) {
  const status = residencyStatus(profile);
  if (status === 'verified' || status === 'rejected') return status;
  return resumeShowsMontalban(profile) || profileShowsMontalban(profile) ? 'verified' : status;
}

export function residencyBasis(profile) {
  const status = residencyStatus(profile);
  if (status === 'verified' || status === 'rejected') return 'admin';
  if (resumeShowsMontalban(profile)) return 'resume';
  return profileShowsMontalban(profile) ? 'profile' : 'none';
}

export function isVerifiedResident(profile) {
  if (residencyStatus(profile) !== 'rejected' &&
      (resumeShowsMontalban(profile) || profileShowsMontalban(profile))) return true;
  return residencyStatus(profile) === 'verified' &&
    normalizeMunicipality(profile?.municipality || profile?.residency?.municipality) === 'Rodriguez' &&
    Boolean(normalizeBarangay(profile?.barangay || profile?.residency?.barangay)) &&
    String(profile?.address || profile?.residency?.address || '').trim().length >= 5;
}

export function normalizeSex(value) {
  const key = String(value ?? '').trim().toLowerCase();
  if (['male', 'm'].includes(key)) return 'Male';
  if (['female', 'f'].includes(key)) return 'Female';
  if (['other', 'non-binary', 'nonbinary'].includes(key)) return 'Other';
  if (['prefer not to say', 'undisclosed'].includes(key)) return 'Prefer not to say';
  return '';
}

function manilaDateParts(value) {
  const fields = new Intl.DateTimeFormat('en-US', { timeZone: 'Asia/Manila',
    year: 'numeric', month: '2-digit', day: '2-digit' }).formatToParts(value);
  return {
    year: Number(fields.find(field => field.type === 'year')?.value),
    month: Number(fields.find(field => field.type === 'month')?.value),
    day: Number(fields.find(field => field.type === 'day')?.value),
  };
}

export function normalizeDateOfBirth(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return '';
  const [year, month, day] = value.split('-').map(Number);
  const date = new Date(Date.UTC(year, month - 1, day));
  if (date.getUTCFullYear() !== year || date.getUTCMonth() !== month - 1 ||
      date.getUTCDate() !== day || year < 1900) return '';
  const now = manilaDateParts(new Date());
  if (year > now.year || (year === now.year && (month > now.month ||
    (month === now.month && day > now.day)))) return '';
  return value;
}

export function ageFromBirthDate(value, now = new Date()) {
  const dob = normalizeDateOfBirth(value);
  if (!dob) return null;
  const [y, m, d] = dob.split('-').map(Number);
  const current = manilaDateParts(now);
  let age = current.year - y;
  if (current.month < m || (current.month === m && current.day < d)) age--;
  return age >= 0 && age <= 125 ? age : null;
}

export function documentSummary(profile, files = []) {
  // Saving an incomplete applicant draft must not falsely mark a submitted
  // resume/NSRP. A pendingDraft is isolated from the canonical submitted data.
  const hasFinalData = (data) => data && typeof data === 'object' &&
    !Array.isArray(data) && Object.keys(data).some((key) =>
      !['pendingDraft', 'draftOnly', 'draftUpdatedAt'].includes(key));
  const resume = hasFinalData(profile?.resumeData);
  const nsrp = hasFinalData(profile?.pesoFormData);
  const list = Array.isArray(files) ? files : [];
  const categories = list.map((file) => String(file?.metadata?.category || file?.category || '').toLowerCase());
  const resumeFile = categories.some((s) => /resume/.test(s));
  const nsrpFile = categories.some((s) => /nsrp|peso_form|employment_form/.test(s));
  return {
    resumeSubmitted: Boolean(profile?.resumeSubmitted || resume ||
      profile?.resumeFileName || profile?.documentSummary?.resumeSubmitted || resumeFile),
    formSubmitted: Boolean(profile?.formSubmitted || nsrp ||
      profile?.documentSummary?.formSubmitted || nsrpFile),
    resumeCount: categories.filter((s) => /resume/.test(s)).length,
    nsrpCount: categories.filter((s) => /nsrp|peso_form|employment_form/.test(s)).length,
  };
}
