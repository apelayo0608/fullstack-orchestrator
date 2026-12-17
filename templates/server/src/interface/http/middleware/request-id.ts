import { randomUUID } from 'node:crypto';
import type { RequestHandler } from 'express';

// Only a short, plain id from the proxy is reused; anything else could inject into logs.
const SAFE_ID = /^[A-Za-z0-9._-]{8,64}$/;

/**
 * Gives every request an id for the server log (§7), the audit row (§6) and the
 * response header, so a user-reported error can be matched to its log lines.
 * An incoming X-Request-Id is reused only when trustUpstream is set (your own proxy sets it).
 */
export function requestId({ trustUpstream }: { trustUpstream: boolean }): RequestHandler {
  return (req, res, next) => {
    const incoming = req.get('x-request-id');
    req.requestId = trustUpstream && incoming && SAFE_ID.test(incoming) ? incoming : randomUUID();
    res.set('X-Request-Id', req.requestId);
    next();
  };
}
