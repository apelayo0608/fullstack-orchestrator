import { useMutation, useQuery } from '@tanstack/react-query';
import { api, ApiError } from '@/shared/lib/api-client';
import { queryKeys } from '@/shared/lib/query-client';

export type MfaMethod = 'totp' | 'email';

export interface LoginResult {
  /** Second-factor methods to offer next; empty when the server already signed the user in. */
  methods: MfaMethod[];
}

export interface Me {
  id: string;
  email: string;
  /** enrolmentOffered is false while the server runs with MFA_MODE=off: hide the TOTP settings. */
  mfa: { totpEnrolled: boolean; enrolmentOffered: boolean };
}

/** Current user, or null when signed out (401) or still MFA-pending (403 mfa_required). */
export function useMe() {
  return useQuery({
    queryKey: queryKeys.me,
    queryFn: async ({ signal }) => {
      try {
        return await api<Me>('/auth/me', { signal });
      } catch (err) {
        if (err instanceof ApiError && (err.status === 401 || err.status === 403)) return null;
        throw err;
      }
    },
  });
}

/**
 * Step 1: password. The server's MFA_MODE decides what comes next:
 * - methods is empty (MFA_MODE off, or optional for a user without TOTP): the full session
 *   cookie is already set; invalidate queryKeys.me and go to the app.
 * - otherwise: the cookie is a short-lived mfa_pending session; show the code step for the
 *   listed methods (TOTP if enrolled, email OTP when MFA_MODE is required).
 */
export function useLogin() {
  return useMutation({
    mutationFn: (input: { email: string; password: string }) =>
      api<LoginResult>('/auth/login', { method: 'POST', body: input }),
  });
}
