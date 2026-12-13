import {
  createBaseThemeOptions,
  createUnifiedTheme,
  palettes,
} from '@backstage/theme';
import openSans from './assets/OpenSans.ttf';

export const osinfraTheme = createUnifiedTheme({
  ...createBaseThemeOptions({
    palette: {
      ...palettes.dark,
      primary: { main: '#ffb400' },
      secondary: { main: '#565a6e' },
      background: { default: '#1e1e1e', paper: '#222222' },
      navigation: {
        background: '#1e1e1e',
        indicator: '#ffb400',
        color: '#d5d6db',
        selectedColor: '#ffffff',
      },
    },
  }),
  fontFamily: 'OpenSans',
  defaultPageTheme: 'home',
  components: {
    BackstageHeader: {
      styleOverrides: {
        header: () => ({ backgroundImage: 'unset', boxShadow: 'unset' }),
        title: () => ({ lineHeight: '1.3' }),
      },
    },
    MuiCssBaseline: {
      styleOverrides: {
        '@font-face': [
          {
            fontFamily: 'OpenSans',
            fontStyle: 'normal',
            fontDisplay: 'swap',
            fontWeight: 300,
            src: `local('OpenSans'), url(${openSans}) format('truetype')`,
          },
        ],
        'div[class*="BackstageSidebarSubmenu-drawer"][class*="BackstageSidebarSubmenu-drawerOpen"]':
          { width: '400px' },
        'div[class*="BackstageSidebarSubmenu-drawer"] span': {
          lineHeight: '1.4',
        },
      },
    },
  },
});
