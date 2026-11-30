import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { EventEmitter } from 'node:events';
import vm from 'node:vm';

// Run the deployed handler sources with fake peers and clocks. These tests
// exercise recovery failures without credentials, cloud calls or real waits.
type AwsOutcome = { status: number; body: string } | { error: string } | { timeout: true }
  | { bodyTimeout: true } | { interrupted: true };
const complete = { status: 200, body: JSON.stringify({ synced: { failed: 0 } }) };
const incomplete = { status: 200, body: JSON.stringify({ synced: { failed: 1 } }) };

function awsRecovery(outcomes: AwsOutcome[]) {
  const terraform = readFileSync(new URL('../../terraform/global/auto-reconcile.tf', import.meta.url), 'utf8');
  const source = terraform.match(/content\s*=\s*<<-JS\n([\s\S]*?)\n\s*JS\n/)?.[1];
  assert.ok(source, 'The recovery Lambda source must be present in Terraform');
  let calls = 0;
  let creatingRequest = false;
  let timerId = 0;
  let timedOutRequests = 0;
  const timers = new Map<number, () => void>();
  const requestDeadlines: number[] = [];
  const exports: { handler?: () => Promise<{ attempts: number; status: number }> } = {};

  const https = {
    request: (_options: unknown, onResponse: (response: EventEmitter & { statusCode: number }) => void) => {
      creatingRequest = true;
      const outcome = outcomes[calls++];
      assert.ok(outcome, 'The handler exceeded its retry budget');
      const request = Object.assign(new EventEmitter(), {
        write: (_body: string) => {},
        destroy: (error: Error) => { timedOutRequests++; request.emit('error', error); },
        end: () => {
          creatingRequest = false;
          queueMicrotask(() => {
            if ('error' in outcome) {
              request.emit('error', new Error(outcome.error));
            } else if ('timeout' in outcome) {
              assert.ok(timers.size > 0, 'A stalled request must have a deadline');
              for (const callback of [...timers.values()]) callback();
            } else if ('bodyTimeout' in outcome || 'interrupted' in outcome) {
              const response = Object.assign(new EventEmitter(), { statusCode: 200 });
              onResponse(response);
              response.emit('data', '{"synced":');
              if ('interrupted' in outcome) {
                response.emit('aborted');
              } else {
                assert.ok(timers.size > 0, 'The deadline must remain active until the body finishes');
                for (const callback of [...timers.values()]) callback();
              }
            } else {
              const response = Object.assign(new EventEmitter(), { statusCode: outcome.status });
              onResponse(response);
              response.emit('data', outcome.body);
              response.emit('end');
            }
          });
        },
      });
      return request;
    },
  };
  vm.runInNewContext(source, {
    exports,
    require: (name: string) => { assert.equal(name, 'https'); return https; },
    process: { env: { RECONCILE_URL: 'https://example.invalid/replicate/reconcile', REPLICATION_SECRET: 'test' } },
    URL,
    Buffer,
    console: { log: () => {}, error: () => {} },
    setTimeout: (callback: () => void, delay: number) => {
      if (!creatingRequest) { queueMicrotask(callback); return 0; }
      requestDeadlines.push(delay);
      timers.set(++timerId, callback);
      return timerId;
    },
    clearTimeout: (id: number) => { timers.delete(id); },
  });
  assert.ok(exports.handler);
  return {
    run: exports.handler,
    calls: () => calls,
    timedOutRequests: () => timedOutRequests,
    remainingTimers: () => timers.size,
    requestDeadlines,
  };
}

test('AWS recovery acknowledges a completed reconciliation and clears its deadline', async () => {
  const recovery = awsRecovery([complete]);
  const result = await recovery.run();
  assert.equal(result.attempts, 1);
  assert.equal(result.status, 200);
  assert.equal(recovery.remainingTimers(), 0);
});

test('AWS recovery throws when rows remain unsynced after all attempts', async () => {
  const recovery = awsRecovery(Array(4).fill(incomplete));
  await assert.rejects(recovery.run(), /Reconcile failed after 4 attempts/);
  assert.equal(recovery.calls(), 4);
  assert.equal(recovery.remainingTimers(), 0);
});

test('AWS recovery retries a network error instead of abandoning the retry loop', async () => {
  const recovery = awsRecovery([{ error: 'ECONNRESET' }, complete]);
  assert.equal((await recovery.run()).attempts, 2);
  assert.equal(recovery.calls(), 2);
  assert.equal(recovery.remainingTimers(), 0);
});

test('AWS recovery destroys a stalled request and retries within a bounded deadline', async () => {
  const recovery = awsRecovery([{ timeout: true }, complete]);
  assert.equal((await recovery.run()).attempts, 2);
  assert.equal(recovery.timedOutRequests(), 1);
  assert.ok(recovery.requestDeadlines.every((ms) => ms > 0 && ms <= 40000));
  assert.equal(recovery.remainingTimers(), 0);
});

