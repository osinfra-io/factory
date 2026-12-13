import { stringifyEntityRef } from '@backstage/catalog-model';

export function authentikUserRef(subject: string): string {
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(subject)) {
    throw new Error('Invalid authentik user subject');
  }
  return stringifyEntityRef({
    kind: 'User',
    namespace: 'authentik',
    name: subject,
  });
}
