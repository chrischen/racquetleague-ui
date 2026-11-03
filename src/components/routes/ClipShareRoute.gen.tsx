/* TypeScript file generated from ClipShareRoute.res by genType. */

/* eslint-disable */
/* tslint:disable */

import * as ClipShareRouteJS from './ClipShareRoute.re.mjs';

import type {RouterRequest_t as Router_RouterRequest_t} from '../../../src/components/shared/Router.gen';

import type {data as WaitForMessages_data} from '../../../src/components/shared/i18n/WaitForMessages.gen';

import type {props as ClipSharePage_props} from '../../../src/components/pages/ClipSharePage.gen';

export type params = { readonly shareId: string; readonly lang: (undefined | string) };

export type LoaderArgs_t = { readonly params: params; readonly request: Router_RouterRequest_t };

export const Component: React.ComponentType<{}> = ClipShareRouteJS.Component as any;

export const loader: (param:LoaderArgs_t) => Promise<WaitForMessages_data<string>> = ClipShareRouteJS.loader as any;
