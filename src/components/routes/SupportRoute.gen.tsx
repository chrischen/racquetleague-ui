/* TypeScript file generated from SupportRoute.res by genType. */

/* eslint-disable */
/* tslint:disable */

import * as SupportRouteJS from './SupportRoute.re.mjs';

import type {RouterRequest_t as Router_RouterRequest_t} from '../../../src/components/shared/Router.gen';

import type {data as WaitForMessages_data} from '../../../src/components/shared/i18n/WaitForMessages.gen';

import type {props as SupportPage_props} from '../../../src/components/pages/SupportPage.gen';

export type params = { readonly lang: (undefined | string) };

export type LoaderArgs_t = { readonly params: params; readonly request: Router_RouterRequest_t };

export const Component: React.ComponentType<{}> = SupportRouteJS.Component as any;

export const loader: <T1>(param:LoaderArgs_t) => Promise<WaitForMessages_data<(undefined | T1)>> = SupportRouteJS.loader as any;
