const PROFILE_LIMITS = Object.freeze({
  inputChars: 300_000,
  fullName: 160,
  email: 254,
  phoneNumber: 32,
  address: 240,
  city: 100,
  professionalTitle: 120,
  dateOfBirth: 10,
  religion: 80,
  placeOfBirth: 100,
  height: 24,
  civilStatus: 24,
  educationCount: 8,
  educationItemChars: 300,
  employmentHistoryCount: 8,
  employmentHistoryItemChars: 400,
  skillsCount: 20,
  skillItemChars: 100,
  certificationsCount: 12,
  certificationItemChars: 180,
});

const FIELD_DEFINITIONS = [
  { key: 'fullName', kind: 'name', labels: ['full name', 'applicant name', 'name'] },
  { key: 'firstName', kind: 'namePart', labels: ['first name', 'given name'] },
  { key: 'middleName', kind: 'namePart', labels: ['middle name', 'middle initial'] },
  { key: 'lastName', kind: 'namePart', labels: ['last name', 'family name', 'surname'] },
  { key: 'email', kind: 'email', labels: ['email address', 'e-mail', 'email'] },
  { key: 'phoneNumber', kind: 'phone', labels: ['telephone number', 'mobile number', 'cellphone number', 'cellular number', 'contact number', 'phone number', 'telephone', 'mobile', 'cellphone', 'phone'] },
  { key: 'address', kind: 'scalar', labels: ['complete address', 'current address', 'home address', 'address'] },
  { key: 'city', kind: 'scalar', labels: ['city or municipality', 'municipality', 'city', 'town'] },
  { key: 'professionalTitle', kind: 'scalar', labels: ['professional title', 'job title', 'current position', 'occupation', 'position'] },
  { key: 'dateOfBirth', kind: 'date', labels: ['date of birth', 'birth date', 'dob'] },
  { key: 'sex', kind: 'sex', labels: ['sex', 'gender'] },
  { key: 'religion', kind: 'scalar', labels: ['religion', 'religious affiliation'] },
  { key: 'placeOfBirth', kind: 'scalar', labels: ['place of birth', 'birthplace'] },
  { key: 'height', kind: 'height', labels: ['height'] },
  { key: 'civilStatus', kind: 'civilStatus', labels: ['civil status', 'marital status'] },
  { key: 'yearsExperience', kind: 'years', labels: ['years of experience', 'years experience', 'total experience'] },
  { key: 'education', kind: 'list', labels: ['educational background', 'educational attainment', 'education'] },
  { key: 'employmentHistory', kind: 'list', labels: ['employment history', 'professional experience', 'work experience', 'employment'] },
  { key: 'skills', kind: 'list', labels: ['technical skills', 'core competencies', 'other skills', 'skills'] },
  { key: 'certifications', kind: 'list', labels: ['certifications', 'certificates', 'licenses', 'licences'] },
];

const SECTION_HEADINGS = new Map([
  ['education', 'education'],
  ['educational background', 'education'],
  ['educational attainment', 'education'],
  ['employment history', 'employmentHistory'],
  ['professional experience', 'employmentHistory'],
  ['work experience', 'employmentHistory'],
  ['experience', 'employmentHistory'],
  ['employment', 'employmentHistory'],
  ['skills', 'skills'],
  ['technical skills', 'skills'],
  ['core competencies', 'skills'],
  ['certifications', 'certifications'],
  ['certificates', 'certifications'],
  ['training and certifications', 'certifications'],
]);

