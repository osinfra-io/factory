import { createApp } from '@backstage/frontend-defaults';
import {
  BackstageIdentityApi,
  OpenIdConnectApi,
  ProfileInfoApi,
  SessionApi,
} from '@backstage/core-plugin-api';
import { OAuth2 } from '@backstage/core-app-api';
import { SignInPage } from '@backstage/core-components';
import {
  ApiBlueprint,
  configApiRef,
  createApiRef,
  createFrontendModule,
  discoveryApiRef,
  oauthRequestApiRef,
} from '@backstage/frontend-plugin-api';
import {
  SignInPageBlueprint,
  ThemeBlueprint,
} from '@backstage/plugin-app-react';
import { UnifiedThemeProvider } from '@backstage/theme';
import { CssBaseline } from '@material-ui/core';
import catalogPlugin from '@backstage/plugin-catalog/alpha';
import { navModule } from './modules/nav';
import { homeModule } from './modules/home';
import { osinfraTheme } from './theme';

const authentikApiRef = createApiRef<
  OpenIdConnectApi & ProfileInfoApi & BackstageIdentityApi & SessionApi
>().with({ id: 'auth.authentik' });

const authentikApi = ApiBlueprint.make({
  name: 'authentik',
  params: defineParams =>
    defineParams({
      api: authentikApiRef,
      deps: {
        configApi: configApiRef,
        discoveryApi: discoveryApiRef,
        oauthRequestApi: oauthRequestApiRef,
      },
      factory: ({ configApi, discoveryApi, oauthRequestApi }) =>
        OAuth2.create({
          configApi,
          discoveryApi,
          oauthRequestApi,
          environment: configApi.getOptionalString('auth.environment'),
          provider: { id: 'oidc', title: 'authentik', icon: () => null },
          defaultScopes: [
            'openid',
            'profile',
            'email',
            'factory_identity',
            'offline_access',
          ],
        }),
    }),
});

const signInPage = SignInPageBlueprint.make({
  params: {
    loader: async () => props =>
      (
        <SignInPage
          {...props}
          provider={{
            id: 'authentik',
            title: 'authentik',
            message: 'Sign in using authentik',
            apiRef: authentikApiRef,
          }}
        />
      ),
  },
});

const theme = ThemeBlueprint.make({
  name: 'osinfra',
  params: {
    theme: {
      id: 'osinfra',
      title: 'osinfra',
      variant: 'dark',
      Provider: ({ children }) => (
        <UnifiedThemeProvider theme={osinfraTheme}>
          <CssBaseline />
          {children}
        </UnifiedThemeProvider>
      ),
    },
  },
});

export default createApp({
  features: [
    catalogPlugin,
    navModule,
    homeModule,
    createFrontendModule({
      pluginId: 'app',
      extensions: [authentikApi, signInPage, theme],
    }),
  ],
});
