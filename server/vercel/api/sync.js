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
    cols: ['id', 'name', 'phone', 'pass_text', 'pass_hash', 'age', 'username', 'file_no', 'created_at', 'updated_at', 'deleted'],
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
  const [result] = await turso([{ sql: "select strftime('%Y-%m-%dT%H:%M:%fZ','now') as now" }]);
  return rowsFrom(result, ['now'])[0]?.now ?? new Date().toISOString();
}

function createStatements() {
  const stmts = [
    { sql: `CREATE TABLE IF NOT EXISTS patients (
      id TEXT PRIMARY KEY, name TEXT, phone TEXT, pass_text TEXT, pass_hash TEXT, age INTEGER, username TEXT,
      file_no INTEGER, created_at TEXT, updated_at TEXT, deleted INTEGER DEFAULT 0)` },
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
  return stmts;
}

/** Writes the rows the phone sent, newest version wins. */
function upsertStatements(table, rows) {
  const t = TABLES[table];
  if (!t) return [];
  const stmts = [];
  for (const row of rows) {
    const cols = t.cols.filter((c) => Object.prototype.hasOwnProperty.call(row, c));
    if (!cols.includes(t.pk)) continue;
    if (table === 'settings' && !SYNCED_SETTINGS.includes(String(row[t.pk]))) continue;
    const placeholders = cols.map(() => '?').join(', ');
    const updates = cols.filter((c) => c !== t.pk).map((c) => `${c} = excluded.${c}`).join(', ');
    stmts.push({
      sql: `INSERT INTO ${table} (${cols.join(', ')}) VALUES (${placeholders})
            ON CONFLICT(${t.pk}) DO UPDATE SET ${updates}
            WHERE excluded.${t.version} >= ${table}.${t.version}`,
      args: cols.map((c) => argFor(row[c])),
    });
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

async function handleSync(body) {
  const incoming = body?.rows ?? {};
  const pushStmts = [];
  for (const [table, rows] of Object.entries(incoming)) {
    if (!Array.isArray(rows) || rows.length === 0) continue;
    pushStmts.push(...upsertStatements(table, rows));
  }
  for (let i = 0; i < pushStmts.length; i += 100) {
    await turso(pushStmts.slice(i, i + 100));
  }

  const since = typeof body?.since === 'string' && body.since ? body.since : null;
  const results = await turso(selectStatements(since));
  const out = {};
  Object.keys(TABLES).forEach((name, i) => {
    out[name] = rowsFrom(results[i], TABLES[name].cols);
  });
  return { now: await currentTime(), rows: out };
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
  if (!expected || key !== expected) return reply(401, { error: 'unauthorized' });

  try {
    if (action === 'init' && req.method === 'POST') {
      await turso(createStatements());
      return reply(200, { ok: true });
    }
    if (action === 'sql' && req.method === 'POST') {
      const body = readBody(req);
      if (!body?.sql || /^\s*(drop|delete\s+from\s+sqlite_master)/i.test(body.sql)) {
        return reply(400, { error: 'statement refused' });
      }
      const results = await turso([{ sql: body.sql, args: (body.args ?? []).map((v) => argFor(v)) }]);
      return reply(200, { rows: rowsFrom(results[0], null) });
    }
    if (req.method === 'POST') {
      return reply(200, await handleSync(readBody(req)));
    }
    return reply(404, { error: 'not found' });
  } catch (e) {
    return reply(500, { error: String(e.message ?? e) });
  }
}
