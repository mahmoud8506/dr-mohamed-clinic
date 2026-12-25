// عيادة د محمد عبدالحافظ - the shared side of the clinic database.
//
// A Cloudflare Worker in front of Turso (libSQL). The app never holds the
// database token: it calls this Worker with a small clinic key, and the Worker
// talks to Turso with the token kept as a Worker secret.
//
// Routes
//   GET  /ping                 health + whether the tables exist
//   POST /init                 creates the tables (safe to run more than once)
//   POST /sync                 { since, rows: { table: [row, ...] } }
//                              -> { now, rows: { table: [row, ...] } }
//   POST /sql                  { sql, args } for a one-off admin query
//
// Secrets / vars (wrangler secret put …)
//   TURSO_URL    libsql://clinic-…turso.io
//   TURSO_TOKEN  the database token
//   SYNC_KEY     the key the app sends in x-sync-key
//
// Everything here is plain fetch + JSON: no build step, no dependencies.

const TABLES = {
  patients: {
    pk: 'id',
    version: 'updated_at',
    cols: ['id', 'name', 'phone', 'pass_text', 'pass_hash', 'username', 'file_no', 'created_at', 'updated_at', 'deleted'],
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
const SYNCED_SETTINGS = ['clinic', 'schedule', 'staff'];

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'content-type, x-sync-key',
  'access-control-allow-methods': 'GET, POST, OPTIONS',
};

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
  });

const text = (v) => (v === null || v === undefined ? { type: 'null' } : { type: 'text', value: String(v) });
const int = (v) => (v === null || v === undefined ? { type: 'null' } : { type: 'integer', value: String(v) });

function argFor(column, value) {
  if (value === null || value === undefined) return { type: 'null' };
  if (typeof value === 'number') return Number.isInteger(value) ? int(value) : { type: 'float', value };
  if (typeof value === 'boolean') return int(value ? 1 : 0);
  return text(value);
}

/** One HTTP round trip to Turso, carrying as many statements as given. */
async function turso(env, statements) {
  const res = await fetch(`${env.TURSO_URL.replace(/^libsql:\/\//, 'https://')}/v2/pipeline`, {
    method: 'POST',
    headers: { authorization: `Bearer ${env.TURSO_TOKEN}`, 'content-type': 'application/json' },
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
  if (cell.type === 'blob') return cell.value;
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

async function currentTime(env) {
  const [result] = await turso(env, [{ sql: "select strftime('%Y-%m-%dT%H:%M:%fZ','now') as now" }]);
  return rowsFrom(result, ['now'])[0]?.now ?? new Date().toISOString();
}

function createStatements() {
  const stmts = [];
  stmts.push({
    sql: `CREATE TABLE IF NOT EXISTS patients (
      id TEXT PRIMARY KEY, name TEXT, phone TEXT, pass_text TEXT, pass_hash TEXT, username TEXT,
      file_no INTEGER, created_at TEXT, updated_at TEXT, deleted INTEGER DEFAULT 0)`,
  });
  stmts.push({
    sql: `CREATE TABLE IF NOT EXISTS bookings (
      id TEXT PRIMARY KEY, ref TEXT, patient_id TEXT, patient_name TEXT, patient_phone TEXT,
      visit_type_id TEXT, visit_type_name TEXT, day TEXT, time TEXT, duration_min INTEGER, price INTEGER,
      status TEXT, note TEXT, doctor_note TEXT, rating INTEGER, proposed_day TEXT, proposed_time TEXT,
      additions INTEGER DEFAULT 0, arrived_at TEXT, visit_note TEXT, queue_pos INTEGER,
      created_at TEXT, updated_at TEXT, deleted INTEGER DEFAULT 0)`,
  });
  stmts.push({
    sql: `CREATE TABLE IF NOT EXISTS visit_types (
      id TEXT PRIMARY KEY, name TEXT, duration_min INTEGER, price INTEGER, sort INTEGER,
      active INTEGER DEFAULT 1, updated_at TEXT, deleted INTEGER DEFAULT 0)`,
  });
  stmts.push({
    sql: `CREATE TABLE IF NOT EXISTS notifications (
      id TEXT PRIMARY KEY, audience TEXT, phone TEXT, booking_id TEXT, kind TEXT, title TEXT, body TEXT,
      show_at TEXT, created_at TEXT, is_read INTEGER DEFAULT 0, updated_at TEXT, deleted INTEGER DEFAULT 0)`,
  });
  stmts.push({
    sql: `CREATE TABLE IF NOT EXISTS booking_log (
      id TEXT PRIMARY KEY, booking_id TEXT, patient_name TEXT, action TEXT, detail TEXT, actor TEXT, at TEXT)`,
  });
  stmts.push({
    sql: `CREATE TABLE IF NOT EXISTS settings (
      key TEXT PRIMARY KEY, value TEXT, updated_at TEXT, deleted INTEGER DEFAULT 0)`,
  });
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
      args: cols.map((c) => argFor(c, row[c])),
    });
  }
  return stmts;
}

