import type { INestApplication } from '@nestjs/common';
import type { IncomingMessage, ServerResponse } from 'http';

/**
 * The path prefix everything the TRIDE web UI serves lives under: the SPA
 * (`ServeStaticModule` `serveRoot` in app.module.ts), the API
 * (`/tride/api/...`, via the global prefix below) and the terminal WebSocket
 * (`WS_PATH` in terminal/terminal.ws.ts). It is a code constant, not
 * configuration: `tailscale serve` mounts `/tride` on this process and `/`
 * on a different backend, so the two must agree by construction.
 */
const APP_PREFIX = 'tride';

/**
 * Routing setup shared by `main.ts` and every e2e spec, so the tests
 * exercise the same prefixed routes production serves. Call it BEFORE
 * `app.init()` / `app.listen()`: `ServeStaticModule` registers its handlers
 * in `onModuleInit`, and the redirect below has to sit ahead of them.
 *
 * Deliberately holds no auth code — the guards and the identity middleware
 * are wired in `AuthModule` and are unaffected by the prefix.
 */
export function configureApp(app: INestApplication): void {
  // 1. `GET /tride` -> `/tride/`. Neither the static mount (`redirect:
  // false`) nor its SPA fallback (`/tride/{*any}`) matches the bare prefix,
  // so without this it would 404. A plain middleware with an exact-path
  // test rather than an Express route: Express routes are non-strict and
  // would also match `/tride/`, redirecting it to itself forever. It sends
  // a fixed 302 and reveals nothing, so answering ahead of the Nest guards
  // bypasses no auth.
  app.use((req: IncomingMessage, res: ServerResponse, next: () => void) => {
    const path = (req.url ?? '').split('?', 1)[0];
    if (
      path === `/${APP_PREFIX}` &&
      (req.method === 'GET' || req.method === 'HEAD')
    ) {
      res.writeHead(302, { Location: `/${APP_PREFIX}/` });
      res.end();
      return;
    }
    next();
  });

  // 2. Controllers move under the prefix. `/healthz` stays at the raw root:
  // health probes call this process's own port directly, not through
  // `tailscale serve`.
  //
  // The leading slash is load-bearing. Nest normalises it away for
  // controller routes, but hands the string as-is to Express when it mounts
  // its not-found handler (`app.use(prefix, router)`); a bare 'tride' never
  // matches there, and an unknown `/tride/api/...` route would then get
  // Express's HTML 404 instead of the JSON error body the front end parses.
  app.setGlobalPrefix('/tride', { exclude: ['healthz'] });
}
