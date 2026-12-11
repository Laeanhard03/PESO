/// A single live export source for every registered job seeker (with or
/// without an application) and every saved application status.
/// The "All Applicants" sheet holds every record, while each application is
/// also grouped into a monthly sheet based on its submitted date.
/// Normalization is pure for regression testing without a database.

const STATUS_LABELS = Object.freeze({
  submitted: 'Submitted',
  under_review: 'Under Review',
  matched: 'Matched',
  accepted: 'Accepted',
  rejected: 'Needs Support (not selected)',
  not_matched: 'Needs Support (not selected)',
  ongoing: 'Ongoing',
  action_required: 'Action Required',
});

const ANSWER_COLUMNS = Object.freeze([
  ['experience', 'Experience'],
  ['availability', 'Availability'],
  ['willingToWork', 'Willing to work'],
  ['interviewWilling', 'Interview willingness'],
  ['driverLicense', 'Driving license'],
  ['certificate', 'Certificate'],
  ['education', 'Education'],
  ['computerSkills', 'Computer skills'],
  ['workLocation', 'Work location preference'],
  ['schedule', 'Work schedule preference'],
  ['skills', 'Task familiarity'],
  ['interview', 'Interview readiness'],
  ['officeTools', 'Office and digital tools'],
  ['customerService', 'Customer service'],
  ['handsOn', 'Hands-on experience'],
  ['support', 'Requested PESO support'],
  ['preference', 'Job priorities'],
  // Post-evaluation MRQ items are additional PESO application details,
  // never inputs to the occupation AI scoring process.
  ['roleRequirements', 'Role requirements reviewed'],
  ['workArrangement', 'Preferred work arrangement'],
  ['learning', 'Interest in additional training'],
]);

// Column order: the submitted date leads, followed by the applicant identity
// block (including age, birth date and school), the job block, and finally the
// screening answers.
const COLUMNS = Object.freeze([
  'Submitted Date',
  'Applicant Name',
  'Email',
  'Barangay / Location',
  'AGE',
  'DATE OF BIRTH',
  'SCHOOL',
  'Phone',
  'Years Experience',
  'Job Title',
  'Employer',
  'Job Location',
  'Match Score',
  'Application Status',
  'Pipeline Category',
  'Registered Date',
  ...ANSWER_COLUMNS.map(([, label]) => label),
  'Additional screening responses',
]);

const MONTH_NAMES = Object.freeze([
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
]);

// The report always carries these tabs even when a month has no applicants.
const MONTH_RANGE_START = Object.freeze({ year: 2026, month: 11 });
const MONTH_RANGE_END = Object.freeze({ year: 2027, month: 11 });

function excelSafe(value) {
  const text = String(value ?? '').slice(0, 32000);
  // Cell strings beginning with Excel formula triggers must remain text.
  return /^[=+\-@\t\r]/.test(text) ? "'" + text : text;
}

function when(value) {
  if (value instanceof Date) return value.toISOString();
  if (typeof value === 'number') return new Date(value).toISOString();
  return String(value ?? '');
}

function toDate(value) {
  if (value instanceof Date) {
    return Number.isNaN(value.getTime()) ? null : value;
  }
  if (typeof value === 'number') {
    const date = new Date(value);
    return Number.isNaN(date.getTime()) ? null : date;
  }
  if (typeof value === 'string' && value.trim() !== '') {
    const date = new Date(value);
    return Number.isNaN(date.getTime()) ? null : date;
  }
  return null;
}

function monthStart(value) {
  const date = toDate(value);
  if (!date) return null;
  return new Date(Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), 1));
}

function monthLabel(date) {
  return MONTH_NAMES[date.getUTCMonth()] + ' ' + date.getUTCFullYear();
}

function numberOrBlank(value) {
  if (value === null || value === undefined || value === '') return '';
  const number = Number(value);
  return Number.isFinite(number) ? number : '';
}

function category(status, hasApplication) {
  if (!hasApplication) return 'Not Yet Applied';
  if (status === 'matched' || status === 'accepted') return 'Successful';
  if (status === 'rejected' || status === 'not_matched') return 'Needs Support';
  return 'Under Review';
}

function answerCells(answerData) {
  const cells = {};
  for (const [key, label] of ANSWER_COLUMNS) cells[label] = excelSafe(answerData[key]);
  return cells;
}

function recordToRow(record) {
  return COLUMNS.map((column) => record[column] ?? '');
}

function applicationRecord(app, profile) {
  const answerData = app.answers && typeof app.answers === 'object' && !Array.isArray(app.answers)
    ? app.answers : {};
  const status = String(app.status || 'submitted');
  return {
    'Submitted Date': excelSafe(when(app.submittedAt)),
    'Applicant Name': excelSafe(app.applicantName || profile.displayName || profile.email || ''),
    'Email': excelSafe(app.email || profile.email),
    'Barangay / Location': excelSafe(profile.barangay || profile.location || app.location || ''),
    'AGE': numberOrBlank(profile.age ?? profile.pesoFormData?.age),
    'DATE OF BIRTH': excelSafe(profile.dateOfBirth || profile.pesoFormData?.dateOfBirth || ''),
    'SCHOOL': excelSafe(profile.educationLevel || profile.school || profile.pesoFormData?.educationLevel || ''),
    'Phone': excelSafe(profile.phoneNumber),
    'Years Experience': numberOrBlank(profile.yearsExperience),
    'Job Title': excelSafe(app.jobTitle),
    'Employer': excelSafe(app.employer),
    'Job Location': excelSafe(app.location),
    'Match Score': numberOrBlank(app.matchScore),
    'Application Status': STATUS_LABELS[status] || excelSafe(status),
    'Pipeline Category': category(status, true),
    'Registered Date': excelSafe(when(profile.createdAt)),
    ...answerCells(answerData),
    'Additional screening responses': excelSafe(Object.entries(answerData)
      .filter(([key]) => !ANSWER_COLUMNS.some(([name]) => name === key))
      .map(([key, value]) => key + ': ' + String(value ?? '')).join('\n')),
  };
}

