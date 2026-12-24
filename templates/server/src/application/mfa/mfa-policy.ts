/**
 * MFA_MODE decides whether a login needs a second factor.
 *
 *   off       no second factor: a correct password gives a full session (secondFactor 'none').
 *             TOTP enrolment is hidden. Development and test only.
 *   optional  users choose: whoever enrolled TOTP must use it; everyone else signs in with the
 *             password alone. Enrolment is offered in account settings.
 *   required  every login needs TOTP (when enrolled) or an email OTP. The only mode production accepts.
 *
 * Default: off when NODE_ENV is development or test, required otherwise. Production refuses to
 * start with anything but required, so a development .env cannot switch MFA off in production.
 * The MFA code (TOTP, email OTP, recovery codes, resets) is always built and tested; the mode
 * only decides whether login asks for it.
 */
export type MfaMode = 'off' | 'optional' | 'required';
export type SecondFactor = 'totp' | 'email' | 'none';
export type MfaMethod = Exclude<SecondFactor, 'none'>;

const MODES: readonly MfaMode[] = ['off', 'optional', 'required'];

export class MfaConfigError extends Error {}

/** Call once in the composition root (startup validation); fails fast on a bad value. */
export function loadMfaMode(env: Record<string, string | undefined>): MfaMode {
  const nodeEnv = env.NODE_ENV ?? 'production';
  const relaxed = nodeEnv === 'development' || nodeEnv === 'test';
  const raw = env.MFA_MODE?.trim().toLowerCase();
  const mode = (raw || (relaxed ? 'off' : 'required')) as MfaMode;
  if (!MODES.includes(mode)) throw new MfaConfigError(`MFA_MODE must be off, optional or required (got "${raw}")`);
  if (!relaxed && mode !== 'required') {
    throw new MfaConfigError(`MFA_MODE=${mode} is only allowed when NODE_ENV is development or test; NODE_ENV=${nodeEnv} needs required`);
  }
  return mode;
}

/**
 * Second-factor methods the login step must offer. An empty list means the password was
 * enough: create the full session at once (secondFactor 'none') instead of an mfa_pending one.
 */
export function loginFactors(mode: MfaMode, user: { totpEnrolled: boolean }): MfaMethod[] {
  if (mode === 'off') return [];
  if (mode === 'optional') return user.totpEnrolled ? ['totp'] : [];
  return user.totpEnrolled ? ['totp', 'email'] : ['email'];
}

/** Whether account settings offer TOTP enrolment and the MFA reset flows. */
export function mfaEnrolmentOffered(mode: MfaMode): boolean {
  return mode !== 'off';
}

/**
 * requireMfa's test. A session made without a second factor stays valid only while the mode
 * allows that: switching MFA_MODE to required turns every such session back into a login.
 */
export function sessionSatisfiesMfa(mode: MfaMode, session: { mfaVerified: boolean; secondFactor: SecondFactor }): boolean {
  if (!session.mfaVerified) return false;
  return mode !== 'required' || session.secondFactor !== 'none';
}
