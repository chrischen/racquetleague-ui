import type { Meta, StoryObj } from "@storybook/react-vite";
import { expect, fn, userEvent, waitFor, within } from "storybook/test";
import { make as StripePaymentEmbedStory } from "./StripePaymentEmbedStory.gen";

// The card sheet a player sees when joining a priced event: Stripe's Payment
// Element inside the app's own sheet. "setup" saves the card for the organizer
// to charge after the event (the flow in use); "payment" charges it now.
// Stripe itself is replaced by a stand-in (see StripePaymentEmbedStory.res):
// no Stripe.js, no network, a labelled skeleton where the card fields go, and
// `outcome` decides how confirming the card turns out. The theme toolbar is
// passed on as the app's dark mode, which picks Stripe's "night" theme.
const meta = {
  title: "Organisms/StripePaymentEmbed",
  component: StripePaymentEmbedStory,
  render: (args, { globals }) => <StripePaymentEmbedStory {...args} dark={globals.theme === "dark"} />,
  parameters: { layout: "fullscreen" },
  argTypes: {
    mode: { control: "inline-radio", options: ["setup", "payment"] },
    purpose: { control: "inline-radio", options: ["claimSpot", "replaceCard"] },
    outcome: { control: "select", options: ["saves", "declines", "failsSilently", "hangs", "blocked", "loadError"] },
  },
  args: { mode: "setup", purpose: "claimSpot", outcome: "saves", amountLabel: "¥1,500", onSuccess: fn(), onClose: fn() },
} satisfies Meta<typeof StripePaymentEmbedStory>;

export default meta;
type Story = StoryObj<typeof meta>;

const confirmButton = (canvasElement: HTMLElement, name: string) =>
  within(canvasElement).findByRole("button", { name });

/** Claiming a spot on a ¥1,500 event: the heading says what the card is for,
 * the notice that it is required and not charged yet, and a saved card
 * reports its SetupIntent. */
export const SaveCard: Story = {
  play: async ({ canvasElement, args }) => {
    const canvas = within(canvasElement);
    await expect(canvas.getByRole("heading", { name: "Save a card to claim your spot" })).toBeVisible();
    await expect(canvas.getByText("This event has a ¥1,500 fee, so a card is required to hold your spot.")).toBeVisible();
    // The amount is named once, in the line above.
    await expect(canvas.getByText(/the organizer charges the fee after the event/)).toBeVisible();
    const save = await confirmButton(canvasElement, "Save card");
    await waitFor(() => expect(save).toBeEnabled());
    await userEvent.click(save);
    await waitFor(() => expect(args.onSuccess).toHaveBeenCalledWith("seti_1StoryFixture0000000000"));
  },
};

/** A player who already holds the spot puts a different card on file (after
 * a decline, or while the issuer waits on them): the heading and notice say
 * so, instead of talking about claiming a spot. Cancel (or a tap outside the
 * sheet) closes it. */
export const ReplaceCard: Story = {
  args: { purpose: "replaceCard" },
  play: async ({ canvasElement, args }) => {
    const canvas = within(canvasElement);
    await expect(canvas.getByRole("heading", { name: "Save a different card" })).toBeVisible();
    await expect(canvas.getByText("The new card replaces the one on file for this event.")).toBeVisible();
    await expect(canvas.getByText(/the organizer charges ¥1,500 after the event/)).toBeVisible();
    await expect(await confirmButton(canvasElement, "Save card")).toBeVisible();
    await userEvent.click(canvas.getByRole("button", { name: "Cancel" }));
    await expect(args.onClose).toHaveBeenCalledTimes(1);
  },
};

/** An organizer whose account can't take some brands: the sheet says which,
 * before the player types a card in. */
export const BrandsNotTaken: Story = {
  args: { brandNote: "This organizer can't take JCB, Diners Club, Discover, or UnionPay cards." },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(canvas.getByText(/can't take JCB, Diners Club, Discover, or UnionPay cards/)).toBeVisible();
  },
};

/** While Stripe confirms: both buttons locked, "Processing…". */
export const Processing: Story = {
  args: { outcome: "hangs" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    const save = await confirmButton(canvasElement, "Save card");
    await waitFor(() => expect(save).toBeEnabled());
    await userEvent.click(save);
    await expect(await canvas.findByRole("button", { name: "Processing…" })).toBeDisabled();
    await expect(canvas.getByRole("button", { name: "Cancel" })).toBeDisabled();
  },
};

/** Stripe's own message for a declined card, under the form. */
export const CardDeclined: Story = {
  args: { outcome: "declines" },
  play: async ({ canvasElement, args }) => {
    const canvas = within(canvasElement);
    const save = await confirmButton(canvasElement, "Save card");
    await waitFor(() => expect(save).toBeEnabled());
    await userEvent.click(save);
    await expect(await canvas.findByText("Your card was declined.")).toBeVisible();
    await expect(args.onSuccess).not.toHaveBeenCalled();
  },
};

/** Paying now, on the organizer's connected account: no notice. */
export const PayNow: Story = {
  args: { mode: "payment" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(canvas.getByRole("heading", { name: "Complete payment" })).toBeVisible();
    await expect(await confirmButton(canvasElement, "Pay now")).toBeVisible();
  },
};

/** A payment error without a message falls back to "Payment failed". */
export const PaymentFailed: Story = {
  args: { mode: "payment", outcome: "failsSilently" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    const pay = await confirmButton(canvasElement, "Pay now");
    await waitFor(() => expect(pay).toBeEnabled());
    await userEvent.click(pay);
    await expect(await canvas.findByText("Payment failed")).toBeVisible();
  },
};

/** Stripe.js never loaded (blocked by the network or an extension): no card
 * fields, Save stays disabled, and the sheet says why. */
export const StripeBlocked: Story = {
  args: { outcome: "blocked" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(await canvas.findByRole("alert")).toHaveTextContent(/could not be loaded/);
    await expect(await confirmButton(canvasElement, "Save card")).toBeDisabled();
  },
};

/** The card fields failed to load (a bad or expired client secret): an error
 * in place of the fields, and Save is disabled. */
export const LoadError: Story = {
  args: { outcome: "loadError" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(await canvas.findByRole("alert")).toHaveTextContent(/Close this and try again/);
    await expect(await confirmButton(canvasElement, "Save card")).toBeDisabled();
  },
};
