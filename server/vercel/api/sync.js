// عيادة د محمد عبدالحافظ - the shared side of the clinic database.
//
// A Vercel serverless function in front of Turso (libSQL). The app never holds
// the database token: it calls this route with a small clinic key, and the
// function talks to Turso with the token kept in a Vercel environment variable.
//
// Routes (one function, so the hosting side only deploys one file)
//   GET  /api/sync?action=ping    health: does it reach Turso, how many tables
//   POST /api/sync?action=init    creates the tables (safe to run again)
//   POST /api/sync                { since, rows: { table: [row, …] } }
//                                 -> { now, rows: { table: [row, …] } }
//   POST /api/sync?action=sql     { sql, args } for a one-off admin query
//
// Environment variables (Vercel → Settings → Environment Variables)
//   TURSO_URL    libsql://clinic-…turso.io
//   TURSO_TOKEN  the database token
//   SYNC_KEY     the key the app sends in x-sync-key (CLINIC_SYNC_KEY works too)
//
// No dependencies: plain fetch + JSON, Node 18+.

const TABLES = {
  patients: {
    pk: 'id',
    version: 'updated_at',
    cols: ['id', 'name', 'phone', 'pass_text', 'pass_hash', 'username', 'file_no', 'age', 'created_at', 'updated_at', 'deleted'],
  },
  bookings: {
    pk: 'id',
    version: 'updated_at',
    cols: [
      'id', 'ref', 'patient_id', 'patient_name', 'patient_phone', 'visit_type_id', 'visit_type_name',
      'day', 'time', 'duration_min', 'price', 'status', 'note', 'doctor_note', 'rating',
      'proposed_day', 'proposed_time', 'additions', 'arrived_at', 'visit_note', 'queue_pos',
      'created_at', 'updated_at', 'deleted',
    ],
  },
  visit_types: {
    pk: 'id',
    version: 'updated_at',
    cols: ['id', 'name', 'duration_min', 'price', 'sort', 'active', 'updated_at', 'deleted'],
  },
  notifications: {
    pk: 'id',
    version: 'updated_at',
    cols: ['id', 'audience', 'phone', 'booking_id', 'kind', 'title', 'body', 'show_at', 'created_at', 'is_read', 'updated_at', 'deleted'],
  },
  booking_log: {
    pk: 'id',
    version: 'at',
    cols: ['id', 'booking_id', 'patient_name', 'action', 'detail', 'actor', 'at'],
  },
  settings: {
    pk: 'key',
    version: 'updated_at',
    cols: ['key', 'value', 'updated_at', 'deleted'],
  },
};

// Only these setting keys travel between devices. Passwords, sessions and
// per-device preferences stay on the device that owns them.
// Only these setting keys travel between devices. The doctor's password goes
// with them as a hash, never as the password itself: the app hashes what is
// typed and the web page hashes what is typed, so both compare the same digest.
// Sessions and per-device preferences still stay on the device that owns them.
const SYNCED_SETTINGS = ['clinic', 'schedule', 'staff', 'doctor_pass'];

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'content-type, x-sync-key',
  'access-control-allow-methods': 'GET, POST, OPTIONS',
};

const text = (v) => (v === null || v === undefined ? { type: 'null' } : { type: 'text', value: String(v) });
const int = (v) => (v === null || v === undefined ? { type: 'null' } : { type: 'integer', value: String(v) });

function argFor(value) {
  if (value === null || value === undefined) return { type: 'null' };
  if (typeof value === 'number') return Number.isInteger(value) ? int(value) : { type: 'float', value };
  if (typeof value === 'boolean') return int(value ? 1 : 0);
  return text(value);
}

/** One HTTP round trip to Turso, carrying as many statements as given. */
async function turso(statements) {
  const url = process.env.TURSO_URL ?? '';
  const token = process.env.TURSO_TOKEN ?? '';
  if (!url || !token) throw new Error('TURSO_URL / TURSO_TOKEN are not set');
  const res = await fetch(`${url.replace(/^libsql:\/\//, 'https://')}/v2/pipeline`, {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify({
      requests: [...statements.map((s) => ({ type: 'execute', stmt: s })), { type: 'close' }],
    }),
  });
  if (!res.ok) throw new Error(`turso ${res.status}: ${(await res.text()).slice(0, 300)}`);
  const body = await res.json();
  const out = [];
  for (const r of body.results ?? []) {
    if (r.type === 'error') throw new Error(r.error?.message ?? 'turso error');
    if (r.type === 'ok' && r.response?.type === 'execute') out.push(r.response.result);
  }
  return out;
}

function cellValue(cell) {
  if (!cell) return null;
  if (cell.type === 'null') return null;
  if (cell.type === 'integer') return Number(cell.value);
  if (cell.type === 'float') return Number(cell.value);
  return cell.value;
}

function rowsFrom(result, cols) {
  if (!result) return [];
  const names = (result.cols ?? []).map((c) => c.name);
  const wanted = cols ?? names;
  return (result.rows ?? []).map((row) => {
    const obj = {};
    names.forEach((n, i) => {
      if (wanted.includes(n)) obj[n] = cellValue(row[i]);
    });
    return obj;
  });
}

async function currentTime() {
  // The clock comes from the runtime, not from a query: that is one Turso round
  // trip saved on every write, and the function's clock is NTP-synced like the
  // database's. The shape matches strftime('%Y-%m-%dT%H:%M:%fZ').
  return new Date().toISOString();
}

function createStatements() {
  const stmts = [
    { sql: `CREATE TABLE IF NOT EXISTS patients (
      id TEXT PRIMARY KEY, name TEXT, phone TEXT, pass_text TEXT, pass_hash TEXT, username TEXT,
      file_no INTEGER, age INTEGER, created_at TEXT, updated_at TEXT, deleted INTEGER DEFAULT 0)` },
    { sql: `CREATE TABLE IF NOT EXISTS bookings (
      id TEXT PRIMARY KEY, ref TEXT, patient_id TEXT, patient_name TEXT, patient_phone TEXT,
      visit_type_id TEXT, visit_type_name TEXT, day TEXT, time TEXT, duration_min INTEGER, price INTEGER,
      status TEXT, note TEXT, doctor_note TEXT, rating INTEGER, proposed_day TEXT, proposed_time TEXT,
      additions INTEGER DEFAULT 0, arrived_at TEXT, visit_note TEXT, queue_pos INTEGER,
      created_at TEXT, updated_at TEXT, deleted INTEGER DEFAULT 0)` },
    { sql: `CREATE TABLE IF NOT EXISTS visit_types (
      id TEXT PRIMARY KEY, name TEXT, duration_min INTEGER, price INTEGER, sort INTEGER,
      active INTEGER DEFAULT 1, updated_at TEXT, deleted INTEGER DEFAULT 0)` },
    { sql: `CREATE TABLE IF NOT EXISTS notifications (
      id TEXT PRIMARY KEY, audience TEXT, phone TEXT, booking_id TEXT, kind TEXT, title TEXT, body TEXT,
      show_at TEXT, created_at TEXT, is_read INTEGER DEFAULT 0, updated_at TEXT, deleted INTEGER DEFAULT 0)` },
    { sql: `CREATE TABLE IF NOT EXISTS booking_log (
      id TEXT PRIMARY KEY, booking_id TEXT, patient_name TEXT, action TEXT, detail TEXT, actor TEXT, at TEXT)` },
    { sql: `CREATE TABLE IF NOT EXISTS settings (
      key TEXT PRIMARY KEY, value TEXT, updated_at TEXT, deleted INTEGER DEFAULT 0)` },
  ];
  for (const [name, t] of Object.entries(TABLES)) {
    stmts.push({ sql: `CREATE INDEX IF NOT EXISTS idx_${name}_v ON ${name}(${t.version})` });
  }
  // The lookups the site makes on every screen.
  stmts.push(
    { sql: DEVICES_DDL },
    { sql: 'CREATE INDEX IF NOT EXISTS idx_bookings_day_time ON bookings(day, time)' },
    { sql: 'CREATE INDEX IF NOT EXISTS idx_bookings_patient ON bookings(patient_id)' },
    { sql: 'CREATE INDEX IF NOT EXISTS idx_bookings_phone ON bookings(patient_phone)' },
    { sql: 'CREATE INDEX IF NOT EXISTS idx_patients_phone ON patients(phone)' },
    { sql: 'CREATE INDEX IF NOT EXISTS idx_notifications_booking ON notifications(booking_id)' },
    { sql: 'CREATE INDEX IF NOT EXISTS idx_devices_token ON devices(token_hash)' },
  );
  return stmts;
}

/** Writes the rows the phone sent, newest version wins. */
function upsertStatements(table, rows, capacity = 1) {
  const t = TABLES[table];
  if (!t) return [];
  const stmts = [];
  for (const row of rows) {
    // A device that has never seen an age sends nothing for it, or a null. Either
    // way the column is left out of the statement, so it can never wipe the age
    // a patient typed on the web page.
    const cols = t.cols.filter(
      (c) => Object.prototype.hasOwnProperty.call(row, c)
        && !(table === 'patients' && c === 'age' && (row[c] === null || row[c] === undefined)),
    );
    if (!cols.includes(t.pk)) continue;
    if (table === 'settings' && !SYNCED_SETTINGS.includes(String(row[t.pk]))) continue;
    const placeholders = cols.map(() => '?').join(', ');
    const updates = cols.filter((c) => c !== t.pk).map((c) => `${c} = excluded.${c}`).join(', ');
    const values = cols.map((c) =>
      (table === 'patients' && c === 'phone' ? argFor(canonicalPhone(row[c])) : argFor(row[c])));

    // A booking coming from the app may not take a slot the web already sold.
    // The check rides in the same statement as the write, so a collision can
    // never slip through between a read and a write. A row that already exists
    // here is the same booking being edited, and is always allowed to update.
    const guarded = table === 'bookings' && holdsSlot(row) && minutesOf(row.time) !== null;
    let sql;
    let args = values;
    if (guarded) {
      const startMin = minutesOf(row.time);
      const durMin = Math.max(5, Number(row.duration_min ?? 20) || 20);
      const guard = slotFreeClause(String(row.day ?? ''), startMin, durMin, capacity, String(row[t.pk]));
      sql = `INSERT INTO ${table} (${cols.join(', ')})
             SELECT ${placeholders}
             WHERE EXISTS (SELECT 1 FROM ${table} x WHERE x.${t.pk} = ?) OR ${guard.sql}
             ON CONFLICT(${t.pk}) DO UPDATE SET ${updates}
             WHERE excluded.${t.version} >= ${table}.${t.version}`;
      args = [...values, argFor(String(row[t.pk])), ...guard.args];
    } else {
      sql = `INSERT INTO ${table} (${cols.join(', ')}) VALUES (${placeholders})
             ON CONFLICT(${t.pk}) DO UPDATE SET ${updates}
             WHERE excluded.${t.version} >= ${table}.${t.version}`;
    }
    stmts.push({ stmt: { sql, args }, table, row, guarded });
  }
  return stmts;
}

