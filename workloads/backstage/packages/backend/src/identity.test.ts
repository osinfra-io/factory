import { authentikUserRef } from './identity';

describe('authentikUserRef', () => {
  it('uses the authentik UUID without requiring a catalog entry', () => {
    expect(authentikUserRef('00000000-0000-0000-0000-000000000123')).toBe(
      'user:authentik/00000000-0000-0000-0000-000000000123',
    );
  });

  it.each(['', 'alice@example.com', '../alice', 'not-a-uuid'])(
    'rejects invalid subject %s',
    subject => {
      expect(() => authentikUserRef(subject)).toThrow('Invalid authentik user subject');
    },
  );
});
