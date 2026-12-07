const PROJECT_NAME = 'Kanshan FlowBuddy OAuth';
const APP_ID = '1742';
const DEFAULT_REDIRECT_URI = 'https://kanshan-oauth.szwlai.app/auth/callback';

const SESSION_COOKIE = 'zhihu_hackathon_session';
const DESKTOP_COOKIE = 'zhihu_desktop_oauth';
const BROWSER_LIFETIME_MS = 10 * 60 * 1000;
const TICKET_LIFETIME_MS = 60 * 1000;
const MAX_PENDING = 1000;

const CLIENT_STATE_PATTERN = /^[A-Za-z0-9_-]{16,128}$/;
const CHALLENGE_PATTERN = /^[A-Za-z0-9_-]{43}$/;
const VERIFIER_PATTERN = /^[A-Za-z0-9._~-]{43,128}$/;
const SUBJECT_FIELD_PATTERN = /^[A-Za-z][A-Za-z0-9_]{0,63}(,[A-Za-z][A-Za-z0-9_]{0,63})*$/;

const USER_INTERFACES = [
  ['contents', '我的创作', '/api/v1/user/contents'],
  ['followees', '我的关注', '/api/v1/user/followees'],
  ['favlists', '收藏夹', '/api/v1/user/favlists'],
  ['favlist_contents', '收藏内容', '/api/v1/user/favlist_contents'],
  ['collections', '近期收藏', '/api/v1/user/collections'],
].map(([id, name, endpoint]) => ({ id, name, endpoint }));

const SAFE_DESKTOP_ERRORS = new Set([
  'DEPLOYMENT_REQUIRED',
  'APP_KEY_REQUIRED',
  'DESKTOP_IDENTITY_NOT_CONFIGURED',
  'DESKTOP_IDENTITY_REQUIRED',
  'DESKTOP_STATE_REQUIRED',
  'INVALID_DESKTOP_REQUEST',
  'DESKTOP_TICKET_INVALID',
  'DESKTOP_BUSY',
]);

const INDEX_HTML = "<!doctype html>\n<html lang=\"zh-CN\">\n  <head>\n    <meta charset=\"UTF-8\" />\n    <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\" />\n    <title>Kanshan FlowBuddy OAuth · 知乎 OAuth Hello World</title>\n    <link rel=\"stylesheet\" href=\"/styles.css\" />\n  </head>\n  <body>\n    <main>\n      <header><span>知乎黑客松</span><b id=\"runtime\">正在检查环境</b></header>\n      <section class=\"hero\">\n        <p class=\"eyebrow\">ZHIHU ACCOUNT / OAUTH</p>\n        <h1>知乎 OAuth<br />Hello World</h1>\n        <p>连接你的知乎账号，然后用登录账号各读取一条创作、关注和收藏数据。</p>\n      </section>\n      <section class=\"account\">\n        <div class=\"account-title\"><span>账号授权状态</span><b id=\"status\">检查中</b></div>\n        <div class=\"identity\"><div id=\"avatar-placeholder\">知</div><img id=\"avatar\" alt=\"知乎头像\" hidden /><div><strong id=\"name\">尚未连接知乎账号</strong><p id=\"headline\">完成授权后显示公开账号信息</p></div></div>\n        <div class=\"meta\"><span>App ID：<b id=\"app-id\">-</b></span><span id=\"redirect-uri\">-</span></div>\n        <p class=\"message\" id=\"message\"></p>\n        <div class=\"actions\"><button id=\"login\">授权知乎账号</button><button class=\"secondary\" id=\"refresh\" hidden>重新请求用户数据</button><button class=\"secondary danger\" id=\"logout\" hidden>退出本次授权</button></div>\n      </section>\n      <aside>本地地址只能预览页面，无法完成知乎登录。请先部署到 Cloudflare、Sealos 等平台，再使用公网地址测试。</aside>\n      <section id=\"results\" hidden><div class=\"results-title\"><h2>OAuth 用户接口</h2><span id=\"summary\">等待请求</span></div><div class=\"grid\" id=\"grid\"></div></section>\n    </main>\n    <script type=\"module\" src=\"/app.js\"></script>\n  </body>\n</html>\n";

