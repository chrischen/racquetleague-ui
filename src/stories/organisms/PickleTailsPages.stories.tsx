import type { Meta, StoryObj } from "@storybook/react-vite";
import { expect, userEvent, waitFor, within } from "storybook/test";
import { make as PrivacyPage } from "../../components/pages/PrivacyPage.gen";
import { make as SupportPage } from "../../components/pages/SupportPage.gen";
import { make as LicencesPage } from "../../components/pages/LicencesPage.gen";

// The Pickle Tails app's pages on pkuru.com: its privacy policy (/privacy),
// support (/support) and third-party notices (/licences), which the App Store
// listing and the app's Settings open. Plain text; the notices list fetches
// /pickle-tails/NOTICES.txt (public/, which Storybook serves) when opened.
const meta = {
  title: "Pages/Pickle Tails",
  component: PrivacyPage,
  parameters: { router: { path: "privacy", url: "/privacy" } },
} satisfies Meta<typeof PrivacyPage>;

export default meta;
type Story = StoryObj<typeof meta>;

export const Privacy: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(await canvas.findByRole("heading", { name: "Pickle Tails privacy policy" })).toBeVisible();
    await expect(canvas.getByRole("heading", { name: "Helping improve the detection, if you choose" })).toBeVisible();
    await expect(canvas.getByRole("link", { name: "support@pkuru.com" })).toHaveAttribute("href", "mailto:support@pkuru.com");
  },
};

export const Support: Story = {
  render: () => <SupportPage />,
  parameters: { router: { path: "support", url: "/support" } },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(await canvas.findByRole("heading", { name: "Pickle Tails support" })).toBeVisible();
    // In-site links keep the reader's language (/en/privacy).
    const policy = canvas.getByRole("link", { name: "Read the privacy policy" });
    await expect(policy.getAttribute("href")).toMatch(/\/privacy$/);
  },
};

export const Licences: Story = {
  render: () => <LicencesPage />,
  parameters: { router: { path: "licences", url: "/licences" } },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(await canvas.findByRole("heading", { name: "Pickle Tails third-party notices" })).toBeVisible();
    // Each shipped model with its upstream's licence and copyright notice.
    await expect(canvas.getByText(/Copyright \(c\) 2023 NTT Communications Corporation/)).toBeVisible();
    await expect(canvas.getByText(/Copyright 2018-2023 OpenMMLab/)).toBeVisible();
    await expect(canvas.getByText(/Copyright \(c\) Soumith Chintala 2016/)).toBeVisible();
    // NOTICES.txt: the models' notices first, then the packages'.
    await userEvent.click(canvas.getByText("Every notice, with its licence text"));
    await waitFor(() => expect(canvas.getByText(/== Models ==[\s\S]*Rust crates \(\d+\)/)).toBeVisible(), { timeout: 10000 });
  },
};
