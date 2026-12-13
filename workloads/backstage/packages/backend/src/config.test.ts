import { resolve } from 'path';
import { ConfigSources } from '@backstage/config-loader';

describe('production listener configuration', () => {
  it('accepts the Helm chart port override', async () => {
    const config = await ConfigSources.toConfig(
      ConfigSources.default({
        rootDir: resolve(__dirname, '../../..'),
        argv: ['--config', resolve(__dirname, '../../../app-config.production.yaml')],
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
