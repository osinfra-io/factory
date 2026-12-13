import {
  authentikUserRef,
  preferCatalogPicture,
  resolveAuthentikIdentity,
  verifiedEmailAnnotation,
} from './identity';

describe('catalog profile picture', () => {
  it('prefers the catalog picture over the authentik picture', () => {
    expect(
      preferCatalogPicture({
        displayName: 'Example',
        email: 'example@example.com',
        picture: 'https://authentik.example.com/avatar',
      }),
    ).toEqual({
      displayName: 'Example',
      email: 'example@example.com',
      picture: undefined,
    });
  });
});

describe('authentikUserRef', () => {
  it('uses the authentik UUID without requiring a catalog entry', () => {
    expect(authentikUserRef('00000000-0000-0000-0000-000000000123')).toBe(
      'user:authentik/00000000-0000-0000-0000-000000000123',
    );
  });

  describe('resolveAuthentikIdentity', () => {
    const sub = '00000000-0000-0000-0000-000000000123';
    const signInWithCatalogUser = jest.fn();
    const ctx = { signInWithCatalogUser };

    beforeEach(() => {
      signInWithCatalogUser.mockReset().mockResolvedValue({ token: 'test' });
    });

    it('matches only the verified Google email to a GitHub catalog user', async () => {
      await expect(
        resolveAuthentikIdentity(
          { sub, factory_verified_google_email: 'User+Tag@Example.com' },
          ctx,
        ),
      ).resolves.toEqual({ token: 'test' });
      expect(signInWithCatalogUser).toHaveBeenCalledWith({
        annotations: {
          [verifiedEmailAnnotation('user+tag@example.com')]: 'verified',
        },
      });
      expect(verifiedEmailAnnotation('user+tag@example.com')).not.toBe(
        verifiedEmailAnnotation('user@example.com'),
      );
    });

    it.each([undefined, null, '', 'not-an-email', 'one@two@three'])(
      'rejects a missing or invalid verified claim %s',
      async email => {
        await expect(
          resolveAuthentikIdentity(
            { sub, factory_verified_google_email: email },
            ctx,
          ),
        ).rejects.toThrow('Invalid verified email');
        expect(signInWithCatalogUser).not.toHaveBeenCalled();
      },
    );

    it.each(['not found', 'multiple matches', 'catalog unavailable'])(
      'fails closed when the catalog reports %s',
      async message => {
        signInWithCatalogUser.mockRejectedValue(new Error(message));
        await expect(
          resolveAuthentikIdentity(
            { sub, factory_verified_google_email: 'user@example.com' },
            ctx,
          ),
        ).rejects.toThrow(message);
      },
    );
  });

  it.each(['', 'alice@example.com', '../alice', 'not-a-uuid'])(
    'rejects invalid subject %s',
    subject => {
      expect(() => authentikUserRef(subject)).toThrow(
        'Invalid authentik user subject',
      );
    },
  );
});
