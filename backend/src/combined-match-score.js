// The applicant-facing match % (1–100) for one job.
//
// It combines three parts, all from the applicant's saved NSRP Form 1 and
// resume (ticked part VII skills, written skills, resume skills, education,
// experience) compared with the job post:
//   40%  career field   – the Go mini_ai occupation score (unchanged Go model)
//   30%  job title      – how much of the job's name the applicant's skills cover
//   30%  qualifications – education, experience and skills the post asks for
// When the NSRP names a preferred occupation: 30 / 25 / 25 and 20% for how
// well that occupation matches the job name and qualifications.
// The Go model is not modified; its own score is kept as `fieldScore`.

export const SCORE_WEIGHTS = Object.freeze({ field: 0.4, title: 0.3, qualifications: 0.3 });
// When the NSRP names a preferred occupation, it counts too.
export const PREFERRED_WEIGHTS = Object.freeze({
  field: 0.3, title: 0.25, qualifications: 0.25, preferred: 0.2,
});

const STOP_WORDS = new Set(['and', 'the', 'for', 'with', 'of', 'in', 'at', 'to', 'or', 'a', 'an',
  'job', 'jobs', 'work', 'worker', 'staff', 'crew', 'opening', 'position', 'hiring', 'least',
  'must', 'willing', 'able', 'good', 'basic', 'skill', 'skills', 'knowledge', 'years', 'year',
  'experience', 'experienced', 'graduate', 'school', 'high', 'college', 'level', 'related',
  'preferred', 'applicant', 'applicants', 'published', 'through', 'feed', 'peso', 'montalban',
  'rodriguez', 'rizal', 'other', 'others', 'etc', 'all', 'any', 'one', 'can', 'will', 'from']);

// Same idea written in different words on a resume and on a job post.
const SAME_MEANING = Object.freeze({
  encoder: 'encod', encoding: 'encod', 'data entry': 'encod', typing: 'encod',
  driver: 'driv', driving: 'driv', rider: 'driv', courier: 'driv', delivery: 'driv',
  cashier: 'cash', cash: 'cash', clerk: 'clerical', clerical: 'clerical', filing: 'clerical',
  office: 'office', 'ms office': 'office', excel: 'office', word: 'office', computer: 'office',
  cook: 'cook', cooking: 'cook', kitchen: 'cook', baker: 'bak', bakery: 'bak', baking: 'bak',
  housekeeping: 'clean', cleaning: 'clean', janitor: 'clean', utility: 'clean', domestic: 'clean',
  customer: 'customer', service: 'service', sales: 'sales', selling: 'sales', promoter: 'sales',
  merchandiser: 'merchand', merchandising: 'merchand', warehouse: 'warehouse', warehouseman: 'warehouse',
  packer: 'pack', packing: 'pack', sorter: 'pack', sorting: 'pack', inventory: 'inventor',
  electrician: 'electric', electrical: 'electric', wiring: 'electric', plumber: 'plumb', plumbing: 'plumb',
  carpenter: 'carpent', carpentry: 'carpent', mason: 'mason', masonry: 'mason', rigger: 'rig', rigging: 'rig',
  mechanic: 'mechanic', automotive: 'mechanic', welder: 'weld', welding: 'weld', safety: 'safety',
  helper: 'helper', installer: 'install', installation: 'install', supervisor: 'supervis',
  supervising: 'supervis', supervision: 'supervis', manager: 'manag', management: 'manag',
  admin: 'admin', administration: 'admin', administrative: 'admin', administrator: 'admin', analyst: 'analy', analysis: 'analy',
  leasing: 'leas', lease: 'leas', building: 'building', guard: 'guard', security: 'guard',
  sewing: 'sew', dressmaking: 'sew', tailoring: 'sew', tailor: 'sew', beautician: 'beauty',
  hair: 'beauty', nail: 'beauty', gardening: 'garden', landscaping: 'garden', painter: 'paint',
  painting: 'paint', photography: 'photo', photographer: 'photo', teacher: 'teach', teaching: 'teach',
  nurse: 'nurs', nursing: 'nurs', caregiver: 'care', caregiving: 'care', accounting: 'account',
  accountant: 'account', bookkeeping: 'account', bookkeeper: 'account', it: 'it', programming: 'program',
  programmer: 'program', developer: 'program',
});

const EDUCATION_RANKS = [
  [/master|doctor|ph\.?d|post.?grad/, 6],
  [/college graduate|bachelor|degree holder|\bbs\b|\bba\b|university graduate/, 5],
  [/college (level|undergrad)|undergraduate|currently in college|some college/, 4],
  [/vocational|technical|tesda|nc ?i/, 4],
  [/senior high|shs|grade 12|k-?12/, 3],
  [/high school|secondary|junior high/, 2],
  [/elementary|primary|grade school/, 1],
];

function educationRank(text) {
  const value = String(text || '').toLowerCase();
  if (!value) return 0;
  for (const [pattern, rank] of EDUCATION_RANKS) if (pattern.test(value)) return rank;
  return 0;
}

function stem(word) {
  if (SAME_MEANING[word]) return SAME_MEANING[word];
  for (const ending of ['ings', 'ing', 'ers', 'er', 'ors', 'or', 'ists', 'ist', 'es', 's']) {
    if (word.length > ending.length + 3 && word.endsWith(ending)) return word.slice(0, -ending.length);
  }
  return word;
}

/** Comparable words of a text: lower case, no filler words, same-meaning words merged. */
export function meaningWords(text) {
  const value = String(text || '').toLowerCase();
  const words = new Set();
  for (const [phrase, root] of Object.entries(SAME_MEANING)) {
    if (phrase.includes(' ') && value.includes(phrase)) words.add(root);
  }
  for (const word of value.split(/[^a-z0-9]+/)) {
    if (word.length < 2 || STOP_WORDS.has(word) || /^\d+$/.test(word)) continue;
    if (word.length < 3 && !SAME_MEANING[word]) continue;
    words.add(stem(word));
  }
  return words;
}

