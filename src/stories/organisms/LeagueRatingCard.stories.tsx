import type { Meta, StoryObj } from "@storybook/react-vite";
import { expect, userEvent, within } from "storybook/test";
import { make as LeagueRatingCardStory } from "./LeagueRatingCardStory.gen";

// The league rating on a player's league page. The big number is the ordinal
// the standings sort by (mu − 3σ). The track runs from DUPR 2.0 to 8.0 on the
// rating scale: the green fill reaches the ordinal, the amber band up to mu
// ("Your MMR") is the 3σ held back, and "Max uncertainty" is where inactivity
// can push the ordinal back to (sigma decays toward a new player's 25/3).
// Pickleball adds the estimated DUPR at mu, and a row under the line with that
// estimate beside the player's synced DUPR: doubles, "Synced" or "Provisional"
// (DUPR does not yet consider it reliable), and singles when rated. Without a
// link it reads "Not synced".
const meta = {
  title: "Organisms/LeagueRatingCard",
  component: LeagueRatingCardStory,
  argTypes: {
    player: {
      control: "inline-radio",
      options: ["newPlayer", "belowScale", "regular", "established", "elite"],
    },
    dupr: { control: "inline-radio", options: ["notLinked", "synced", "provisional"] },
  },
  args: { player: "regular", pickleball: true, dupr: "notLinked" },
} satisfies Meta<typeof LeagueRatingCardStory>;

export default meta;
type Story = StoryObj<typeof meta>;

/** mu 31.4, σ 5.3: ordinal 15.5, estimated DUPR 3.78; DUPR 3.62 doubles, provisional 3.41 singles. The details explain the formula. */
export const Regular: Story = {
  args: { dupr: "synced" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(canvas.getByText("Taking shape")).toBeVisible();
    await expect(canvas.getByText("3.62")).toBeVisible();
    await expect(canvas.getByText("Synced")).toBeVisible();
    await expect(canvas.getByText(/Singles 3\.41/)).toHaveTextContent("Singles 3.41 · provisional");
    await expect(canvas.getByText("Your rating 15.5")).toBeVisible();
    await expect(canvas.getByText("Est. DUPR 3.78")).toBeVisible();
    await expect(canvas.getByText("−15.9")).toBeVisible();
    await userEvent.hover(canvas.getByRole("button", { name: "Your MMR 31.4" }));
    await expect(await canvas.findByRole("tooltip")).toHaveTextContent(
      "This is the level you will be tested against",
    );
    await userEvent.click(canvas.getByRole("button", { name: "How this rating works" }));
    await expect(canvas.getByText(/31\.4 − \(3 × 5\.3\) = 15\.5/)).toBeVisible();
  },
};

/** Unrated: σ is already at its ceiling, so the ordinal and the max-uncertainty floor coincide at 0. */
export const NewPlayer: Story = {
  args: { player: "newPlayer" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(canvas.getByText("New estimate")).toBeVisible();
    await expect(canvas.getByText("Your rating 0.0")).toBeVisible();
    await expect(canvas.getByRole("button", { name: "Max uncertainty 0.0" })).toBeVisible();
  },
};

/** Ordinal −17.8, below the track's start at −15: the fill is empty and the labels crowd the left edge. */
export const BelowScale: Story = {
  args: { player: "belowScale" },
};

/** σ 3.6: "Well established", with only a narrow amber band. No DUPR link. */
export const Established: Story = {
  args: { player: "established" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(canvas.getByText("Well established")).toBeVisible();
    await expect(canvas.getByText("Not synced")).toBeVisible();
  },
};

/** DUPR 7.6, near the 8.0 end: the DUPR and MMR labels stay inside the card. */
export const Elite: Story = {
  args: { player: "elite" },
};

/** A linked DUPR whose doubles DUPR does not yet consider reliable. */
export const ProvisionalDupr: Story = {
  args: { dupr: "provisional" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(canvas.getByText("3.18")).toBeVisible();
    await expect(canvas.getByText("Provisional")).toBeVisible();
    await expect(canvas.queryByText("Synced")).toBeNull();
    await expect(canvas.queryByText(/Singles/)).toBeNull();
  },
};

/** Other sports have no DUPR: no estimate marker and no DUPR row. */
export const NotPickleball: Story = {
  args: { pickleball: false },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(canvas.queryByText(/Est\. DUPR/)).toBeNull();
    await expect(canvas.queryByText("Official DUPR")).toBeNull();
  },
};
