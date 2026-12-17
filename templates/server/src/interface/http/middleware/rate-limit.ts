import type { Request, RequestHandler } from 'express';
import { ipKeyGenerator, rateLimit, type Options, type Store } from 'express-rate-limit';

/**
 * Rate-limit policy (security.md §4.1). One place to tune; every number here is
 * also in the docs table, so change both together.
 *   ip       = client IP (IPv6 grouped by /56), correct only when `trust proxy` is right
 *   account  = HMAC of the normalized email (never the raw address)
 *   user     = the session's user id
 */
const MIN = 60_000;
export const RATE_LIMIT_POLICY = {
  api:           { windowMs: 1 * MIN,  limit: 300 }, // ip, every /api request
  user:          { windowMs: 1 * MIN,  limit: 120 }, // user, signed-in app routes
  loginIp:       { windowMs: 15 * MIN, limit: 30 },  // ip, every login attempt (mobile carriers share IPs: keep it loose)
  loginAccount:  { windowMs: 15 * MIN, limit: 5 },   // account, failed logins only
  mfaVerify:     { windowMs: 15 * MIN, limit: 10 },  // user, TOTP / email OTP / recovery code checks
  otpSendIp:     { windowMs: 15 * MIN, limit: 10 },  // ip, email OTP sends
  otpSendUser:   { windowMs: 15 * MIN, limit: 3 },   // user, email OTP sends
  forgotIp:      { windowMs: 15 * MIN, limit: 10 },  // ip, forgot-password requests
  forgotAccount: { windowMs: 15 * MIN, limit: 3 },   // account, over-limit requests are dropped silently
  resetIp:       { windowMs: 15 * MIN, limit: 10 },  // ip, reset-password token submissions
  stepUp:        { windowMs: 15 * MIN, limit: 5 },   // user, failed re-authentication (MFA reset, password change, TOTP disable)
} as const satisfies Record<string, { windowMs: number; limit: number }>;

export type LimiterName = keyof typeof RATE_LIMIT_POLICY;

/** Forgot-password always answers 202 with this body; the route must send the same one. */
export const FORGOT_ACCEPTED = { status: 'accepted' } as const;

export interface RateLimitDeps {
  /**
   * Keyed hash of the normalized email, e.g.
   *   (email) => blindIndex('ratelimit.account', normalizeEmail(email))
   * so the limiter store never holds an address and keys cannot be reversed.
   */
  accountKey: (email: string) => string;
  /**
   * Store factory; express-rate-limit needs a separate instance per limiter.
   * Omit for the in-memory store (one process, dev and tests). With more than one
   * API instance use a shared store so limits are global, e.g. rate-limit-redis:
   *   (prefix) => new RedisStore({ sendCommand: (...args) => redis.sendCommand(args), prefix })
   */
  store?: (prefix: string) => Store;
  /**
   * Called once per rejected request. Log 'security.rate_limited' with the limiter
   * name, and audit it for auth limiters (security.md §6). Never log the email.
   */
  onLimited?: (limiter: LimiterName, req: Request) => void;
}

const AUTH_LIMITERS: ReadonlySet<LimiterName> = new Set(['loginIp', 'loginAccount', 'mfaVerify', 'otpSendIp', 'otpSendUser', 'forgotIp', 'forgotAccount', 'resetIp', 'stepUp']);

const ipOf = (req: Request) => `ip:${ipKeyGenerator(req.ip ?? 'unknown')}`;

function emailOf(req: Request): string | undefined {
  const email: unknown = req.body?.email;
  return typeof email === 'string' && email.length > 0 ? email.slice(0, 320) : undefined;
}

/** Actor-keyed limiters must run after requireAuth. A missing actor is a wiring bug: fail closed. */
function userOf(name: LimiterName) {
  return (req: Request) => {
    if (!req.actor) throw new Error(`rate limiter "${name}" is mounted before requireAuth`);
    return `user:${req.actor.userId}`;
  };
}

export type RateLimits = ReturnType<typeof createRateLimits>;

export function createRateLimits({ accountKey, store, onLimited }: RateLimitDeps) {
  const limiter = (name: LimiterName, options: Partial<Options>): RequestHandler =>
    rateLimit({
      ...RATE_LIMIT_POLICY[name],
      identifier: name,
      standardHeaders: 'draft-8', // RateLimit + RateLimit-Policy headers, and Retry-After on 429
      legacyHeaders: false,
      store: store?.(`rl:${name}:`),
      // Auth limiters fail closed when the store is down; the general limiter stays available.
      passOnStoreError: !AUTH_LIMITERS.has(name),
      handler: (req, res, _next, opts) => {
        onLimited?.(name, req);
        res.status(opts.statusCode).json({ error: 'rate_limited' });
      },
      ...options,
    });

  return {
    /** All of /api, per IP. */
    api: limiter('api', { keyGenerator: ipOf }),
    /** Signed-in app routes, per user. Mount after requireAuth + requireMfa. */
    user: limiter('user', { keyGenerator: userOf('user') }),

    /** POST /api/auth/login: per IP, plus failed attempts per account (a success does not count). */
    login: [
      limiter('loginIp', { keyGenerator: ipOf }),
      limiter('loginAccount', {
        skip: (req) => emailOf(req) === undefined,
        keyGenerator: (req) => `acct:${accountKey(emailOf(req)!)}`,
        skipSuccessfulRequests: true,
      }),
    ],

    /** POST /api/auth/mfa/verify (and recovery-code login), per user. Mount after requireAuth. */
    mfaVerify: [limiter('mfaVerify', { keyGenerator: userOf('mfaVerify') })],

    /** POST /api/auth/mfa/email/send, per IP and per user. Mount after requireAuth. */
    otpSend: [limiter('otpSendIp', { keyGenerator: ipOf }), limiter('otpSendUser', { keyGenerator: userOf('otpSendUser') })],

    /**
     * POST /api/auth/password/forgot: per IP (429), and per account answered with the
     * same 202 as a real request, so the limit reveals nothing about the account.
     */
    passwordForgot: [
      limiter('forgotIp', { keyGenerator: ipOf }),
      limiter('forgotAccount', {
        skip: (req) => emailOf(req) === undefined,
        keyGenerator: (req) => `acct:${accountKey(emailOf(req)!)}`,
        handler: (req, res) => {
          onLimited?.('forgotAccount', req);
          res.status(202).json(FORGOT_ACCEPTED);
        },
      }),
    ],

    /** POST /api/auth/password/reset, per IP. */
    passwordReset: [limiter('resetIp', { keyGenerator: ipOf })],

    /** Step-up re-authentication (MFA reset, password change, TOTP disable), failures per user. Mount after requireAuth. */
    stepUp: [limiter('stepUp', { keyGenerator: userOf('stepUp'), skipSuccessfulRequests: true })],
  };
}
