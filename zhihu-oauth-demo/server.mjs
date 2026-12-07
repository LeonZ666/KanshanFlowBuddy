import http from 'node:http';
import { existsSync } from 'node:fs';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createOAuth } from './lib/oauth.mjs';
import { createDesktopOAuth } from './lib/desktop-oauth.mjs';

const root = path.dirname(fileURLToPath(import.meta.url));
const config = JSON.parse(await readFile(path.join(root, 'hackathon.config.json'), 'utf8'));
const publicDir = path.join(root, 'public');
const oauth = createOAuth(config);
const desktop = createDesktopOAuth({ startProvider: oauth.startDesktop, authorizeProvider: oauth.authorizeDesktop });
const runtimeHost = process.env.HOST || (process.env.PORT ? '0.0.0.0' : config.host);
const runtimePort = Number(process.env.PORT || config.port);
const types = new Map([['.html', 'text/html; charset=utf-8'], ['.css', 'text/css; charset=utf-8'], ['.js', 'text/javascript; charset=utf-8']]);

function headers(type = 'application/json; charset=utf-8') {
  return {
    'Content-Type': type, 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'no-referrer',
    'Content-Security-Policy': "default-src 'self'; img-src 'self' https: data:; style-src 'self'; script-src 'self'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'",
  };
}
function json(response, status, payload) { response.writeHead(status, headers()); response.end(JSON.stringify(payload)); }
function redirect(response, location) { response.writeHead(302, { Location: location, 'Cache-Control': 'no-store', 'Referrer-Policy': 'no-referrer' }); response.end(); }

async function exchangeBody(request) {
  if (request.headers['content-type']?.split(';')[0].trim() !== 'application/json') {
    throw Object.assign(new Error('登录码请求需要 JSON。'), { code: 'INVALID_DESKTOP_REQUEST' });
  }
  let size = 0;
  const chunks = [];
  for await (const chunk of request.iterator({ destroyOnReturn: false })) {
    size += chunk.length;
    if (size > 4096) {
      request.resume();
      throw Object.assign(new Error('登录码请求超出大小限制。'), { code: 'INVALID_DESKTOP_REQUEST' });
    }
    chunks.push(chunk);
  }
  try { return JSON.parse(Buffer.concat(chunks).toString('utf8')); }
  catch { throw Object.assign(new Error('登录码请求格式不正确。'), { code: 'INVALID_DESKTOP_REQUEST' }); }
}

function desktopError(response, error) {
  const safeCodes = new Set(['DEPLOYMENT_REQUIRED', 'APP_KEY_REQUIRED', 'DESKTOP_IDENTITY_NOT_CONFIGURED',
    'DESKTOP_IDENTITY_REQUIRED', 'DESKTOP_STATE_REQUIRED', 'INVALID_DESKTOP_REQUEST',
    'DESKTOP_TICKET_INVALID', 'DESKTOP_BUSY']);
  const publicError = safeCodes.has(error.code) ? { code: error.code, message: error.message }
    : { code: 'DESKTOP_LOGIN_FAILED', message: '知乎登录暂时无法完成。' };
  const status = publicError.code === 'INVALID_DESKTOP_REQUEST' ? 400
    : publicError.code === 'DESKTOP_TICKET_INVALID' || publicError.code === 'DESKTOP_STATE_REQUIRED' ? 401 : 503;
  return json(response, status, { ok: false, error: publicError });
}

const server = http.createServer(async (request, response) => {
  const url = new URL(request.url, `http://${config.host}:${config.port}`);
  try {
    if (request.method === 'GET' && url.pathname === '/api/health') return json(response, 200, { ok: true, project: config.projectName, oauthEnabled: true });
    if (request.method === 'GET' && url.pathname === '/api/oauth/status') return json(response, 200, { ok: true, ...(await oauth.status(request, response)) });
    if (request.method === 'GET' && url.pathname === '/api/oauth/start') {
      try { return redirect(response, await oauth.start(request, response)); }
      catch (error) { oauth.record(request, response, error); return redirect(response, '/?oauth=error'); }
    }
    if (request.method === 'GET' && url.pathname === '/start') {
      try { return redirect(response, await desktop.start(request, response, url)); }
      catch (error) { return desktopError(response, error); }
    }
    if (request.method === 'POST' && url.pathname === '/exchange') {
      try { return json(response, 200, desktop.exchange(await exchangeBody(request))); }
      catch (error) { return desktopError(response, error); }
    }
    if (request.method === 'GET' && url.pathname === '/auth/callback') {
      if (desktop.isCallback(request, url)) {
        try { return redirect(response, await desktop.callback(request, response, url)); }
        catch (error) { return desktopError(response, error); }
      }
      try { await oauth.callback(request, response, url); return redirect(response, '/?oauth=success'); }
      catch (error) { oauth.record(request, response, error); return redirect(response, '/?oauth=error'); }
    }
    if (request.method === 'POST' && url.pathname === '/api/oauth/run-all') return json(response, 200, { ok: true, results: await oauth.runAll(request, response) });
    if (request.method === 'POST' && url.pathname === '/api/oauth/logout') { oauth.logout(request, response); return json(response, 200, { ok: true }); }
    if (request.method !== 'GET') return json(response, 405, { ok: false, error: { message: '不支持的请求方法' } });
    const requested = url.pathname === '/' ? '/index.html' : url.pathname;
    const filePath = path.join(publicDir, path.normalize(requested));
    if (!filePath.startsWith(publicDir) || !existsSync(filePath)) return json(response, 404, { ok: false, error: { message: '页面不存在' } });
    response.writeHead(200, headers(types.get(path.extname(filePath)) || 'application/octet-stream'));
    response.end(await readFile(filePath));
  } catch (error) { json(response, 401, { ok: false, error: { code: error.code || 'REQUEST_FAILED', message: error.message } }); }
});

server.listen(runtimePort, runtimeHost, () => process.stdout.write(`${config.projectName}: http://${runtimeHost}:${runtimePort}/\n`));
for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => server.close(() => process.exit(0)));
