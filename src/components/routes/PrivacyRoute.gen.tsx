/* TypeScript file generated from PrivacyRoute.res by genType. */

/* eslint-disable */
/* tslint:disable */

import * as PrivacyRouteJS from './PrivacyRoute.re.mjs';

import type {RouterRequest_t as Router_RouterRequest_t} from '../../../src/components/shared/Router.gen';

import type {data as WaitForMessages_data} from '../../../src/components/shared/i18n/WaitForMessages.gen';

import type {props as PrivacyPage_props} from '../../../src/components/pages/PrivacyPage.gen';

export type params = { readonly lang: (undefined | string) };

export type LoaderArgs_t = { readonly params: params; readonly request: Router_RouterRequest_t };

export const Component: React.ComponentType<{}> = PrivacyRouteJS.Component as any;

export const loader: <T1>(param:LoaderArgs_t) => Promise<WaitForMessages_data<(undefined | T1)>> = PrivacyRouteJS.loader as any;
