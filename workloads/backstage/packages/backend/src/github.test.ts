import { ConflictError } from '@backstage/errors';
import type {
  GithubUser,
  TransformerContext,
} from '@backstage/plugin-catalog-backend-module-github';
import { githubUserTransformer, refreshGithubOrgOnStartup } from './github';
import { verifiedEmailAnnotation } from './identity';

const client = jest.fn();
const ctx = {
  org: 'osinfra-io',
  query: '',
} as TransformerContext;
Object.assign(ctx, { client });

describe('GitHub catalog startup refresh', () => {
  const scheduler = { triggerTask: jest.fn() };
  const logger = { info: jest.fn() };

  beforeEach(() => {
    jest.resetAllMocks();
  });

  it('triggers the configured provider', async () => {
    await refreshGithubOrgOnStartup(scheduler, logger, 'github');
    expect(scheduler.triggerTask).toHaveBeenCalledWith(
      'GithubMultiOrgEntityProvider:github:refresh',
    );
  });

  it('accepts a refresh already in progress', async () => {
    scheduler.triggerTask.mockRejectedValue(new ConflictError('running'));
    await expect(
      refreshGithubOrgOnStartup(scheduler, logger, 'github'),
    ).resolves.toBeUndefined();
    expect(logger.info).toHaveBeenCalled();
  });

  it('surfaces other scheduler errors', async () => {
    scheduler.triggerTask.mockRejectedValue(new Error('scheduler unavailable'));
    await expect(
      refreshGithubOrgOnStartup(scheduler, logger, 'github'),
    ).rejects.toThrow('scheduler unavailable');
  });
});

describe('GitHub catalog users', () => {
  const transform = githubUserTransformer;

  beforeEach(() => {
    client.mockReset().mockResolvedValue({
      user: { organizationVerifiedDomainEmails: [] },
    });
  });

  it('indexes each verified email and retains the GitHub avatar', async () => {
    const user: GithubUser = {
      login: 'example',
      email: 'public@example.com',
      avatarUrl: 'https://avatars.githubusercontent.com/u/123',
      organizationVerifiedDomainEmails: [
        'other@example.com',
        'Owner@Example.com',
      ],
    };
    const entity = await transform(user, ctx);
    expect(entity?.metadata.annotations).toMatchObject({
      [verifiedEmailAnnotation('other@example.com')]: 'verified',
      [verifiedEmailAnnotation('owner@example.com')]: 'verified',
    });
    expect(
      entity?.metadata.annotations?.[
        verifiedEmailAnnotation('public@example.com')
      ],
    ).toBeUndefined();
    expect(entity?.spec).toMatchObject({
      memberOf: [],
      profile: {
        email: 'other@example.com',
        picture: 'https://avatars.githubusercontent.com/u/123',
      },
    });
  });

  it('does not trust public email', async () => {
    const entity = await transform(
      { login: 'example', email: 'owner@example.com' },
      ctx,
    );
    expect(
      entity?.metadata.annotations?.[
        verifiedEmailAnnotation('owner@example.com')
      ],
    ).toBeUndefined();
    expect(entity?.spec?.memberOf).toEqual([]);
  });

  it('fetches verified emails when a webhook lacks them', async () => {
    client.mockResolvedValue({
      user: { organizationVerifiedDomainEmails: ['owner@example.com'] },
    });
    const entity = await transform({ login: 'example' }, ctx);
    expect(client).toHaveBeenCalledWith(expect.any(String), {
      login: 'example',
      org: 'osinfra-io',
    });
    expect(
      entity?.metadata.annotations?.[
        verifiedEmailAnnotation('owner@example.com')
      ],
    ).toBe('verified');
    expect(entity?.spec?.memberOf).toEqual([]);
  });

  it('does not trust webhook data if the GitHub lookup fails', async () => {
    client.mockRejectedValue(new Error('GitHub unavailable'));
    await expect(
      transform({ login: 'example', email: 'owner@example.com' }, ctx),
    ).rejects.toThrow('GitHub unavailable');
  });
});