function registeredRecord(profile) {
  return {
    'Submitted Date': '',
    'Applicant Name': excelSafe(profile.displayName ||
      [profile.firstName, profile.lastName].filter(Boolean).join(' ') ||
      profile.email || ''),
    'Email': excelSafe(profile.email),
    'Barangay / Location': excelSafe(profile.barangay || profile.location),
    'AGE': numberOrBlank(profile.age ?? profile.pesoFormData?.age),
    'DATE OF BIRTH': excelSafe(profile.dateOfBirth || profile.pesoFormData?.dateOfBirth || ''),
    'SCHOOL': excelSafe(profile.educationLevel || profile.school || profile.pesoFormData?.educationLevel || ''),
    'Phone': excelSafe(profile.phoneNumber),
    'Years Experience': numberOrBlank(profile.yearsExperience),
    'Job Title': excelSafe(profile.professionalTitle || ''),
    'Employer': '',
    'Job Location': '',
    'Match Score': '',
    'Application Status': 'Not Yet Applied',
    'Pipeline Category': 'Not Yet Applied',
    'Registered Date': excelSafe(when(profile.createdAt)),
    ...answerCells({}),
    'Additional screening responses': '',
  };
}

export function buildAdminWorkbookRows({ profiles = [], applications = [] } = {}) {
  const profileByUid = new Map(
    profiles.filter((p) => p && p.uid && p.role !== 'admin' && p.firebaseAuthAccountDeleted !== true)
      .map((profile) => [String(profile.uid), profile]),
  );
  const matchedUids = new Set();
  const entries = [];

  for (const app of applications) {
    if (!app) continue;
    const uid = String(app.uid || app.applicantUid || '');
    const profile = profileByUid.get(uid) || {};
    entries.push({
      row: recordToRow(applicationRecord(app, profile)),
      submittedDate: toDate(app.submittedAt),
      name: String(app.applicantName || profile.displayName || profile.email || ''),
      title: String(app.jobTitle || ''),
    });
    if (uid) matchedUids.add(uid);
  }

  for (const [uid, profile] of profileByUid) {
    if (matchedUids.has(uid)) continue;
    entries.push({
      row: recordToRow(registeredRecord(profile)),
      submittedDate: null,
      name: String(profile.displayName ||
        [profile.firstName, profile.lastName].filter(Boolean).join(' ') ||
        profile.email || ''),
      title: String(profile.professionalTitle || ''),
    });
  }

  // Newest applications first; registered-only profiles (no submitted date) last.
  entries.sort((a, b) => {
    const at = a.submittedDate ? a.submittedDate.getTime() : -Infinity;
    const bt = b.submittedDate ? b.submittedDate.getTime() : -Infinity;
    if (bt !== at) return bt - at;
    return a.name.localeCompare(b.name) || a.title.localeCompare(b.title);
  });

  const monthGroups = new Map();
  function groupFor(date) {
    const start = monthStart(date);
    const key = start.getTime();
    if (!monthGroups.has(key)) {
      monthGroups.set(key, { label: monthLabel(start), sortKey: key, rows: [] });
    }
    return monthGroups.get(key);
  }

  // Guarantee the base month tabs exist even when empty.
  let cursor = new Date(Date.UTC(MONTH_RANGE_START.year, MONTH_RANGE_START.month, 1));
  const end = new Date(Date.UTC(MONTH_RANGE_END.year, MONTH_RANGE_END.month, 1));
  while (cursor <= end) {
    groupFor(cursor);
    cursor = new Date(Date.UTC(cursor.getUTCFullYear(), cursor.getUTCMonth() + 1, 1));
  }

  // Group each application into its submitted month; any month outside the base
  // range (e.g. 2028) is auto-added with its year.
  for (const entry of entries) {
    if (!entry.submittedDate) continue;
    groupFor(entry.submittedDate).rows.push(entry.row);
  }

  const sections = { 'All Applicants': entries.map((entry) => entry.row) };
  for (const group of [...monthGroups.values()].sort((a, b) => a.sortKey - b.sortKey)) {
    sections[group.label] = group.rows;
  }
  return { headers: [...COLUMNS], sections };
}

export async function generateAdminWorkbookBuffer(data) {
  const XLSX = await import('xlsx');
  const report = buildAdminWorkbookRows(data);
  const workbook = XLSX.utils.book_new();
  for (const [name, rows] of Object.entries(report.sections)) {
    const sheet = XLSX.utils.aoa_to_sheet([report.headers, ...rows]);
    sheet['!cols'] = report.headers.map((header) => ({
      wch: Math.max(18, Math.min(header.length + 5, 38)),
    }));
    sheet['!autofilter'] = {
      ref: 'A1:' + XLSX.utils.encode_col(report.headers.length - 1) + (rows.length + 1),
    };
    XLSX.utils.book_append_sheet(workbook, sheet, name);
  }
  return XLSX.write(workbook, { type: 'buffer', bookType: 'xlsx' });
}