function selectStatements(since) {
  const stmts = [];
  for (const [name, t] of Object.entries(TABLES)) {
    if (name === 'settings') {
      const list = SYNCED_SETTINGS.map(() => '?').join(', ');
      stmts.push({
        sql: `SELECT ${t.cols.join(', ')} FROM settings WHERE key IN (${list}) ${since ? 'AND updated_at > ?' : ''}`,
        args: [...SYNCED_SETTINGS.map((k) => argFor(k)), ...(since ? [argFor(since)] : [])],
      });
    } else {
      stmts.push({
        sql: `SELECT ${t.cols.join(', ')} FROM ${name} ${since ? `WHERE ${t.version} > ?` : ''}`,
        args: since ? [argFor(since)] : [],
      });
    }
  }
  return stmts;
}

// Paging for a brand-new device. The first pull used to be one giant reply and
// a phone could fail to read it; with `limit` the client walks the same data a
// page at a time and follows `next` until it comes back null. Without `limit`
// the old single-reply behaviour is untouched.
function encodeCursor(obj) {
  return Buffer.from(JSON.stringify(obj), 'utf8').toString('base64url');
}

function decodeCursor(value) {
  if (!value || typeof value !== 'string') return null;
  try {
    const obj = JSON.parse(Buffer.from(value, 'base64url').toString('utf8'));
    return obj && typeof obj === 'object' ? obj : null;
  } catch {
    return null;
  }
}

/** One page: the tables from `startTable` on, each read from `startKey`, capped. */
function pageStatements(since, startTable, startKey, limit) {
  const names = Object.keys(TABLES);
  const picked = names.slice(Math.max(0, names.indexOf(startTable)));
  const stmts = picked.map((name, i) => {
    const t = TABLES[name];
    const where = [];
    const args = [];
    if (name === 'settings') {
      where.push(`key IN (${SYNCED_SETTINGS.map(() => '?').join(', ')})`);
      args.push(...SYNCED_SETTINGS.map((k) => argFor(k)));
    }
    if (since) {
      where.push(`${t.version} > ?`);
      args.push(argFor(since));
    }
    if (i === 0 && startKey) {
      where.push(`${t.pk} > ?`);
      args.push(argFor(startKey));
    }
    return {
      sql: `SELECT ${t.cols.join(', ')} FROM ${name}${where.length ? ` WHERE ${where.join(' AND ')}` : ''}
            ORDER BY ${t.pk} LIMIT ?`,
      args: [...args, argFor(limit)],
    };
  });
  return { names: picked, stmts };
}

async function handleSync(body, req) {
  const incoming = body?.rows ?? {};
  const entries = [];
  let capacity = 1;
  const hasBookings = Array.isArray(incoming.bookings) && incoming.bookings.length > 0;
  if (hasBookings) capacity = await slotCapacity();
  for (const [table, rows] of Object.entries(incoming)) {
    if (!Array.isArray(rows) || rows.length === 0) continue;
    entries.push(...upsertStatements(table, rows, capacity));
  }

  const conflicts = [];
  for (let i = 0; i < entries.length; i += 100) {
    const chunk = entries.slice(i, i + 100);
    const results = await turso(chunk.map((e) => e.stmt));
    chunk.forEach((entry, j) => {
      if (!entry.guarded) return;
      if (insertedOk(results[j])) return;
      // The slot is taken by another booking: the phone keeps its own copy,
      // nothing is overwritten here, and the clinic is told.
      conflicts.push({
        id: String(entry.row.id ?? ''),
        day: String(entry.row.day ?? ''),
        time: String(entry.row.time ?? ''),
        patient_name: String(entry.row.patient_name ?? ''),
        status: String(entry.row.status ?? ''),
        reason: 'slot_taken',
        message: SLOT_TAKEN_ERROR,
      });
    });
  }
  if (conflicts.length) await recordBookingConflicts(conflicts);

  const since = typeof body?.since === 'string' && body.since ? body.since : null;

  const query = new URL(req?.url ?? '/', 'https://x').searchParams;
  const limitRaw = body?.limit ?? query.get('limit');
  const limitNum = parseInt(String(limitRaw ?? ''), 10);
  const limit = Number.isFinite(limitNum) && limitNum > 0 ? Math.min(limitNum, 1000) : 0;
  const cursorRaw = body?.cursor ?? body?.next ?? query.get('cursor') ?? query.get('next');

  // No `limit`: exactly the reply the app has always got.
  if (!limit) {
    const results = await turso(selectStatements(since));
    const out = {};
    Object.keys(TABLES).forEach((name, i) => {
      out[name] = rowsFrom(results[i], TABLES[name].cols);
    });
    return { now: await currentTime(), rows: out, conflicts };
  }

  // A paged pull. `now` travels inside the cursor, so every page of one walk
  // reports the same timestamp and the device can set its `since` on any page.
  const cursor = decodeCursor(cursorRaw) ?? {};
  const now = typeof cursor.now === 'string' && cursor.now ? cursor.now : await currentTime();
  const startTable = Object.prototype.hasOwnProperty.call(TABLES, cursor.t) ? cursor.t : null;
  const startKey = typeof cursor.k === 'string' ? cursor.k : '';
  const { names, stmts } = pageStatements(since, startTable, startKey, limit);
  const results = await turso(stmts);

  const out = {};
  let remaining = limit;
  let next = null;
  for (let i = 0; i < names.length; i++) {
    const name = names[i];
    const pk = TABLES[name].pk;
    if (remaining <= 0) {
      next = { t: name, k: '' };
      break;
    }
    const rows = rowsFrom(results[i], TABLES[name].cols);
    if (rows.length === 0) continue;
    const take = rows.slice(0, remaining);
    if (take.length) out[name] = take;
    remaining -= take.length;
    if (take.length < rows.length || rows.length === limit) {
      next = { t: name, k: String(take[take.length - 1][pk] ?? '') };
      break;
    }
  }
  return { now, rows: out, next: next ? encodeCursor({ ...next, now }) : null, conflicts };
}


// ---------------------------------------------------------------------------
// Patient-facing actions.
//
// The public page calls these. They never return whole tables: a patient
// proves who she is with her mobile and her password, and the answer is scoped
// to that one patient. The bulk sync, init and sql actions below still require
// the clinic key, even when the request comes from the site's own origin.
// ---------------------------------------------------------------------------

const SITE_ORIGIN = 'https://clinic-msabdelhafez.vercel.app';
const PASS_SALT = 'abdelhafez-clinic-v1';
const DEFAULT_PATIENT_PASS = '1234';

const PATIENT_BOOKING_FIELDS = [
  'id', 'ref', 'day', 'time', 'visit_type_name', 'status', 'price', 'duration_min',
  'note', 'queue_pos', 'arrived_at', 'proposed_day', 'proposed_time', 'created_at',
];

