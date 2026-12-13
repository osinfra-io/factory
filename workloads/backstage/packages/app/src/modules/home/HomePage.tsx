import { Content, Page } from '@backstage/core-components';
import {
  HomePageCompanyLogo,
  HomePageStarredEntities,
  HomePageToolkit,
} from '@backstage/plugin-home';
import { HomePageSearchBar } from '@backstage/plugin-search';
import { SearchContextProvider } from '@backstage/plugin-search-react';
import { Grid, makeStyles } from '@material-ui/core';
import CloudIcon from '@material-ui/icons/Cloud';
import GitHubIcon from '@material-ui/icons/GitHub';
import logo from '../../assets/osinfra-home.png';

const useStyles = makeStyles(theme => ({
  logoContainer: {
    display: 'flex',
    justifyContent: 'center',
    marginBottom: -theme.spacing(3),
  },
  logo: {
    width: 260,
    height: 'auto',
    display: 'block',
    margin: '0 auto 8px',
  },
}));

const tools = [
  {
    url: 'https://github.com/osinfra-io',
    label: 'GitHub',
    icon: <GitHubIcon />,
  },
  {
    url: 'https://console.cloud.google.com',
    label: 'Google',
    icon: <CloudIcon />,
  },
];

export const HomePage = () => {
  const classes = useStyles();

  return (
    <SearchContextProvider>
      <Page themeId="home">
        <Content>
          <Grid container justifyContent="center" spacing={6}>
            <Grid item xs={12} className={classes.logoContainer}>
              <HomePageCompanyLogo
                logo={<img src={logo} className={classes.logo} alt="osinfra" />}
              />
            </Grid>
            <Grid container item xs={12} justifyContent="center">
              <HomePageSearchBar placeholder="Search" />
            </Grid>
            <Grid container item xs={12} spacing={3}>
              <Grid item xs={12} md={6}>
                <HomePageStarredEntities />
              </Grid>
              <Grid item xs={12} md={6}>
                <HomePageToolkit tools={tools} />
              </Grid>
            </Grid>
          </Grid>
        </Content>
      </Page>
    </SearchContextProvider>
  );
};
