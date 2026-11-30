import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { resolve, dirname } from 'node:path';
import { runInNewContext } from 'node:vm';
import * as crypto from 'node:crypto';

// Run the production CommonJS modules with in-memory cloud/SQL adapters.
// No credentials, network requests, or external databases are used.
const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const quietContext = { log() {}, error() {} };
type Cloud = 'aws' | 'azure';

function loadModule(path: string, dependencies: Record<string, any>) {
  const exports = {};
  const context = {
    module: { exports },
    exports,
    require(name: string) {
      if (!(name in dependencies)) throw new Error(`Unexpected dependency: ${name}`);
      return dependencies[name];
    },
    process: { env: {} },
    console: quietContext,
    AbortController,
    setTimeout,
    clearTimeout,
    fetch: async () => { throw new Error('Network requests are forbidden in unit tests'); },
  };
  runInNewContext(readFileSync(resolve(root, path), 'utf8'), context, { filename: path });
  return context.module.exports as any;
}

function notificationHandler(cloud: Cloud, db: Record<string, any>) {
  const auth = {
    verifyToken(header: string | null) {
      return header === 'Bearer valid'
        ? { sub: 'user-a', email: 'untrusted-token-email@test.invalid' }
        : null;
    },
  };
  if (cloud === 'aws') {
    const { handler } = loadModule('lambda/list-notifications/index.js', {
      '/opt/nodejs/db': db,
      '/opt/nodejs/auth': auth,
    });
    return async (authorization?: string) => {
      const response = await handler({
        headers: authorization ? { authorization } : {},
        queryStringParameters: { email: 'other-user@test.invalid' },
      });
      return { status: response.statusCode, body: JSON.parse(response.body) };
    };
  }
  let handler: any;
  loadModule('azure-functions/src/functions/listNotifications.js', {
    '@azure/functions': { app: { http: (_name: string, config: any) => { handler = config.handler; } } },
    '../db': db,
    '../auth': auth,
  });
  return async (authorization?: string) => {
    const response = await handler({
      headers: new Headers(authorization ? { authorization } : {}),
      query: new URLSearchParams({ email: 'other-user@test.invalid' }),
    }, quietContext);
    return { status: response.status, body: response.jsonBody };
  };
}

for (const cloud of ['aws', 'azure'] as const) {
  test(`${cloud}: notifications reject anonymous, invalid, and deleted-user sessions`, async () => {
    let lookups = 0;
    let notificationReads = 0;
    const call = notificationHandler(cloud, {
      findUserById: async () => { lookups++; return null; },
      listNotifications: async () => { notificationReads++; return []; },
    });
    assert.equal((await call()).status, 401);
    assert.equal((await call('Bearer invalid')).status, 401);
    assert.equal(lookups, 0);
    assert.equal((await call('Bearer valid')).status, 404);
    assert.equal(lookups, 1);
    assert.equal(notificationReads, 0);
  });

  test(`${cloud}: notification recipient comes from the stored user, not request or token email`, async () => {
    let requestedRecipient = '';
    const own = [{ id: 'notice-a', recipient_email: 'owner@test.invalid' }];
    const call = notificationHandler(cloud, {
      findUserById: async (id: string) => {
        assert.equal(id, 'user-a');
        return { id, email: 'owner@test.invalid' };
      },
      listNotifications: async (email: string) => { requestedRecipient = email; return own; },
    });
    const response = await call('Bearer valid');
    assert.equal(response.status, 200);
    assert.equal(requestedRecipient, 'owner@test.invalid');
    assert.deepEqual(response.body, own);
  });

  test(`${cloud}: notification query filters by a bound recipient`, async () => {
    const notices = [
      { id: 'notice-a', recipient_email: 'owner@test.invalid' },
      { id: 'notice-b', recipient_email: 'other@test.invalid' },
    ];
    let db: any;
    if (cloud === 'aws') {
      const pool = {
        async query(query: string, values: string[]) {
          assert.match(query, /WHERE\s+recipient_email\s*=\s*\$1/i);
          assert.equal(values[0], 'owner@test.invalid');
          return { rows: notices.filter((row) => row.recipient_email === values[0]) };
        },
      };
      db = loadModule('lambda/layer/nodejs/db.js', {
        pg: { Pool: function () { return pool; } }, crypto,
      });
    } else {
      const pool = {
        request() {
          const inputs: Record<string, any> = {};
          return {
            input(name: string, _type: any, value: any) { inputs[name] = value; return this; },
            async query(query: string) {
              assert.match(query, /WHERE\s+recipient_email\s*=\s*@recipientEmail/i);
              assert.equal(inputs.recipientEmail, 'owner@test.invalid');
              return { recordset: notices.filter((row) => row.recipient_email === inputs.recipientEmail) };
            },
          };
        },
      };
      db = loadModule('azure-functions/src/db.js', {
        mssql: { connect: async () => pool, NVarChar: 'NVarChar' }, crypto,
      });
    }
    assert.deepEqual(await db.listNotifications('owner@test.invalid'), [notices[0]]);
  });
}