async function hashPass(pass) {
  const bytes = new TextEncoder().encode(`${PASS_SALT}|${pass}`);
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

function digitsOf(value) {
  const arabic = '\u0660\u0661\u0662\u0663\u0664\u0665\u0666\u0667\u0668\u0669';
  return String(value ?? '')
    .replace(/[\u0660-\u0669]/g, (d) => String(arabic.indexOf(d)))
    .replace(/\D/g, '');
}

/** Last nine digits: the part that actually identifies a mobile here. */
function phoneKey(value) {
  const d = digitsOf(value);
  return d.length > 9 ? d.slice(-9) : d;
}

/**
 * One stored form for an Egyptian mobile: 201xxxxxxxxx. A number typed as
 * 01xxxxxxxxx, 00201xxxxxxxxx or +201xxxxxxxxx all land here, so the same woman
 * cannot end up as two patients.
 */
function canonicalPhone(value) {
  const d = digitsOf(value);
  if (!d) return '';
  const bare = d.startsWith('00') ? d.slice(2) : d;
  if (bare.length === 12 && bare.startsWith('20')) return bare;
  if (bare.length === 11 && bare.startsWith('0')) return `20${bare.slice(1)}`;
  if (bare.length === 10 && bare.startsWith('1')) return `20${bare}`;
  return bare;
}

// Two records for one number: the clinic decides which one lives, the server
// never picks silently and never merges on its own.
const AMBIGUOUS_PHONE = 'الرقم ده مسجل في أكتر من حساب. كلمي العيادة على 0502948863 عشان يظبطوا الملف.';

function cameFromSite(req) {
  const origin = String(req.headers?.origin ?? '');
  if (origin && origin === SITE_ORIGIN) return true;
  const referer = String(req.headers?.referer ?? '');
  return Boolean(referer) && referer.startsWith(`${SITE_ORIGIN}/`);
}

/** Every live record whose number ends in the same nine digits. */
async function findPatientMatches(phone) {
  const wanted = phoneKey(phone);
  if (!wanted) return [];
  const [result] = await turso([{
    sql: 'SELECT id, name, phone, pass_hash, file_no, age FROM patients WHERE deleted = 0',
  }]);
  return rowsFrom(result, null).filter((r) => phoneKey(r.phone) === wanted);
}

/** One patient, or null when the number has no record or more than one. */
async function findPatient(phone) {
  const matches = await findPatientMatches(phone);
  return matches.length === 1 ? matches[0] : null;
}

async function patientAuth(body) {
  const phone = String(body?.phone ?? '').trim();
  const password = String(body?.password ?? '');
  if (!phone) return { error: 'اكتبي رقم الموبايل' };
  const matches = await findPatientMatches(phone);
  if (matches.length > 1) return { error: AMBIGUOUS_PHONE };
  const patient = matches[0] ?? null;
  if (!patient) return { error: 'مفيش حساب بالرقم ده' };
  const stored = String(patient.pass_hash ?? '').trim();
  const ok = stored ? stored === (await hashPass(password)) : password === DEFAULT_PATIENT_PASS;
  if (!ok) return { error: 'كلمة السر غلط' };
  return { patient };
}

async function patientBookings(patient) {
  const [result] = await turso([{
    sql: `SELECT patient_id, patient_phone, ${PATIENT_BOOKING_FIELDS.join(', ')} FROM bookings
          WHERE deleted = 0 AND patient_id = ?`,
    args: [text(patient.id)],
  }]);
  const mine = phoneKey(patient.phone);
  const rows = rowsFrom(result, null).filter(
    (r) => r.patient_id === patient.id || phoneKey(r.patient_phone) === mine,
  );
  return rows.map((r) => {
    const out = {};
    for (const f of PATIENT_BOOKING_FIELDS) out[f] = r[f] ?? null;
    return out;
  });
}

function dayDigit(day) {
  const d = new Date(`${day}T00:00:00Z`);
  if (Number.isNaN(d.getTime())) return null;
  return { 6: 1, 0: 2, 1: 3, 2: 4, 3: 5, 4: 6, 5: 7 }[d.getUTCDay()] ?? null;
}

function slotLetter(time) {
  if (!time) return 'W';
  const parts = String(time).split(':');
  const h = parseInt(parts[0], 10);
  if (Number.isNaN(h)) return 'A';
  const m = parseInt(parts[1] ?? '0', 10) || 0;
  const mins = h * 60 + m;
  if (mins >= 19 * 60) return 'C';
  if (mins >= 17 * 60) return 'B';
  return 'A';
}

async function nextRef(day, time) {
  const head = `${slotLetter(time)}-${dayDigit(day)}`;
  const [result] = await turso([{ sql: 'SELECT ref FROM bookings WHERE ref LIKE ?', args: [text(`${head}%`)] }]);
  let max = 0;
  for (const row of rowsFrom(result, ['ref'])) {
    const n = parseInt(String(row.ref ?? '').slice(head.length), 10);
    if (!Number.isNaN(n) && n > max) max = n;
  }
  return `${head}${String(max + 1).padStart(2, '0')}`;
}


// ---------------------------------------------------------------------------
// Throttling. A small counter per mobile, kept in the database so it survives
// cold starts: a few failures inside the hour and the number waits, while a
// patient who simply mistyped her password still gets several more tries.
// ---------------------------------------------------------------------------

const RATE_TABLE = `CREATE TABLE IF NOT EXISTS rate_limits (k TEXT PRIMARY KEY, n INTEGER, start TEXT)`;

async function rateState(key) {
  // Two statements in one round trip: the table guard, then the read. The
  // read is the second result, not the first.
  const results = await turso([
    { sql: RATE_TABLE },
    { sql: 'SELECT n, start FROM rate_limits WHERE k = ?', args: [text(key)] },
  ]);
  const row = rowsFrom(results[1], ['n', 'start'])[0] ?? null;
  if (!row) return { count: 0, start: null };
  return { count: Number(row.n ?? 0), start: row.start ?? null };
}

async function rateBlock(key, limit, windowMs = RATE_WINDOW_MS) {
  const state = await rateState(key);
  if (!state.start || state.count < limit) return null;
  const started = Date.parse(state.start);
  const waited = Date.now() - started;
  if (!Number.isFinite(started) || waited >= windowMs) return null;
  return Math.max(1, Math.ceil((windowMs - waited) / 60000));
}

async function rateFail(key, limit, windowMs = RATE_WINDOW_MS) {
  const state = await rateState(key);
  const fresh = !state.start || Date.now() - Date.parse(state.start) >= windowMs;
  const next = fresh ? 1 : state.count + 1;
  const start = fresh ? new Date().toISOString() : state.start;
  await turso([{
    sql: `INSERT INTO rate_limits (k, n, start) VALUES (?, ?, ?)
          ON CONFLICT(k) DO UPDATE SET n = excluded.n, start = excluded.start`,
    args: [text(key), argFor(next), text(start)],
  }]);
  return next;
}

async function rateReset(key) {
  await turso([{ sql: 'DELETE FROM rate_limits WHERE k = ?', args: [text(key)] }]);
}

const LOGIN_FAILURES_PER_HOUR = 8;
const REGISTER_FAILURES_PER_HOUR = 5;
const RATE_WINDOW_MS = 60 * 60 * 1000;
// The clinic's own people are typing a password at the counter, not guessing
// someone else's: twenty tries inside a quarter of an hour, then a short wait.
const STAFF_FAILURES = 20;
const STAFF_WINDOW_MS = 15 * 60 * 1000;

function tooManyError(minutes) {
  return `محاولات كتير على الرقم ده. جرّبي تاني بعد ${minutes} دقيقة`;
}

// Staff wording: the doctor and the secretary, not a patient.
function tooManyStaffError(minutes) {
  return `محاولات كثيرة. استنى ${minutes} دقيقة وجرّب تاني`;
}

// ---------------------------------------------------------------------------
// Self registration: the patient makes her own account and keeps her own
// password. A patient the clinic creates starts on the default 1234.
// ---------------------------------------------------------------------------

async function createPatient(body) {
  const phone = String(body?.phone ?? '').trim();
  const password = String(body?.password ?? '');
  const name = String(body?.name ?? '').trim().slice(0, 120);
  const ageRaw = body?.age;
  const digits = digitsOf(phone);
  const age = ageRaw === undefined || ageRaw === null || ageRaw === '' ? null : parseInt(ageRaw, 10);

  const key = `register:${phoneKey(phone)}`;
  const blocked = await rateBlock(key, REGISTER_FAILURES_PER_HOUR);
  if (blocked) return { status: 429, body: { ok: false, error: tooManyError(blocked) } };

  const fail = async (message, status = 400) => {
    await rateFail(key, REGISTER_FAILURES_PER_HOUR);
    return { status, body: { ok: false, error: message } };
  };

  if (digits.length < 10 || digits.length > 13) return fail('اكتبي رقم موبايل صحيح');
  if (name.length < 3) return fail('اكتبي اسمك');
  if (password.length < 4) return fail('كلمة السر ٤ حروف على الأقل');
  if (age !== null && (!Number.isFinite(age) || age < 0 || age > 120)) return fail('السن مش صحيح');

  const existing = await findPatientMatches(phone);
  if (existing.length > 1) return fail(AMBIGUOUS_PHONE, 409);
  if (existing.length === 1) return fail('الرقم ده مسجل بالفعل، سجّلي الدخول', 409);

  // The age lives in its own column, added the first time a patient registers.
  const [info] = await turso([{ sql: 'PRAGMA table_info(patients)' }]);
  const hasAge = rowsFrom(info, null).some((c) => c.name === 'age');
  if (!hasAge) {
    try {
      await turso([{ sql: 'ALTER TABLE patients ADD COLUMN age INTEGER' }]);
    } catch {
      // another request added it first; harmless
    }
  }

  const [maxResult] = await turso([{ sql: 'SELECT max(file_no) AS n FROM patients' }]);
  const nextFile = Number(rowsFrom(maxResult, ['n'])[0]?.n ?? 0) + 1;

  const now = await currentTime();
  const id = `p_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 8)}`;
  const hash = await hashPass(password);

  await turso([{
    sql: `INSERT INTO patients (id, name, phone, pass_text, pass_hash, username, file_no, age, created_at, updated_at, deleted)
          VALUES (?, ?, ?, NULL, ?, ?, ?, ?, ?, ?, 0)`,
    args: [
      text(id), text(name), text(canonicalPhone(phone)), text(hash), text(canonicalPhone(phone)), argFor(nextFile),
      argFor(age), text(now), text(now),
    ],
  }]);

  await rateReset(key);
  return {
    status: 200,
    body: { ok: true, patient: { id, name, file_no: nextFile, age }, bookings: [] },
  };
}


// ---------------------------------------------------------------------------
// The rest of the patient pages: slots, cancel, reschedule, arrival, notices
// and her own card. Every one of them is scoped to the patient whose mobile
// and password were given, and every one shares the login counter.
// ---------------------------------------------------------------------------

function todayInCairo() {
  try {
    return new Intl.DateTimeFormat('en-CA', { timeZone: 'Africa/Cairo' }).format(new Date());
  } catch {
    return new Date().toISOString().slice(0, 10);
  }
}

function nowInCairoIso() {
  return new Date().toISOString();
}

/** Dart weekday (1 = Monday … 7 = Sunday) for a yyyy-mm-dd string. */
function dartWeekday(day) {
  const d = new Date(`${day}T00:00:00Z`);
  if (Number.isNaN(d.getTime())) return null;
  return ((d.getUTCDay() + 6) % 7) + 1;
}

function minutesOf(hhmm) {
  const m = /^(\d{1,2}):(\d{2})$/.exec(String(hhmm ?? '').trim());
  if (!m) return null;
  return parseInt(m[1], 10) * 60 + parseInt(m[2], 10);
}

function hhmmOf(minutes) {
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}`;
}

async function readSchedule() {
  const [result] = await turso([{
    sql: "SELECT value FROM settings WHERE key = 'schedule' AND deleted = 0",
  }]);
  const raw = rowsFrom(result, ['value'])[0]?.value;
  if (!raw) return null;
  try {
    return JSON.parse(raw);
  } catch {
    return null;
  }
}

const OPEN_STATUSES = ['pending', 'accepted', 'reschedule', 'arrived', 'in_room', 'completed'];

// The patient's words when the slot went while she was filling the form.
const SLOT_TAKEN_ERROR = 'الميعاد ده اتحجز قبل ما نأكّد الحجز. اختاري ميعاد تاني.';

/** Minutes since midnight for a 'HH:MM' column, in SQL. */
const sqlMinutes = (col) => `(CAST(substr(${col}, 1, 2) AS INTEGER) * 60 + CAST(substr(${col}, 4, 2) AS INTEGER))`;

/** A row that holds a slot: live, an open status, and a real time. */
function holdsSlot(row) {
  return Number(row?.deleted ?? 0) === 0
    && OPEN_STATUSES.includes(String(row?.status ?? ''))
    && minutesOf(row?.time) !== null;
}

async function slotCapacity() {
  const schedule = await readSchedule();
  return Math.max(1, Number(schedule?.slot_capacity ?? 1) || 1);
}

/**
 * A SQL condition that is true only when the slot [startMin, startMin + durMin)
 * still has room. It counts overlapping live bookings inside the same statement
 * as the write, so two requests can never both pass: SQLite runs the count and
 * the insert in one write transaction.
 *
 * `exceptId` keeps a booking from colliding with itself when it is updated.
 * Returns { sql, args } to be appended to an INSERT … SELECT … WHERE …
 */
function slotFreeClause(day, startMin, durMin, capacity, exceptId = null) {
  const statuses = OPEN_STATUSES.map(() => '?').join(', ');
  const exceptSql = exceptId ? 'AND b.id <> ?' : '';
  const sql = `(SELECT COUNT(*) FROM bookings b
      WHERE b.day = ?
        AND b.deleted = 0
        AND b.status IN (${statuses})
        AND b.time GLOB '[0-9][0-9]:[0-9][0-9]'
        ${exceptSql}
        AND ${startMin} < ${sqlMinutes('b.time')} + MAX(5, COALESCE(b.duration_min, 20))
        AND ${sqlMinutes('b.time')} < ${startMin + durMin}) < ?`;
  const args = [text(day), ...OPEN_STATUSES.map((s) => text(s))];
  if (exceptId) args.push(text(exceptId));
  args.push(argFor(capacity));
  return { sql, args };
}

/** Runs one INSERT that carries the slot guard; true when the row was written. */
function insertedOk(result) {
  return Number(result?.affected_row_count ?? 0) > 0;
}

async function herBookingRow(patient, bookingId) {
  if (!bookingId) return null;
  const [result] = await turso([{
    sql: `SELECT ${['id', 'ref', 'patient_id', 'patient_name', 'day', 'time', 'status', 'note',
      'proposed_day', 'proposed_time', 'duration_min', 'visit_type_name', 'queue_pos',
      'arrived_at', 'created_at', 'updated_at'].join(', ')}
          FROM bookings WHERE id = ? AND deleted = 0`,
    args: [text(bookingId)],
  }]);
  const row = rowsFrom(result, null)[0] ?? null;
  if (!row) return null;
  if (row.patient_id !== patient.id) return null; // never someone else's booking
  return row;
}

/** The booking as the page may see it: no doctor notes, no internal columns. */
function patientBookingView(row) {
  return {
    id: row.id,
    ref: row.ref,
    day: row.day,
    time: row.time,
    status: row.status,
    visit_type_name: row.visit_type_name ?? null,
    duration_min: row.duration_min ?? null,
    note: row.note ?? null,
    queue_pos: row.queue_pos ?? null,
    arrived_at: row.arrived_at ?? null,
    proposed_day: row.proposed_day ?? null,
    proposed_time: row.proposed_time ?? null,
    created_at: row.created_at ?? null,
  };
}

async function logBooking(booking, action, detail, actor = 'patient-web') {
  const now = await currentTime();
  await turso([{
    sql: `INSERT INTO booking_log (id, booking_id, patient_name, action, detail, actor, at)
          VALUES (?, ?, ?, ?, ?, ?, ?)`,
    args: [
      text(`bl_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`),
      text(booking.id), text(booking.patient_name ?? ''), text(action), text(detail), text(actor), text(now),
    ],
  }]);
  return now;
}

/** Surfaces a booking that the app pushed but the server could not place. */
async function recordBookingConflicts(conflicts) {
  if (!conflicts.length) return;
  const ids = conflicts.map((c) => c.id).filter(Boolean);
  let known = [];
  if (ids.length) {
    const [result] = await turso([{
      sql: `SELECT booking_id FROM notifications WHERE kind = 'conflict' AND deleted = 0
            AND booking_id IN (${ids.map(() => '?').join(', ')})`,
      args: ids.map((id) => text(id)),
    }]);
    known = rowsFrom(result, ['booking_id']).map((r) => String(r.booking_id ?? ''));
  }
  const now = await currentTime();
  const stmts = conflicts
    .filter((c) => c.id && !known.includes(c.id))
    .map((c) => ({
      sql: `INSERT INTO notifications (id, audience, phone, booking_id, kind, title, body, show_at, created_at, is_read, updated_at, deleted)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, 0)`,
      args: [
        text(`nt_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`),
        text('doctor'), text(''), text(c.id), text('conflict'),
        text('تعارض في الميعاد'),
        text(`${c.patient_name || 'حجز'} - ${c.day} ${c.time} - الميعاد ده محجوز على السيرفر، فالحجز مش اتحفظ.`),
        text(now), text(now), text(now),
      ],
    }));
  if (stmts.length) await turso(stmts);
}

async function notifyClinic(booking, kind, title, body) {
  const now = await currentTime();
  await turso([{
    sql: `INSERT INTO notifications (id, audience, phone, booking_id, kind, title, body, show_at, created_at, is_read, updated_at, deleted)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, 0)`,
    args: [
      text(`nt_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`),
      text('doctor'), text(''), text(booking.id), text(kind), text(title), text(body),
      text(now), text(now), text(now),
    ],
  }]);
}

async function patientSlots(patient, body) {
  const day = String(body?.day ?? '').trim();
  const visitTypeId = String(body?.visit_type_id ?? '').trim();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) return { status: 400, body: { ok: false, error: 'اختاري اليوم' } };

  // One round trip for the whole screen: schedule, visit type and the day's
  // bookings go to Turso together instead of one after the other.
  const [schedRes, typeRes, takenRes] = await turso([
    { sql: "SELECT value FROM settings WHERE key = 'schedule' AND deleted = 0" },
    { sql: 'SELECT duration_min FROM visit_types WHERE id = ? AND deleted = 0', args: [text(visitTypeId)] },
    {
      sql: `SELECT time, duration_min FROM bookings WHERE day = ? AND deleted = 0
            AND status IN (${OPEN_STATUSES.map(() => '?').join(', ')})`,
      args: [text(day), ...OPEN_STATUSES.map((v) => text(v))],
    },
  ]);
  let schedule = null;
  try {
    const raw = rowsFrom(schedRes, ['value'])[0]?.value;
    schedule = raw ? JSON.parse(raw) : null;
  } catch {
    schedule = null;
  }
  const weekday = dartWeekday(day);
  const paused = Boolean(schedule?.paused);
  const offDays = Array.isArray(schedule?.off_days) ? schedule.off_days : [];
  const hours = schedule?.days?.[String(weekday)] ?? null;
  const closed = paused || offDays.includes(day) || (hours ? Boolean(hours.closed) : weekday === 4 || weekday === 5);
  if (closed) {
    return { status: 200, body: { ok: true, day, open: false, slots: [] } };
  }

  const openMinutes = minutesOf(hours?.open ?? '15:00') ?? 15 * 60;
  const closeMinutes = minutesOf(hours?.close ?? '20:00') ?? 20 * 60;
  const capacity = Math.max(1, Number(schedule?.slot_capacity ?? 1) || 1);

  let duration = 20;
  {
    const found = Number(rowsFrom(typeRes, ['duration_min'])[0]?.duration_min ?? 0);
    if (found > 0) duration = Math.min(180, Math.max(5, found));
  }

  const taken = rowsFrom(takenRes, ['time', 'duration_min'])
    .map((r) => ({ start: minutesOf(r.time), len: Math.max(5, Number(r.duration_min ?? 20) || 20) }))
    .filter((t) => t.start !== null);

  const isToday = day === todayInCairo();
  let nowMinutes = -1;
  if (isToday) {
    const parts = new Intl.DateTimeFormat('en-GB', { timeZone: 'Africa/Cairo', hour: '2-digit', minute: '2-digit', hour12: false })
      .format(new Date())
      .split(':');
    nowMinutes = parseInt(parts[0], 10) * 60 + parseInt(parts[1], 10);
  }

  const slots = [];
  for (let start = openMinutes; start + duration <= closeMinutes; start += duration) {
    const overlapping = taken.filter((t) => start < t.start + t.len && t.start < start + duration).length;
    const left = capacity - overlapping;
    const past = isToday && start <= nowMinutes;
    slots.push({ time: hhmmOf(start), left: past ? 0 : Math.max(0, left) });
  }

  return {
    status: 200,
    body: {
      ok: true,
      day,
      open: true,
      open_time: hhmmOf(openMinutes),
      close_time: hhmmOf(closeMinutes),
      duration_min: duration,
      slots: slots.filter((s) => s.left > 0),
    },
  };
}

async function patientCancel(patient, body) {
  const booking = await herBookingRow(patient, String(body?.booking_id ?? '').trim());
  if (!booking) return { status: 404, body: { ok: false, error: 'الحجز مش موجود' } };
  if (['cancelled', 'declined', 'completed'].includes(booking.status)) {
    return { status: 400, body: { ok: false, error: 'الحجز ده مقفول خلاص', booking: patientBookingView(booking) } };
  }
  const [logResult] = await turso([{
    sql: "SELECT id FROM booking_log WHERE booking_id = ? AND action = 'cancel_request' LIMIT 1",
    args: [text(booking.id)],
  }]);
  const already = rowsFrom(logResult, ['id']).length > 0;

  if (!already) {
    await logBooking(booking, 'cancel_request', 'طلب إلغاء من الموقع');
    await notifyClinic(booking, 'cancel_request', 'طلب إلغاء موعد',
      `${booking.patient_name ?? ''} - ${booking.visit_type_name ?? ''} - ${booking.day} ${booking.time} - ${booking.ref}`);
  }

  return {
    status: 200,
    body: {
      ok: true,
      booking: patientBookingView(booking),
      request: { type: 'cancel', state: 'pending', message: 'بانتظار موافقة العيادة' },
    },
  };
}

async function patientReschedule(patient, body) {
  const booking = await herBookingRow(patient, String(body?.booking_id ?? '').trim());
  if (!booking) return { status: 404, body: { ok: false, error: 'الحجز مش موجود' } };
  if (['cancelled', 'declined', 'completed', 'arrived', 'in_room'].includes(booking.status)) {
    return { status: 400, body: { ok: false, error: 'الحجز ده مش قابل للتعديل', booking: patientBookingView(booking) } };
  }
  const day = String(body?.day ?? '').trim();
  const time = String(body?.time ?? '').trim();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) return { status: 400, body: { ok: false, error: 'اختاري اليوم' } };
  if (!/^\d{2}:\d{2}$/.test(time)) return { status: 400, body: { ok: false, error: 'اختاري الميعاد' } };
  if (day < todayInCairo()) return { status: 400, body: { ok: false, error: 'اليوم ده عدّى' } };

  const now = await currentTime();
  await turso([{
    sql: `UPDATE bookings SET status = ?, proposed_day = ?, proposed_time = ?, updated_at = ?
          WHERE id = ? AND deleted = 0`,
    args: [text('reschedule'), text(day), text(time), text(now), text(booking.id)],
  }]);
  await logBooking(booking, 'reschedule_request', `طلبت ${day} ${time}`);
  await notifyClinic(booking, 'reschedule_request', 'طلب تعديل موعد',
    `${booking.patient_name ?? ''} - ${booking.ref} - من ${booking.day} ${booking.time} إلى ${day} ${time}`);

  const fresh = await herBookingRow(patient, booking.id);
  return {
    status: 200,
    body: {
      ok: true,
      booking: patientBookingView(fresh ?? booking),
      request: { type: 'reschedule', state: 'pending', day, time, message: 'بانتظار موافقة العيادة' },
    },
  };
}

async function patientArrive(patient, body) {
  const booking = await herBookingRow(patient, String(body?.booking_id ?? '').trim());
  if (!booking) return { status: 404, body: { ok: false, error: 'الحجز مش موجود' } };
  const today = todayInCairo();
  if (booking.day !== today) return { status: 400, body: { ok: false, error: 'الحجز ده مش النهاردة' } };
  if (booking.arrived_at || ['arrived', 'in_room', 'completed'].includes(booking.status)) {
    return {
      status: 409,
      body: { ok: false, error: 'سجّلتي وصولك بالفعل', queue_pos: booking.queue_pos ?? null, booking: patientBookingView(booking) },
    };
  }
  if (['cancelled', 'declined'].includes(booking.status)) {
    return { status: 400, body: { ok: false, error: 'الحجز ده ملغي', booking: patientBookingView(booking) } };
  }

  const [queueResult] = await turso([{
    sql: `SELECT max(queue_pos) AS n FROM bookings WHERE day = ? AND deleted = 0 AND status IN (?, ?)`,
    args: [text(today), text('arrived'), text('in_room')],
  }]);
  const queuePos = Number(rowsFrom(queueResult, ['n'])[0]?.n ?? 0) + 1;
  const at = nowInCairoIso();

  await turso([{
    sql: `UPDATE bookings SET status = ?, arrived_at = ?, queue_pos = ?, updated_at = ?
          WHERE id = ? AND deleted = 0`,
    args: [text('arrived'), text(at), argFor(queuePos), text(at), text(booking.id)],
  }]);
  await logBooking(booking, 'arrived', 'وصلت من الموقع');

  const fresh = await herBookingRow(patient, booking.id);
  return { status: 200, body: { ok: true, queue_pos: queuePos, booking: patientBookingView(fresh ?? booking) } };
}

async function patientNotifications(patient) {
  const [result] = await turso([{
    sql: `SELECT id, kind, title, body, created_at, is_read FROM notifications
          WHERE deleted = 0 AND audience = ? AND phone = ?
          ORDER BY created_at DESC LIMIT 50`,
    args: [text('patient'), text(patient.phone ?? '')],
  }]);
  const notices = rowsFrom(result, null).map((n) => ({
    id: n.id,
    kind: n.kind ?? null,
    title: n.title ?? null,
    body: n.body ?? null,
    created_at: n.created_at ?? null,
    is_read: Number(n.is_read ?? 0) === 1,
  }));
  return { status: 200, body: { ok: true, notifications: notices } };
}

async function patientCard(patient) {
  const [result] = await turso([{
    sql: `SELECT day, time, ref, status FROM bookings
          WHERE deleted = 0 AND patient_id = ? AND day >= ?
          ORDER BY day, time LIMIT 1`,
    args: [text(patient.id), text(todayInCairo())],
  }]);
  const next = rowsFrom(result, null)[0] ?? null;
  return {
    status: 200,
    body: {
      ok: true,
      card: {
        id: patient.id,
        name: patient.name ?? null,
        file_no: patient.file_no ?? null,
        phone: patient.phone ?? null,
        age: patient.age ?? null,
        next_booking: next
          ? { day: next.day ?? null, time: next.time ?? null, ref: next.ref ?? null, status: next.status ?? null }
          : null,
      },
    },
  };
}

/** Shared guard: counter, password, then the action. */
async function withPatient(body, run) {
  const key = `login:${phoneKey(body?.phone)}`;
  const blocked = await rateBlock(key, LOGIN_FAILURES_PER_HOUR);
  if (blocked) return { status: 429, body: { ok: false, error: tooManyError(blocked) } };
  const auth = await patientAuth(body);
  if (auth.error) {
    await rateFail(key, LOGIN_FAILURES_PER_HOUR);
    return { status: 401, body: { ok: false, error: auth.error } };
  }
  await rateReset(key);
  return run(auth.patient);
}


// ---------------------------------------------------------------------------
// Staff side: the doctor and the secretary from a browser.
//
// Signing in checks the same credentials the app checks (the clinic password
// for the doctor, or a staff username/password from the synced staff list) and
// returns a short-lived signed token. Every other staff action needs that
// token; nothing here is reachable from the patient side, and the patient
// actions never gain any of it.
// ---------------------------------------------------------------------------

const STAFF_SESSION_HOURS = 12;
const STAFF_STATUSES = ['pending', 'accepted', 'declined', 'cancelled', 'reschedule', 'completed', 'arrived', 'in_room', 'waitlist'];

function b64url(input) {
  return Buffer.from(input).toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function unb64url(text) {
  return Buffer.from(String(text).replace(/-/g, '+').replace(/_/g, '/'), 'base64').toString('utf8');
}

async function signText(text) {
  const secret = process.env.SYNC_KEY || process.env.CLINIC_SYNC_KEY || '';
  if (!secret) throw new Error('SYNC_KEY is not set, so staff sessions cannot be signed');
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(text));
  return b64url(Buffer.from(new Uint8Array(sig)));
}

async function issueStaffToken(user) {
  const payload = {
    u: user.username,
    r: user.role,
    n: user.name,
    exp: Math.floor(Date.now() / 1000) + STAFF_SESSION_HOURS * 3600,
  };
  const body = b64url(JSON.stringify(payload));
  return { token: `${body}.${await signText(body)}`, payload };
}

async function staffFromRequest(req) {
  const header = req.headers['x-staff-token'] ?? req.headers['X-Staff-Token'] ?? '';
  const bearer = String(req.headers.authorization ?? '').replace(/^Bearer\s+/i, '');
  const raw = String(header || bearer || '').trim();
  if (!raw.includes('.')) return null;
  const [body, sig] = raw.split('.');
  if (!body || !sig) return null;
  let expected;
  try {
    expected = await signText(body);
  } catch {
    return null;
  }
  if (sig !== expected) return null;
  let payload;
  try {
    payload = JSON.parse(unb64url(body));
  } catch {
    return null;
  }
  if (!payload || !payload.exp || payload.exp * 1000 <= Date.now()) return null;
  return payload;
}

async function settingValue(key) {
  const [result] = await turso([{ sql: 'SELECT value FROM settings WHERE key = ? AND deleted = 0', args: [text(key)] }]);
  return rowsFrom(result, ['value'])[0]?.value ?? null;
}

/**
 * The one-time activation of the doctor's web login. It proves the caller knows
 * the clinic's sync password (the same comparison a device claim makes) and then
 * stores the web password as the digest the app uses, so both sides agree.
 */
async function staffActivate(body, ip) {
  const stored = await settingValue('doctor_pass');
  if (stored) return { status: 409, body: { ok: false, error: 'already_activated' } };

  const rateKey = `staffactivate:${ip}`;
  const blocked = await rateBlock(rateKey, 5, STAFF_WINDOW_MS);
  if (blocked) return { status: 429, body: { ok: false, error: tooManyStaffError(blocked) } };

  const syncPass = String(body?.sync_password ?? '');
  const password = String(body?.password ?? '');
  const syncStored = await syncPasswordHash();
  if (!syncStored) {
    await rateFail(rateKey, 5, STAFF_WINDOW_MS);
    return { status: 400, body: { ok: false, error: 'المزامنة لسه مش متظبطة على التطبيق' } };
  }
  if (!syncPass || (await hashPass(syncPass)) !== syncStored) {
    await rateFail(rateKey, 5, STAFF_WINDOW_MS);
    return { status: 401, body: { ok: false, error: 'كلمة سر المزامنة غلط' } };
  }
  if (password.length < 6) {
    return { status: 400, body: { ok: false, error: 'كلمة السر ٦ حروف على الأقل' } };
  }

  const now = await currentTime();
  await turso([{
    sql: "INSERT OR REPLACE INTO settings (key, value, updated_at, deleted) VALUES ('doctor_pass', ?, ?, 0)",
    args: [text(await hashPass(password)), text(now)],
  }]);
  await rateReset(rateKey);
  return { status: 200, body: { ok: true, activated: true } };
}

async function staffLogin(body) {
  const username = String(body?.username ?? '').trim();
  const password = String(body?.password ?? '');
  const who = username.toLowerCase() || 'doctor';
  const rateKey = `stafflogin:${who}`;

  const blocked = await rateBlock(rateKey, STAFF_FAILURES, STAFF_WINDOW_MS);
  if (blocked) return { status: 429, body: { ok: false, error: tooManyStaffError(blocked) } };

  const fail = async () => {
    await rateFail(rateKey, STAFF_FAILURES, STAFF_WINDOW_MS);
    return { status: 401, body: { ok: false, error: 'الاسم أو كلمة السر غلط' } };
  };

  if (!password) return fail();
  const hash = await hashPass(password);

  if (!username) {
    const stored = await settingValue('doctor_pass');
    if (!stored || stored !== hash) return fail();
    await rateReset(rateKey);
    const session = await issueStaffToken({ username: 'doctor', name: 'الطبيب', role: 'doctor' });
    return { status: 200, body: { ok: true, token: session.token, role: 'doctor', name: 'الطبيب', expires_in: STAFF_SESSION_HOURS * 3600 } };
  }

  const raw = await settingValue('staff');
  let list = [];
  if (raw) {
    try {
      list = JSON.parse(raw);
    } catch {
      list = [];
    }
  }
  const person = (Array.isArray(list) ? list : []).find(
    (x) => String(x?.username ?? '').toLowerCase() === who,
  );
  if (!person) return fail();
  if (person.active === false) return { status: 403, body: { ok: false, error: 'الحساب ده متوقف' } };
  if (String(person.pass ?? '') !== hash) return fail();

  await rateReset(rateKey);
  const role = person.role === 'doctor' ? 'doctor' : 'secretary';
  const session = await issueStaffToken({ username: String(person.username), name: String(person.name ?? ''), role });
  return {
    status: 200,
    body: {
      ok: true,
      token: session.token,
      role,
      name: String(person.name ?? ''),
      expires_in: STAFF_SESSION_HOURS * 3600,
    },
  };
}

async function staffBookings() {
  const today = todayInCairo();
  const [result] = await turso([{
    sql: `SELECT b.id, b.ref, b.patient_name, b.patient_phone, b.day, b.time, b.visit_type_name,
                 b.status, b.queue_pos, b.arrived_at, b.note,
                 (SELECT l.actor FROM booking_log l WHERE l.booking_id = b.id ORDER BY l.at LIMIT 1) AS first_actor
          FROM bookings b
          WHERE b.deleted = 0 AND b.day >= ?
          ORDER BY b.day, b.time LIMIT 300`,
    args: [text(today)],
  }]);
  const rows = rowsFrom(result, null).map((b) => ({
    id: b.id,
    ref: b.ref ?? null,
    patient_name: b.patient_name ?? null,
    patient_phone: b.patient_phone ?? null,
    day: b.day ?? null,
    time: b.time ?? null,
    visit_type_name: b.visit_type_name ?? null,
    status: b.status ?? null,
    source: b.first_actor === 'patient-web' ? 'web' : 'clinic',
    queue_pos: b.queue_pos ?? null,
    arrived_at: b.arrived_at ?? null,
    note: b.note ?? null,
  }));
  return { status: 200, body: { ok: true, today, bookings: rows } };
}

async function staffBookingRow(bookingId) {
  if (!bookingId) return null;
  const [result] = await turso([{
    sql: `SELECT id, ref, patient_name, patient_phone, day, time, visit_type_name, status, queue_pos, arrived_at
          FROM bookings WHERE id = ? AND deleted = 0`,
    args: [text(bookingId)],
  }]);
  return rowsFrom(result, null)[0] ?? null;
}

function staffBookingView(row) {
  return {
    id: row.id,
    ref: row.ref ?? null,
    patient_name: row.patient_name ?? null,
    patient_phone: row.patient_phone ?? null,
    day: row.day ?? null,
    time: row.time ?? null,
    visit_type_name: row.visit_type_name ?? null,
    status: row.status ?? null,
    queue_pos: row.queue_pos ?? null,
    arrived_at: row.arrived_at ?? null,
  };
}

/**
 * The account is born at confirmation, not before. A booking that has no patient
 * row yet gets one here, with the file number and the mobile she booked with; no
 * password is set, so the clinic's default patient password lets her in.
 */
async function ensurePatientForBooking(booking) {
  const phone = canonicalPhone(booking.patient_phone ?? '');
  const existing = await findPatientMatches(phone);
  if (existing.length > 1) return { ambiguous: true, patient: null };
  if (existing.length === 1) {
    const patient = existing[0];
    if (booking.patient_id !== patient.id) {
      await turso([{
        sql: 'UPDATE bookings SET patient_id = ? WHERE id = ? AND deleted = 0',
        args: [text(patient.id), text(booking.id)],
      }]);
    }
    return { ambiguous: false, patient, created: false };
  }
  if (!phone) return { ambiguous: false, patient: null, created: false };

  const [maxResult] = await turso([{ sql: 'SELECT max(file_no) AS n FROM patients' }]);
  const nextFile = Number(rowsFrom(maxResult, ['n'])[0]?.n ?? 0) + 1;
  const id = `p_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 8)}`;
  const now = await currentTime();
  const name = String(booking.patient_name ?? '').trim().slice(0, 120) || 'مريضة';
  // Her username is her mobile and the clinic's default password gets her in;
  // she changes it from her own account.
  const password = DEFAULT_PATIENT_PASS;
  const hash = await hashPass(password);
  const cols = ['id', 'name', 'phone', 'pass_hash', 'username', 'file_no', 'created_at', 'updated_at', 'deleted'];
  const args = [
    text(id), text(name), text(phone), text(hash), text(phone), argFor(nextFile),
    text(now), text(now), argFor(0),
  ];
  await turso([{
    sql: `INSERT INTO patients (${cols.join(', ')}) VALUES (${cols.map(() => '?').join(', ')})`,
    args,
  }]);
  await turso([{
    sql: 'UPDATE bookings SET patient_id = ? WHERE id = ? AND deleted = 0',
    args: [text(id), text(booking.id)],
  }]);
  return { ambiguous: false, patient: { id, name, phone, file_no: nextFile }, created: true, password };
}

const SITE_URL = 'https://clinic-msabdelhafez.vercel.app';

/** The WhatsApp text that carries the confirmation and her login details. */
function confirmationMessage(patient, booking, password) {
  const name = String(patient?.name ?? booking.patient_name ?? '').trim();
  const fileNo = patient?.file_no ?? '';
  const phone = canonicalPhone(patient?.phone ?? booking.patient_phone ?? '');
  const lines = [
    `أهلاً ${name} 🌷`,
    'تم تأكيد حجزك في عيادة أ. د. محمد عبد الحافظ',
    `اليوم: ${booking.day}`,
    `الساعة: ${booking.time}`,
    `نوع الزيارة: ${booking.visit_type_name || 'كشف'}`,
    `رقم الحجز: ${booking.ref}`,
  ];
  if (password) {
    lines.push(
      '',
      'بيانات الدخول للموقع:',
      `اسم المستخدم: ${phone}`,
      `كلمة السر: ${password}`,
      `رقم الملف: ${fileNo}`,
      `تقدري تدخلي تتطمني على مواعيدك من هنا: ${SITE_URL}`,
      'وتقدري تغيّري كلمة السر من حسابك بعد الدخول.',
    );
  }
  lines.push('ولو محتاجة تغيير الموعد، كلمي العيادة على 0502948863.');
  const message = lines.join('\n');
  return {
    phone,
    message,
    url: `https://wa.me/${phone}?text=${encodeURIComponent(message)}`,
  };
}

