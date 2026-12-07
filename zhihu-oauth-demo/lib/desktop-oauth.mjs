import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';

const cookieName = 'zhihu_desktop_oauth';
const browserLifetime = 10 * 60 * 1000;
const ticketLifetime = 60 * 1000;
const maxPending = 1000;
const clientStatePattern = /^[A-Za-z0-9_-]{16,128}$/;
const challengePattern = /^[A-Za-z0-9_-]{43}$/;
const verifierPattern = /^[A-Za-z0-9._~-]{43,128}$/;

function opaqueValue() { return randomBytes(32).toString('base64url'); }
function digest(value) { return createHash('sha256').update(value).digest('base64url'); }
function equal(first, second) {
  if (typeof first !== 'string' || typeof second !== 'string') return false;
  const a = Buffer.from(first);
  const b = Buffer.from(second);
  return a.length === b.length && timingSafeEqual(a, b);
}
function invalid(code, message) { return Object.assign(new Error(message), { code }); }
function one(query, key) {
  const values = query.getAll(key);
  return values.length === 1 ? values[0] : null;
}
function browserCookie(request) {
  const value = (request.headers.cookie || '').split(';')
    .map((item) => item.trim()).find((item) => item.startsWith(`${cookieName}=`));
  return value?.slice(cookieName.length + 1) ?? null;
}
function setBrowserCookie(response, value, maxAge) {
  response.setHeader('Set-Cookie', `${cookieName}=${value}; Path=/auth/callback; HttpOnly; Secure; SameSite=Lax; Max-Age=${maxAge}`);
}

export function createDesktopOAuth({ startProvider, authorizeProvider, now = Date.now }) {
  const pending = new Map();
  const tickets = new Map();

  function prune() {
    const time = now();
    for (const entries of [pending, tickets]) {
      for (const [key, entry] of entries) if (entry.deadline <= time) entries.delete(key);
    }
  }

  async function start(_request, response, url) {
    prune();
    const state = one(url.searchParams, 'state');
    const challenge = one(url.searchParams, 'code_challenge');
    if (!state || !clientStatePattern.test(state) || !challenge || !challengePattern.test(challenge)) {
      throw invalid('INVALID_DESKTOP_REQUEST', '桌面登录请求格式不正确。');
    }
    if (pending.size >= maxPending) throw invalid('DESKTOP_BUSY', '登录请求过多，请稍后重试。');
    const providerState = opaqueValue();
    const browser = opaqueValue();
    const address = await startProvider(providerState);
    if (pending.size >= maxPending) throw invalid('DESKTOP_BUSY', '登录请求过多，请稍后重试。');
    pending.set(providerState, { state, challenge, browser, deadline: now() + browserLifetime });
    setBrowserCookie(response, browser, browserLifetime / 1000);
    return address;
  }

  function isCallback(request, url) {
    return Boolean(browserCookie(request) || pending.has(url.searchParams.get('state')));
  }

  async function callback(request, response, url) {
    prune();
    const providerState = one(url.searchParams, 'state');
    const browser = browserCookie(request);
    const attempt = pending.get(providerState);
    const providerCodes = [...url.searchParams.getAll('authorization_code'), ...url.searchParams.getAll('code')];
    setBrowserCookie(response, '', 0);
    if (!attempt || !equal(browser, attempt.browser) || providerCodes.length !== 1 || !providerCodes[0]) {
      throw invalid('DESKTOP_STATE_REQUIRED', '知乎回调缺少可验证的授权状态，桌面登录无法完成。');
    }
    pending.delete(providerState);
    const identity = await authorizeProvider(url);
    if (!identity || typeof identity.accountID !== 'string' || !identity.accountID.trim() ||
        !Number.isFinite(identity.expiresAt) || identity.expiresAt <= Math.floor(now() / 1000)) {
      throw invalid('DESKTOP_IDENTITY_REQUIRED', '知乎未返回可验证的账号身份。');
    }
    prune();
    if (tickets.size >= maxPending) throw invalid('DESKTOP_BUSY', '登录请求过多，请稍后重试。');
    const code = opaqueValue();
    tickets.set(digest(code), {
      ...identity, state: attempt.state, challenge: attempt.challenge, deadline: now() + ticketLifetime,
    });
    const target = new URL('kanshan-assistant://oauth/callback');
    target.searchParams.set('code', code);
    target.searchParams.set('state', attempt.state);
    return target.toString();
  }

  function exchange(payload) {
    prune();
    const { code, verifier, state } = payload ?? {};
    if (![code, verifier, state].every((value) => typeof value === 'string') ||
        !challengePattern.test(code) || !verifierPattern.test(verifier) || !clientStatePattern.test(state)) {
      throw invalid('INVALID_DESKTOP_REQUEST', '桌面登录码格式不正确。');
    }
    const key = digest(code);
    const ticket = tickets.get(key);
    if (!ticket || ticket.expiresAt <= Math.floor(now() / 1000) ||
        !equal(state, ticket.state) || !equal(digest(verifier), ticket.challenge)) {
      throw invalid('DESKTOP_TICKET_INVALID', '登录码已过期或无法验证，请重新授权。');
    }
    tickets.delete(key);
    return { accountID: ticket.accountID, sessionToken: opaqueValue(), expiresAt: ticket.expiresAt };
  }

  return { start, isCallback, callback, exchange };
}
