import { renderInTestApp } from '@backstage/frontend-test-utils';
import { MockSearchApi, searchApiRef } from '@backstage/plugin-search-react';
import catalogPlugin from '@backstage/plugin-catalog/alpha';
import searchPlugin from '@backstage/plugin-search/alpha';
import { screen } from '@testing-library/react';
import { HomePage } from './HomePage';

describe('HomePage', () => {
  it('shows the osinfra branding, search, starred entities, and toolkit', async () => {
    await renderInTestApp(<HomePage />, {
      apis: [[searchApiRef, new MockSearchApi()]],
      features: [catalogPlugin, searchPlugin],
      mountedRoutes: { '/search': searchPlugin.routes.root },
    });

    expect(await screen.findByAltText('osinfra')).toBeInTheDocument();
    expect(screen.getByPlaceholderText('Search')).toBeInTheDocument();
    expect(
      await screen.findByText('Your Starred Entities'),
    ).toBeInTheDocument();
    expect(screen.getByRole('link', { name: /GitHub/i })).toHaveAttribute(
      'href',
      'https://github.com/osinfra-io',
    );
    expect(screen.getByRole('link', { name: /Google/i })).toHaveAttribute(
      'href',
      'https://console.cloud.google.com',
    );
  });
});