async function notifyPatient(booking, kind, title, body) {
  const now = await currentTime();
  await turso([{
    sql: `INSERT INTO notifications (id, audience, phone, booking_id, kind, title, body, show_at, created_at, is_read, updated_at, deleted)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, 0)`,
    args: [
      text(`nt_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`),
      text('patient'), text(booking.patient_phone ?? ''), text(booking.id), text(kind), text(title), text(body),
      text(now), text(now), text(now),
    ],
  }]);
}

async function staffArrive(booking) {
  const today = todayInCairo();
  if (booking.day !== today) return { status: 400, body: { ok: false, error: 'الحجز ده مش النهاردة' } };
  if (booking.arrived_at || ['arrived', 'in_room', 'completed'].includes(booking.status)) {
    return { status: 409, body: { ok: false, error: 'مسجّلة وصول بالفعل', booking: staffBookingView(booking) } };
  }
  const [queueResult] = await turso([{
    sql: `SELECT max(queue_pos) AS n FROM bookings WHERE day = ? AND deleted = 0 AND status IN (?, ?)`,
    args: [text(today), text('arrived'), text('in_room')],
  }]);
  const queuePos = Number(rowsFrom(queueResult, ['n'])[0]?.n ?? 0) + 1;
  const at = nowInCairoIso();
  await turso([{
    sql: `UPDATE bookings SET status = ?, arrived_at = ?, queue_pos = ?, updated_at = ? WHERE id = ? AND deleted = 0`,
    args: [text('arrived'), text(at), argFor(queuePos), text(at), text(booking.id)],
  }]);
  await logBooking(booking, 'arrived', 'وصلت - من الشاشة', 'staff-web');
  const fresh = await staffBookingRow(booking.id);
  return { status: 200, body: { ok: true, queue_pos: queuePos, booking: staffBookingView(fresh ?? booking) } };
}

