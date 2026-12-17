import type { Express } from 'express';
import request from 'supertest';
import { beforeEach, describe, expect, it } from 'vitest';
import { FORGOT_ACCEPTED, RATE_LIMIT_POLICY } from '../src/interface/http/middleware/rate-limit.ts';
import { buildTestApp, TEST_ORIGIN } from './helpers.ts';

// Each test builds a fresh app so the in-memory limiter stores start empty.
// Keep these when the policy changes: they prove the limits exist, not their exact values.

describe('rate limiting', () => {
  let app: Express;
  beforeEach(async () => {
    app = await buildTestApp();
  });

  const login = (email: string, ip = '203.0.113.7') =>
    request(app).post('/api/auth/login').set('Origin', TEST_ORIGIN).set('X-Forwarded-For', ip).send({ email, password: 'wrong-password-123' });

  it('locks an account out after repeated failed logins, with Retry-After', async () => {
    for (let i = 0; i < RATE_LIMIT_POLICY.loginAccount.limit; i++) await login('victim@example.com');
    const res = await login('victim@example.com');
    expect(res.status).toBe(429);
    expect(res.body).toEqual({ error: 'rate_limited' });
    expect(Number(res.get('retry-after'))).toBeGreaterThan(0);
  });

  it('counts the account limit across IPs (no reset by rotating addresses)', async () => {
    for (let i = 0; i < RATE_LIMIT_POLICY.loginAccount.limit; i++) await login('victim@example.com', `198.51.100.${i + 1}`);
    expect((await login('victim@example.com', '198.51.100.200')).status).toBe(429);
  });

  it('does not let one account lockout block other accounts', async () => {
    for (let i = 0; i < RATE_LIMIT_POLICY.loginAccount.limit + 1; i++) await login('victim@example.com');
    expect((await login('someone-else@example.com')).status).not.toBe(429);
  });

  it('answers forgot-password over the account limit with the normal 202', async () => {
    const forgot = () => request(app).post('/api/auth/password/forgot').set('Origin', TEST_ORIGIN).send({ email: 'victim@example.com' });
    for (let i = 0; i < RATE_LIMIT_POLICY.forgotAccount.limit; i++) await forgot();
    const res = await forgot();
    expect(res.status).toBe(202);
    expect(res.body).toEqual(FORGOT_ACCEPTED);
  });

  it('sends standard RateLimit headers on API responses', async () => {
    const res = await request(app).get('/api/notes');
    expect(res.get('ratelimit-policy')).toBeDefined();
    expect(res.get('ratelimit')).toBeDefined();
  });
});

describe('baseline hardening', () => {
  let app: Express;
  beforeEach(async () => {
    app = await buildTestApp();
  });

  it('rejects non-JSON bodies on writes (415)', async () => {
    await request(app).post('/api/auth/login').set('Origin', TEST_ORIGIN).set('Content-Type', 'text/plain').send('email=a').expect(415);
  });

  it('sets API security headers and a request id', async () => {
    const res = await request(app).get('/api/notes');
    expect(res.get('content-security-policy')).toContain("default-src 'none'");
    expect(res.get('cache-control')).toBe('no-store');
    expect(res.get('x-content-type-options')).toBe('nosniff');
    expect(res.get('x-request-id')).toMatch(/^[A-Za-z0-9._-]{8,64}$/);
    expect(res.get('x-powered-by')).toBeUndefined();
  });

  it('lets a native client (no cookie, no Origin) write with a Bearer token, but not a browser from another site', async () => {
    // No session: 401 from requireAuth, not 403 from the CSRF check.
    await request(app).post('/api/notes').set('Authorization', `Bearer ${'x'.repeat(43)}`).send({ title: 't', body: 'b' }).expect(401);
    await request(app).post('/api/notes').set('Origin', 'https://evil.example').send({ title: 't', body: 'b' }).expect(403);
  });
});