function selectStatements(since) {
  const stmts = [];
  for (const [name, t] of Object.entries(TABLES)) {
    const where = since ? `WHERE ${t.version} > ?` : '';
    const args = since ? [argFor(t.version, since)] : [];
    if (name === 'settings') {
      const list = SYNCED_SETTINGS.map(() => '?').join(', ');
      stmts.push({
        sql: `SELECT ${t.cols.join(', ')} FROM settings WHERE key IN (${list}) ${since ? `AND updated_at > ?` : ''}`,
        args: [...SYNCED_SETTINGS.map((k) => argFor('key', k)), ...args],
      });
    } else {
      stmts.push({ sql: `SELECT ${t.cols.join(', ')} FROM ${name} ${where}`, args });
    }
  }
  return stmts;
}

async function handleSync(env, body) {
  const incoming = body?.rows ?? {};
  const pushStmts = [];
  for (const [table, rows] of Object.entries(incoming)) {
    if (!Array.isArray(rows) || rows.length === 0) continue;
    pushStmts.push(...upsertStatements(table, rows));
  }
  const chunks = [];
  for (let i = 0; i < pushStmts.length; i += 100) chunks.push(pushStmts.slice(i, i + 100));
  for (const chunk of chunks) await turso(env, chunk);

  const since = typeof body?.since === 'string' && body.since ? body.since : null;
  const results = await turso(env, selectStatements(since));
  const out = {};
  const names = Object.keys(TABLES);
  names.forEach((name, i) => {
    out[name] = rowsFrom(results[i], TABLES[name].cols);
  });
  return { now: await currentTime(env), rows: out };
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === 'OPTIONS') {
      return new Response(null, { headers: CORS });
    }
    if (url.pathname === '/ping') {
      try {
        const [result] = await turso(env, [{ sql: 'select count(*) as n from sqlite_master where type = ?', args: [text('table')] }]);
        return json({ ok: true, tables: rowsFrom(result, ['n'])[0]?.n ?? 0, now: await currentTime(env) });
      } catch (e) {
        return json({ ok: false, error: String(e.message ?? e) }, 500);
      }
    }

    const key = request.headers.get('x-sync-key') ?? '';
    if (!env.SYNC_KEY || key !== env.SYNC_KEY) return json({ error: 'unauthorized' }, 401);

    try {
      if (url.pathname === '/init') {
        await turso(env, createStatements());
        return json({ ok: true });
      }
      if (url.pathname === '/sync' && request.method === 'POST') {
        const body = await request.json().catch(() => ({}));
        return json(await handleSync(env, body));
      }
      if (url.pathname === '/sql' && request.method === 'POST') {
        const body = await request.json();
        if (!body?.sql || /^\s*(drop|delete\s+from\s+sqlite_master)/i.test(body.sql)) {
          return json({ error: 'statement refused' }, 400);
        }
        const results = await turso(env, [{ sql: body.sql, args: (body.args ?? []).map((v) => argFor('x', v)) }]);
        return json({ rows: rowsFrom(results[0], null) });
      }
      return json({ error: 'not found' }, 404);
    } catch (e) {
      return json({ error: String(e.message ?? e) }, 500);
    }
  },
};
