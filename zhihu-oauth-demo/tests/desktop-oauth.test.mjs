import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import test from 'node:test';
import { createDesktopOAuth } from '../lib/desktop-oauth.mjs';

const state = '2D842D59-7ADB-40A9-8ED1-B30084598841';
const verifier = 'BBE16F6C-F780-4B6C-8CDD-1021FEB59CE0940D275C-F8E1-4EC2-A341-D64883386D8C';
const challenge = createHash('sha256').update(verifier).digest('base64url');
const origin = 'https://demo.example.test';
const providerIdentity = { accountID: 'provider-subject-123', expiresAt: 2_000_000_600 };

function fixture(identity = providerIdentity) {
  let timestamp = 2_000_000_000_000;
  let callbackCount = 0;
  const desktop = createDesktopOAuth({
    now: () => timestamp,
    startProvider(providerState) {
      return 'https://provider.example.test/authorize?' + new URLSearchParams({ state: providerState });
    },
    async authorizeProvider() {
      callbackCount += 1;
      return identity;
    },
  });
  return {
    desktop,
    advance: (ms) => { timestamp += ms; },
    callbacks: () => callbackCount,
  };
}

function fakeResponse() {
  const headers = new Map();
  return {
    setHeader: (name, value) => headers.set(name.toLowerCase(), value),
    getHeader: (name) => headers.get(name.toLowerCase()),
  };
}

async function start(desktop) {
  const url = new URL('/start', origin);
  url.search = new URLSearchParams({ state, code_challenge: challenge });
  const response = fakeResponse();
  const location = new URL(await desktop.start({ headers: {} }, response, url));
  const [binding] = [response.getHeader('set-cookie')].flat();
  assert.ok(binding);
  assert.match(binding, /HttpOnly/i);
  const cookie = binding.split(';')[0];
  const request = { headers: { cookie } };
  const providerState = location.searchParams.get('state');
  assert.ok(providerState);
  assert.notEqual(providerState, state);

  const callbackURL = new URL('/auth/callback', origin);
  callbackURL.search = new URLSearchParams({ state: providerState, authorization_code: 'single-use-provider-code' });
  return { request, callbackURL };
}

test('desktop bridge exchanges a browser-bound callback once using the Swift verifier contract', async () => {
  const { desktop, callbacks } = fixture();
  const { request, callbackURL } = await start(desktop);
  assert.equal(desktop.isCallback(request, callbackURL), true);
  const handoff = new URL(await desktop.callback(request, fakeResponse(), callbackURL));
  assert.equal(handoff.protocol, 'kanshan-assistant:');
  assert.equal(handoff.host, 'oauth');
  assert.equal(handoff.pathname, '/callback');
  assert.equal(handoff.searchParams.get('state'), state);

  const code = handoff.searchParams.get('code');
  assert.ok(code);
  assert.notEqual(code, 'single-use-provider-code');
  const session = await desktop.exchange({ code, verifier, state });
  assert.equal(session.accountID, providerIdentity.accountID);
  assert.equal(typeof session.sessionToken, 'string');
  assert.ok(session.sessionToken.length > 16);
  assert.ok(session.expiresAt > 2_000_000_000);
  assert.ok(session.expiresAt <= providerIdentity.expiresAt);
  await assert.rejects(async () => desktop.exchange({ code, verifier, state }));
  assert.equal(callbacks(), 1);
});

test('desktop bridge rejects a valid handoff code with the wrong verifier', async () => {
  const { desktop } = fixture();
  const { request, callbackURL } = await start(desktop);
  const handoff = new URL(await desktop.callback(request, fakeResponse(), callbackURL));
  const code = handoff.searchParams.get('code');
  await assert.rejects(async () => desktop.exchange({ code, verifier: verifier.replaceAll('B', 'A'), state }));
});

for (const problem of ['missing state', 'wrong state', 'missing cookie']) {
  test('desktop bridge refuses callback with ' + problem, async () => {
    const { desktop, callbacks } = fixture();
    let { request, callbackURL } = await start(desktop);
    if (problem === 'missing state') callbackURL.searchParams.delete('state');
    if (problem === 'wrong state') callbackURL.searchParams.set('state', 'mismatched-provider-state');
    if (problem === 'missing cookie') request = { headers: {} };
    let location;
    try {
      location = await desktop.callback(request, fakeResponse(), callbackURL);
    } catch {
      // Rejecting the callback before exchange is also valid.
    }
    if (location) assert.equal(new URL(location).searchParams.has('code'), false);
    assert.equal(callbacks(), 0);
  });
}

test('desktop bridge refuses to issue a handoff without an account identity', async () => {
  const { desktop } = fixture({ accountID: '', expiresAt: providerIdentity.expiresAt });
  const { request, callbackURL } = await start(desktop);
  let location;
  try {
    location = await desktop.callback(request, fakeResponse(), callbackURL);
  } catch {
    // Rejecting the callback before exchange is also valid.
  }
  if (location) assert.equal(new URL(location).searchParams.has('code'), false);
});

test('desktop bridge refuses to exchange expired handoffs', async () => {
  const { desktop, advance } = fixture();
  const { request, callbackURL } = await start(desktop);
  const handoff = new URL(await desktop.callback(request, fakeResponse(), callbackURL));
  advance(3_600_000);
  await assert.rejects(async () => desktop.exchange({
    code: handoff.searchParams.get('code'),
    verifier,
    state,
  }));
});

test('desktop bridge never redeems the same handoff for two simultaneous requests', async () => {
  const { desktop } = fixture();
  const { request, callbackURL } = await start(desktop);
  const handoff = new URL(await desktop.callback(request, fakeResponse(), callbackURL));
  const credentials = { code: handoff.searchParams.get('code'), verifier, state };
  const outcomes = await Promise.allSettled([
    Promise.resolve().then(() => desktop.exchange(credentials)),
    Promise.resolve().then(() => desktop.exchange(credentials)),
  ]);
  assert.equal(outcomes.filter(({ status }) => status === 'fulfilled').length, 1);
});

test('desktop bridge does not forward the same provider callback twice', async () => {
  const { desktop, callbacks } = fixture();
  const { request, callbackURL } = await start(desktop);
  await desktop.callback(request, fakeResponse(), callbackURL);
  let location;
  try {
    location = await desktop.callback(request, fakeResponse(), callbackURL);
  } catch {
    // Rejecting the replay before exchange is also valid.
  }
  if (location) assert.equal(new URL(location).searchParams.has('code'), false);
  assert.equal(callbacks(), 1);
});
