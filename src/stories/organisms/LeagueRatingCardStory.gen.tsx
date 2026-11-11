/* TypeScript file generated from LeagueRatingCardStory.res by genType. */

/* eslint-disable */
/* tslint:disable */

import * as LeagueRatingCardStoryJS from './LeagueRatingCardStory.re.mjs';

export type props<player,pickleball,dupr> = {
  readonly player?: player; 
  readonly pickleball?: pickleball; 
  readonly dupr?: dupr
};

export const make: React.ComponentType<{
  readonly player?: 
    "belowScale"
  | "elite"
  | "established"
  | "newPlayer"
  | "regular"; 
  readonly pickleball?: boolean; 
  readonly dupr?: 
    "notLinked"
  | "provisional"
  | "synced"
}> = LeagueRatingCardStoryJS.make as any;
