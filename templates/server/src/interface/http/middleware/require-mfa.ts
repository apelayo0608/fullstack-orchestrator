import type { RequestHandler } from 'express';
import { sessionSatisfiesMfa, type MfaMode } from '../../../application/mfa/mfa-policy.ts';
import { ForbiddenError, UnauthorizedError } from '../../../domain/errors.ts';

/**
 * Mount after requireAuth on every route except the login/MFA endpoints:
 *   app.use('/api/notes', requireAuth(sessions), requireMfa(mfaMode), limits.user, notesRouter(n))
 * A session is MFA-verified after a TOTP or email OTP check, or, while MFA_MODE allows it
 * (off or optional, development and test only), straight after the password.
 */
export function requireMfa(mode: MfaMode): RequestHandler {
  return (req, _res, next) => {
    if (!req.actor) throw new UnauthorizedError();
    if (!sessionSatisfiesMfa(mode, req.actor)) throw new ForbiddenError('mfa_required');
    next();
  };
}