async function staffSetStatus(booking, status) {
  if (!STAFF_STATUSES.includes(status)) return { status: 400, body: { ok: false, error: 'حالة غير معروفة' } };
  const now = await currentTime();
  await turso([{
    sql: 'UPDATE bookings SET status = ?, updated_at = ? WHERE id = ? AND deleted = 0',
    args: [text(status), text(now), text(booking.id)],
  }]);
  await logBooking(booking, status, `تغيير الحالة إلى ${status}`, 'staff-web');
  let whatsapp = null;
  let account = null;
  if (status === 'accepted') {
    // Confirmation is the moment the patient record and the login are born.
    const made = await ensurePatientForBooking(booking);
    if (made.ambiguous) {
      await notifyClinic(booking, 'conflict', 'رقم مكرر',
        `${booking.patient_name ?? ''} - ${booking.patient_phone ?? ''} - الرقم مسجل في أكتر من ملف، مش اتعمل حساب جديد.`);
    } else if (made.patient) {
      account = {
        created: Boolean(made.created),
        file_no: made.patient.file_no ?? null,
        phone: made.patient.phone ?? '',
        username: made.created ? made.patient.phone ?? '' : null,
        password: made.password ?? null,
      };
      whatsapp = confirmationMessage(made.patient, booking, made.password ?? null);
      await notifyPatient(booking, 'info', 'تم تأكيد الموعد', whatsapp.message);
      await turso([{
        sql: `INSERT INTO notifications (id, audience, phone, booking_id, kind, title, body, show_at, created_at, is_read, updated_at, deleted)
              VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, 0)`,
        args: [
          text(`nt_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`),
          text('doctor'), text(whatsapp.phone), text(booking.id), text('whatsapp'),
          text(`رسالة تأكيد للحجز ${booking.ref}`), text(whatsapp.message),
          text(now), text(now), text(now),
        ],
      }]);
    }
  }
  if (status === 'declined' || status === 'cancelled') {
    await notifyPatient(booking, 'info', status === 'cancelled' ? 'تم إلغاء الموعد' : 'الموعد لم يُعتمد',
      `بخصوص حجزك ${booking.ref} يوم ${booking.day}. كلمي العيادة لو محتاجة موعد تاني.`);
  }
  const fresh = await staffBookingRow(booking.id);
  return { status: 200, body: { ok: true, booking: staffBookingView(fresh ?? booking), account, whatsapp } };
}


