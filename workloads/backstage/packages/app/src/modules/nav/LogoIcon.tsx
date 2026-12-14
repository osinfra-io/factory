import { sidebarConfig } from '@backstage/core-components';
import logo from '../../assets/osinfra-icon.png';

export const LogoIcon = () => (
  <img src={logo} alt="osinfra" height={sidebarConfig.logoHeight} />
);
