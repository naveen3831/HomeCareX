import type { NextFunction, Request, Response } from 'express';

/**
 * Recursively removes MongoDB operator keys (`$...` or keys containing `.`)
 * from incoming request payloads to prevent NoSQL operator injection.
 */
function sanitizeValue(value: unknown): unknown {
  if (Array.isArray(value)) {
    return value.map(sanitizeValue);
  }
  if (value && typeof value === 'object') {
    const record = value as Record<string, unknown>;
    const clean: Record<string, unknown> = {};
    for (const [key, val] of Object.entries(record)) {
      if (key.startsWith('$') || key.includes('.')) {
        continue;
      }
      clean[key] = sanitizeValue(val);
    }
    return clean;
  }
  return value;
}

export function sanitizeRequest(req: Request, _res: Response, next: NextFunction): void {
  if (req.body && typeof req.body === 'object') {
    req.body = sanitizeValue(req.body);
  }
  if (req.query && typeof req.query === 'object') {
    const sanitizedQuery = sanitizeValue(req.query) as Record<string, unknown>;
    for (const key of Object.keys(req.query)) {
      if (!(key in sanitizedQuery)) {
        delete (req.query as Record<string, unknown>)[key];
      }
    }
  }
  if (req.params && typeof req.params === 'object') {
    const sanitizedParams = sanitizeValue(req.params) as Record<string, string>;
    for (const key of Object.keys(req.params)) {
      if (!(key in sanitizedParams)) {
        delete req.params[key];
      }
    }
  }
  next();
}
