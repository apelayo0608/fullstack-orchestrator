import type { RequestHandler } from 'express';

const BODY_METHODS = new Set(['POST', 'PUT', 'PATCH', 'DELETE']);

/**
 * Requests with a body must be application/json. Blocks HTML-form and text/plain
 * "simple requests" (a CSRF vector that skips CORS preflight) and makes sure the
 * body went through express.json() and its size limit.
 */
export const requireJson: RequestHandler = (req, res, next) => {
  const hasBody = req.get('transfer-encoding') !== undefined || Number(req.get('content-length') ?? 0) > 0;
  if (BODY_METHODS.has(req.method) && hasBody && !req.is('application/json')) {
    return void res.status(415).json({ error: 'unsupported_media_type' });
  }
  next();
};
