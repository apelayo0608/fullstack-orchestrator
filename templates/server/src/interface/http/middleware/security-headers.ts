import type { RequestHandler } from 'express';
import helmet from 'helmet';

/**
 * Headers for a JSON API (security.md §4). The SPA's own CSP is set where the
 * SPA is served: templates/client/csp.ts (Vite) and client/deploy/nginx.conf.
 * hsts: true in production behind HTTPS; false on plain-http local dev.
 */
export function securityHeaders({ hsts }: { hsts: boolean }): RequestHandler[] {
  return [
    helmet({
      // An API returns JSON, never documents: nothing may load, frame or submit from it.
      contentSecurityPolicy: {
        useDefaults: false,
        directives: { defaultSrc: ["'none'"], frameAncestors: ["'none'"], baseUri: ["'none'"], formAction: ["'none'"] },
      },
      strictTransportSecurity: hsts ? { maxAge: 63_072_000, includeSubDomains: true } : false,
      referrerPolicy: { policy: 'no-referrer' },
      crossOriginResourcePolicy: { policy: 'same-origin' },
      crossOriginOpenerPolicy: { policy: 'same-origin' },
      frameguard: { action: 'deny' },
    }),
    (_req, res, next) => {
      // Responses hold per-user data: never store them in shared or browser caches.
      res.set('Cache-Control', 'no-store');
      res.set('Permissions-Policy', 'camera=(), microphone=(), geolocation=(), payment=(), usb=()');
      next();
    },
  ];
}