// ---------------------------------------------------------------------------
// The guest flow: a woman with no account books with her name, mobile and age,
// and can see real availability before she commits. Both of these are
// same-origin and both are rate limited, because they need no password.
// ---------------------------------------------------------------------------

function clientIp(req) {
  const forwarded = String(req.headers['x-forwarded-for'] ?? '').split(',')[0].trim();
  const real = String(req.headers['x-real-ip'] ?? '').trim();
  return forwarded || real || 'unknown';
}

/** Counts every call (not just failures) and blocks over the limit. */
async function rateHit(key, limit) {
  const state = await rateState(key);
  const windowMs = 60 * 60 * 1000;
  const fresh = !state.start || Date.now() - Date.parse(state.start) >= windowMs;
  if (!fresh && state.count >= limit) {
    const waited = Date.now() - Date.parse(state.start);
    return { blocked: true, minutes: Math.max(1, Math.ceil((windowMs - waited) / 60000)) };
  }
  const next = fresh ? 1 : state.count + 1;
  const start = fresh ? new Date().toISOString() : state.start;
  await turso([{
    sql: `INSERT INTO rate_limits (k, n, start) VALUES (?, ?, ?)
          ON CONFLICT(k) DO UPDATE SET n = excluded.n, start = excluded.start`,
    args: [text(key), argFor(next), text(start)],
  }]);
  return { blocked: false };
}

async function patientHasAgeColumn() {
  const [info] = await turso([{ sql: 'PRAGMA table_info(patients)' }]);
  return rowsFrom(info, null).some((c) => c.name === 'age');
}

async function guestBook(body, ip) {
  const name = String(body?.name ?? '').trim().slice(0, 120);
  const phone = String(body?.phone ?? '').trim();
  const digits = digitsOf(phone);
  const ageRaw = body?.age;
  const age = ageRaw === undefined || ageRaw === null || ageRaw === '' ? null : parseInt(ageRaw, 10);
  const day = String(body?.day ?? '').trim();
  const time = String(body?.time ?? '').trim();
  const visitTypeId = String(body?.visit_type_id ?? '').trim();
  const note = String(body?.note ?? '').trim().slice(0, 500);

  const phoneCounter = await rateHit(`guestbook:${phoneKey(phone) || 'none'}`, 5);
  if (phoneCounter.blocked) return { status: 429, body: { ok: false, error: tooManyError(phoneCounter.minutes) } };
  const ipCounter = await rateHit(`guestbook-ip:${ip}`, 15);
  if (ipCounter.blocked) return { status: 429, body: { ok: false, error: tooManyError(ipCounter.minutes) } };

  if (name.length < 3) return { status: 400, body: { ok: false, error: 'اكتبي اسمك' } };
  if (digits.length < 10 || digits.length > 13) return { status: 400, body: { ok: false, error: 'اكتبي رقم موبايل صحيح' } };
  if (age !== null && (!Number.isFinite(age) || age < 0 || age > 120)) return { status: 400, body: { ok: false, error: 'السن مش صحيح' } };
  if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) return { status: 400, body: { ok: false, error: 'اختاري اليوم' } };
  if (time && !/^\d{2}:\d{2}$/.test(time)) return { status: 400, body: { ok: false, error: 'اختاري الميعاد' } };
  const today = todayInCairo();
  if (day < today) return { status: 400, body: { ok: false, error: 'اليوم ده عدّى' } };

  const known = await findPatientMatches(phone);
  if (known.length > 1) return { status: 409, body: { ok: false, error: AMBIGUOUS_PHONE } };
  // A booking on its own: no account and no patient record until the clinic
  // confirms it. An existing patient is linked, nothing new is created here.
  const patient = known[0] ?? null;
  const storedPhone = canonicalPhone(phone);
  const now = await currentTime();

  let type = null;
  if (visitTypeId) {
    const [vt] = await turso([{
      sql: 'SELECT id, name, duration_min, price FROM visit_types WHERE id = ? AND deleted = 0',
      args: [text(visitTypeId)],
    }]);
    type = rowsFrom(vt, null)[0] ?? null;
  }

  // The slot is decided before anything is written.
  const startMin = minutesOf(time);
  const durMin = Math.max(5, Number(type?.duration_min ?? 20) || 20);
  const capacity = await slotCapacity();
  if (startMin !== null) {
    const guard = slotFreeClause(day, startMin, durMin, capacity);
    const [counted] = await turso([{ sql: `SELECT ${guard.sql} AS free`, args: guard.args }]);
    if (!rowsFrom(counted, ['free'])[0]?.free) {
      return { status: 409, body: { ok: false, error: SLOT_TAKEN_ERROR } };
    }
  }

  const id = `bk_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 8)}`;
  const ref = await nextRef(day, time);
  const bookingArgs = [
    text(id), text(ref), text(patient?.id ?? ''), text(name), text(storedPhone),
    text(type?.id ?? ''), text(type?.name ?? ''), text(day), text(time),
    argFor(type?.duration_min ?? null), argFor(type?.price ?? null),
    text('pending'), text(note), text(now), text(now),
  ];
  const bookingCols = `(id, ref, patient_id, patient_name, patient_phone, visit_type_id, visit_type_name,
            day, time, duration_min, price, status, note, additions, created_at, updated_at, deleted)`;
  // One statement decides and writes: the count runs in the same write
  // transaction as the insert, so two requests cannot both win.
  const guard = startMin === null ? null : slotFreeClause(day, startMin, durMin, capacity);
  const insert = {
    sql: `INSERT INTO bookings ${bookingCols}
          SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, 0${guard ? `\n          WHERE ${guard.sql}` : ''}`,
    args: [...bookingArgs, ...(guard ? guard.args : [])],
  };
  const [inserted] = await turso([insert]);
  if (!insertedOk(inserted)) {
    return { status: 409, body: { ok: false, error: SLOT_TAKEN_ERROR } };
  }

  await turso([
    {
      sql: `INSERT INTO booking_log (id, booking_id, patient_name, action, detail, actor, at)
            VALUES (?, ?, ?, ?, ?, ?, ?)`,
      args: [
        text(`bl_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`),
        text(id), text(patient?.name ?? name), text('create'), text('حجز بدون حساب من الموقع'), text('guest-web'), text(now),
      ],
    },
    {
      sql: `INSERT INTO notifications (id, audience, phone, booking_id, kind, title, body, show_at, created_at, is_read, updated_at, deleted)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, 0)`,
      args: [
        text(`nt_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`),
        text('doctor'), text(''), text(id), text('request'), text('طلب حجز جديد'),
        text(`${name} - ${type?.name ?? ''} - ${day} ${time} - ${ref}`),
        text(now), text(now), text(now),
      ],
    },
  ]);

  return {
    status: 200,
    body: {
      ok: true,
      new_patient: false,
      booking: {
        id, ref, day, time,
        visit_type_name: type?.name ?? null,
        status: 'pending',
        price: type?.price ?? null,
        duration_min: type?.duration_min ?? null,
        note: note || null,
        created_at: now,
        account: patient ? 'existing' : 'after_confirmation',
      },
    },
  };
}

