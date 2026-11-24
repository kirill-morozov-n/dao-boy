import { describe, expect, it } from 'vitest';
import { decrypt, encrypt, randomState, sha256Hex } from '../src/crypto.js';
import { config } from './helpers.js';

describe('token encryption', () => {
  it('round-trips and never stores plaintext', () => {
    const blob = encrypt('access-token-value', config.encKey);
    expect(blob).not.toContain('access-token-value');
    expect(decrypt(blob, config.encKey)).toBe('access-token-value');
  });

  it('uses a fresh IV every time', () => {
    expect(encrypt('same', config.encKey)).not.toBe(encrypt('same', config.encKey));
  });

  it('rejects tampered ciphertext', () => {
    const blob = Buffer.from(encrypt('secret', config.encKey), 'base64');
    blob.writeUInt8(blob.readUInt8(blob.length - 1) ^ 0xff, blob.length - 1);
    expect(() => decrypt(blob.toString('base64'), config.encKey)).toThrow();
  });

  it('rejects a key that is not 32 bytes', () => {
    expect(() => encrypt('x', Buffer.alloc(16).toString('base64'))).toThrow(/32 bytes/);
  });
});

describe('helpers', () => {
  it('generates 8-character alphanumeric OAuth state (WHOOP requirement)', () => {
    const state = randomState();
    expect(state).toMatch(/^[A-Za-z0-9]{8}$/);
    expect(randomState()).not.toBe(state);
  });

  it('hashes secrets as hex sha256', () => {
    expect(sha256Hex('abc')).toBe('ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  });
});
