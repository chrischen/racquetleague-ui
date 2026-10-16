/* TypeScript file generated from ChatComposerStory.res by genType. */

/* eslint-disable */
/* tslint:disable */

import * as ChatComposerStoryJS from './ChatComposerStory.re.mjs';

export type props<initial,placeholder,busy,disabled,onSend> = {
  readonly initial?: initial; 
  readonly placeholder?: placeholder; 
  readonly busy?: busy; 
  readonly disabled?: disabled; 
  readonly onSend?: onSend
};

export const make: React.ComponentType<{
  readonly initial?: string; 
  readonly placeholder?: string; 
  readonly busy?: boolean; 
  readonly disabled?: boolean; 
  readonly onSend?: (_1:string) => void
}> = ChatComposerStoryJS.make as any;
