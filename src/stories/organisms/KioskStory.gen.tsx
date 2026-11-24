/* TypeScript file generated from KioskStory.res by genType. */

/* eslint-disable */
/* tslint:disable */

import * as KioskStoryJS from './KioskStory.re.mjs';

import type {cameraAccess as StoryFixturesServices_cameraAccess} from './StoryFixturesServices.gen';

import type {sidecar as StoryFixturesServices_sidecar} from './StoryFixturesServices.gen';

export type props<camera,sidecar,testMode,courtCalibrated,startScreen,appHost,savedVideo,nativePreview,autoRallies,deviceMoves,consent,recorder,lensZoom> = {
  readonly camera?: camera; 
  readonly sidecar?: sidecar; 
  readonly testMode?: testMode; 
  readonly courtCalibrated?: courtCalibrated; 
  readonly startScreen?: startScreen; 
  readonly appHost?: appHost; 
  readonly savedVideo?: savedVideo; 
  readonly nativePreview?: nativePreview; 
  readonly autoRallies?: autoRallies; 
  readonly deviceMoves?: deviceMoves; 
  readonly consent?: consent; 
  readonly recorder?: recorder; 
  readonly lensZoom?: lensZoom
};

export const make: React.ComponentType<{
  readonly camera?: StoryFixturesServices_cameraAccess; 
  readonly sidecar?: StoryFixturesServices_sidecar; 
  readonly testMode?: boolean; 
  readonly courtCalibrated?: boolean; 
  readonly startScreen?: 
    "basic"
  | "full"; 
  readonly appHost?: boolean; 
  readonly savedVideo?: boolean; 
  readonly nativePreview?: boolean; 
  readonly autoRallies?: 
    "every"
  | "hot"
  | "off"; 
  readonly deviceMoves?: boolean; 
  readonly consent?: 
    "declined"
  | "granted"
  | "unasked"; 
  readonly recorder?: boolean; 
  readonly lensZoom?: boolean
}> = KioskStoryJS.make as any;