const STYLES_CSS = ":root {\n  /* ADS: Text/02A 主标题 MapText02A */ --text-primary: #121212;\n  /* ADS: Text/04A 次级文本 MapText04A */ --text-secondary: #646464;\n  /* ADS: Frame/09A 浅色分割线1 MapUIFrame09A */ --line: #ebebeb;\n  /* ADS: Frame/10A 组件常用灰 MapUIFrame10A */ --soft: #f6f6f6;\n  /* ADS: Frame/99A 页面白背景 MapUIFrame99A */ --paper: #ffffff;\n  /* ADS: Blue/品牌蓝 MapBrand */ --blue: #1772f6;\n  /* ADS: Green/通过绿 MapPass */ --green: #00a854;\n  /* ADS: Red/提示红 MapCriticalTip */ --red: #f1403c;\n  /* ADS: Orange/高亮橘 MapHighlight */ --orange: #ff9607;\n}\n* { box-sizing: border-box; }\n[hidden] { display: none !important; }\nbody { margin: 0; color: var(--text-primary); background: var(--soft); font-family: \"Noto Sans SC\"; }\nmain { margin: 0 auto; max-width: 1040px; padding: 32px 24px 72px; }\nheader { align-items: center; display: flex; justify-content: space-between; } header span { color: var(--blue); font-weight: 700; } header b { color: var(--text-secondary); font-size: 12px; }\n.hero { padding: 92px 0 48px; } .eyebrow { color: var(--blue); font-size: 12px; font-weight: 700; letter-spacing: .14em; } h1 { font-size: clamp(52px, 8vw, 84px); letter-spacing: -.065em; line-height: 1; margin: 18px 0; } .hero > p:last-child { color: var(--text-secondary); font-size: 17px; }\n.account { background: var(--paper); border: 1px solid var(--line); border-radius: 22px; padding: 24px; } .account-title,.results-title,.account-title+div,article>div { align-items: center; display: flex; justify-content: space-between; } .account-title { color: var(--text-secondary); font-size: 12px; }\n.identity { justify-content: flex-start !important; gap: 14px; margin-top: 24px; } #avatar,#avatar-placeholder { border-radius: 14px; height: 52px; width: 52px; } #avatar { object-fit: cover; } #avatar-placeholder { align-items: center; background: var(--blue); color: var(--paper); display: flex; font-size: 20px; font-weight: 700; justify-content: center; } .identity p,.message { color: var(--text-secondary); font-size: 12px; margin: 5px 0 0; }\n.meta { display: flex; flex-wrap: wrap; gap: 8px; margin-top: 20px; }.meta span { background: var(--soft); border-radius: 999px; color: var(--text-secondary); font-size: 10px; padding: 6px 9px; }.message { margin: 18px 0; }\n.actions { display: flex; gap: 9px; } button { background: var(--blue); border: 0; border-radius: 10px; color: var(--paper); cursor: pointer; font: inherit; font-weight: 700; padding: 12px 16px; } button.secondary { background: var(--soft); color: var(--text-primary); } button.danger { color: var(--red); }\naside { background: #fff4e5; border-radius: 12px; color: #8a5300; font-size: 12px; line-height: 1.6; margin: 16px 0 56px; padding: 12px 14px; }\n.results-title { border-bottom: 1px solid var(--line); padding-bottom: 18px; }.results-title h2 { margin: 0; }.results-title span { color: var(--text-secondary); font-size: 12px; }.grid { display: grid; gap: 14px; grid-template-columns: repeat(2,minmax(0,1fr)); margin-top: 20px; } article { background: var(--paper); border: 1px solid var(--line); border-radius: 16px; padding: 18px; } article>div>span,code { color: var(--blue); font-size: 11px; } article h3 { margin: 10px 0; }.state { background: var(--soft); border-radius: 999px; font-size: 10px; padding: 5px 8px; }.state.success { color: var(--green); }.state.empty { color: var(--orange); }.state.error { color: var(--red); }.preview { background: var(--soft); border-radius: 10px; color: var(--text-secondary); font-size: 12px; margin-top: 16px; min-height: 110px; padding: 14px; }.preview strong { color: var(--text-primary); } details { margin-top: 12px; } pre { max-height: 200px; overflow: auto; white-space: pre-wrap; }\n@media(max-width:640px){.hero{padding-top:64px}.grid{grid-template-columns:1fr}.actions{align-items:stretch;flex-direction:column}}\n";

