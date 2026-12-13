import { createHash } from 'crypto';
import { stringifyEntityRef } from '@backstage/catalog-model';
import type {
  AuthResolverContext,
  ProfileInfo,
} from '@backstage/plugin-auth-node';

export function preferCatalogPicture(profile: ProfileInfo): ProfileInfo {
  return { ...profile, picture: undefined };
}

export function authentikUserRef(subject: string): string {
  if (
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
      subject,
    )
  ) {
    throw new Error('Invalid authentik user subject');
  }
  return stringifyEntityRef({
    kind: 'User',
    namespace: 'authentik',
    name: subject,
  });
}

export function normalizeVerifiedEmail(value: unknown): string {
  if (typeof value !== 'string' || !/^[^\s@]+@[^\s@]+$/.test(value)) {
    throw new Error('Invalid verified email');
  }
  return value.toLowerCase();
}

export function verifiedEmailAnnotation(email: string): string {
  const hash = createHash('sha256')
    .update(normalizeVerifiedEmail(email))
    .digest('hex')
    .slice(0, 56);
  return `osinfra.io/email-${hash}`;
}

export async function resolveAuthentikIdentity(
  userinfo: { sub: string; [key: string]: unknown },
  ctx: Pick<AuthResolverContext, 'signInWithCatalogUser'>,
) {
  authentikUserRef(userinfo.sub);
  const email = normalizeVerifiedEmail(userinfo.factory_verified_google_email);
  return ctx.signInWithCatalogUser({
    annotations: { [verifiedEmailAnnotation(email)]: 'verified' },
  });
}