test('AWS recovery also times out a response that stalls after its headers arrive', async () => {
  const recovery = awsRecovery([{ bodyTimeout: true }, complete]);
  assert.equal((await recovery.run()).attempts, 2);
  assert.equal(recovery.timedOutRequests(), 1);
  assert.equal(recovery.remainingTimers(), 0);
});

test('AWS recovery retries an interrupted response and clears its deadline', async () => {
  const recovery = awsRecovery([{ interrupted: true }, complete]);
  assert.equal((await recovery.run()).attempts, 2);
  assert.equal(recovery.remainingTimers(), 0);
});

test('AWS recovery rejects HTTP errors even if the body claims no failed rows', async () => {
  const recovery = awsRecovery(Array(4).fill({ ...complete, status: 503 }));
  await assert.rejects(recovery.run(), /HTTP 503/);
});

test('AWS recovery does not acknowledge a malformed success response', async () => {
  const recovery = awsRecovery([{ status: 200, body: 'not-json' }, complete]);
  assert.equal((await recovery.run()).attempts, 2);
});

type AzureOutcome = { failed: number } | Error;
type AzureResponse = { status: number; jsonBody: { status?: string; attempts?: number; error?: string } };

function azureRecovery(outcomes: AzureOutcome[]) {
  let calls = 0;
  let handler: (request: unknown, context: unknown) => Promise<AzureResponse>;
  vm.runInNewContext(readFileSync(new URL('../../azure-functions/src/functions/recoveryReconcile.js', import.meta.url), 'utf8'), {
    require: (name: string) => {
      if (name === '@azure/functions') return { app: { http: (_name: string, config: { handler: typeof handler }) => { handler = config.handler; } } };
      if (name === '../auth') return { secretsMatch: (a: string, b: string) => a === b };
      assert.equal(name, '../db');
      return { reconcileToPeer: async () => {
        const result = outcomes[calls++];
        assert.ok(result, 'The handler exceeded its retry budget');
        if (result instanceof Error) throw result;
        return result;
      } };
    },
    process: { env: { RECOVERY_SECRET: 'test' } },
    setTimeout: (callback: () => void) => { queueMicrotask(callback); return 0; },
  });
  return {
    run: (payload: unknown, key = 'test') => handler({
      query: new Map([['key', key]]),
      json: async () => { if (payload instanceof Error) throw payload; return payload; },
    }, { log: () => {}, error: () => {} }),
    calls: () => calls,
  };
}

const resolved = { schemaId: 'azureMonitorCommonAlertSchema', data: { essentials: { monitorCondition: 'Resolved' } } };

test('Azure recovery returns 503 when all reconciliation attempts are incomplete', async () => {
  const recovery = azureRecovery(Array(4).fill({ failed: 1 }));
  const response = await recovery.run(resolved);
  assert.equal(response.status, 503);
  assert.equal(response.jsonBody.status, 'incomplete');
  assert.equal(recovery.calls(), 4);
});

test('Azure recovery retries transient errors and acknowledges a completed sync', async () => {
  const recovery = azureRecovery([new Error('Peer unavailable'), { failed: 0 }]);
  const response = await recovery.run(resolved);
  assert.equal(response.status, 200);
  assert.equal(response.jsonBody.status, 'reconciled');
  assert.equal(response.jsonBody.attempts, 2);
});

test('Azure recovery returns 503 when the database keeps throwing', async () => {
  const recovery = azureRecovery(Array(4).fill(new Error('Database unavailable')));
  assert.equal((await recovery.run(resolved)).status, 503);
});

test('Azure recovery supports the existing metric alert resolution payload', async () => {
  const recovery = azureRecovery([{ failed: 0 }]);
  const response = await recovery.run({ schemaId: 'AzureMonitorMetricAlert', data: { status: 'Deactivated' } });
  assert.equal(response.status, 200);
  assert.equal(response.jsonBody.status, 'reconciled');
  assert.equal(recovery.calls(), 1);
});

test('Azure recovery ignores firing notifications in both supported alert schemas', async () => {
  const recovery = azureRecovery([]);
  for (const payload of [
    { data: { essentials: { monitorCondition: 'Fired' } } },
    { data: { status: 'Activated' } },
  ]) {
    const response = await recovery.run(payload);
    assert.equal(response.status, 200);
    assert.equal(response.jsonBody.status, 'ignored');
  }
  assert.equal(recovery.calls(), 0);
});

test('Azure recovery rejects missing alert state and malformed JSON without syncing', async () => {
  const recovery = azureRecovery([]);
  assert.equal((await recovery.run({})).status, 400);
  assert.equal((await recovery.run(new Error('Invalid JSON'))).status, 400);
  assert.equal(recovery.calls(), 0);
});

test('Azure recovery authenticates before processing a resolution notification', async () => {
  const recovery = azureRecovery([]);
  assert.equal((await recovery.run(resolved, 'wrong')).status, 401);
  assert.equal(recovery.calls(), 0);
});