const APP_JS = "const $ = (selector) => document.querySelector(selector);\nconst elements = {\n  runtime: $('#runtime'), status: $('#status'), name: $('#name'), headline: $('#headline'), avatar: $('#avatar'),\n  avatarPlaceholder: $('#avatar-placeholder'), appId: $('#app-id'), redirectUri: $('#redirect-uri'), message: $('#message'),\n  login: $('#login'), refresh: $('#refresh'), logout: $('#logout'), results: $('#results'), summary: $('#summary'), grid: $('#grid'),\n};\n\nasync function api(url, options = {}) {\n  const response = await fetch(url, { ...options, headers: { 'Content-Type': 'application/json' } });\n  const payload = await response.json();\n  if (!response.ok || payload.ok === false) throw new Error(payload.error?.message || '请求失败');\n  return payload;\n}\n\nfunction card(definition) {\n  let node = document.querySelector(`[data-id=\"${definition.id}\"]`);\n  if (node) return node;\n  node = document.createElement('article');\n  node.dataset.id = definition.id;\n  node.innerHTML = `<div><span>OAuth 用户数据</span><b class=\"state\">未运行</b></div><h3></h3><code></code><div class=\"preview\">授权后自动请求一条数据</div>`;\n  node.querySelector('h3').textContent = definition.name;\n  node.querySelector('code').textContent = definition.endpoint;\n  elements.grid.append(node);\n  return node;\n}\n\nfunction renderResult(result) {\n  const node = card(result);\n  const state = node.querySelector('.state');\n  const preview = node.querySelector('.preview');\n  state.textContent = result.status === 'success' ? '成功' : result.status === 'empty' ? '空数据' : '失败';\n  state.className = `state ${result.status}`;\n  preview.replaceChildren();\n  if (result.status === 'success') {\n    const strong = document.createElement('strong');\n    strong.textContent = result.item?.Title || result.item?.Fullname || result.item?.Description || '已返回结构化数据';\n    const details = document.createElement('details');\n    const summary = document.createElement('summary'); summary.textContent = '查看第一条 JSON';\n    const pre = document.createElement('pre'); pre.textContent = JSON.stringify(result.item, null, 2);\n    details.append(summary, pre); preview.append(strong, details);\n  } else preview.textContent = result.message || '没有可展示的数据';\n}\n\nasync function runAll() {\n  elements.summary.textContent = '正在请求';\n  try {\n    const payload = await api('/api/oauth/run-all', { method: 'POST', body: '{}' });\n    payload.results.forEach(renderResult);\n    const count = (status) => payload.results.filter((result) => result.status === status).length;\n    elements.summary.textContent = `${count('success')} 成功 · ${count('empty')} 空数据 · ${count('error')} 失败`;\n  } catch (error) { elements.summary.textContent = error.message; }\n}\n\nasync function load() {\n  try {\n    const data = await api('/api/oauth/status');\n    elements.runtime.textContent = !data.callbackConfigured\n      ? '等待部署配置'\n      : data.configured ? '登录环境已就绪' : '需要配置平台密钥';\n    elements.appId.textContent = data.appId;\n    elements.redirectUri.textContent = data.redirectUri || '部署后配置';\n    data.interfaces.forEach(card);\n    if (!data.authorized) {\n      elements.status.textContent = data.error ? '授权失败' : '未授权';\n      elements.message.textContent = data.error?.message || (data.callbackConfigured\n        ? '点击按钮后前往知乎完成授权。'\n        : '本地只能预览页面。请先部署到 Cloudflare、Sealos 等平台，再配置公网回调地址。');\n      elements.login.disabled = !data.callbackConfigured;\n      elements.login.hidden = false; elements.refresh.hidden = true; elements.logout.hidden = true; elements.results.hidden = true;\n      return;\n    }\n    elements.status.textContent = '已授权';\n    elements.name.textContent = data.profile?.name || '已授权知乎账号';\n    elements.headline.textContent = data.profile?.headline || 'OAuth Token 已安全保存在本地后端';\n    if (data.profile?.avatarUrl) { elements.avatar.src = data.profile.avatarUrl; elements.avatar.hidden = false; elements.avatarPlaceholder.hidden = true; }\n    elements.message.textContent = data.stateVerified ? 'state 已校验。' : '平台未返回 state，本次仅适合临时联调。';\n    elements.login.hidden = true; elements.refresh.hidden = false; elements.logout.hidden = false; elements.results.hidden = false;\n    await runAll();\n  } catch (error) { elements.runtime.textContent = '环境检查失败'; elements.message.textContent = error.message; }\n}\n\nelements.login.addEventListener('click', () => window.location.assign('/api/oauth/start'));\nelements.refresh.addEventListener('click', runAll);\nelements.logout.addEventListener('click', async () => { await api('/api/oauth/logout', { method: 'POST', body: '{}' }); window.location.assign('/'); });\nload();\n";

function baseHeaders(contentType = 'application/json; charset=utf-8') {
  return new Headers({
    'Content-Type': contentType,
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'no-referrer',
    'Content-Security-Policy': "default-src 'self'; img-src 'self' https: data:; style-src 'self'; script-src 'self'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'",
  });
}

function applySetCookies(headers, setCookies) {
  for (const cookie of setCookies) headers.append('Set-Cookie', cookie);
}

function jsonResponse(status, payload, setCookies = []) {
  const headers = baseHeaders('application/json; charset=utf-8');
  applySetCookies(headers, setCookies);
  return new Response(JSON.stringify(payload), { status, headers });
}

function redirectResponse(location, setCookies = []) {
  const headers = new Headers({
    Location: location,
    'Cache-Control': 'no-store',
    'Referrer-Policy': 'no-referrer',
  });
  applySetCookies(headers, setCookies);
  return new Response(null, { status: 302, headers });
}

function textResponse(body, contentType, setCookies = []) {
  const headers = baseHeaders(contentType);
  applySetCookies(headers, setCookies);
  return new Response(body, { status: 200, headers });
}

function toBase64Url(bytes) {
  let binary = '';
  for (let i = 0; i < bytes.length; i += 1) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function randomBase64Url(byteLength) {
  const bytes = new Uint8Array(byteLength);
  crypto.getRandomValues(bytes);
  return toBase64Url(bytes);
}

async function sha256Base64Url(value) {
  const encoded = new TextEncoder().encode(value);
  const digest = await crypto.subtle.digest('SHA-256', encoded);
  return toBase64Url(new Uint8Array(digest));
}

function constantTimeEqual(left, right) {
  if (typeof left !== 'string' || typeof right !== 'string') return false;
  const encoder = new TextEncoder();
  const a = encoder.encode(left);
  const b = encoder.encode(right);
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i += 1) {
    diff |= a[i] ^ b[i];
  }
  return diff === 0;
}

function readCookie(request, name) {
  const raw = request.headers.get('cookie') || '';
  const prefix = `${name}=`;
  const entry = raw.split(';').map((item) => item.trim()).find((item) => item.startsWith(prefix));
  if (!entry) return null;
  const value = entry.slice(prefix.length);
  if (name === SESSION_COOKIE) {
    try { return decodeURIComponent(value); }
    catch { return value; }
  }
  return value;
}

