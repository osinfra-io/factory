import { existsSync } from 'fs';
import { resolve } from 'path';
import { ConfigSources } from '@backstage/config-loader';

const rootDir = resolve(__dirname, '../../..');

describe('production listener configuration', () => {
  it('accepts the Helm chart port override', async () => {
    const config = await ConfigSources.toConfig(
      ConfigSources.default({
        rootDir,
        argv: ['--config', resolve(rootDir, 'app-config.production.yaml')],
        env: { APP_CONFIG_backend_listen_port: '7007' },
      }),
    );

    try {
      expect(config.getString('backend.listen.host')).toBe('0.0.0.0');
      expect(config.getNumber('backend.listen.port')).toBe(7007);
    } finally {
      config.close();
    }
  });
});

describe('avatar policy', () => {
  it('allows GitHub avatars without allowing arbitrary image hosts', async () => {
    const config = await ConfigSources.toConfig(
      ConfigSources.default({
        rootDir,
        argv: ['--config', resolve(rootDir, 'app-config.yaml')],
      }),
    );
    try {
      expect(config.getStringArray('backend.csp.img-src')).toEqual([
        "'self'",
        'data:',
        'https://avatars.githubusercontent.com',
      ]);
    } finally {
      config.close();
    }
  });
});

describe('authentik session scopes', () => {
  it('requests offline access so authentik issues refresh tokens', async () => {
    const config = await ConfigSources.toConfig(
      ConfigSources.default({
        rootDir,
        argv: ['--config', resolve(rootDir, 'app-config.yaml')],
      }),
    );
    try {
      expect(
        config.getStringArray('auth.providers.oidc.factory.additionalScopes'),
      ).toContain('offline_access');
    } finally {
      config.close();
    }
  });
});

describe('catalog locations', () => {
  it('loads the same local catalog and remote template in development and production', async () => {
    const configPath = resolve(rootDir, 'app-config.yaml');
    const configs = await Promise.all(
      [false, true].map(production =>
        ConfigSources.toConfig(
          ConfigSources.default({
            rootDir,
            argv: [
              '--config',
              configPath,
              ...(production
                ? ['--config', resolve(rootDir, 'app-config.production.yaml')]
                : []),
            ],
          }),
        ),
      ),
    );

    try {
      const [development, production] = configs.map(config =>
        config.getConfigArray('catalog.locations'),
      );
      const developmentFile = resolve(
        rootDir,
        'packages/backend',
        development[0].getString('target'),
      );
      const productionFile = resolve(
        rootDir,
        production[0].getString('target'),
      );

      expect(productionFile).toBe(developmentFile);
      expect(existsSync(productionFile)).toBe(true);
      expect(production[0].getOptional('rules')).toEqual(
        development[0].getOptional('rules'),
      );
      expect(production[1].get()).toEqual(development[1].get());
    } finally {
      configs.forEach(config => config.close());
    }
  });
});

describe('app routes', () => {
  it('redirects the root URL to the home page', async () => {
    const config = await ConfigSources.toConfig(
      ConfigSources.default({
        rootDir,
        argv: ['--config', resolve(rootDir, 'app-config.yaml')],
      }),
    );

    try {
      const extensions = config
        .getConfigArray('app.extensions')
        .map(extension => extension.get());
      expect(extensions).toContainEqual({
        'app/routes': {
          config: { redirects: [{ from: '/', to: '/home' }] },
        },
      });
    } finally {
      config.close();
    }
  });
});
