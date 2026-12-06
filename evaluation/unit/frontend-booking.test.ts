import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import ts from 'typescript';

// Render real page callbacks with controlled hooks and HTTP responses.
type View = { type: unknown; props: Record<string, any> };
type Request = { url: string; init?: RequestInit };

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
}

function pageHarness(file: 'home' | 'book' | 'account', respond: (request: Request) => Promise<Response>, initialId = 'event-a') {
  const states: any[] = [];
  const effects: { deps: unknown[]; cleanup?: () => void }[] = [];
  const queuedEffects: (() => void)[] = [];
  const requests: Request[] = [];
  const destinations: string[] = [];
  const alerts: string[] = [];
  let stateIndex = 0;
  let effectIndex = 0;
  let eventId = initialId;
  const user = { id: 'user-a', name: 'Test User', email: 'test@example.test' };
  const react = {
    Suspense: Symbol('Suspense'),
    useMemo(factory: () => unknown) { return factory(); },
    useState(initial: unknown) {
      const index = stateIndex++;
      if (!(index in states)) states[index] = initial;
      return [states[index], (value: any) => {
        states[index] = typeof value === 'function' ? value(states[index]) : value;
      }];
    },
    useEffect(callback: () => void | (() => void), deps: unknown[]) {
      const index = effectIndex++;
      const previous = effects[index];
      if (previous && deps.length === previous.deps.length && deps.every((value, i) => Object.is(value, previous.deps[i]))) return;
      effects[index] = { deps, cleanup: previous?.cleanup };
      queuedEffects.push(() => {
        effects[index].cleanup?.();
        const cleanup = callback();
        effects[index].cleanup = typeof cleanup === 'function' ? cleanup : undefined;
      });
    },
  };
  const jsx = (type: unknown, props: View['props']) => ({ type, props });
  const exports: Record<string, any> = {};
  const path = file === 'home' ? '../../app/page.tsx' : `../../app/${file}/page.tsx`;
  const source = readFileSync(new URL(path, import.meta.url), 'utf8');
  const compiled = ts.transpileModule(source, {
    compilerOptions: { jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
  }).outputText;
  vm.runInNewContext(compiled, {
    exports,
    AbortController,
    console,
    confirm: () => true,
    alert: (message: string) => alerts.push(message),
    fetch: async (url: string, init?: RequestInit) => {
      const request = { url, init };
      requests.push(request);
      return respond(request);
    },
    require(name: string) {
      if (name === 'react') return react;
      if (name === 'react/jsx-runtime') return { jsx, jsxs: jsx };
      if (name === 'next/link') return { default: 'a' };
      if (name === '@/components/EventCard') return { default: 'EventCard' };
      if (name === 'next/navigation') return {
        useRouter: () => ({ push: (destination: string) => destinations.push(destination) }),
        useSearchParams: () => new URLSearchParams(eventId ? { eventId } : {}),
      };
      if (name === '@/lib/auth-context') return {
        API_BASE_URL: 'https://api.example.test',
        useAuth: () => ({ user, token: 'test-token', loading: false, updateUser() {}, logout() {} }),
      };
      if (name === '@/lib/validation') return { validatePasswordClient: () => null, PASSWORD_HINT: '' };
      throw new Error(`Unexpected page import: ${name}`);
    },
  });
  return {
    requests, destinations, alerts,
    setEventId(value: string) { eventId = value; },
    render(): View {
      stateIndex = 0;
      effectIndex = 0;
      const page = exports.default();
      return page.type === react.Suspense ? page.props.children.type() : page;
    },
    runEffects() { while (queuedEffects.length) queuedEffects.shift()!(); },
  };
}

function nodes(view: any): View[] {
  if (Array.isArray(view)) return view.flatMap(nodes);
  if (!view || typeof view !== 'object') return [];
  return [view, ...nodes(view.props?.children)];
}

function text(view: any): string {
  if (Array.isArray(view)) return view.map(text).join(' ');
  if (view === null || view === undefined || typeof view === 'boolean') return '';
  if (typeof view !== 'object') return String(view);
  return text(view.props?.children);
}

function submitButton(view: View) {
  return nodes(view).find((node) => node.type === 'button' && node.props.type === 'submit')!;
}

function submit(view: View) {
  return nodes(view).find((node) => node.type === 'form')!.props.onSubmit({ preventDefault() {} });
}

const settled = () => new Promise<void>((resolve) => setImmediate(resolve));
const availableEvent = { id: 'event-a', title: 'Test event', event_date: '2030-01-01', location: 'Test venue', capacity: 10, price: '12.50', booking_count: '0' };

test('homepage displays returned events and accepts numeric strings from the API', async () => {
  const upcomingEvent = { ...availableEvent, event_date: new Date(Date.now() + 86400000).toISOString() };
  const page = pageHarness('home', async () => json([upcomingEvent]));
  page.render();
  page.runEffects();
  await settled();
  const view = page.render();
  const eventCard = nodes(view).find((node) => node.type === 'EventCard');
  assert.equal(page.requests[0].url, 'https://api.example.test/events');
  assert.equal(eventCard?.props.id, upcomingEvent.id);
  assert.equal(eventCard?.props.title, upcomingEvent.title);
  assert.equal(eventCard?.props.price, 12.5);
  assert.equal(eventCard?.props.bookingCount, 0);
  assert.equal(nodes(view).some((node) => node.props.role === 'alert'), false);
});

test('homepage shows the empty state for a successful empty event list', async () => {
  const page = pageHarness('home', async () => json([]));
  page.render();
  page.runEffects();
  await settled();
  const view = page.render();
  assert.match(text(view), /Nothing.s coming up yet/);
  assert.equal(nodes(view).some((node) => node.props.role === 'alert'), false);
});

test('homepage reports an HTTP error instead of showing an empty event list', async () => {
  const page = pageHarness('home', async () => json([], 503));
  page.render();
  page.runEffects();
  await settled();
  const view = page.render();
  assert.match(text(view), /Could not load events right now/);
  assert.doesNotMatch(text(view), /Nothing.s coming up yet/);
  assert.ok(nodes(view).some((node) => node.props.role === 'alert'));
});

test('homepage rejects malformed event-list responses', async () => {
  for (const response of [json({ error: 'Unavailable' }), json(null), json([null]), json([12]), json([[]]), new Response('not JSON')]) {
    const page = pageHarness('home', async () => response);
    page.render();
    page.runEffects();
    await settled();
    const view = page.render();
    assert.match(text(view), /Could not load events right now/);
    assert.doesNotMatch(text(view), /Nothing.s coming up yet/);
    assert.ok(nodes(view).some((node) => node.props.role === 'alert'));
  }
});

test('homepage reports a network failure instead of showing an empty event list', async () => {
  const page = pageHarness('home', async () => { throw new TypeError('Network unavailable'); });
  page.render();
  page.runEffects();
  await settled();
  const view = page.render();
  assert.match(text(view), /Could not load events right now/);
  assert.doesNotMatch(text(view), /Nothing.s coming up yet/);
  assert.ok(nodes(view).some((node) => node.props.role === 'alert'));
});

test('booking waits for event details and preserves the paid-event checkout path', async () => {
  let finishLoad!: (response: Response) => void;
  const pending = new Promise<Response>((resolve) => { finishLoad = resolve; });
  const page = pageHarness('book', async ({ init }) => init?.method === 'POST' ? json({ id: 'booking-a' }, 201) : pending);
  let view = page.render();
  page.runEffects();
  assert.equal(submitButton(view).props.disabled, true);
  await submit(view);
  assert.equal(page.requests.filter(({ init }) => init?.method === 'POST').length, 0);
  finishLoad(json([availableEvent]));
  await settled();
  view = page.render();
  assert.equal(submitButton(view).props.disabled, false);
  await submit(view);
  assert.deepEqual(page.destinations, ['/payment?bookingId=booking-a&amount=12.5']);
});

test('an event HTTP error, missing event, or invalid price never creates a booking', async () => {
  for (const response of [json([availableEvent], 503), json([]), json([{ ...availableEvent, price: null }])]) {
    const page = pageHarness('book', async () => response);
    page.render();
    page.runEffects();
    await settled();
    const view = page.render();
    assert.equal(submitButton(view).props.disabled, true);
    assert.ok(nodes(view).some((node) => node.props.role === 'alert'));
    await submit(view);
    assert.equal(page.requests.length, 1);
    assert.deepEqual(page.destinations, []);
  }
});

test('missing event selection and full events cannot be submitted', async () => {
  const missing = pageHarness('book', async () => json([]), '');
  missing.render();
  missing.runEffects();
  const missingView = missing.render();
  await submit(missingView);
  assert.equal(submitButton(missingView).props.disabled, true);
  assert.equal(missing.requests.length, 0);

  const full = pageHarness('book', async () => json([{ ...availableEvent, booking_count: 10 }]));
  full.render();
  full.runEffects();
  await settled();
  const fullView = full.render();
  await submit(fullView);
  assert.equal(submitButton(fullView).props.disabled, true);
  assert.equal(full.requests.length, 1);
});

test('a changed event URL cannot use the previous event details before its effect runs', async () => {
  const page = pageHarness('book', async () => json([availableEvent]));
  page.render();
  page.runEffects();
  await settled();
  assert.equal(submitButton(page.render()).props.disabled, false);
  page.setEventId('event-b');
  const changedView = page.render();
  assert.equal(submitButton(changedView).props.disabled, true);
  await submit(changedView);
  assert.equal(page.requests.length, 1);
  assert.deepEqual(page.destinations, []);
});

test('free bookings go to the account, while a failed booking never redirects', async () => {
  for (const succeeds of [true, false]) {
    const page = pageHarness('book', async ({ init }) => init?.method === 'POST'
      ? json(succeeds ? { id: 'booking-free' } : { error: 'Booking rejected' }, succeeds ? 201 : 409)
      : json([{ ...availableEvent, price: 0 }]));
    page.render();
    page.runEffects();
    await settled();
    await submit(page.render());
    assert.deepEqual(page.destinations, succeeds ? ['/account'] : []);
    if (!succeeds) assert.match(text(page.render()), /Booking rejected/);
  }
});

test('account activity sends the bearer token and displays a failed request instead of an empty history', async () => {
  const page = pageHarness('account', async ({ url }) => json([], url.endsWith('/notifications') ? 401 : 200));
  page.render();
  page.runEffects();
  await settled();
  const request = page.requests.find(({ url }) => url.endsWith('/notifications'))!;
  assert.equal(new Headers(request.init?.headers).get('Authorization'), 'Bearer test-token');
  const view = page.render();
  assert.match(text(view), /Could not load your activity/);
  assert.doesNotMatch(text(view), /Nothing here yet/);
});
