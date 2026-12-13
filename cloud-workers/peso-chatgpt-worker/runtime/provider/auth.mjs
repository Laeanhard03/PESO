import { timingSafeEqual } from 'node:crypto';

const MIN_SECRET_LENGTH = 32;

export function authorizeControlRequest(authorizationHeader, configuredSecret) {
  const secret = String(configuredSecret || '');
  const header = String(authorizationHeader || '');

  if (secret.length < MIN_SECRET_LENGTH || !header.startsWith('Bearer ')) {
    return { ok: false, reason: 'missing_or_invalid_credentials' };
  }

  const supplied = header.slice(7);
  if (!supplied || supplied.length !== secret.length) {
    return { ok: false, reason: 'missing_or_invalid_credentials' };
  }

  const suppliedBytes = Buffer.from(supplied, 'utf8');
  const secretBytes = Buffer.from(secret, 'utf8');
  if (suppliedBytes.length !== secretBytes.length || !timingSafeEqual(suppliedBytes, secretBytes)) {
    return { ok: false, reason: 'missing_or_invalid_credentials' };
  }

  return { ok: true };
}
