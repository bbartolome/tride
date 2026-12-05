import { INestApplication } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { mkdtempSync, rmSync, writeFileSync } from 'fs';
import { tmpdir } from 'os';
import { join } from 'path';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { configureApp } from '../src/bootstrap';

const SEEDED_LOGIN = 'seeded-admin@example.com';
const INDEX_HTML =
  '<!doctype html><html><head><base href="/tride/"></head><body>prefix-e2e-index</body></html>';

const ENV_KEYS = [
  'WEBUI_STATIC_ROOT',
  'WEBUI_STATE_DIR',
  'WEBUI_WORKSPACE_ROOT',
  'WEBUI_ADMIN_LOGINS',
  'WEBUI_REQUIRE_AUTH',
] as const;

/**
 * The `/tride` prefix as production serves it: the app is built the way
 * main.ts builds it (`NestFactory.create` + `configureApp()`). The default static root
 * (`../web/browser` next to the compiled api) does not exist in a test run,
 * so this spec points `WEBUI_STATIC_ROOT` at a temp folder holding a small
 * `index.html`. State dir and workspace root are temp folders too, so
 * nothing touches the real ones.
 */
describe('/tride prefix (e2e)', () => {
  let app: INestApplication;
  let staticRoot: string;
  let stateDir: string;
  let workspaceRoot: string;
  let prevEnv: Record<string, string | undefined>;

  beforeEach(async () => {
    staticRoot = mkdtempSync(join(tmpdir(), 'webui-prefix-e2e-static-'));
    writeFileSync(join(staticRoot, 'index.html'), INDEX_HTML);
    writeFileSync(join(staticRoot, 'asset.txt'), 'prefix-e2e-asset');
    stateDir = mkdtempSync(join(tmpdir(), 'webui-prefix-e2e-state-'));
    workspaceRoot = mkdtempSync(join(tmpdir(), 'webui-prefix-e2e-root-'));

    prevEnv = {};
    for (const key of ENV_KEYS) {
      prevEnv[key] = process.env[key];
    }
    process.env.WEBUI_STATIC_ROOT = staticRoot;
    process.env.WEBUI_STATE_DIR = stateDir;
    process.env.WEBUI_WORKSPACE_ROOT = workspaceRoot;
    process.env.WEBUI_ADMIN_LOGINS = SEEDED_LOGIN;
    process.env.WEBUI_REQUIRE_AUTH = 'true';

    // NestFactory, not Test.createTestingModule: the testing module compiles
    // its providers before an HTTP adapter exists, which makes
    // ServeStaticModule pick its no-op loader and serve nothing. This is
    // also exactly how main.ts builds the app. `init()` binds no port.
    app = await NestFactory.create(AppModule, { logger: false });
    configureApp(app);
    await app.init();
  });

  afterEach(async () => {
    await app.close();

    for (const key of ENV_KEYS) {
      const prev = prevEnv[key];
      if (prev === undefined) {
        delete process.env[key];
      } else {
        process.env[key] = prev;
      }
    }

    rmSync(staticRoot, { recursive: true, force: true });
    rmSync(stateDir, { recursive: true, force: true });
    rmSync(workspaceRoot, { recursive: true, force: true });
  });

  it('GET /healthz stays at the raw root -> 200 JSON', async () => {
    await request(app.getHttpServer())
      .get('/healthz')
      .expect(200)
      .expect('Content-Type', /json/)
      .expect({ status: 'ok' });
  });

  it('GET /tride/healthz is not the health route -> JSON 404, not index.html', async () => {
    const res = await request(app.getHttpServer())
      .get('/tride/healthz')
      .expect(404)
      .expect('Content-Type', /json/);
    expect(res.text).not.toContain('prefix-e2e-index');
  });

  it('GET /tride/api/me -> 200 JSON for a seeded admin', async () => {
    const res = await request(app.getHttpServer())
      .get('/tride/api/me')
      .set('Tailscale-User-Login', SEEDED_LOGIN)
      .expect(200)
      .expect('Content-Type', /json/);
    expect(res.body).toMatchObject({ login: SEEDED_LOGIN, role: 'admin' });
  });

  it('GET /tride/api/me with no identity -> 401: the prefixed route is still guarded', async () => {
    await request(app.getHttpServer())
      .get('/tride/api/me')
      .expect(401)
      .expect('Content-Type', /json/);
  });

  it('the Authorization header is ignored: Basic credentials neither grant nor deny, and no challenge is sent', async () => {
    const basic = `Basic ${Buffer.from('opencode:whatever').toString('base64')}`;

    const anonymous = await request(app.getHttpServer())
      .get('/tride/api/me')
      .set('Authorization', basic)
      .expect(401);
    expect(anonymous.headers['www-authenticate']).toBeUndefined();

    const identified = await request(app.getHttpServer())
      .get('/tride/api/me')
      .set('Tailscale-User-Login', SEEDED_LOGIN)
      .set('Authorization', basic)
      .expect(200);
    expect(identified.body).toMatchObject({ login: SEEDED_LOGIN });
    expect(identified.headers['www-authenticate']).toBeUndefined();
  });

  it('GET /tride/api/unknown -> JSON 404, not the SPA fallback', async () => {
    const res = await request(app.getHttpServer())
      .get('/tride/api/unknown')
      .set('Tailscale-User-Login', SEEDED_LOGIN)
      .expect(404)
      .expect('Content-Type', /json/);
    expect(res.text).not.toContain('prefix-e2e-index');
  });

  it('GET /tride/ -> 200 HTML (index.html from WEBUI_STATIC_ROOT)', async () => {
    const res = await request(app.getHttpServer())
      .get('/tride/')
      .expect(200)
      .expect('Content-Type', /html/);
    expect(res.text).toBe(INDEX_HTML);
  });

  it('GET /tride/<client-side route> -> 200 index.html (SPA fallback)', async () => {
    const res = await request(app.getHttpServer())
      .get('/tride/repos/some/deep/link')
      .expect(200)
      .expect('Content-Type', /html/);
    expect(res.text).toBe(INDEX_HTML);
  });

  it('GET /tride/<static file> is served from the static root', async () => {
    const res = await request(app.getHttpServer())
      .get('/tride/asset.txt')
      .expect(200);
    expect(res.text).toBe('prefix-e2e-asset');
  });

  it('GET /tride -> 302 Location: /tride/', async () => {
    await request(app.getHttpServer())
      .get('/tride')
      .expect(302)
      .expect('Location', '/tride/');
  });

  it('GET /tride?x=1 -> 302 Location: /tride/ (query does not defeat the exact-path match)', async () => {
    await request(app.getHttpServer())
      .get('/tride?x=1')
      .expect(302)
      .expect('Location', '/tride/');
  });

  it('GET / -> 404: nothing is served at the raw root except /healthz', async () => {
    const res = await request(app.getHttpServer()).get('/').expect(404);
    expect(res.text).not.toContain('prefix-e2e-index');
  });

  it('GET /api/me (unprefixed) -> 404, even with a valid identity', async () => {
    const res = await request(app.getHttpServer())
      .get('/api/me')
      .set('Tailscale-User-Login', SEEDED_LOGIN)
      .expect(404);
    expect(res.text).not.toContain('prefix-e2e-index');
  });

  it('GET /asset.txt (unprefixed static file) -> 404', async () => {
    await request(app.getHttpServer()).get('/asset.txt').expect(404);
  });
});