function share(wanted, owned) {
  if (!wanted.size) return null;
  let hit = 0;
  for (const word of wanted) if (owned.has(word)) hit++;
  return hit / wanted.size;
}

/** Everything the applicant stated that can show what they are good at. */
export function applicantWords(applicant = {}) {
  return meaningWords([
    ...(applicant.skills || []), ...(applicant.certifications || []), ...(applicant.licenses || []),
    applicant.professionalTitle, applicant.resumeText,
  ].filter(Boolean).join(' ; '));
}

/**
 * The combined % and its three parts for one Go result row.
 * `job` is the saved job post; `owned` is applicantWords(applicant).
 */
export function combinedMatchScore({
  row, job, applicant, owned = applicantWords(applicant), preferred = [], checkedSkills = [],
}) {
  const field = Math.max(0, Math.min(100, Number(row?.score) || 0)) / 100;

  // Job title: the Go model's own title clues, or the title's words.
  const title = String(job?.title || row?.title || '').split(' — ')[0];
  const clues = (row?.matchedTitleClues || []).length;
  const missingClues = (row?.skillsToExplore || []).length;
  const fromClues = clues + missingClues ? clues / (clues + missingClues) : null;
  const fromWords = share(meaningWords(title), owned);
  const titleFit = Math.max(fromClues ?? 0, fromWords ?? 0);

  // Qualifications written on the post.
  const requirements = (Array.isArray(job?.requirements) ? job.requirements : [])
    .concat(Array.isArray(job?.requiredSkills) ? job.requiredSkills : [])
    .map(item => String(item || '')).filter(Boolean);
  // Eligibility: the education and experience the post asks for.
  const eligibility = [];
  const requiredEducation = Math.max(0, ...requirements.map(educationRank));
  if (requiredEducation) {
    const have = educationRank(applicant?.educationLevel);
    eligibility.push(have >= requiredEducation ? 1 : have ? 0.35 : 0.15);
  }
  const yearsLine = requirements.join(' ').toLowerCase().match(/(\d+)\s*\+?\s*years?/);
  if (yearsLine) {
    const need = Number(yearsLine[1]);
    const have = Number(applicant?.yearsExperience) || 0;
    eligibility.push(have >= need ? 1 : need ? Math.min(0.8, have / need) : 1);
  }
  // Skills the post asks for. Meeting only the education rule must not make
  // an unrelated job look qualified, so skills carry most of this part.
  const skillLines = requirements.filter(line => !educationRank(line) &&
    !/willing|resident|residing|located|age|years? old|male|female|single|married|height/i.test(line));
  const requirementWords = meaningWords(skillLines.join(' '));
  for (const word of meaningWords(title)) requirementWords.delete(word);
  const fromDescription = share(meaningWords(String(job?.description || '')), owned) ?? 0;
  const skillShare = share(requirementWords, owned);
  // A post without listed skills is judged by its field and title, with the
  // description as a small extra clue.
  const skillsFit = skillShare ?? (0.8 * Math.max(field, titleFit) + 0.2 * fromDescription);
  const eligible = eligibility.length
    ? eligibility.reduce((sum, value) => sum + value, 0) / eligibility.length
    : null;
  const qualifications = eligible === null ? skillsFit : 0.4 * eligible + 0.6 * skillsFit;

  // NSRP "Preferred occupation": how much of what the applicant wants to do
  // is this job's name and qualifications. Best of their 1–3 choices.
  // Only the job's name and listed qualifications count, not the general
  // description (it often names the employer's building, store or office).
  const postWords = meaningWords([title, ...requirements].join(' '));
  const titleWords = meaningWords(title);
  const preferredFits = (Array.isArray(preferred) ? preferred : [])
    .map(occupation => ({ occupation, words: meaningWords(occupation) }))
    .filter(item => item.words.size)
    .map(item => ({ occupation: item.occupation,
      fit: Math.max(share(item.words, postWords) ?? 0, share(titleWords, item.words) ?? 0),
      // At least half of the occupation's words are in the job's name.
      named: (share(item.words, titleWords) ?? 0) >= 0.5 }));
  const preferredFit = preferredFits.reduce((best, item) => Math.max(best, item.fit), -1);

  // Why this job belongs in the applicant's "Match" list: its name is one of
  // their preferred occupations, or the work of a part VII skill they ticked.
  // Only the job's name decides this (a qualification line such as "Computer
  // Science degree" or "administration" must not pull in unrelated jobs);
  // the listed qualifications still count in the %.
  const matchReasons = {
    preferredOccupations: preferredFits.filter(item => item.named).map(item => item.occupation),
    checkedSkills: (Array.isArray(checkedSkills) ? checkedSkills : [])
      .filter(skill => [...meaningWords((skill.phrases || [skill.label]).join(' '))]
        .some(word => titleWords.has(word)))
      .map(skill => skill.label),
  };

  const weights = preferredFit < 0 ? SCORE_WEIGHTS : PREFERRED_WEIGHTS;
  const total = weights.field * field + weights.title * titleFit +
    weights.qualifications * qualifications +
    (preferredFit < 0 ? 0 : weights.preferred * preferredFit);
  return {
    score: Math.max(1, Math.min(100, Math.round(total * 100))),
    breakdown: {
      field: Math.round(field * 100),
      title: Math.round(titleFit * 100),
      qualifications: Math.round(qualifications * 100),
      preferredOccupation: preferredFit < 0 ? null : Math.round(preferredFit * 100),
    },
    matchReasons,
  };
}
