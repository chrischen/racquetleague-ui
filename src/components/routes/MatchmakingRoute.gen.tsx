/* TypeScript file generated from MatchmakingRoute.res by genType. */

/* eslint-disable */
/* tslint:disable */

import * as MatchmakingRouteJS from './MatchmakingRoute.re.mjs';

import type {RouterRequest_t as Router_RouterRequest_t} from '../../../src/components/shared/Router.gen';

import type {context as RelayEnv_context} from '../../../src/entry/RelayEnv.gen';

import type {data as WaitForMessages_data} from '../../../src/components/shared/i18n/WaitForMessages.gen';

import type {props as MatchmakingPage_props} from '../../../src/components/pages/MatchmakingPage.gen';

import type {queryRef as MatchmakingPageQuery_graphql_queryRef} from '../../../src/__generated__/MatchmakingPageQuery_graphql.gen';

export type params = { readonly lang: (undefined | string) };

export type LoaderArgs_t = {
  readonly context: RelayEnv_context; 
  readonly params: params; 
  readonly request: Router_RouterRequest_t
};

export const Component: React.ComponentType<{}> = MatchmakingRouteJS.Component as any;

export const loader: (param:LoaderArgs_t) => Promise<(null | WaitForMessages_data<MatchmakingPageQuery_graphql_queryRef>)> = MatchmakingRouteJS.loader as any;
