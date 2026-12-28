/**
 * Content Security Policy for the SPA (security.md §4, "SPA headers"). On by default:
 * vite.config.ts sends it from the dev server and `vite preview`, and
 * deploy/security-headers.conf sends the same production policy from nginx.
 * Change the policy here and in security-headers.conf together.
 *
 * The API sends its own, stricter CSP (`default-src 'none'`) from security-headers.ts.
 */

type Directives = Record<string, readonly string[]>;

/** Production policy: no inline scripts or styles, no third-party origins. */
export const productionCsp: Directives = {
  'default-src': ["'self'"],
  'script-src': ["'self'"],
  'style-src': ["'self'"],
  // data:/blob: for Vite-inlined small assets, CSS data-URI icons and local previews of picked files.
  'img-src': ["'self'", 'data:', 'blob:'],
  'font-src': ["'self'", 'data:'],
  'connect-src': ["'self'"],
  'object-src': ["'none'"],
  'base-uri': ["'none'"],
  'frame-ancestors': ["'none'"],
  'form-action': ["'self'"],
};

/**
 * Dev-server policy. Only two relaxations, both needed by Vite itself:
 * the React Fast Refresh preamble is an inline script and HMR injects <style> tags,
 * and HMR talks over a WebSocket (ws: covers phones opening the LAN address).
 * Test the strict policy with `npm run build && npx vite preview` before shipping.
 */
export const devCsp: Directives = {
  ...productionCsp,
  'script-src': ["'self'", "'unsafe-inline'"],
  'style-src': ["'self'", "'unsafe-inline'"],
  'connect-src': ["'self'", 'ws:', 'wss:'],
};

export function serializeCsp(directives: Directives): string {
  return Object.entries(directives)
    .map(([name, values]) => `${name} ${values.join(' ')}`)
    .join('; ');
}

/** Headers for the dev server and preview server (HSTS is left to the HTTPS proxy). */
export function spaHeaders(directives: Directives): Record<string, string> {
  return {
    'Content-Security-Policy': serializeCsp(directives),
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'strict-origin-when-cross-origin',
    'X-Frame-Options': 'DENY',
    'Cross-Origin-Opener-Policy': 'same-origin',
    'Permissions-Policy': 'camera=(), microphone=(), geolocation=(), payment=(), usb=()',
  };
}
