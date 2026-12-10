import type { NextFunction, Request, Response } from 'express';
import { HttpError } from '../modules/auth/auth.types';

export interface RateLimitOptions {
  windowMs: number;
  max: number;
  keyGenerator?: (req: Request) => string;
}

/** Fixed-window, per-IP, in-memory limiter. Swap for Redis when running more than one instance. */
export const rateLimit = ({ windowMs, max, keyGenerator }: RateLimitOptions) => {
  const hits = new Map<string, { count: number; resetAt: number }>();
  return (req: Request, res: Response, next: NextFunction) => {
    const key = keyGenerator?.(req) ?? `${req.ip}:${req.baseUrl}${req.path}`;
    const now = Date.now();
    if (hits.size > 5000) {
      for (const [k, v] of hits.entries()) {
        if (v.resetAt <= now) hits.delete(k);
      }
    }
    const entry = hits.get(key);
    if (!entry || entry.resetAt <= now) {
      hits.set(key, { count: 1, resetAt: now + windowMs });
      return next();
    }
    entry.count += 1;
    if (entry.count > max) {
      const retryAfterSeconds = Math.ceil((entry.resetAt - now) / 1000);
      if (typeof res.setHeader === 'function') {
        res.setHeader('Retry-After', String(Math.max(1, retryAfterSeconds)));
      }
      return next(new HttpError(429, 'Too many requests. Please wait a minute and try again.', 'RATE_LIMITED'));
    }
    next();
  };
};

/** Login / register: 5 requests per minute per IP. */
export const authRateLimit = rateLimit({ windowMs: 60_000, max: 5 });
/** General API protection: 120 requests per minute per IP. */
export const apiRateLimit = rateLimit({ windowMs: 60_000, max: 120 });
export const rateLimitMiddleware = rateLimit;
