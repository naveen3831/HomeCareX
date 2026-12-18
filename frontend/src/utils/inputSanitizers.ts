/**
 * Shared input sanitization helpers for real-time form field filtering.
 * Prevents irrelevant characters, enforces max lengths, and strips unsafe text.
 */

const clamp = (value: string, maxLen?: number): string =>
  maxLen !== undefined && value.length > maxLen ? value.slice(0, maxLen) : value;

/** Allows digits only (0-9). Ideal for phone, pincode, OTP, Aadhaar, bank account. */
export const digitsOnly = (value: string, maxLen?: number): string =>
  clamp(value.replace(/\D/g, ''), maxLen);

/** Allows digits and at most one decimal point with bounded decimal places. */
export const decimalOnly = (value: string, maxDecimals = 2, maxLen?: number): string => {
  const cleaned = value.replace(/[^0-9.]/g, '');
  const parts = cleaned.split('.');
  const normalized =
    parts.length > 1
      ? `${parts[0]}.${parts.slice(1).join('').slice(0, maxDecimals)}`
      : cleaned;
  return clamp(normalized, maxLen);
};

/** Allows uppercase alphanumeric characters only (IFSC, PAN, coupon codes). */
export const alphanumericUpper = (value: string, maxLen?: number): string =>
  clamp(value.replace(/[^a-zA-Z0-9]/g, '').toUpperCase(), maxLen);

/** Allows letters, spaces, and basic name punctuation (.'-). */
export const lettersAndSpacesOnly = (value: string, maxLen?: number): string =>
  clamp(value.replace(/[^a-zA-Z\s.'-]/g, '').replace(/\s{2,}/g, ' '), maxLen);

/** Strips all whitespace (for emails, passwords, UPI IDs). */
export const noWhitespace = (value: string, maxLen?: number): string =>
  clamp(value.replace(/\s+/g, ''), maxLen);

/** Strips control chars and HTML angle brackets (<, >) while preserving normal text. */
export const sanitizeText = (value: string, maxLen?: number): string =>
  clamp(value.replace(/[<>]/g, '').replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, ''), maxLen);