// ---------------------------------------------------------------------------
// Card sign-in: the QR on her card carries a short-lived token instead of her
// password. Separate from patient-card so that shape never changes.
// ---------------------------------------------------------------------------

const PATIENT_SESSION_HOURS = 12;

async function patientCardToken(patient) {
  const payload = {
    typ: 'patient',
    p: patient.id,
    ph: patient.phone ?? '',
    exp: Math.floor(Date.now() / 1000) + PATIENT_SESSION_HOURS * 3600,
  };
  const body = b64url(JSON.stringify(payload));
  return {
    status: 200,
    body: { ok: true, token: `${body}.${await signText(body)}`, expires_in: PATIENT_SESSION_HOURS * 3600 },
  };
}

async function patientSessionLogin(body) {
  const raw = String(body?.token ?? '').trim();
  if (!raw.includes('.')) return { status: 401, body: { ok: false, error: 'الجلسة غلط' } };
  const [part, sig] = raw.split('.');
  if (sig !== (await signText(part))) return { status: 401, body: { ok: false, error: 'الجلسة غلط' } };
  let payload;
  try {
    payload = JSON.parse(unb64url(part));
  } catch {
    return { status: 401, body: { ok: false, error: 'الجلسة غلط' } };
  }
  if (payload?.typ !== 'patient' || !payload.exp || payload.exp * 1000 <= Date.now()) {
    return { status: 401, body: { ok: false, error: 'انتهت الجلسة، سجّلي الدخول تاني' } };
  }
  const [result] = await turso([{
    sql: 'SELECT id, name, phone, file_no, age FROM patients WHERE id = ? AND deleted = 0',
    args: [text(payload.p)],
  }]);
  const patient = rowsFrom(result, null)[0] ?? null;
  if (!patient) return { status: 401, body: { ok: false, error: 'الحساب مش موجود' } };
  return {
    status: 200,
    body: {
      ok: true,
      patient: { id: patient.id, name: patient.name, file_no: patient.file_no, age: patient.age ?? null },
      bookings: await patientBookings(patient),
    },
  };
}


// ---------------------------------------------------------------------------
// Devices. The clinic key no longer opens the bulk sync: each phone or tablet
// signs in once with the sync password the doctor sets on his first device,
// and gets its own token. The server stores the password hashed and the token
// hashed, so a database leak hands nobody the clinic.
// ---------------------------------------------------------------------------

const DEVICES_DDL = `CREATE TABLE IF NOT EXISTS devices (
  id TEXT PRIMARY KEY, name TEXT, token_hash TEXT, created_at TEXT, last_seen_at TEXT, revoked INTEGER DEFAULT 0)`;

async function sha256Hex(value) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(String(value)));
  return Array.from(new Uint8Array(digest)).map((b) => b.toString(16).padStart(2, '0')).join('');
}

function randomToken(bytes = 32) {
  const buf = new Uint8Array(bytes);
  crypto.getRandomValues(buf);
  return Array.from(buf).map((b) => b.toString(16).padStart(2, '0')).join('');
}

async function syncPasswordHash() {
  return (await settingValue('sync_password')) || null;
}

async function createDevice(name) {
  const token = randomToken(32);
  const now = await currentTime();
  const id = `dv_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 8)}`;
  await turso([
    { sql: DEVICES_DDL },
    {
      sql: 'INSERT INTO devices (id, name, token_hash, created_at, last_seen_at, revoked) VALUES (?, ?, ?, ?, ?, 0)',
      args: [text(id), text(name), text(await sha256Hex(token)), text(now), text(now)],
    },
  ]);
  return { id, token, name, created_at: now };
}

/** A device token, sent as `authorization: Bearer …` or `x-device-token`. */
async function deviceAuth(req) {
  const bearer = String(req.headers.authorization ?? '').replace(/^Bearer\s+/i, '').trim();
  const header = String(req.headers['x-device-token'] ?? '').trim();
  const raw = bearer || header;
  if (!raw || raw.includes('.')) return null; // a staff/patient token is not a device
  const hash = await sha256Hex(raw);
  const results = await turso([
    { sql: DEVICES_DDL },
    { sql: 'SELECT id, name, created_at FROM devices WHERE token_hash = ? AND revoked = 0', args: [text(hash)] },
  ]);
  const row = rowsFrom(results[1], null)[0] ?? null;
  if (!row) return null;
  await turso([{ sql: 'UPDATE devices SET last_seen_at = ? WHERE id = ?', args: [text(await currentTime()), text(row.id)] }]);
  return row;
}

/**
 * First run: the doctor sets the sync password himself and this device is
 * enrolled in the same call. Later devices log in with that password.
 */
async function deviceClaimOrLogin(body, ip) {
  const password = String(body?.password ?? '');
  const deviceName = String(body?.device_name ?? '').trim().slice(0, 60) || 'جهاز';
  const stored = await syncPasswordHash();

  if (!stored) {
    if (password.length < 6) {
      return { status: 400, body: { error: 'weak_password' } };
    }
    const now = await currentTime();
    await turso([{
      sql: "INSERT OR REPLACE INTO settings (key, value, updated_at, deleted) VALUES ('sync_password', ?, ?, 0)",
      args: [text(await hashPass(password)), text(now)],
    }]);
    const device = await createDevice(deviceName);
    return { status: 200, body: { token: device.token, device_id: device.id, device_name: device.name } };
  }

  const rateKey = `devicelogin:${deviceName.toLowerCase()}:${ip}`;
  const blocked = await rateBlock(rateKey, LOGIN_FAILURES_PER_HOUR);
  if (blocked) return { status: 429, body: { error: tooManyError(blocked) } };

  if (!password || (await hashPass(password)) !== stored) {
    await rateFail(rateKey, LOGIN_FAILURES_PER_HOUR);
    return { status: 401, body: { error: 'bad_password' } };
  }
  await rateReset(rateKey);
  const device = await createDevice(deviceName);
  return { status: 200, body: { token: device.token, device_id: device.id, device_name: device.name } };
}

async function devicesList(current) {
  const results = await turso([
    { sql: DEVICES_DDL },
    { sql: 'SELECT id, name, created_at, last_seen_at, revoked FROM devices ORDER BY created_at' },
  ]);
  return {
    status: 200,
    body: {
      devices: rowsFrom(results[1], null).map((d) => ({
        device_id: d.id,
        device_name: d.name ?? null,
        last_seen: d.last_seen_at ?? null,
        current: current ? d.id === current.id : false,
        revoked: Number(d.revoked ?? 0) === 1,
      })),
    },
  };
}

async function deviceRevokeById(deviceId) {
  if (!deviceId) return { status: 400, body: { error: 'device_id required' } };
  const results = await turso([
    { sql: DEVICES_DDL },
    { sql: 'SELECT id FROM devices WHERE id = ?', args: [text(deviceId)] },
  ]);
  if (!rowsFrom(results[1], null)[0]) return { status: 404, body: { error: 'no_such_device' } };
  await turso([{ sql: 'UPDATE devices SET revoked = 1 WHERE id = ?', args: [text(deviceId)] }]);
  return { status: 200, body: { ok: true } };
}

async function createPatientBooking(body) {
  // Booking carries the same password as login, so it shares the same counter:
  // nobody gets to guess passwords through this door instead.
  const bookKey = `login:${phoneKey(body?.phone)}`;
  const blocked = await rateBlock(bookKey, LOGIN_FAILURES_PER_HOUR);
  if (blocked) return { status: 429, body: { ok: false, error: tooManyError(blocked) } };
  const auth = await patientAuth(body);
  if (auth.error) {
    await rateFail(bookKey, LOGIN_FAILURES_PER_HOUR);
    return { status: 401, body: { ok: false, error: auth.error } };
  }
  await rateReset(bookKey);
  const patient = auth.patient;

  const day = String(body?.day ?? '').trim();
  const time = String(body?.time ?? '').trim();
  const visitTypeId = String(body?.visit_type_id ?? '').trim();
  const note = String(body?.note ?? '').trim().slice(0, 500);

  if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) return { status: 400, body: { ok: false, error: 'اختاري اليوم' } };
  if (time && !/^\d{2}:\d{2}$/.test(time)) return { status: 400, body: { ok: false, error: 'اختاري الميعاد' } };
  const today = new Date().toISOString().slice(0, 10);
  if (day < today) return { status: 400, body: { ok: false, error: 'اليوم ده عدّى' } };

  let type = null;
  if (visitTypeId) {
    const [vt] = await turso([{
      sql: 'SELECT id, name, duration_min, price FROM visit_types WHERE id = ? AND deleted = 0',
      args: [text(visitTypeId)],
    }]);
    type = rowsFrom(vt, null)[0] ?? null;
  }

  const now = await currentTime();
  const id = `bk_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 8)}`;
  const ref = await nextRef(day, time);

  const startMin = minutesOf(time);
  const durMin = Math.max(5, Number(type?.duration_min ?? 20) || 20);
  const capacity = await slotCapacity();
  const guard = startMin === null ? null : slotFreeClause(day, startMin, durMin, capacity);
  const [inserted] = await turso([
    {
      sql: `INSERT INTO bookings (id, ref, patient_id, patient_name, patient_phone, visit_type_id, visit_type_name,
            day, time, duration_min, price, status, note, additions, created_at, updated_at, deleted)
            SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, 0${guard ? `\n            WHERE ${guard.sql}` : ''}`,
      args: [
        text(id), text(ref), text(patient.id), text(patient.name ?? ''), text(canonicalPhone(patient.phone ?? '')),
        text(type?.id ?? ''), text(type?.name ?? ''), text(day), text(time),
        argFor(type?.duration_min ?? null), argFor(type?.price ?? null),
        text('pending'), text(note), text(now), text(now),
        ...(guard ? guard.args : []),
      ],
    },
  ]);
  if (!insertedOk(inserted)) {
    return { status: 409, body: { ok: false, error: SLOT_TAKEN_ERROR } };
  }

  await turso([
    {
      sql: `INSERT INTO booking_log (id, booking_id, patient_name, action, detail, actor, at)
            VALUES (?, ?, ?, ?, ?, ?, ?)`,
      args: [
        text(`bl_${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`),
        text(id), text(patient.name ?? ''), text('create'), text('حجز من الموقع'), text('patient-web'), text(now),
      ],
    },
  ]);

  return {
    status: 200,
    body: {
      ok: true,
      booking: {
        id, ref, day, time,
        visit_type_name: type?.name ?? null,
        status: 'pending',
        price: type?.price ?? null,
        duration_min: type?.duration_min ?? null,
        note: note || null,
        created_at: now,
      },
    },
  };
}

