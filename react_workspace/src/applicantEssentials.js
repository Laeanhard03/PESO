// Applicant-owned essentials for the React NSRP/Resume onboarding editors.
// Deliberately excludes tax/government IDs, licenses, assessor signatures,
// work history for new entrants, and any employer-only or PESO-only fields.
export const educationChoices = Object.freeze([
  'No formal schooling',
  'Elementary',
  'Junior High School',
  'Senior High School',
  'Technical / Vocational',
  'College Undergraduate',
  'College Graduate',
  'Postgraduate',
  'Currently studying',
]);
export const experienceChoices = Object.freeze([
  'No previous work experience',
  'Has work experience',
  'Prefer to discuss with PESO',
]);
export const skillsChoices = Object.freeze([
  'Has skills or training to list',
  'New entrant / still learning',
]);
const nonempty = value => String(value ?? '').trim();

const hasMeaningfulNsrpValue = value => {
  const text = nonempty(value);
  return text && !/^(?:n\s*\/\s*a|none|not applicable|not provided|[-–—]+)$/i.test(text);
};

/**
 * Career metadata for matching, derived only from values in the official NSRP
 * controls. This keeps the saved matching profile useful without asking the
 * applicant to repeat education, work, or skills in a second form.
 */
export function applicantEssentialsFromNsrp({
  education = [],
  workRows = [],
  selectedSkills = [],
  trainingSkills = [],
  otherSkillsText = '',
  newEntrant = false,
  preferredOccupation = '',
  city = '',
} = {}) {
  const educationFacts = [...new Set(education.map(nonempty).filter(hasMeaningfulNsrpValue))];
  const skills = [...new Set([
    ...selectedSkills.map(nonempty).filter(value =>
      hasMeaningfulNsrpValue(value) &&
      !/^n\s*\/\s*a\b/i.test(value) &&
      !/^others?:?$/i.test(value)),
    ...trainingSkills.map(nonempty).filter(hasMeaningfulNsrpValue),
    nonempty(otherSkillsText),
  ].filter(hasMeaningfulNsrpValue))].slice(0, 40);
  const hasWork = workRows.some(row => {
    const values = (Array.isArray(row) ? row : [row]).map(nonempty);
    const company = values[0] || '';
    if (/^n\s*\/\s*a$/i.test(company)) return false;
    return values.some(hasMeaningfulNsrpValue);
  });
  const explicitNoWork = Boolean(newEntrant) || workRows.some(row =>
    /^n\s*\/\s*a$/i.test(nonempty(Array.isArray(row) ? row[0] : row)),
  );

  return {
    education: educationFacts.join('; ').slice(0, 5000),
    experience: hasWork ? 'Has work experience' : explicitNoWork ? 'No previous work experience' : '',
    skillsStage: skills.length ? 'Has skills or training to list' : '',
    skills: skills.join(', ').slice(0, 5000),
    preferredOccupation: nonempty(preferredOccupation).slice(0, 120),
    city: nonempty(city).slice(0, 100),
  };
}

export function applicantCareerEntries(details = {}) {
  return [
    { label: 'Highest education attained', fieldKey: 'applicant.highestEducation', value: nonempty(details.education) },
    { label: 'Work experience status', fieldKey: 'applicant.experienceStatus', value: nonempty(details.experience) },
    { label: 'Career readiness stage', fieldKey: 'applicant.skillsStage', value: nonempty(details.skillsStage) },
    ...(details.skillsStage === skillsChoices[0] && nonempty(details.skills)
      ? [{ label: 'Other skills acquired', fieldKey: 'applicant.skills', value: nonempty(details.skills) }]
      : []),
  ].filter(entry => entry.value);
}
export function validateApplicantEssentials(data = {}, { nsrp = true } = {}) {
  const missing = [];
  const first = nonempty(data.firstName);
  const last = nonempty(data.lastName);
  const full = nonempty(data.fullName);
  const completeName = nsrp ? Boolean(first && last)
    : Boolean((first && last) || full.split(/\s+/).filter(Boolean).length >= 2);
  if (!completeName) missing.push({ key: 'firstName', label: 'Your real first and last name' });
  if (!nonempty(data.email) && !nonempty(data.phone)) missing.push({ key: 'email', label: 'An email address or mobile number' });
  if (nsrp && !nonempty(data.city)) missing.push({ key: 'city', label: 'Your city or municipality' });
  if (nsrp && !nonempty(data.preferredOccupation)) missing.push({ key: 'preferredOccupation', label: 'A preferred occupation (or "Open to opportunities")' });
  if (!educationChoices.includes(data.education)) missing.push({ key: 'education', label: 'Highest schooling or currently studying' });
  if (!experienceChoices.includes(data.experience)) missing.push({ key: 'experience', label: 'Experience status (new entrants can select no experience)' });
  if (!skillsChoices.includes(data.skillsStage)) missing.push({ key: 'skillsStage', label: 'Whether you have skills to list or are still learning' });
  if (data.skillsStage === skillsChoices[0] && !nonempty(data.skills)) {
    missing.push({ key: 'skills', label: 'Your skills or training (or choose "still learning")' });
  }
  return missing;
}

/**
 * Career answers the applicant already gave in the other editor (resume ↔
 * NSRP), sent by Flutter so they are not asked twice. Unknown values are
 * dropped rather than guessed.
 */
export function knownEssentialsFrom(raw) {
  const data = raw && typeof raw === 'object' && !Array.isArray(raw) ? raw : {};
  const skillsStage = skillsChoices.includes(data.skillsStage) ? data.skillsStage : '';
  return {
    education: educationChoices.includes(data.education) ? data.education : '',
    experience: experienceChoices.includes(data.experience) ? data.experience : '',
    skillsStage,
    skills: skillsStage === skillsChoices[0] ? nonempty(data.skills).slice(0, 5000) : '',
  };
}

export const hasKnownEssentials = known =>
  Boolean(known.education || known.experience || known.skillsStage);
