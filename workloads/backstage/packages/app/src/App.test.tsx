import { fireEvent, render, screen, waitFor } from '@testing-library/react';
import type { SignInPageProps } from '@backstage/core-plugin-api';
import { OAuth2 } from '@backstage/core-app-api';
import manifest from '../public/manifest.json';
import App from './App';

let mockSuccessfulSignIn = false;

jest.mock('@backstage/frontend-defaults', () => {
  const actual = jest.requireActual('@backstage/frontend-defaults');
  const homePlugin = jest.requireActual('@backstage/plugin-home/alpha').default;
  return {
    ...actual,
    createApp: (options: { features: unknown[] }) =>
      actual.createApp({
        ...options,
        features: [...options.features, homePlugin],
      }),
  };
});

jest.mock('./modules/nav', () => {
  const { createFrontendModule } = jest.requireActual(
    '@backstage/frontend-plugin-api',
  );
  return {
    navModule: createFrontendModule({ pluginId: 'app', extensions: [] }),
  };
});

jest.mock('./modules/home/HomePage', () => ({
  HomePage: () => <div>Home test page</div>,
}));

jest.mock('@backstage/core-components', () => {
  const actual = jest.requireActual('@backstage/core-components');
  return {
    ...actual,
    SignInPage: (props: SignInPageProps) =>
      mockSuccessfulSignIn ? (
        <button
          onClick={() =>
            props.onSignInSuccess({
              getBackstageIdentity: async () => ({
                type: 'user',
                userEntityRef: 'user:default/test',
                ownershipEntityRefs: ['user:default/test'],
              }),
              getProfileInfo: async () => ({}),
              getCredentials: async () => ({ token: 'test' }),
              signOut: async () => {},
            })
          }
        >
          Complete sign-in
        </button>
      ) : (
        <actual.SignInPage {...props} />
      ),
  };
});

describe('App', () => {
  beforeEach(() => {
    mockSuccessfulSignIn = false;
    window.history.replaceState(null, '', '/');
    process.env = {
      NODE_ENV: 'test',
      APP_CONFIG: [
        {
          data: {
            app: {
              title: 'Test',
              extensions: [
                {
                  'app/routes': {
                    config: { redirects: [{ from: '/', to: '/home' }] },
                  },
                },
                { 'theme:app/light': false },
                { 'theme:app/dark': false },
              ],
            },
            backend: { baseUrl: 'http://localhost:7007' },
            techdocs: {
              storageUrl: 'http://localhost:7007/api/techdocs/static/docs',
            },
          },
          context: 'test',
        },
      ] as any,
    };
  });

  it('requests offline access when signing in', async () => {
    const create = jest.spyOn(OAuth2, 'create');
    try {
      render(App.createRoot());
      await waitFor(() =>
        expect(create).toHaveBeenCalledWith(
          expect.objectContaining({
            defaultScopes: expect.arrayContaining(['offline_access']),
          }),
        ),
      );
    } finally {
      create.mockRestore();
    }
  });

  it('should render', async () => {
    render(App.createRoot());

    expect(
      await screen.findByText('Sign in using authentik'),
    ).toBeInTheDocument();
    expect(document.body).toHaveStyle('background-color: rgb(30, 30, 30)');
  });

  it('opens Home after sign-in from the installed app start URL', async () => {
    const startUrl = new URL(
      manifest.start_url,
      'http://localhost/manifest.json',
    );
    window.history.replaceState(null, '', startUrl.pathname);
    mockSuccessfulSignIn = true;
    render(App.createRoot());
    fireEvent.click(await screen.findByText('Complete sign-in'));

    await waitFor(() => expect(window.location.pathname).toBe('/home'));
    expect(await screen.findByText('Home test page')).toBeInTheDocument();
  });

  it('preserves deep links after sign-in', async () => {
    window.history.replaceState(null, '', '/catalog');
    mockSuccessfulSignIn = true;
    render(App.createRoot());
    fireEvent.click(await screen.findByText('Complete sign-in'));

    expect(await screen.findByText('Catalog')).toBeInTheDocument();
    expect(window.location.pathname).toBe('/catalog');
  });
});