const TEMPLATE_VALUE = /\b(?:sample|placeholder|lorem ipsum|tbd|to be completed|not available|not provided|your name|name here|school here|company here|employer here|test candidate|test school|test employer|sample school|sample university|sample employer|sample company|example school|example university|example employer|example company|n\s*\/\s*a)\b/i;
const TEMPLATE_ADDRESS = /\b(?:test|sample|example)\s+(?:street|st\.?|road|rd\.?|avenue|ave\.?|city|address|barangay|village|subdivision)\b/i;
const PRIVATE_IDENTIFIER = /\b(?:sss|tin|gsis|philhealth|pag\s*[- ]?ibig|umid|passport|national\s+id|government\s+id|voter(?:'s)?\s+id|household\s+id|id\s+(?:number|no\.?))\b/i;
const LONG_ID_NUMBER = /\b\d{8,}\b/;
const PLACEHOLDER_SCALAR = /^(?:[-–—]+|[?*#]+|unknown|none|nil|n\s*\/\s*a|not\s+(?:available|provided|applicable|specified)|tbd|to\s+be\s+determined|redacted)$/i;
const FIELD_BY_LABEL = new Map();

for (const definition of FIELD_DEFINITIONS) {
  for (const label of definition.labels) FIELD_BY_LABEL.set(label, definition);
}

const labelAlternatives = FIELD_DEFINITIONS.flatMap((definition) => definition.labels)
  .sort((a, b) => b.length - a.length)
  .map((label) => label.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
  .join('|');
const LABELED_FIELD_PATTERN = new RegExp(
  `(?:^|[;|.!?]\\s+|\\s{2,})(${labelAlternatives})\\s*[:=–—-]\\s*`,
  'gi',
);

function emptyProfile() {
  return {
    fullName: '', firstName: '', middleName: '', lastName: '', email: '',
    phoneNumber: '', address: '', city: '', professionalTitle: '',
    dateOfBirth: '', sex: '', sexSourceQuote: '', religion: '',
    placeOfBirth: '', height: '', civilStatus: '', education: [],
    employmentHistory: [], skills: [], certifications: [], yearsExperience: 0,
  };
}

function cleanText(value) {
  return String(value ?? '').replace(/\u0000/g, ' ').replace(/\r\n?/g, '\n')
    .replace(/[\t\f\v ]+/g, ' ').trim();
}

function stripPageMarker(line) {
  return String(line || '').replace(/^\s*(?:(?:PDF\s+)?Page\s+\d+(?:\s*;\s*OCR\s+confidence\s+\d+%)?\s*:\s*)+/i, '').trim();
}

function normalizeLabel(value) {
  return String(value || '').toLowerCase().replace(/\s+/g, ' ').trim();
}

function isTemplateLike(value) {
  const text = cleanText(value);
  return !text || PLACEHOLDER_SCALAR.test(text) || TEMPLATE_VALUE.test(text) ||
    TEMPLATE_ADDRESS.test(text) || /\b(?:enter|insert|type|write)\s+(?:your|the)\b/i.test(text);
}

function isSensitiveOrIdentifier(value) {
  const text = String(value || '');
  return PRIVATE_IDENTIFIER.test(text) || LONG_ID_NUMBER.test(text);
}

function isReadable(value) {
  const text = cleanText(value);
  if (!text || /[\uFFFD\u2588\u2591-\u2593]{2,}/u.test(text)) return false;
  const letters = (text.match(/[\p{L}]/gu) || []).length;
  return letters >= 2 && letters / Math.max(1, text.length) >= 0.28;
}

function cleanValue(value, maxChars) {
  const text = cleanText(value).replace(/^[\s:;,.|–—-]+|[\s;|]+$/g, '').trim()
    .replace(/[.!?]+$/g, '').trim();
  if (!text || text.length > maxChars || isTemplateLike(text) || isSensitiveOrIdentifier(text) || !isReadable(text)) return '';
  return text;
}

function sentenceBound(value) {
  // Inline extraction is intentionally conservative. A sentence-ending period
  // followed by another capitalized word is treated as a boundary so unrelated
  // unlabelled facts are not swept into the preceding field.
  const match = /[.!?]\s+(?=[A-Z][a-z])/u.exec(value);
  return match ? value.slice(0, match.index) : value;
}

function collectLabelSegments(line) {
  const matches = [];
  LABELED_FIELD_PATTERN.lastIndex = 0;
  let match;
  while ((match = LABELED_FIELD_PATTERN.exec(line)) !== null) {
    const label = normalizeLabel(match[1]);
    const definition = FIELD_BY_LABEL.get(label);
    if (!definition) continue;
    const markerEnd = LABELED_FIELD_PATTERN.lastIndex;
    matches.push({ definition, label: match[1], markerStart: match.index, valueStart: markerEnd });
  }
  return matches.map((item, index) => {
    const next = matches[index + 1];
    const end = next ? next.markerStart : line.length;
    const rawValue = line.slice(item.valueStart, end).trim();
    return { ...item, rawValue: sentenceBound(rawValue) };
  });
}

function nameParts(value, { allowSingle = false, explicit = false } = {}) {
  const cleaned = cleanText(value).replace(/^[,.;:]+|[,.;:]+$/g, '').trim();
  if (!cleaned || cleaned.length > PROFILE_LIMITS.fullName || isTemplateLike(cleaned) ||
      isSensitiveOrIdentifier(cleaned)) return null;
  const tokens = cleaned.split(/\s+/);
  if (tokens.length < (allowSingle ? 1 : 2) || tokens.length > 5 ||
      !tokens.every((token) => /^[\p{L}][\p{L}'’.\-]*$/u.test(token))) return null;
  if (!explicit && tokens.every((token) => token === token.toUpperCase())) return null;
  if (tokens.some((token) => /^(?:resume|curriculum|vitae|profile|summary|objective|skills|education|experience)$/i.test(token))) return null;
  if (tokens.length === 1) return { value: tokens[0], firstName: tokens[0], middleName: '', lastName: '' };
  return {
    value: tokens.join(' '),
    firstName: tokens[0],
    middleName: tokens.length > 2 ? tokens.slice(1, -1).join(' ') : '',
    lastName: tokens.at(-1),
  };
}

function normalizeEmail(value) {
  const text = cleanValue(value, PROFILE_LIMITS.email).toLowerCase();
  if (!text || !/^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/i.test(text) ||
      text.includes('..')) return '';
  return text;
}

function normalizePhone(value) {
  const text = cleanText(value);
  if (!text || text.length > PROFILE_LIMITS.phoneNumber || !/^\+?[\d\s().-]+$/.test(text)) return '';
  const digits = text.replace(/\D/g, '');
  if (digits.length < 8 || digits.length > 15 || /^([0-9])\1+$/.test(digits) ||
      /^0{3,}/.test(digits) || /^(?:0123456789|1234567890)$/.test(digits)) return '';
  return `${text.startsWith('+') ? '+' : ''}${digits}`;
}

const MONTHS = new Map([
  ['jan', 1], ['january', 1], ['feb', 2], ['february', 2], ['mar', 3], ['march', 3],
  ['apr', 4], ['april', 4], ['may', 5], ['jun', 6], ['june', 6], ['jul', 7],
  ['july', 7], ['aug', 8], ['august', 8], ['sep', 9], ['sept', 9], ['september', 9],
  ['oct', 10], ['october', 10], ['nov', 11], ['november', 11], ['dec', 12], ['december', 12],
]);

function validIsoDate(year, month, day) {
  if (!Number.isInteger(year) || year < 1900 || year > new Date().getUTCFullYear() ||
      month < 1 || month > 12 || day < 1 || day > 31) return '';
  const date = new Date(Date.UTC(year, month - 1, day));
  if (date.getUTCFullYear() !== year || date.getUTCMonth() !== month - 1 || date.getUTCDate() !== day) return '';
  return `${String(year).padStart(4, '0')}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
}

function normalizeBirthDate(value) {
  const text = cleanText(value).replace(/[,.]+$/g, '').trim();
  if (!text || isTemplateLike(text) || isSensitiveOrIdentifier(text)) return '';
  let match = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(text);
  if (match) return validIsoDate(Number(match[1]), Number(match[2]), Number(match[3]));
  match = /^(\d{1,2})\s+([a-z]+)\.?\s+(\d{4})$/i.exec(text);
  if (match) {
    const month = MONTHS.get(match[2].toLowerCase());
    return month ? validIsoDate(Number(match[3]), month, Number(match[1])) : '';
  }
  match = /^([a-z]+)\.?\s+(\d{1,2}),?\s+(\d{4})$/i.exec(text);
  if (match) {
    const month = MONTHS.get(match[1].toLowerCase());
    return month ? validIsoDate(Number(match[3]), month, Number(match[2])) : '';
  }
  // Numeric day/month formats are ambiguous across locales, so they need review.
  return '';
}

function normalizeSex(value) {
  const text = cleanText(value).toLowerCase();
  if (text === 'male') return 'Male';
  if (text === 'female') return 'Female';
  if (text === 'other') return 'Other';
  return '';
}

function normalizeHeight(value) {
  const text = cleanText(value).toLowerCase();
  let match = /^(\d{2,3}(?:\.\d+)?)\s*(?:cm|centimet(?:er|re)s?)$/.exec(text);
  if (match) {
    const cm = Number(match[1]);
    return cm >= 90 && cm <= 230 ? `${Number.isInteger(cm) ? cm : cm.toFixed(1)} cm` : '';
  }
  match = /^(\d)\s*(?:ft|feet|')\s*(\d{1,2})\s*(?:in|inches|\")?$/.exec(text);
  if (match) {
    const feet = Number(match[1]);
    const inches = Number(match[2]);
    const cm = (feet * 12 + inches) * 2.54;
    return feet >= 3 && feet <= 8 && inches < 12 && cm >= 90 && cm <= 230
      ? `${feet} ft ${inches} in` : '';
  }
  return '';
}

function normalizeCivilStatus(value) {
  const text = cleanText(value).toLowerCase().replace(/\s+/g, ' ');
  const statuses = new Map([
    ['single', 'Single'], ['never married', 'Single'], ['married', 'Married'],
    ['widowed', 'Widowed'], ['separated', 'Separated'], ['divorced', 'Divorced'],
    ['annulled', 'Annulled'],
  ]);
  return statuses.get(text) || '';
}

function normalizeYears(value) {
  const text = cleanText(value).replace(/,/g, '');
  const match = /^(\d{1,2})(?:\.\d+)?\s*(?:years?|yrs?)?$/i.exec(text);
  if (!match) return 0;
  const years = Math.floor(Number(match[1]));
  return years >= 0 && years <= 70 ? years : 0;
}

function listLimits(key) {
  if (key === 'education') return [PROFILE_LIMITS.educationCount, PROFILE_LIMITS.educationItemChars];
  if (key === 'employmentHistory') return [PROFILE_LIMITS.employmentHistoryCount, PROFILE_LIMITS.employmentHistoryItemChars];
  if (key === 'skills') return [PROFILE_LIMITS.skillsCount, PROFILE_LIMITS.skillItemChars];
  return [PROFILE_LIMITS.certificationsCount, PROFILE_LIMITS.certificationItemChars];
}

function splitListValue(value, key) {
  const separators = key === 'skills' || key === 'certifications' ? /[,;|\n]+/ : /[;|\n]+/;
  return String(value || '').split(separators).map((item) => cleanValue(item, listLimits(key)[1])).filter(Boolean);
}

function addListValues(profile, key, values) {
  const [count, maxChars] = listLimits(key);
  const current = profile[key];
  const seen = new Set(current.map((item) => item.toLowerCase()));
  for (const candidate of values) {
    if (current.length >= count) break;
    const value = cleanValue(candidate, maxChars);
    if (!value || seen.has(value.toLowerCase())) continue;
    current.push(value);
    seen.add(value.toLowerCase());
    if (current.length >= count) break;
  }
}

function setNameFromFull(profile, value, explicit = true) {
  if (profile.fullName) return;
  const parsed = nameParts(value, { explicit });
  if (!parsed || !parsed.lastName) return;
  profile.fullName = parsed.value;
  profile.firstName = parsed.firstName;
  profile.middleName = parsed.middleName;
  profile.lastName = parsed.lastName;
}

function applyLabeledValue(profile, segment) {
  const { definition } = segment;
  const key = definition.key;
  const raw = segment.rawValue;
  if (definition.kind === 'list') {
    if (raw) addListValues(profile, key, splitListValue(raw, key));
    return;
  }
  if (!raw || profile[key] && key !== 'sex') return;
  if (definition.kind === 'name') {
    setNameFromFull(profile, cleanValue(raw, PROFILE_LIMITS.fullName), true);
    return;
  }
  if (definition.kind === 'namePart') {
    const value = cleanValue(raw, 60);
    const parsed = nameParts(value, { allowSingle: true, explicit: true });
    if (parsed && value.split(/\s+/).length === 1) profile[key] = parsed.value;
    return;
  }
  if (definition.kind === 'email') {
    profile.email = normalizeEmail(raw);
    return;
  }
  if (definition.kind === 'phone') {
    profile.phoneNumber = normalizePhone(raw);
    return;
  }
  if (definition.kind === 'date') {
    profile.dateOfBirth = normalizeBirthDate(raw);
    return;
  }
  if (definition.kind === 'sex') {
    const sex = normalizeSex(raw);
    if (sex) {
      profile.sex = sex;
      profile.sexSourceQuote = `${segment.label.trim()}: ${sex}`;
    }
    return;
  }
  if (definition.kind === 'height') {
    profile.height = normalizeHeight(raw);
    return;
  }
  if (definition.kind === 'civilStatus') {
    profile.civilStatus = normalizeCivilStatus(raw);
    return;
  }
  if (definition.kind === 'years') {
    profile.yearsExperience = normalizeYears(raw);
    return;
  }
  const maxChars = PROFILE_LIMITS[key] || 120;
  profile[key] = cleanValue(raw, maxChars);
}

function getSectionHeading(line) {
  const heading = normalizeLabel(line.replace(/[:：]$/, '').trim());
  return SECTION_HEADINGS.get(heading) || '';
}

function isDocumentHeading(line) {
  return /^(?:resume|curriculum vitae|cv|professional summary|profile|objective|references|personal information|personal details)$/i.test(cleanText(line).replace(/[:：]$/, ''));
}

function processSections(profile, lines) {
  let section = '';
  for (const rawLine of lines) {
    const line = stripPageMarker(rawLine).replace(/^[•·▪◦*-]\s*/, '').trim();
    if (!line) continue;
    const heading = getSectionHeading(line);
    if (heading) {
      section = heading;
      continue;
    }
    const segments = collectLabelSegments(line);
    if (segments.length) {
      for (const segment of segments) applyLabeledValue(profile, segment);
      // A field heading begins a fresh section; a scalar field ends one.
      const finalDefinition = segments.at(-1).definition;
      section = finalDefinition.kind === 'list' && !segments.at(-1).rawValue
        ? finalDefinition.key : '';
      continue;
    }
    if (!section || isDocumentHeading(line) || isSensitiveOrIdentifier(line) || isTemplateLike(line)) continue;
    if (!isReadable(line) || line.length > 500) continue;
    const candidates = section === 'skills' || section === 'certifications'
      ? line.split(/[,;|]+/) : [line];
    addListValues(profile, section, candidates);
  }
}

function parseTopName(profile, lines) {
  if (profile.fullName) return;
  let examined = 0;
  let previousNonempty = '';
  for (const rawLine of lines) {
    const line = stripPageMarker(rawLine).replace(/^[•·▪◦*-]\s*/, '').trim();
    if (!line) continue;
    examined += 1;
    if (examined > 6) return;
    if (collectLabelSegments(line).length || isDocumentHeading(line) || getSectionHeading(line)) {
      previousNonempty = line;
      continue;
    }
    const looksLikeNonName = /\b(?:analyst|manager|engineer|assistant|specialist|coordinator|director|developer|designer|accountant|teacher|nurse|technician|officer|consultant|associate|clerk|supervisor|executive|representative|operator|driver|chef|architect|scientist|intern|administrator|encoder|bachelor|master|doctor|science|arts|education|school|university|college|data|profile|summary|objective|skills|experience|full|given|first|middle|last|name)\b/i.test(line);
    const followsResumeBanner = /\b(?:resume|curriculum vitae|cv)\b/i.test(previousNonempty);
    const uppercaseName = line === line.toUpperCase() && followsResumeBanner &&
      !looksLikeNonName && !/[|\d@]/.test(line);
    previousNonempty = line;
    const parsed = nameParts(line, { explicit: uppercaseName });
    if (parsed?.lastName) {
      profile.fullName = parsed.value;
      profile.firstName = parsed.firstName;
      profile.middleName = parsed.middleName;
      profile.lastName = parsed.lastName;
      return;
    }
  }
}

function parseUnlabeledContact(profile, lines) {
  for (const line of lines) {
    if (PRIVATE_IDENTIFIER.test(line)) continue;
    if (!profile.email) {
      const email = line.match(/[A-Z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Z0-9](?:[A-Z0-9-]{0,61}[A-Z0-9])?(?:\.[A-Z0-9](?:[A-Z0-9-]{0,61}[A-Z0-9])?)+/i)?.[0];
      if (email) profile.email = normalizeEmail(email);
    }
    if (!profile.phoneNumber) {
      const candidates = line.match(/\+?\d[\d\s().-]{6,}\d/g) || [];
      for (const candidate of candidates) {
        const digits = candidate.replace(/\D/g, '');
        // An unlabeled number needs an international prefix or the local
        // Philippine mobile pattern; arbitrary 10+ digit IDs are not phones.
        const hasPhoneLabel = /\b(?:phone|mobile|telephone|cellphone|contact)\b/i.test(line);
        const localMobile = /^09\d{9}$/.test(digits) || /^639\d{9}$/.test(digits);
        if (!candidate.trim().startsWith('+') && !hasPhoneLabel && !localMobile) continue;
        const phone = normalizePhone(candidate);
        if (phone) {
          profile.phoneNumber = phone;
          break;
        }
      }
    }
    if (profile.email && profile.phoneNumber) return;
  }
}

function parseTopResumeTitle(profile, lines) {
  if (profile.professionalTitle) return;
  let examined = 0;
  for (const rawLine of lines) {
    const line = stripPageMarker(rawLine).replace(/^[•·▪◦*-]\s*/, '').trim();
    if (!line) continue;
    examined += 1;
    if (examined > 10) return;
    if (!line.includes('|') || collectLabelSegments(line).length) continue;
    const candidate = line.split('|')[0].replace(/\s+\d+\s*$/, '').trim();
    if (!candidate || candidate.length > PROFILE_LIMITS.professionalTitle ||
        !/\b(?:analyst|manager|engineer|assistant|specialist|coordinator|director|developer|designer|accountant|teacher|nurse|technician|officer|consultant|associate|clerk|supervisor|executive|representative|operator|driver|chef|architect|scientist|intern|administrator)\b/i.test(candidate)) continue;
    const title = cleanValue(candidate, PROFILE_LIMITS.professionalTitle);
    if (title) {
      profile.professionalTitle = title;
      return;
    }
  }
}

function reconcileName(profile) {
  if (profile.fullName) return;
  if (profile.firstName && profile.lastName) {
    profile.fullName = [profile.firstName, profile.middleName, profile.lastName].filter(Boolean).join(' ');
  }
}

/**
 * Extract conservative, deterministic resume facts from already-read text.
 * Callers should pass only readable native PDF text or confidence-qualified OCR.
 * This parser never uses an external model and never infers sensitive fields.
 */
export function extractResumeProfileText(input) {
  const profile = emptyProfile();
  const text = cleanText(String(input ?? '').slice(0, PROFILE_LIMITS.inputChars));
  if (!text) return profile;
  const lines = text.split('\n').map(stripPageMarker);

  processSections(profile, lines);
  parseTopName(profile, lines);
  parseUnlabeledContact(profile, lines);
  parseTopResumeTitle(profile, lines);
  reconcileName(profile);
  return profile;
}