test('Azure API reconnects after its initial SQL connection fails', async () => {
  let attempts = 0;
  const pool = { request: () => ({ query: async () => ({ recordset: [] }) }) };
  const db = loadModule('azure-functions/src/db.js', {
    mssql: {
      connect: async () => {
        attempts++;
        if (attempts === 1) throw new Error('Temporary SQL connection failure');
        return pool;
      },
    },
    crypto,
  });
  await assert.rejects(db.listEvents(), /Temporary SQL connection failure/);
  assert.deepEqual(await db.listEvents(), []);
  assert.deepEqual(await db.listEvents(), []);
  assert.equal(attempts, 2, 'successful connections should still be reused');
});

test('Azure health returns to 200 after its initial SQL connection fails', async () => {
  let attempts = 0;
  let handler: any;
  loadModule('azure-functions/src/functions/health.js', {
    '@azure/functions': { app: { http: (_name: string, config: any) => { handler = config.handler; } } },
    mssql: {
      connect: async () => {
        attempts++;
        if (attempts === 1) throw new Error('Temporary SQL connection failure');
        return { request: () => ({ query: async () => ({ recordset: [{ ok: 1 }] }) }) };
      },
    },
  });
  assert.equal((await handler({}, quietContext)).status, 503);
  assert.equal((await handler({}, quietContext)).status, 200);
  assert.equal((await handler({}, quietContext)).status, 200);
  assert.equal(attempts, 2);
});

function bookingDatabase(cloud: Cloud, event: Record<string, any>) {
  const state = { inserted: false, committed: false, rolledBack: false };
  const booking = { id: 'new-booking', event_id: 'event-a' };
  function records(query: string) {
    if (/FROM events/i.test(query)) {
      // Project only the fields the real query requests, so dropping the
      // cancellation/date columns would make the corresponding test fail.
      const selected = query.match(/SELECT (.*?) FROM events/i)?.[1].split(',') || [];
      return [Object.fromEntries(selected.map((field) => [field.trim(), event[field.trim()]]))];
    }
    if (/SELECT COUNT\(\*\)/i.test(query)) return [{ count: 0 }];
    if (/INSERT INTO bookings/i.test(query)) { state.inserted = true; return [booking]; }
    return [];
  }
  let db: any;
  if (cloud === 'aws') {
    const client = {
      async query(query: string) {
        if (query === 'COMMIT') state.committed = true;
        if (query === 'ROLLBACK') state.rolledBack = true;
        return { rows: records(query) };
      },
      release() {},
    };
    const pool = { connect: async () => client, query: async () => ({ rows: [] }) };
    db = loadModule('lambda/layer/nodejs/db.js', {
      pg: { Pool: function () { return pool; } }, crypto,
    });
  } else {
    class Request {
      constructor(_transaction?: any) {}
      input(_name: string, _type: any, _value: any) { return this; }
      async query(query: string) { return { recordset: records(query) }; }
    }
    class Transaction {
      constructor(_pool: any) {}
      async begin() {}
      async commit() { state.committed = true; }
      async rollback() { state.rolledBack = true; }
    }
    db = loadModule('azure-functions/src/db.js', {
      mssql: {
        connect: async () => ({ request: () => new Request() }),
        Request, Transaction, UniqueIdentifier: 'UUID', NVarChar: 'Text',
      },
      crypto,
    });
  }
  const create = () => db.createBooking({
    userId: 'attendee-a', eventId: 'event-a',
    attendeeName: 'Synthetic attendee', attendeeEmail: 'test@test.invalid',
  });
  return { state, create };
}

for (const cloud of ['aws', 'azure'] as const) {
  test(`${cloud}: cancelled events reject bookings and roll back`, async () => {
    const { state, create } = bookingDatabase(cloud, {
      user_id: 'host-a', capacity: 10, cancelled_at: new Date(),
      event_date: new Date(Date.now() + 86400000),
    });
    await assert.rejects(create(), /event has been cancelled/);
    assert.equal(state.inserted, false);
    assert.equal(state.committed, false);
    assert.equal(state.rolledBack, true);
  });

  test(`${cloud}: past events reject bookings and roll back`, async () => {
    const { state, create } = bookingDatabase(cloud, {
      user_id: 'host-a', capacity: 10, cancelled_at: null,
      event_date: new Date(Date.now() - 60000),
    });
    await assert.rejects(create(), /event has already started/);
    assert.equal(state.inserted, false);
    assert.equal(state.committed, false);
    assert.equal(state.rolledBack, true);
  });

  test(`${cloud}: active future events still accept bookings`, async () => {
    const { state, create } = bookingDatabase(cloud, {
      user_id: 'host-a', capacity: 10, cancelled_at: null,
      event_date: new Date(Date.now() + 86400000),
    });
    assert.equal((await create()).id, 'new-booking');
    assert.equal(state.inserted, true);
    assert.equal(state.committed, true);
    assert.equal(state.rolledBack, false);
  });
}
