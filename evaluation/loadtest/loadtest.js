// k6 health and registration load for the API selected by BASE.
// Use a distinct RUN tag for each trial's synthetic users and summary.

import http from 'k6/http';
import { check, sleep } from 'k6';
import { textSummary } from 'https://jslib.k6.io/k6-summary/0.0.1/index.js';

const BASE = __ENV.BASE;
const RUN  = __ENV.RUN || `${Date.now()}`;

export const options = {
  scenarios: {
    reads: {
      executor: 'ramping-vus',
      exec: 'readScenario',
      startVUs: 0,
      stages: [
        { duration: '30s', target: 20 },
        { duration: '1m',  target: 20 },
        { duration: '15s', target: 0 },
      ],
    },
    writes: {
      executor: 'ramping-vus',
      exec: 'writeScenario',
      startVUs: 0,
      stages: [
        { duration: '30s', target: 5 },
        { duration: '1m',  target: 5 },
        { duration: '15s', target: 0 },
      ],
    },
  },
  thresholds: {
    http_req_duration: ['p(95)<2000'],
    http_req_failed:   ['rate<0.05'],
  },
};

export function readScenario() {
  const res = http.get(`${BASE}/health`);
  check(res, { 'health 200': (r) => r.status === 200 });
  sleep(1);
}

export function writeScenario() {
  const id = `${RUN}-${__VU}-${__ITER}`;
  const payload = JSON.stringify({
    name: `Load ${id}`,
    email: `load-${id}@test.local`,
    password: 'TestPass123!',
    securityQuestion: 'load test',
    securityAnswer: 'load test',
  });
  const res = http.post(`${BASE}/users/register`, payload, {
    headers: { 'Content-Type': 'application/json' },
  });
  check(res, { 'register 201': (r) => r.status === 201 });
  sleep(1);
}

export function handleSummary(data) {
  const stamp = RUN;
  const out = {};
  out[`loadtest-summary-${stamp}.json`] = JSON.stringify(data, null, 2);
  out['stdout'] = textSummary(data, { indent: ' ', enableColors: true });
  return out;
}