function safeCredential(value) {
  if (!value || /[\r\n"\\]/.test(value)) throw new Error('凭证格式无效');
  return value;
}

function payloadError(payload, fallback) {
  const data = payload?.data ?? payload?.Data;
  const message = typeof data === 'string' ? data : data?.message || payload?.message || payload?.Message || fallback;
  const error = new Error(String(message).slice(0, 200));
  error.code = payload?.code ?? payload?.Code ?? 'OAUTH_FAILED';
  return error;
}

function firstItem(payload) {
  return Array.isArray(payload?.Data?.Items) ? payload.Data.Items[0] || null : null;
}

function invalid(code, message) {
  return Object.assign(new Error(message), { code });
}

function one(query, key) {
  const values = query.getAll(key);
  return values.length === 1 ? values[0] : null;
}

function delay(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function isRateLimitError(error) {
  if (error?.status === 429) return true;
  const message = String(error?.message || '').toLowerCase();
  return message.includes('second limit exceeded') || message.includes('429');
}

async function fetchJson(url, options = {}, { timeoutMs = 20000, failOnHttp = false } = {}) {
  let response;
  try {
    response = await fetch(url, { ...options, signal: AbortSignal.timeout(timeoutMs) });
  } catch (error) {
    throw new Error(error?.message || '网络请求失败');
  }
  const text = await response.text();
  if (response.status === 429) {
    let message = 'second limit exceeded (HTTP 429)';
    try {
      const payload = JSON.parse(text);
      const err = payloadError(payload, message);
      err.status = 429;
      throw err;
    } catch (parseError) {
      if (parseError?.status === 429) throw parseError;
      throw Object.assign(new Error(message), { status: 429, code: 'RATE_LIMITED' });
    }
  }
  if (failOnHttp && !response.ok) {
    throw new Error(`知乎开放平台请求失败 (${response.status})`);
  }
  try {
    return JSON.parse(text);
  } catch {
    throw new Error('知乎开放平台返回了无法解析的响应');
  }
}

async function exchangeBody(request) {
  const contentType = request.headers.get('content-type')?.split(';')[0].trim();
  if (contentType !== 'application/json') {
    throw invalid('INVALID_DESKTOP_REQUEST', '登录码请求需要 JSON。');
  }
  const buffer = await request.arrayBuffer();
  if (buffer.byteLength > 4096) {
    throw invalid('INVALID_DESKTOP_REQUEST', '登录码请求超出大小限制。');
  }
  try {
    return JSON.parse(new TextDecoder().decode(buffer));
  } catch {
    throw invalid('INVALID_DESKTOP_REQUEST', '登录码请求格式不正确。');
  }
}

function desktopError(error, setCookies = []) {
  const publicError = SAFE_DESKTOP_ERRORS.has(error.code)
    ? { code: error.code, message: error.message }
    : { code: 'DESKTOP_LOGIN_FAILED', message: '知乎登录暂时无法完成。' };
  const status = publicError.code === 'INVALID_DESKTOP_REQUEST' ? 400
    : publicError.code === 'DESKTOP_TICKET_INVALID' || publicError.code === 'DESKTOP_STATE_REQUIRED' ? 401
      : 503;
  return jsonResponse(status, { ok: false, error: publicError }, setCookies);
}

export class KanshanOAuthDO {
  constructor(state, env) {
    this.state = state;
    this.env = env;
    this.sessions = new Map();
    this.pending = new Map();
    this.tickets = new Map();
    this.desktopSessions = new Map();
    this.desktopRateLimits = new Map();
  }

  getRedirectUri() {
    return this.env.ZHIHU_REDIRECT_URI || DEFAULT_REDIRECT_URI;
  }

  getCredentials() {
    return {
      appKey: this.env.ZHIHU_OAUTH_APP_KEY || null,
      accessSecret: this.env.ZHIHU_ACCESS_SECRET || null,
    };
  }

  getOrCreateSession(request, setCookies) {
    let id = readCookie(request, SESSION_COOKIE);
    let current = id ? this.sessions.get(id) : null;
    if (!current) {
      id = randomBase64Url(24);
      current = { id, state: null, token: null, expiresAt: null, profile: null, stateVerified: null, error: null };
      this.sessions.set(id, current);
      setCookies.push(`${SESSION_COOKIE}=${id}; HttpOnly; SameSite=Lax; Path=/; Max-Age=28800`);
    }
    return current;
  }

  authorizationURL(state) {
    const url = new URL('https://openapi.zhihu.com/authorize');
    url.searchParams.set('redirect_uri', this.getRedirectUri());
    url.searchParams.set('app_id', APP_ID);
    url.searchParams.set('response_type', 'code');
    url.searchParams.set('state', state);
    return url.toString();
  }

  requireDeployment() {
    const redirectUri = this.getRedirectUri();
    if (!redirectUri) {
      throw invalid('DEPLOYMENT_REQUIRED', '本地地址无法完成知乎登录。请先部署应用并配置公网回调地址。');
    }
    const { appKey } = this.getCredentials();
    if (!appKey) {
      throw invalid('APP_KEY_REQUIRED', 'OAuth app_key 尚未配置');
    }
  }

  desktopSubjectField() {
    const field = this.env.ZHIHU_OAUTH_SUBJECT_FIELD;
    if (!field || !SUBJECT_FIELD_PATTERN.test(field)) {
      throw invalid('DESKTOP_IDENTITY_NOT_CONFIGURED', '尚未配置由知乎确认的稳定账号标识字段。');
    }
    return field;
  }

  userHeaders(accessSecret, oauthToken) {
    return {
      Authorization: `Bearer ${safeCredential(accessSecret)}`,
      'X-OAuth-Token': safeCredential(oauthToken),
      'X-Request-Timestamp': String(Math.floor(Date.now() / 1000)),
      'Content-Type': 'application/json',
    };
  }

  async providerToken(code) {
    const { appKey, accessSecret } = this.getCredentials();
    if (!appKey || !accessSecret) throw new Error('后端凭证配置不完整');
    const body = new URLSearchParams({
      app_id: APP_ID,
      app_key: safeCredential(appKey),
      grant_type: 'authorization_code',
      redirect_uri: this.getRedirectUri(),
      code: safeCredential(code),
    }).toString();

    const payload = await fetchJson('https://openapi.zhihu.com/access_token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body,
    }, { timeoutMs: 20000 });

    const token = payload?.access_token || payload?.data?.access_token || payload?.Data?.access_token;
    if (!token) throw payloadError(payload, '未获得 OAuth access token');
    const expiresIn = Number(payload?.expires_in ?? payload?.data?.expires_in ?? payload?.Data?.expires_in);
    const tokenKeys = payload && typeof payload === 'object' ? Object.keys(payload).join(',') : typeof payload;
    return { token, accessSecret, expiresAt: Number.isFinite(expiresIn) ? Date.now() + expiresIn * 1000 : null, tokenKeys };
  }

  status(request, setCookies) {
    const current = this.getOrCreateSession(request, setCookies);
    const creds = this.getCredentials();
    const redirectUri = this.getRedirectUri();
    if (current.expiresAt && current.expiresAt <= Date.now()) {
      current.token = null;
      current.profile = null;
      current.error = { code: 'TOKEN_EXPIRED', message: '授权已过期，请重新连接。' };
    }
    return {
      configured: Boolean(creds.appKey && creds.accessSecret && redirectUri),
      callbackConfigured: Boolean(redirectUri),
      authorized: Boolean(current.token),
      appId: APP_ID,
      redirectUri,
      profile: current.profile,
      stateVerified: current.stateVerified,
      expiresAt: current.expiresAt ? new Date(current.expiresAt).toISOString() : null,
      error: current.error,
      interfaces: USER_INTERFACES,
    };
  }

  startWeb(request, setCookies) {
    const current = this.getOrCreateSession(request, setCookies);
    this.requireDeployment();
    current.state = randomBase64Url(24);
    current.error = null;
    return this.authorizationURL(current.state);
  }

  async callbackWeb(request, url, setCookies) {
    const current = this.getOrCreateSession(request, setCookies);
    const code = url.searchParams.get('authorization_code') || url.searchParams.get('code');
    const returnedState = url.searchParams.get('state');
    if (!code) throw invalid('CODE_MISSING', '回调缺少 authorization_code');
    if (returnedState && !constantTimeEqual(returnedState, current.state || '')) {
      throw invalid('STATE_MISMATCH', 'state 校验失败');
    }
    const { token, accessSecret, expiresAt } = await this.providerToken(code);
    current.token = token;
    current.expiresAt = expiresAt;
    current.stateVerified = Boolean(returnedState);
    current.state = null;
    current.error = null;

    try {
      const profilePayload = await fetchJson('https://openapi.zhihu.com/user', {
        method: 'GET',
        headers: this.userHeaders(accessSecret, token),
      }, { timeoutMs: 30000 });
      const source = profilePayload?.data || profilePayload?.Data || profilePayload?.user || null;
      if (source && typeof source === 'object') {
        current.profile = {
          name: source.name || source.Fullname || source.fullname || null,
          avatarUrl: source.avatar_url || source.AvatarUrl || null,
          headline: source.headline || source.Headline || null,
          url: source.url || source.Url || null,
        };
      }
    } catch {
      current.profile = null;
    }
  }

  async runAll(request, setCookies) {
    const current = this.getOrCreateSession(request, setCookies);
    if (!current.token) throw invalid('LOGIN_REQUIRED', '请先完成知乎账号授权');
    const { accessSecret } = this.getCredentials();
    if (!accessSecret) throw new Error('开放平台 Access Secret 未配置');
    const context = {};
    const results = [];
    let requestCount = 0;
    for (const definition of USER_INTERFACES) {
      let query = { Limit: '1' };
      if (definition.id === 'contents') query = { ...query, ContentType: 'all', Offset: '0', SortField: 'ts', SortOrder: 'desc' };
      if (definition.id === 'followees') query.Offset = '0';
      if (definition.id === 'favlist_contents') {
        if (!context.favlistToken) {
          results.push({ ...definition, status: 'empty', item: null, message: '账号没有可用于测试的收藏夹。' });
          continue;
        }
        query = { ...query, FavlistUrlToken: String(context.favlistToken), Offset: '0' };
      }
      if (requestCount > 0) await delay(1100);
      requestCount += 1;
      const endpointUrl = `https://developer.zhihu.com${definition.endpoint}?${new URLSearchParams(query)}`;
      const fetchInterface = async () => {
        const payload = await fetchJson(
          endpointUrl,
          { method: 'GET', headers: this.userHeaders(accessSecret, current.token) },
          { timeoutMs: 30000 },
        );
        if (payload?.Code !== 0) throw payloadError(payload, '用户数据接口失败');
        return payload;
      };
      try {
        let payload;
        try {
          payload = await fetchInterface();
        } catch (error) {
          if (!isRateLimitError(error)) throw error;
          await delay(1200);
          payload = await fetchInterface();
        }
        const item = firstItem(payload);
        if (definition.id === 'favlists' && item?.UrlToken) context.favlistToken = item.UrlToken;
        results.push({ ...definition, status: item ? 'success' : 'empty', item, message: item ? null : '接口成功但没有数据。' });
      } catch (error) {
        results.push({ ...definition, status: 'error', item: null, message: error.message });
      }
    }
    return results;
  }

  logout(request, setCookies) {
    const current = this.getOrCreateSession(request, setCookies);
    current.token = null;
    current.expiresAt = null;
    current.profile = null;
    current.state = null;
    current.stateVerified = null;
    current.error = null;
  }

  recordError(request, setCookies, error) {
    this.getOrCreateSession(request, setCookies).error = {
      code: String(error.code || 'OAUTH_FAILED'),
      message: String(error.message).slice(0, 200),
    };
  }

  pruneDesktop() {
    const time = Date.now();
    for (const entries of [this.pending, this.tickets]) {
      for (const [key, entry] of entries) {
        if (entry.deadline <= time) entries.delete(key);
      }
    }
  }

  startDesktop(url, setCookies) {
    this.pruneDesktop();
    const state = one(url.searchParams, 'state');
    const challenge = one(url.searchParams, 'code_challenge');
    if (!state || !CLIENT_STATE_PATTERN.test(state) || !challenge || !CHALLENGE_PATTERN.test(challenge)) {
      throw invalid('INVALID_DESKTOP_REQUEST', '桌面登录请求格式不正确。');
    }
    if (this.pending.size >= MAX_PENDING) throw invalid('DESKTOP_BUSY', '登录请求过多，请稍后重试。');
    const providerState = randomBase64Url(32);
    const browser = randomBase64Url(32);
    this.requireDeployment();
    this.desktopSubjectField();
    const address = this.authorizationURL(providerState);
    if (this.pending.size >= MAX_PENDING) throw invalid('DESKTOP_BUSY', '登录请求过多，请稍后重试。');
    this.pending.set(providerState, { state, challenge, browser, deadline: Date.now() + BROWSER_LIFETIME_MS });
    setCookies.push(`${DESKTOP_COOKIE}=${browser}; Path=/auth/callback; HttpOnly; Secure; SameSite=Lax; Max-Age=${BROWSER_LIFETIME_MS / 1000}`);
    return address;
  }

  isDesktopCallback(request, url) {
    return Boolean(readCookie(request, DESKTOP_COOKIE) || this.pending.has(url.searchParams.get('state')));
  }

  async callbackDesktop(request, url, setCookies) {
    this.pruneDesktop();
    const providerState = one(url.searchParams, 'state');
    const browser = readCookie(request, DESKTOP_COOKIE);
    const attempt = this.pending.get(providerState);
    const providerCodes = [...url.searchParams.getAll('authorization_code'), ...url.searchParams.getAll('code')];
    setCookies.push(`${DESKTOP_COOKIE}=; Path=/auth/callback; HttpOnly; Secure; SameSite=Lax; Max-Age=0`);
    if (!attempt || !constantTimeEqual(browser, attempt.browser) || providerCodes.length !== 1 || !providerCodes[0]) {
      throw invalid('DESKTOP_STATE_REQUIRED', '知乎回调缺少可验证的授权状态，桌面登录无法完成。');
    }
    this.pending.delete(providerState);

    const fields = this.desktopSubjectField().split(',');
    const codeParam = url.searchParams.get('authorization_code') || url.searchParams.get('code');
    const { token, accessSecret, expiresAt, tokenKeys } = await this.providerToken(codeParam);
    const userResp = await fetch('https://openapi.zhihu.com/user', {
      method: 'GET',
      headers: {
        Authorization: `Bearer ${safeCredential(token)}`,
        'Content-Type': 'application/json',
      },
      signal: AbortSignal.timeout(30000),
    });
    const userText = await userResp.text();
    let payload = null;
    try { payload = JSON.parse(userText); } catch { payload = null; }
    const isObj = (v) => v && typeof v === 'object' && !Array.isArray(v);
    const profile = isObj(payload?.data) ? payload.data : isObj(payload?.Data) ? payload.Data : isObj(payload?.user) ? payload.user : isObj(payload) ? payload : null;
    let subject = null;
    for (const field of fields) {
      if (profile && Object.hasOwn(profile, field) && profile[field] != null && String(profile[field]).trim() !== '') {
        subject = profile[field];
        break;
      }
    }
    const accountID = typeof subject === 'string' ? subject
      : Number.isSafeInteger(subject) && subject > 0 ? String(subject) : null;
    if (!accountID || !accountID.trim() || accountID.length > 250 || /[\x00-\x1f]/.test(accountID) || !expiresAt) {
      const keys = profile ? Object.keys(profile).slice(0, 12).join(',') : 'none';
      throw invalid('DESKTOP_IDENTITY_REQUIRED', `无账号标识(s:${userResp.status},k:${keys},b:${userText.slice(0, 90)})`);
    }
    const expiresAtSec = Math.floor(expiresAt / 1000);
    if (!Number.isFinite(expiresAtSec) || expiresAtSec <= Math.floor(Date.now() / 1000)) {
      throw invalid('DESKTOP_IDENTITY_REQUIRED', '知乎未返回可验证的账号身份。');
    }

    this.pruneDesktop();
    if (this.tickets.size >= MAX_PENDING) throw invalid('DESKTOP_BUSY', '登录请求过多，请稍后重试。');
    const handoffCode = randomBase64Url(32);
    this.tickets.set(await sha256Base64Url(handoffCode), {
      accountID,
      token,
      accessSecret,
      expiresAt: expiresAtSec,
      state: attempt.state,
      challenge: attempt.challenge,
      deadline: Date.now() + TICKET_LIFETIME_MS,
    });
    const target = new URL('kanshan-assistant://oauth/callback');
    target.searchParams.set('code', handoffCode);
    target.searchParams.set('state', attempt.state);
    return target.toString();
  }

  async exchangeDesktop(payload) {
    this.pruneDesktop();
    const { code, verifier, state } = payload ?? {};
    if (![code, verifier, state].every((value) => typeof value === 'string') ||
      !CHALLENGE_PATTERN.test(code) || !VERIFIER_PATTERN.test(verifier) || !CLIENT_STATE_PATTERN.test(state)) {
      throw invalid('INVALID_DESKTOP_REQUEST', '桌面登录码格式不正确。');
    }
    const key = await sha256Base64Url(code);
    const ticket = this.tickets.get(key);
    const verifierChallenge = await sha256Base64Url(verifier);
    if (!ticket || ticket.expiresAt <= Math.floor(Date.now() / 1000) ||
      !constantTimeEqual(state, ticket.state) || !constantTimeEqual(verifierChallenge, ticket.challenge)) {
      throw invalid('DESKTOP_TICKET_INVALID', '登录码已过期或无法验证，请重新授权。');
    }
    this.tickets.delete(key);
    const sessionToken = randomBase64Url(32);
    const sessionKey = await sha256Base64Url(sessionToken);
    if (this.desktopSessions.size >= MAX_PENDING) {
      const oldestKey = this.desktopSessions.keys().next().value;
      if (oldestKey) this.desktopSessions.delete(oldestKey);
    }
    this.desktopSessions.set(sessionKey, {
      accountID: ticket.accountID,
      token: ticket.token,
      accessSecret: ticket.accessSecret,
      expiresAt: ticket.expiresAt,
    });
    return { accountID: ticket.accountID, sessionToken, expiresAt: ticket.expiresAt };
  }

  async requireDesktopSession(request) {
    const auth = request.headers.get('authorization') || '';
    const match = auth.match(/^Bearer\s+([A-Za-z0-9._~-]{16,128})$/);
    if (!match) throw invalid('DESKTOP_TICKET_INVALID', '缺少有效的桌面登录会话。');
    const sessionKey = await sha256Base64Url(match[1]);
    const session = this.desktopSessions.get(sessionKey);
    const nowSec = Math.floor(Date.now() / 1000);
    if (!session || session.expiresAt <= nowSec) {
      this.desktopSessions.delete(sessionKey);
      throw invalid('DESKTOP_TICKET_INVALID', '桌面登录会话已过期，请重新用知乎登录。');
    }
    return session;
  }

  enforceDesktopRateLimit(accountID, limitPerMinute = 25) {
    const now = Date.now();
    const windowMs = 60 * 1000;
    const prev = this.desktopRateLimits.get(accountID) || [];
    const recent = prev.filter((ts) => now - ts < windowMs);
    if (recent.length >= limitPerMinute) {
      throw invalid('DESKTOP_BUSY', '请求过于频繁，请稍候片刻再试。');
    }
    recent.push(now);
    this.desktopRateLimits.set(accountID, recent);
  }

  async desktopContext(request) {
    const session = await this.requireDesktopSession(request);

    const extractItems = (payload) => {
      const list = Array.isArray(payload?.Data?.Items) ? payload.Data.Items : [];
      return list.slice(0, 5).map((item) => ({
        title: String(item?.Title || item?.Fullname || item?.Name || '').trim(),
        summary: String(item?.Excerpt || item?.Description || item?.Content || '').trim().slice(0, 140),
        url: String(item?.Url || item?.Link || '').trim(),
      })).filter((entry) => entry.title || entry.summary);
    };

    const fetchBucket = async (endpoint) => {
      try {
        const payload = await fetchJson(`https://developer.zhihu.com${endpoint}?Page=1&PageSize=5`, {
          method: 'GET',
          headers: this.userHeaders(session.accessSecret, session.token),
        }, { timeoutMs: 12000 });
        return extractItems(payload);
      } catch {
        return [];
      }
    };

    const [contents, favlists, collections] = await Promise.all([
      fetchBucket('/api/v1/user/contents'),
      fetchBucket('/api/v1/user/favlists'),
      fetchBucket('/api/v1/user/collections'),
    ]);
    return {
      ok: true,
      accountID: session.accountID,
      contents,
      favlists,
      collections,
    };
  }

  async desktopSearchProxy(request, url) {
    const session = await this.requireDesktopSession(request);
    this.enforceDesktopRateLimit(session.accountID, 25);
    const query = (url.searchParams.get('Query') || '').trim();
    const countRaw = Number(url.searchParams.get('Count') || '5');
    const count = Number.isFinite(countRaw) ? Math.min(Math.max(Math.floor(countRaw), 1), 10) : 5;
    if (!query || query.length > 300) {
      throw invalid('INVALID_DESKTOP_REQUEST', '检索关键词无效。');
    }
    const target = new URL('https://developer.zhihu.com/api/v1/content/zhihu_search');
    target.searchParams.set('Query', query);
    target.searchParams.set('Count', String(count));
    const upstream = await fetch(target.toString(), {
      method: 'GET',
      headers: {
        Authorization: `Bearer ${safeCredential(session.accessSecret)}`,
        'X-Request-Timestamp': String(Math.floor(Date.now() / 1000)),
        Accept: 'application/json',
      },
      signal: AbortSignal.timeout(15000),
    });
    const text = await upstream.text();
    return new Response(text, {
      status: upstream.status,
      headers: baseHeaders('application/json; charset=utf-8'),
    });
  }

  async desktopZhidaProxy(request) {
    const session = await this.requireDesktopSession(request);
    this.enforceDesktopRateLimit(session.accountID, 25);
    const buffer = await request.arrayBuffer();
    if (buffer.byteLength > 131072) {
      throw invalid('INVALID_DESKTOP_REQUEST', '请求内容超出大小限制。');
    }
    let body;
    try {
      body = JSON.parse(new TextDecoder().decode(buffer));
    } catch {
      throw invalid('INVALID_DESKTOP_REQUEST', '请求体必须是合法 JSON。');
    }
    const model = typeof body?.model === 'string' && body.model.trim() ? body.model.trim() : 'zhida-fast-1p5';
    const messages = Array.isArray(body?.messages) ? body.messages : null;
    if (!messages || messages.length === 0) {
      throw invalid('INVALID_DESKTOP_REQUEST', '缺少有效的对话消息。');
    }
    const upstream = await fetch('https://developer.zhihu.com/v1/chat/completions', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${safeCredential(session.accessSecret)}`,
        'X-Request-Timestamp': String(Math.floor(Date.now() / 1000)),
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ model, messages, stream: false }),
      signal: AbortSignal.timeout(60000),
    });
    const text = await upstream.text();
    return new Response(text, {
      status: upstream.status,
      headers: baseHeaders('application/json; charset=utf-8'),
    });
  }

  async fetch(request) {
    const url = new URL(request.url);
    const setCookies = [];
    try {
      if (request.method === 'GET' && url.pathname === '/api/health') {
        return jsonResponse(200, { ok: true, project: PROJECT_NAME, oauthEnabled: true });
      }
      if (request.method === 'GET' && url.pathname === '/api/oauth/status') {
        const data = this.status(request, setCookies);
        return jsonResponse(200, { ok: true, ...data }, setCookies);
      }
      if (request.method === 'GET' && url.pathname === '/api/oauth/start') {
        try {
          const location = this.startWeb(request, setCookies);
          return redirectResponse(location, setCookies);
        } catch (error) {
          this.recordError(request, setCookies, error);
          return redirectResponse('/?oauth=error', setCookies);
        }
      }
      if (request.method === 'GET' && url.pathname === '/start') {
        try {
          const location = this.startDesktop(url, setCookies);
          return redirectResponse(location, setCookies);
        } catch (error) {
          return desktopError(error, setCookies);
        }
      }
      if (request.method === 'POST' && url.pathname === '/exchange') {
        try {
          const body = await exchangeBody(request);
          return jsonResponse(200, await this.exchangeDesktop(body));
        } catch (error) {
          return desktopError(error);
        }
      }
      if (request.method === 'GET' && url.pathname === '/api/desktop/context') {
        try {
          return jsonResponse(200, await this.desktopContext(request));
        } catch (error) {
          return desktopError(error);
        }
      }
      if (request.method === 'GET' && url.pathname === '/api/desktop/search') {
        try {
          return await this.desktopSearchProxy(request, url);
        } catch (error) {
          return desktopError(error);
        }
      }
      if (request.method === 'POST' && url.pathname === '/api/desktop/zhida') {
        try {
          return await this.desktopZhidaProxy(request);
        } catch (error) {
          return desktopError(error);
        }
      }
      if (request.method === 'GET' && url.pathname === '/auth/callback') {
        if (this.isDesktopCallback(request, url)) {
          try {
            const location = await this.callbackDesktop(request, url, setCookies);
            return redirectResponse(location, setCookies);
          } catch (error) {
            return desktopError(error, setCookies);
          }
        }
        try {
          await this.callbackWeb(request, url, setCookies);
          return redirectResponse('/?oauth=success', setCookies);
        } catch (error) {
          this.recordError(request, setCookies, error);
          return redirectResponse('/?oauth=error', setCookies);
        }
      }
      if (request.method === 'POST' && url.pathname === '/api/oauth/run-all') {
        const results = await this.runAll(request, setCookies);
        return jsonResponse(200, { ok: true, results }, setCookies);
      }
      if (request.method === 'POST' && url.pathname === '/api/oauth/logout') {
        this.logout(request, setCookies);
        return jsonResponse(200, { ok: true }, setCookies);
      }
      if (request.method !== 'GET') {
        return jsonResponse(405, { ok: false, error: { message: '不支持的请求方法' } });
      }
      if (url.pathname === '/' || url.pathname === '/index.html') {
        return textResponse(INDEX_HTML, 'text/html; charset=utf-8');
      }
      if (url.pathname === '/styles.css') {
        return textResponse(STYLES_CSS, 'text/css; charset=utf-8');
      }
      if (url.pathname === '/app.js') {
        return textResponse(APP_JS, 'text/javascript; charset=utf-8');
      }
      return jsonResponse(404, { ok: false, error: { message: '页面不存在' } });
    } catch (error) {
      return jsonResponse(401, { ok: false, error: { code: error.code || 'REQUEST_FAILED', message: error.message } }, setCookies);
    }
  }
}

export default {
  async fetch(request, env) {
    const id = env.KANSHAN_OAUTH_DO.idFromName('global');
    const stub = env.KANSHAN_OAUTH_DO.get(id);
    return stub.fetch(request);
  },
};
