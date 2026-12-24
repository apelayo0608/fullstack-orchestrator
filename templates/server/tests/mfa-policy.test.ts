import { describe, expect, it } from 'vitest';
import { loadMfaMode, loginFactors, mfaEnrolmentOffered, sessionSatisfiesMfa } from '../src/application/mfa/mfa-policy.ts';

describe('MFA_MODE', () => {
  it('is off by default in development and test, required elsewhere', () => {
    expect(loadMfaMode({ NODE_ENV: 'development' })).toBe('off');
    expect(loadMfaMode({ NODE_ENV: 'test' })).toBe('off');
    expect(loadMfaMode({ NODE_ENV: 'production' })).toBe('required');
    expect(loadMfaMode({})).toBe('required'); // no NODE_ENV counts as production
  });

  it('lets a developer turn it on', () => {
    expect(loadMfaMode({ NODE_ENV: 'development', MFA_MODE: 'required' })).toBe('required');
    expect(loadMfaMode({ NODE_ENV: 'development', MFA_MODE: 'optional' })).toBe('optional');
  });

  it('refuses to start production without MFA, and rejects unknown values', () => {
    expect(() => loadMfaMode({ NODE_ENV: 'production', MFA_MODE: 'off' })).toThrow(/only allowed/);
    expect(() => loadMfaMode({ NODE_ENV: 'staging', MFA_MODE: 'optional' })).toThrow(/only allowed/);
    expect(() => loadMfaMode({ NODE_ENV: 'development', MFA_MODE: 'maybe' })).toThrow(/must be/);
  });

  it('asks for the right factors at login', () => {
    expect(loginFactors('off', { totpEnrolled: true })).toEqual([]);
    expect(loginFactors('optional', { totpEnrolled: false })).toEqual([]);
    expect(loginFactors('optional', { totpEnrolled: true })).toEqual(['totp']);
    expect(loginFactors('required', { totpEnrolled: false })).toEqual(['email']);
    expect(loginFactors('required', { totpEnrolled: true })).toEqual(['totp', 'email']);
    expect(mfaEnrolmentOffered('off')).toBe(false);
    expect(mfaEnrolmentOffered('optional')).toBe(true);
  });

  it('drops password-only sessions once MFA becomes required', () => {
    const passwordOnly = { mfaVerified: true, secondFactor: 'none' as const };
    expect(sessionSatisfiesMfa('off', passwordOnly)).toBe(true);
    expect(sessionSatisfiesMfa('optional', passwordOnly)).toBe(true);
    expect(sessionSatisfiesMfa('required', passwordOnly)).toBe(false);
    expect(sessionSatisfiesMfa('required', { mfaVerified: true, secondFactor: 'totp' })).toBe(true);
    expect(sessionSatisfiesMfa('off', { mfaVerified: false, secondFactor: 'none' })).toBe(false);
  });
});
