import type { Meta, StoryObj } from "@storybook/react-vite";
import { expect, fn, userEvent, waitFor, within } from "storybook/test";
import { make as ChatComposerStory } from "./ChatComposerStory.gen";

// The chat composer the event form's AI prompt and the messages page share:
// one line that grows with the text up to about six lines, then scrolls.
// Enter sends, Shift+Enter breaks a line, Cmd/Ctrl+Enter always sends.
const meta = {
  title: "Molecules/ChatComposer",
  component: ChatComposerStory,
  args: { onSend: fn() },
} satisfies Meta<typeof ChatComposerStory>;

export default meta;
type Story = StoryObj<typeof meta>;

const field = (canvasElement: HTMLElement) =>
  within(canvasElement).getByRole("textbox", { name: "Write a message" }) as HTMLTextAreaElement;

/** Empty: one line, the arrow disabled until there is something to send. */
export const Empty: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(field(canvasElement)).toHaveValue("");
    await expect(canvas.getByRole("button", { name: "Send" })).toBeDisabled();
  },
};

/** Typing past one line makes the field taller; a paragraph caps it and scrolls. */
export const GrowsWithText: Story = {
  play: async ({ canvasElement }) => {
    const textarea = field(canvasElement);
    const oneLine = textarea.getBoundingClientRect().height;
    await userEvent.type(textarea, "First line{Shift>}{Enter}{/Shift}Second line{Shift>}{Enter}{/Shift}Third line");
    await waitFor(() => expect(textarea.getBoundingClientRect().height).toBeGreaterThan(oneLine + 30));
    const threeLines = textarea.getBoundingClientRect().height;
    await userEvent.type(textarea, "{Shift>}{Enter}{/Shift}4{Shift>}{Enter}{/Shift}5{Shift>}{Enter}{/Shift}6{Shift>}{Enter}{/Shift}7{Shift>}{Enter}{/Shift}8{Shift>}{Enter}{/Shift}9");
    await waitFor(() => expect(textarea.getBoundingClientRect().height).toBeGreaterThan(threeLines));
    // Capped: nine lines do not make it nine lines tall.
    await expect(textarea.getBoundingClientRect().height).toBeLessThanOrEqual(160);
    await expect(textarea.scrollHeight).toBeGreaterThan(textarea.clientHeight);
  },
};

/** Enter sends and clears; Shift+Enter is a new line. */
export const EnterSends: Story = {
  play: async ({ canvasElement, args }) => {
    const textarea = field(canvasElement);
    await userEvent.type(textarea, "See you{Shift>}{Enter}{/Shift}at 7");
    await expect(textarea).toHaveValue("See you\nat 7");
    await expect(args.onSend).not.toHaveBeenCalled();
    await userEvent.type(textarea, "{Enter}");
    await expect(args.onSend).toHaveBeenCalledWith("See you\nat 7");
    await expect(textarea).toHaveValue("");
    // Back to one line once sent.
    await waitFor(() => expect(textarea.getBoundingClientRect().height).toBeLessThan(60));
  },
};

/** Cmd/Ctrl+Enter sends too. */
export const ModifierEnterSends: Story = {
  play: async ({ canvasElement, args }) => {
    const textarea = field(canvasElement);
    await userEvent.type(textarea, "On my way{Meta>}{Enter}{/Meta}");
    await expect(args.onSend).toHaveBeenCalledWith("On my way");
  },
};

/** Sending: the arrow becomes a spinner and the field keeps its text. */
export const Busy: Story = {
  args: { initial: "On my way", busy: true },
  play: async ({ canvasElement }) => {
    await expect(within(canvasElement).getByRole("button", { name: "Send" })).toBeDisabled();
  },
};

/** Disabled, as while an AI proposal waits for an answer. */
export const Disabled: Story = {
  args: { disabled: true, placeholder: "Approve or deny the pending action to continue." },
  play: async ({ canvasElement }) => {
    await expect(field(canvasElement)).toBeDisabled();
  },
};
