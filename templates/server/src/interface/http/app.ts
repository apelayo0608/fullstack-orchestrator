import cookieParser from 'cookie-parser';
import express, { type Express } from 'express';
import type { MfaMode } from '../../application/mfa/mfa-policy.ts';
import type { NoteUseCases } from '../../application/notes/note.use-cases.ts';
import { errorHandler } from './middleware/error-handler.ts';
import { createRateLimits, type RateLimitDeps } from './middleware/rate-limit.ts';
import { requestId } from './middleware/request-id.ts';
import { requireAuth, type SessionStore } from './middleware/require-auth.ts';
import { requireJson } from './middleware/require-json.ts';
import { requireMfa } from './middleware/require-mfa.ts';
import { sameOriginWrites } from './middleware/same-origin-writes.ts';
import { securityHeaders } from './middleware/security-headers.ts';
import { notesRouter } from './routes/notes.routes.ts';

export interface AppDeps {
  sessions: SessionStore;
  notes: NoteUseCases;
  /** Origins allowed to send state-changing requests, e.g. ['http://localhost:5173']. */
  appOrigins: readonly string[];
  /**
   * TRUST_PROXY: hop count (1 behind one nginx/Caddy/ALB) or the proxy addresses
   * ('loopback, 10.0.0.0/8'); false when clients connect directly. Never `true`:
   * it lets any client set X-Forwarded-For and dodge every per-IP limit.
   */
  trustProxy: number | string | false;
  /** true in production (HTTPS); sends HSTS. */
  hsts: boolean;
  rateLimits: RateLimitDeps;
  /** loadMfaMode(process.env): off by default in development and test, always required in production. */
  mfaMode: MfaMode;
}

/** Built by the composition root (src/main.ts), which wires infrastructure into use cases. */
export function createApp({ sessions, notes, appOrigins, trustProxy, hsts, rateLimits, mfaMode }: AppDeps): Express {
  const app = express();
  app.disable('x-powered-by');
  app.set('trust proxy', trustProxy);
  const limits = createRateLimits(rateLimits);

  app.use(requestId({ trustUpstream: trustProxy !== false }));
  app.use(securityHeaders({ hsts }));
  app.use('/api', limits.api); // before body parsing, so floods are cheap to reject
  app.use(requireJson);
  app.use(express.json({ limit: '100kb', strict: true }));
  app.use(cookieParser());
  app.use('/api', sameOriginWrites(appOrigins));

  // Anonymous auth routes: limiters run first and call next() into the auth router.
  app.post('/api/auth/login', limits.login);
  app.post('/api/auth/password/forgot', limits.passwordForgot);
  app.post('/api/auth/password/reset', limits.passwordReset);
  // Session-keyed limits go inside the auth/me routers, after requireAuth:
  //   router.post('/mfa/verify', limits.mfaVerify, handler)
  //   router.post('/mfa/email/send', limits.otpSend, handler)
  //   router.post('/me/mfa/reset', requireMfa(mfaMode), limits.stepUp, handler)   (also /me/password, TOTP disable)
  // The auth router gets mfaMode too: login uses loginFactors(mfaMode, user) and, when it returns no
  // methods, creates the full session at once (secondFactor 'none'); enrolment routes answer 404 while
  // mfaEnrolmentOffered(mfaMode) is false.
  // app.use('/api/auth', authRouter({ ..., sessions, limits, mfaMode }));

  app.use('/api/notes', requireAuth(sessions), requireMfa(mfaMode), limits.user, notesRouter(notes));

  app.use('/api', (_req, res) => void res.status(404).json({ error: 'not_found' }));
  app.use(errorHandler);
  return app;
}
