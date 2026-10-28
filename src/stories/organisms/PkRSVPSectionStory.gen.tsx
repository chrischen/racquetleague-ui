/* TypeScript file generated from PkRSVPSectionStory.res by genType. */

/* eslint-disable */
/* tslint:disable */

import * as PkRSVPSectionStoryJS from './PkRSVPSectionStory.re.mjs';

import type {ConcreteRequest as $$concreteRequest} from 'relay-runtime';

export type concreteRequest = $$concreteRequest;

export type props<editable,onCapacityEdited> = { readonly editable?: editable; readonly onCapacityEdited?: onCapacityEdited };

/** The operation for the story's `parameters.relay.query`. */
export const query: concreteRequest = PkRSVPSectionStoryJS.query as any;

export const make: React.ComponentType<{ readonly editable?: boolean; readonly onCapacityEdited?: (_1:(undefined | number)) => void }> = PkRSVPSectionStoryJS.make as any;