function readBody(req) {
  if (req.body && typeof req.body === 'object') return req.body;
  if (typeof req.body === 'string' && req.body.trim()) {
    try {
      return JSON.parse(req.body);
    } catch {
      return {};
    }
  }
  return {};
}

export default async function handler(req, res) {
  for (const [k, v] of Object.entries(CORS)) res.setHeader(k, v);
  if (req.method === 'OPTIONS') return res.status(204).end();

  const action = req.query?.action ?? new URL(req.url ?? '/', 'https://x').searchParams.get('action');
  const expected = process.env.SYNC_KEY || process.env.CLINIC_SYNC_KEY || '';

  const reply = (status, body) => {
    res.setHeader('content-type', 'application/json; charset=utf-8');
    res.setHeader('cache-control', 'no-store');
    return res.status(status).send(JSON.stringify(body));
  };

  if (action === 'ping' && req.method === 'GET') {
    try {
      const [result] = await turso([{ sql: 'select count(*) as n from sqlite_master where type = ?', args: [text('table')] }]);
      return reply(200, { ok: true, tables: rowsFrom(result, ['n'])[0]?.n ?? 0, now: await currentTime() });
    } catch (e) {
      return reply(500, { ok: false, error: String(e.message ?? e) });
    }
  }

  const key = req.headers['x-sync-key'] ?? '';
  const keyOk = Boolean(expected) && key === expected;
  const patientAction = typeof action === 'string' && action.startsWith('patient-');

  try {
    // Open to the site itself, no password: a guest sees real availability and
    // books with her name, mobile and age. Both are counted per mobile and per
    // ip so neither can be used to scrape or to flood the clinic.
    if (action === 'guest-book' || action === 'patient-slots') {
      if (!keyOk && !cameFromSite(req)) return reply(401, { error: 'unauthorized' });
      const body = readBody(req);
      if (action === 'patient-slots') {
        const hit = await rateHit(`slots-ip:${clientIp(req)}`, 60);
        if (hit.blocked) return reply(429, { ok: false, error: tooManyError(hit.minutes) });
        const out = await patientSlots(null, body);
        return reply(out.status, out.body);
      }
      const out = await guestBook(body, clientIp(req));
      return reply(out.status, out.body);
    }
    if (action === 'patient-session-login' && req.method === 'POST') {
      if (!keyOk && !cameFromSite(req)) return reply(401, { error: 'unauthorized' });
      const hit = await rateHit(`cardsession-ip:${clientIp(req)}`, 60);
      if (hit.blocked) return reply(429, { ok: false, error: tooManyError(hit.minutes) });
      const out = await patientSessionLogin(readBody(req));
      return reply(out.status, out.body);
    }

    // Devices: claim once, sign in per device, then the bulk sync runs on the
    // device token instead of the clinic key.
    if (action === 'device-claim' || action === 'device-login') {
      if (req.method !== 'POST') return reply(404, { error: 'not found' });
      // Open by design: the app has no session yet, and the password itself is
      // what authorises the device. The first claim is the only window, so the
      // clinic should claim from its own device straight away.
      const out = await deviceClaimOrLogin(readBody(req), clientIp(req));
      return reply(out.status, out.body);
    }
    if (action === 'devices' || action === 'devices-revoke') {
      const device = await deviceAuth(req);
      if (!device) return reply(401, { error: 'device_revoked' });
      if (action === 'devices') {
        const out = await devicesList(device);
        return reply(out.status, out.body);
      }
      if (req.method !== 'POST') return reply(404, { error: 'not found' });
      const out = await deviceRevokeById(String(readBody(req)?.device_id ?? '').trim());
      return reply(out.status, out.body);
    }

    // The staff side. Signing in needs the key or a request from the site
    // itself; every other staff action needs a live signed token.
    if (typeof action === 'string' && action.startsWith('staff-')) {
      if (action === 'staff-login' && req.method === 'POST') {
        if (!keyOk && !cameFromSite(req)) return reply(401, { error: 'unauthorized' });
        const out = await staffLogin(readBody(req));
        return reply(out.status, out.body);
      }
      // One-time door: while no doctor password is stored, the clinic can set
      // one from the site by proving it knows the sync password it chose on the
      // phone's first run. Once the value exists this closes for good.
      if (action === 'staff-activation' && (req.method === 'GET' || req.method === 'POST')) {
        const stored = await settingValue('doctor_pass');
        return reply(200, { ok: true, open: !stored });
      }
      if (action === 'staff-activate' && req.method === 'POST') {
        if (!keyOk && !cameFromSite(req)) return reply(401, { error: 'unauthorized' });
        const out = await staffActivate(readBody(req), clientIp(req));
        return reply(out.status, out.body);
      }
      const staff = await staffFromRequest(req);
      if (!staff) return reply(401, { ok: false, error: 'الجلسة انتهت، سجّل الدخول تاني' });
      const body = readBody(req);
      if (action === 'staff-bookings' && (req.method === 'POST' || req.method === 'GET')) {
        const out = await staffBookings();
        return reply(out.status, { ...out.body, staff: { name: staff.n, role: staff.r } });
      }
      if ((action === 'staff-confirm' || action === 'staff-arrive' || action === 'staff-status') && req.method === 'POST') {
        const booking = await staffBookingRow(String(body?.booking_id ?? '').trim());
        if (!booking) return reply(404, { ok: false, error: 'الحجز مش موجود' });
        if (action === 'staff-arrive') {
          const out = await staffArrive(booking);
          return reply(out.status, out.body);
        }
        if (action === 'staff-confirm') {
          const out = await staffSetStatus(booking, 'accepted');
          return reply(out.status, out.body);
        }
        const out = await staffSetStatus(booking, String(body?.status ?? '').trim());
        return reply(out.status, out.body);
      }
      return reply(404, { error: 'not found' });
    }

    // What the public page may call. Either the clinic key, or a request that
    // really came from the site itself; either way the answer is scoped to the
    // one patient whose mobile and password were given.
    if (patientAction) {
      const publicTypeList = action === 'patient-visit-types';
      if (!keyOk && !publicTypeList && !cameFromSite(req)) return reply(401, { error: 'unauthorized' });
      const body = readBody(req);
      if (publicTypeList) {
        const [result] = await turso([{
          sql: 'SELECT id, name, duration_min, price, sort FROM visit_types WHERE deleted = 0 AND active = 1 ORDER BY sort, name',
        }]);
        return reply(200, { ok: true, visit_types: rowsFrom(result, null) });
      }
      if (action === 'patient-login' && req.method === 'POST') {
        const loginKey = `login:${phoneKey(body?.phone)}`;
        const blocked = await rateBlock(loginKey, LOGIN_FAILURES_PER_HOUR);
        if (blocked) return reply(429, { ok: false, error: tooManyError(blocked) });
        const auth = await patientAuth(body);
        if (auth.error) {
          await rateFail(loginKey, LOGIN_FAILURES_PER_HOUR);
          return reply(401, { ok: false, error: auth.error });
        }
        await rateReset(loginKey);
        return reply(200, {
          ok: true,
          patient: {
            id: auth.patient.id,
            name: auth.patient.name,
            file_no: auth.patient.file_no,
            age: auth.patient.age ?? null,
          },
          bookings: await patientBookings(auth.patient),
        });
      }
      if (action === 'patient-register' && req.method === 'POST') {
        const out = await createPatient(body);
        return reply(out.status, out.body);
      }
      if (action === 'patient-book' && req.method === 'POST') {
        const out = await createPatientBooking(body);
        return reply(out.status, out.body);
      }
      if (action === 'patient-cancel' && req.method === 'POST') {
        const out = await withPatient(body, (patient) => patientCancel(patient, body));
        return reply(out.status, out.body);
      }
      if (action === 'patient-reschedule' && req.method === 'POST') {
        const out = await withPatient(body, (patient) => patientReschedule(patient, body));
        return reply(out.status, out.body);
      }
      if (action === 'patient-arrive' && req.method === 'POST') {
        const out = await withPatient(body, (patient) => patientArrive(patient, body));
        return reply(out.status, out.body);
      }
      if (action === 'patient-notifications' && req.method === 'POST') {
        const out = await withPatient(body, (patient) => patientNotifications(patient));
        return reply(out.status, out.body);
      }
      if (action === 'patient-card' && req.method === 'POST') {
        const out = await withPatient(body, (patient) => patientCard(patient));
        return reply(out.status, out.body);
      }
      if (action === 'patient-card-token' && req.method === 'POST') {
        const out = await withPatient(body, (patient) => patientCardToken(patient));
        return reply(out.status, out.body);
      }
      if (action === 'patient-change-password' && req.method === 'POST') {
        const out = await withPatient(body, async (patient) => {
          const next = String(body?.new_password ?? '');
          if (next.length < 4) return { status: 400, body: { ok: false, error: 'كلمة السر الجديدة ٤ حروف على الأقل' } };
          const now = await currentTime();
          await turso([{
            sql: 'UPDATE patients SET pass_hash = ?, pass_text = NULL, updated_at = ? WHERE id = ?',
            args: [text(await hashPass(next)), text(now), text(patient.id)],
          }]);
          return { status: 200, body: { ok: true } };
        });
        return reply(out.status, out.body);
      }
      return reply(404, { error: 'not found' });
    }

    // Admin surface, still on the clinic key: remove it when the build side no
    // longer needs it.
    if (action === 'sql' && req.method === 'POST') {
      if (!keyOk) return reply(401, { error: 'unauthorized' });
      const body = readBody(req);
      if (!body?.sql || /^\s*(drop|delete\s+from\s+sqlite_master)/i.test(body.sql)) {
        return reply(400, { error: 'statement refused' });
      }
      const results = await turso([{ sql: body.sql, args: (body.args ?? []).map((v) => argFor(v)) }]);
      return reply(200, { rows: rowsFrom(results[0], null) });
    }

    // The bulk sync and init: a device token is required, so unpacking the APK
    // no longer hands anyone the database. 401 here means the device was
    // revoked or never enrolled.
    const device = await deviceAuth(req);
    if (!device) return reply(401, { error: 'device_revoked' });
    if (action === 'init' && req.method === 'POST') {
      await turso(createStatements());
      return reply(200, { ok: true });
    }
    if (req.method === 'POST') {
      return reply(200, await handleSync(readBody(req), req));
    }
    return reply(404, { error: 'not found' });
  } catch (e) {
    return reply(500, { error: String(e.message ?? e) });
  }
}
