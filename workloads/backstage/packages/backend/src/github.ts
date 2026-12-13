import type {
  LoggerService,
  SchedulerService,
} from '@backstage/backend-plugin-api';
import { isUserEntity } from '@backstage/catalog-model';
import { ConflictError } from '@backstage/errors';
import {
  defaultUserTransformer,
  type UserTransformer,
} from '@backstage/plugin-catalog-backend-module-github';
import { normalizeVerifiedEmail, verifiedEmailAnnotation } from './identity';

export async function refreshGithubOrgOnStartup(
  scheduler: Pick<SchedulerService, 'triggerTask'>,
  logger: Pick<LoggerService, 'info'>,
  providerId: string,
): Promise<void> {
  try {
    await scheduler.triggerTask(
      `GithubMultiOrgEntityProvider:${providerId}:refresh`,
    );
  } catch (error) {
    if (!ConflictError.is(error)) {
      throw error;
    }
    logger.info('GitHub organization refresh is already running');
  }
}

export const githubUserTransformer: UserTransformer = async (user, ctx) => {
  const entity = await defaultUserTransformer(user, ctx);
  if (!entity || !isUserEntity(entity)) {
    throw new Error('GitHub user transformer did not return a user entity');
  }

  let emails = user.organizationVerifiedDomainEmails;
  if (emails === undefined) {
    const result = await ctx.client<{
      user: { organizationVerifiedDomainEmails: string[] } | null;
    }>(
      `query FactoryVerifiedEmails($login: String!, $org: String!) {
          user(login: $login) {
            organizationVerifiedDomainEmails(login: $org)
          }
        }`,
      { login: user.login, org: ctx.org },
    );
    emails = result.user?.organizationVerifiedDomainEmails ?? [];
  }
  const verifiedEmails = emails.map(normalizeVerifiedEmail);
  for (const email of verifiedEmails) {
    entity.metadata.annotations ??= {};
    entity.metadata.annotations[verifiedEmailAnnotation(email)] = 'verified';
  }
  if (verifiedEmails.length > 0) {
    entity.spec.profile ??= {};
    entity.spec.profile.email = verifiedEmails[0];
  }
  return entity;
};
