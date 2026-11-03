import * as React from "react";
import type { Decorator, Meta, StoryObj } from "@storybook/react-vite";
import { expect, userEvent, waitFor, within } from "storybook/test";
import { make as KioskStory } from "./KioskStory.gen";

// COURTSIDE.AI, the full-screen courtside camera kiosk: pick a live game or
// an analysis mode, start the camera, then clip rallies, run a Challenge
// (bounce detection by the dinkhunt sidecar) or end an analysis for its
// result. The kiosk takes no props, so each story sets up its surroundings
// and clicks through to a state:
// - camera: "granted" hands out a synthetic court camera (a canvas stream,
//   never a real camera); "denied" and "absent" fail like a browser does;
// - sidecar: a stand-in for localhost:3003 (fixture bounces, or offline), so
//   no story reaches the real analysis server;
// - testMode / courtCalibrated: the kiosk's saved settings in localStorage;
// - startScreen: "basic" (what the app opens on for now: a live session
//   only) or "full" (the design's live game / analysis picker).
const meta = {
  title: "Organisms/Kiosk",
  component: KioskStory,
  parameters: { layout: "fullscreen" },
  argTypes: {
    camera: { control: "inline-radio", options: ["granted", "denied", "absent"] },
    sidecar: { control: "inline-radio", options: ["online", "offline", "noTestClip", "noBounces"] },
    startScreen: { control: "inline-radio", options: ["basic", "full"] },
    autoRallies: { control: "inline-radio", options: ["off", "every", "hot"] },
    consent: { control: "inline-radio", options: ["unasked", "granted", "declined"] },
  },
  args: {
    camera: "granted",
    sidecar: "online",
    testMode: false,
    courtCalibrated: true,
    startScreen: "full",
    appHost: false,
    savedVideo: false,
    autoRallies: "off",
    deviceMoves: false,
    consent: "granted",
  },
} satisfies Meta<typeof KioskStory>;

export default meta;
type Story = StoryObj<typeof meta>;

type Canvas = ReturnType<typeof within>;

const startLive = async (canvas: Canvas) =>
  userEvent.click(canvas.getByRole("button", { name: /Start live session/ }));

const startAnalysis = async (canvas: Canvas, mode: RegExp) => {
  await userEvent.click(canvas.getByRole("tab", { name: "Analysis" }));
  await userEvent.click(canvas.getByRole("button", { name: mode }));
  await userEvent.click(canvas.getByRole("button", { name: /Start analysis/ }));
  await canvas.findByText("Analysis capture active");
};

// The kiosk logs why a test-mode Challenge found no clip before showing its
// notice. Expected in that story, so exactly that message is muted there.
const muteTestClipLog: Decorator = (Story) => {
  const [restore] = React.useState(() => {
    const original = console.error;
    console.error = (...args: unknown[]) => {
      if (typeof args[0] === "string" && args[0].startsWith("[kiosk] test clip fetch failed")) return;
      original(...args);
    };
    return () => {
      console.error = original;
    };
  });
  React.useEffect(() => restore, [restore]);
  return <Story />;
};

/** The start screen the app opens on for now: what a session offers, the
 * court and tracker status, and Start session. */
export const BasicStart: Story = {
  args: { startScreen: "basic" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(await canvas.findByText("Tracker online")).toBeVisible();
    await expect(canvas.getByText("Court calibrated (1920x1080)")).toBeVisible();
    await expect(canvas.getByRole("button", { name: /Start session/ })).toBeEnabled();
  },
};

/** The basic start screen with no court on file and the tracker down. */
export const BasicStartNotReady: Story = {
  args: { startScreen: "basic", courtCalibrated: false, sidecar: "offline" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(await canvas.findByText(/Tracker offline/)).toBeVisible();
    await expect(canvas.getByText(/Court not set up/)).toBeVisible();
  },
};

/** Start session from the basic start screen: a live game, court setup first. */
export const BasicStartSession: Story = {
  args: { startScreen: "basic" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("button", { name: /Start session/ }));
    await expect(await canvas.findByRole("button", { name: "Confirm court (6 anchored)" })).toBeVisible();
  },
};

/** Settings in the apps: no browser-only sections, and the tracker URL (a
 * phone reaches the dev tracker on a Mac by its LAN name). */
export const AppSettings: Story = {
  args: { startScreen: "basic", appHost: true },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("button", { name: "Open kiosk settings" }));
    const url = await canvas.findByRole("textbox", { name: "Tracker server URL" });
    await waitFor(() => expect(url).toHaveValue("http://localhost:3004"));
    await expect(canvas.queryByText("PROCESSING MODE")).toBeNull();
    await userEvent.clear(url);
    await userEvent.type(url, "http://my-mac.local:3004");
    await userEvent.click(canvas.getByRole("button", { name: "Save" }));
    await expect(await canvas.findByText("Saved")).toBeVisible();
  },
};

/** The apps at first launch: may court stills and contact crops leave the
 * device? Not now leaves them on it, and Settings → Privacy shows the answer. */
export const AppConsent: Story = {
  args: { startScreen: "basic", appHost: true, consent: "unasked" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(await canvas.findByRole("dialog", { name: "Help improve ball tracking?" })).toBeVisible();
    await userEvent.click(canvas.getByRole("button", { name: "Not now" }));
    await waitFor(() => expect(canvas.queryByRole("dialog", { name: "Help improve ball tracking?" })).toBeNull());
    await userEvent.click(await canvas.findByRole("button", { name: "Open kiosk settings" }));
    const send = await canvas.findByRole("switch", { name: /Send training images/ });
    await expect(send).toHaveAttribute("aria-checked", "false");
  },
};

/** Allowed at first launch: the switch in Settings → Privacy is on. */
export const AppConsentAllowed: Story = {
  args: { startScreen: "basic", appHost: true, consent: "unasked" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(await canvas.findByRole("button", { name: "Allow" }));
    await userEvent.click(await canvas.findByRole("button", { name: "Open kiosk settings" }));
    const send = await canvas.findByRole("switch", { name: /Send training images/ });
    await expect(send).toHaveAttribute("aria-checked", "true");
  },
};

/** Settings → Privacy and About in the apps: the answer changes both ways,
 * and the version, licences and privacy policy are a tap away. */
export const AppPrivacyAndAbout: Story = {
  args: { startScreen: "basic", appHost: true },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("button", { name: "Open kiosk settings" }));
    const send = await canvas.findByRole("switch", { name: /Send training images/ });
    await waitFor(() => expect(send).toHaveAttribute("aria-checked", "true"));
    await userEvent.click(send);
    await waitFor(() => expect(send).toHaveAttribute("aria-checked", "false"));
    await userEvent.click(send);
    await waitFor(() => expect(send).toHaveAttribute("aria-checked", "true"));
    await expect(await canvas.findByText("Version 1.0.0 (42)")).toBeVisible();
    await expect(canvas.getByRole("button", { name: "Licences" })).toBeVisible();
    await expect(canvas.getAllByRole("button", { name: "Privacy policy" }).length).toBeGreaterThan(0);
  },
};

/** Court setup in the apps: the host shows the feed itself (a native layer
 * under the page), so setup works on the host's still of the camera — shown
 * where the feed is, its court suggested by the detector, confirmed through
 * the host. */
export const AppCourtSetup: Story = {
  args: { startScreen: "basic", appHost: true, nativePreview: true, courtCalibrated: false, sidecar: "suggests" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("button", { name: /Start session/ }));
    await expect(await canvas.findByText(/Suggested court: 12 of 14/, {}, { timeout: 15000 })).toBeVisible();
    const still = canvasElement.querySelector('img[src^="data:image/jpeg"]');
    await expect(still).not.toBeNull();
    await expect(canvas.queryByText("Capturing the frame…")).toBeNull();
  },
};

/** A saved video as the session's camera: its own court setup (the kiosk
 * camera's court stays), the buffer filling as it plays in real time, and the
 * session staying open with clipping once it has played out. */
export const SavedVideoSession: Story = {
  args: { startScreen: "basic", savedVideo: true },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("button", { name: /Play a saved video/ }));
    // No court on file for this video: setup opens empty (the camera's court is not offered).
    await userEvent.click(await canvas.findByRole("button", { name: "Skip" }, { timeout: 15000 }));
    await expect(await canvas.findByText("rally.mp4")).toBeVisible();
    await expect(await canvas.findByText("VIDEO ENDED", {}, { timeout: 20000 })).toBeVisible();
    const clip = canvas.getByRole("button", { name: "Clip rally" });
    await waitFor(() => expect(clip).toBeEnabled(), { timeout: 5000 });
    await userEvent.click(clip);
    await expect(await canvas.findByRole("button", { name: /^Clips: 1\b/ }, { timeout: 15000 })).toBeVisible();
  },
};

/** A saved video's playback: a tap on the picture brings up its bar (the
 * scrub bar over the whole video, play/pause, a frame back and on) in the clip
 * shelf's place; untouched, it goes again. Paused with the bar away, a pill
 * says so and plays on. A seek carries the session on from there. */
export const SavedVideoControls: Story = {
  args: { startScreen: "basic", savedVideo: true },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    const bar = () => canvas.queryByRole("group", { name: "Video playback" });
    const tapPicture = async () => {
      const picture = canvasElement.querySelector("section > div.touch-none");
      await expect(picture).not.toBeNull();
      await userEvent.click(picture as HTMLElement);
      return canvas.findByRole("group", { name: "Video playback" });
    };
    await userEvent.click(canvas.getByRole("button", { name: /Play a saved video/ }));
    await userEvent.click(await canvas.findByRole("button", { name: "Skip" }, { timeout: 15000 }));
    await expect(await canvas.findByText("rally.mp4")).toBeVisible();
    let controls = await tapPicture();
    // Back to the start (5 s a key), a frame on, then play.
    const position = within(controls).getByRole("slider", { name: "Video position" });
    position.focus();
    await userEvent.keyboard("{ArrowLeft}{ArrowLeft}");
    await waitFor(() => expect(Number(position.getAttribute("aria-valuenow"))).toBeLessThan(1));
    await userEvent.click(within(controls).getByRole("button", { name: "Next frame" }));
    await userEvent.click(await within(controls).findByRole("button", { name: "Play" }));
    await expect(await within(controls).findByRole("button", { name: "Pause" })).toBeVisible();
    // Untouched, the bar goes and the clip shelf's place is free again.
    await waitFor(() => expect(bar()).toBeNull(), { timeout: 6000 });
    controls = await tapPicture();
    await userEvent.click(within(controls).getByRole("button", { name: "Pause" }));
    await waitFor(() => expect(bar()).toBeNull(), { timeout: 6000 });
    await expect(canvas.getByText(/^Paused \d+:\d\d$/)).toBeVisible();
    await userEvent.click(canvas.getByRole("button", { name: "Play" }));
    await waitFor(() => expect(canvas.queryByText(/^Paused/)).toBeNull());
  },
};

/** The full start screen: a live game with the two actions available while playing. */
export const LiveSetup: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(canvas.getByRole("tab", { name: "Live game" })).toHaveAttribute("aria-selected", "true");
    await expect(canvas.getByRole("button", { name: /Start live session/ })).toBeVisible();
  },
};

/** YouTube streaming switched on before starting. */
export const StreamingOn: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    const toggle = canvas.getByRole("switch", { name: /Stream on YouTube/ });
    await userEvent.click(toggle);
    await expect(toggle).toHaveAttribute("aria-checked", "true");
  },
};

/** The Analysis tab with serve speed picked. */
export const AnalysisSetup: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("tab", { name: "Analysis" }));
    const serve = canvas.getByRole("button", { name: /Serve speed analysis/ });
    await userEvent.click(serve);
    await expect(serve).toHaveAttribute("aria-pressed", "true");
  },
};

/** Settings with camera access granted: the connected cameras by name, the
 * processing mode, and test mode. */
export const Settings: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("button", { name: "Open kiosk settings" }));
    await expect(await canvas.findByText("Logitech BRIO (046d:085e)")).toBeVisible();
    await expect(canvas.getByText("OBSBOT Tail Air (3564:fef8)")).toBeVisible();
  },
};

/** Before camera permission is granted the browser hides device names, so
 * the picker falls back to numbered cameras. */
export const SettingsBeforePermission: Story = {
  args: { camera: "denied" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("button", { name: "Open kiosk settings" }));
    await expect(await canvas.findByText("Camera 1")).toBeVisible();
  },
};

/** No camera connected at all. */
export const SettingsNoCamera: Story = {
  args: { camera: "absent" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("button", { name: "Open kiosk settings" }));
    await expect(await canvas.findByText(/No cameras detected/)).toBeVisible();
  },
};

/** Camera permission denied: starting a session only raises a notice. */
export const CameraDenied: Story = {
  args: { camera: "denied" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await expect(await canvas.findByRole("status")).toHaveTextContent(/Camera unavailable/);
  },
};

/** Starting a live session opens court setup over the feed, prefilled with
 * the calibration on file. */
export const CourtSetupOnStart: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await expect(await canvas.findByRole("button", { name: "Confirm court (6 anchored)" })).toBeVisible();
  },
};

/** The live session after court setup: the feed fills the screen under the
 * HUD, and the control bar floats over it while the rolling buffer fills. */
export const LiveSession: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await userEvent.click(await canvas.findByRole("button", { name: "Skip" }));
    await expect(await canvas.findByRole("navigation", { name: "Live session controls" })).toBeVisible();
    // The actions unlock once the buffer holds a couple of seconds.
    const clip = canvas.getByRole("button", { name: "Clip rally" });
    await waitFor(() => expect(clip).toBeEnabled(), { timeout: 15000 });
  },
};

/** "Clip rally" once the buffer holds a couple of seconds: the clip is muxed
 * on the device from the synthetic feed and counted on the one clip counter;
 * its list opens it, sliding its playback up with Save, Delete and Done. */
export const RallyClipReview: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await userEvent.click(await canvas.findByRole("button", { name: "Skip" }));
    const clip = canvas.getByRole("button", { name: "Clip rally" });
    await waitFor(() => expect(clip).toBeEnabled(), { timeout: 15000 });
    await userEvent.click(clip);
    await userEvent.click(await canvas.findByRole("button", { name: /^Clips: 1\b/ }, { timeout: 15000 }));
    const list = await canvas.findByRole("dialog", { name: "Clips" });
    await userEvent.click(within(list).getByRole("button", { name: /^Manual clip, \d+ seconds$/ }));
    const playback = await canvas.findByRole("dialog", { name: "Clip playback" });
    await expect(within(playback).getByRole("button", { name: /Delete/ })).toBeVisible();
  },
};

/** The tracker streams through a live game: each rally it ends is cut from
 * the buffer and analysed in the background (the live view lists none);
 * between rallies Check call opens the last one on its last bounce, with the
 * rallies to switch between. The stand-in tracker follows the synthetic
 * camera's rally loop. */
export const CheckCallBounce: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await userEvent.click(await canvas.findByRole("button", { name: "Skip" }));
    // A rally has ended and none is in play: Check call opens its review.
    await waitFor(
      () => expect(canvas.getByRole("button", { name: "Check call" })).toHaveAttribute("title", "Opens the last rally"),
      { timeout: 40000 },
    );
    await expect(canvas.queryByText("Bounces")).toBeNull();
    await userEvent.click(canvas.getByRole("button", { name: "Check call" }));
    const review = await canvas.findByRole("dialog", { name: "Check call review" });
    await expect(within(review).getByRole("heading", { name: /^Bounce \d+ · \d\d:\d\d:\d\d$/ })).toBeVisible();
    await expect(within(review).getByText(/Rally \d+ \(latest\)/)).toBeVisible();
    // Opens paused on the rally's last bounce, looping around it.
    await expect(within(review).getByRole("button", { name: "Play" })).toBeVisible();
    await expect(within(review).getByRole("button", { name: /^Loop/ })).toHaveAttribute("aria-pressed", "true");
  },
};

/** Auto-Rallies, every rally: each rally is held from its start as it plays
 * and becomes a clip when it ends (the hot ones marked red); one counter over
 * the video counts every clip and opens their list. End session asks first
 * while clips are not exported: Review & export opens the review screen over
 * the live view (delete with undo, back to live — nothing joined until
 * exported), End and delete ends it. */
export const AutoRallies: Story = {
  args: { autoRallies: "every" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await userEvent.click(await canvas.findByRole("button", { name: "Skip" }));
    await userEvent.click(await canvas.findByRole("button", { name: /^Clips: 1\b/ }, { timeout: 40000 }));
    const list = await canvas.findByRole("dialog", { name: "Clips" });
    await userEvent.click(within(list).getByRole("button", { name: /^(Hot rally|Rally) clip/ }));
    const playback = await canvas.findByRole("dialog", { name: "Clip playback" }, { timeout: 15000 });
    await expect(within(playback).getByText("RALLY CLIP")).toBeVisible();
    await userEvent.click(within(playback).getByRole("button", { name: "Done" }));
    await waitFor(() => expect(canvas.queryByRole("dialog", { name: "Clip playback" })).toBeNull());
    await userEvent.click(within(list).getByRole("button", { name: "Close" }));
    await userEvent.click(canvas.getByRole("button", { name: "End session" }));
    const ask = await canvas.findByRole("alertdialog", { name: "End session?" });
    await userEvent.click(within(ask).getByRole("button", { name: "Review & export clips" }));
    await expect(await canvas.findByRole("heading", { name: "Review clips" })).toBeVisible();
    await expect(canvas.queryByRole("dialog", { name: "Save as one video" })).toBeNull();
    await userEvent.click(canvas.getByRole("button", { name: "Delete clip 1" }));
    await expect(await canvas.findByText("Clip deleted")).toBeVisible();
    await userEvent.click(canvas.getByRole("button", { name: "Undo" }));
    await expect(await canvas.findByRole("button", { name: "Delete clip 1" })).toBeVisible();
    await userEvent.click(canvas.getByRole("button", { name: "Back to live" }));
    await waitFor(() => expect(canvas.queryByRole("heading", { name: "Review clips" })).toBeNull());
    await userEvent.click(canvas.getByRole("button", { name: "End session" }));
    const again = await canvas.findByRole("alertdialog", { name: "End session?" });
    await userEvent.click(within(again).getByRole("button", { name: "End and delete clips" }));
    await expect(await canvas.findByText("Live session ended")).toBeVisible();
  },
};

/** The clip list goes on to the review screen, where Export clips joins them
 * (all, or only the hot ones) in the order they happened. */
export const ReviewClips: Story = {
  args: { autoRallies: "every" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await userEvent.click(await canvas.findByRole("button", { name: "Skip" }));
    await userEvent.click(await canvas.findByRole("button", { name: /^Clips: 1\b/ }, { timeout: 40000 }));
    const list = await canvas.findByRole("dialog", { name: "Clips" });
    await userEvent.click(within(list).getByRole("button", { name: "Review Clips" }));
    await expect(await canvas.findByRole("heading", { name: "Review clips" })).toBeVisible();
    await expect(canvas.getByText(/1 not exported/)).toBeVisible();
    await userEvent.click(canvas.getByRole("button", { name: "Export clips" }));
    const sheet = await canvas.findByRole("dialog", { name: "Save as one video" });
    await expect(within(sheet).getByRole("radio", { name: /All clips/ })).toBeChecked();
  },
};

/** The live camera controls: lens, resolution and frame rate (up to what the
 * camera offers — 1080p by default), zoom within the lens, and the focus /
 * exposure lock. The lock keeps the camera; another lens, zoom or frame size
 * is another camera, so court setup opens over it as at a session's start
 * (and the new mode shows once it is skipped or confirmed). */
export const CameraControls: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await userEvent.click(await canvas.findByRole("button", { name: "Skip" }));
    await userEvent.click(await canvas.findByRole("button", { name: "Camera controls" }));
    let sheet = await canvas.findByRole("dialog", { name: "Camera" });
    await expect(within(sheet).getByRole("button", { name: "1080p · 30 fps" })).toHaveAttribute("aria-pressed", "true");
    await userEvent.click(within(sheet).getByRole("button", { name: /Lock on the court/ }));
    await waitFor(() => expect(within(sheet).getByRole("button", { name: /Locked on the court/ })).toBeVisible(), { timeout: 5000 });
    await userEvent.click(within(sheet).getByRole("button", { name: "4K · 60 fps" }));
    await userEvent.click(await canvas.findByRole("button", { name: "Skip" }, { timeout: 15000 }));
    await userEvent.click(await canvas.findByRole("button", { name: "Camera controls" }));
    sheet = await canvas.findByRole("dialog", { name: "Camera" });
    await expect(within(sheet).getByRole("button", { name: "4K · 60 fps" })).toHaveAttribute("aria-pressed", "true");
    await userEvent.click(within(sheet).getByRole("button", { name: "2×" }));
    await expect(await canvas.findByRole("button", { name: "Skip" }, { timeout: 15000 })).toBeVisible();
  },
};

/** Another camera (here a USB camera picked in the live sheet) opens court
 * setup over its feed, as a session's start does. */
export const CameraSwitchCalibrates: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await userEvent.click(await canvas.findByRole("button", { name: "Skip" }));
    await userEvent.click(await canvas.findByRole("button", { name: "Camera controls" }));
    const sheet = await canvas.findByRole("dialog", { name: "Camera" });
    await userEvent.click(within(sheet).getByRole("button", { name: /OBSBOT/ }));
    await expect(await canvas.findByRole("button", { name: "Skip" }, { timeout: 15000 })).toBeVisible();
    await expect(canvas.queryByRole("dialog", { name: "Camera" })).toBeNull();
  },
};

/** On a phone the camera moves with the device: its court lasts the session
 * (a new session sets it up afresh, from the court detector), and when the
 * device is moved mid-game the court is dropped and set up again. */
export const PhoneMoved: Story = {
  args: { startScreen: "basic", appHost: true, deviceMoves: true },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("button", { name: /Start session/ }));
    // No court is restored for a built-in camera: setup starts empty.
    await expect(await canvas.findByRole("button", { name: "Skip" }, { timeout: 15000 })).toBeVisible();
    await expect(canvas.queryByRole("button", { name: /Confirm court \(6 anchored\)/ })).toBeNull();
    await userEvent.click(canvas.getByRole("button", { name: "Skip" }));
    await expect(await canvas.findByText("The camera moved — set the court again", {}, { timeout: 5000 })).toBeVisible();
    await expect(await canvas.findByRole("button", { name: "Skip" })).toBeVisible();
  },
};

/** Streaming on: the HUD shows LIVE, and STREAM QR opens the viewer code. */
export const LiveSessionStreaming: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("switch", { name: /Stream on YouTube/ }));
    await startLive(canvas);
    await userEvent.click(await canvas.findByRole("button", { name: "Skip" }));
    await userEvent.click(await canvas.findByRole("button", { name: "Show stream QR code" }));
    await expect(await canvas.findByText("Scan to watch")).toBeVisible();
  },
};

/** Test mode: no camera; the placeholder court stands in, clipping is off
 * and Challenge runs on the sidecar's fixed test clip. */
export const TestModeSession: Story = {
  args: { testMode: true },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await expect(await canvas.findByText("CLIPPING UNAVAILABLE")).toBeVisible();
    await expect(canvas.getByRole("button", { name: "Check call" })).toBeEnabled();
  },
};

/** A Challenge review: the clip with the shot paths and ground bounces the
 * sidecar found, a marker per bounce on the timeline (tap one to replay it),
 * Zoom and Overlay above the bar. The clip is the synthetic rally encoded on
 * the fly; the bounces are fixture data. */
export const ChallengeReview: Story = {
  args: { testMode: true },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await userEvent.click(await canvas.findByRole("button", { name: "Check call" }));
    const marker = await canvas.findByRole("button", { name: /^Replay bounce 3 at/ }, { timeout: 25000 });
    await userEvent.click(marker);
    await expect(marker).toHaveAttribute("aria-pressed", "true");
    await expect(canvas.getByRole("heading", { name: /^Bounce 3 · / })).toBeVisible();
    await userEvent.click(canvas.getByRole("button", { name: "Zoom" }));
    await expect(canvas.getByRole("button", { name: "Zoom" })).toHaveAttribute("aria-pressed", "true");
  },
};

/** A Challenge from the live buffer with the sidecar not running: the
 * buffered clip is still there to review, with the reason analysis failed. */
export const ChallengeSidecarOffline: Story = {
  args: { sidecar: "offline" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await userEvent.click(await canvas.findByRole("button", { name: "Skip" }));
    const challenge = canvas.getByRole("button", { name: "Check call" });
    await waitFor(() => expect(challenge).toBeEnabled(), { timeout: 15000 });
    await userEvent.click(challenge);
    await expect(
      await canvas.findByText("dinkhunt server unreachable at http://localhost:3003", {}, { timeout: 20000 }),
    ).toBeVisible();
  },
};

/** The sidecar analyzed the clip and found no bounces. */
export const ChallengeNoBounces: Story = {
  args: { testMode: true, sidecar: "noBounces" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await userEvent.click(await canvas.findByRole("button", { name: "Check call" }));
    await expect(
      await canvas.findByText("No ground bounces were detected in the buffered footage.", {}, { timeout: 25000 }),
    ).toBeVisible();
  },
};

/** Test mode without test_challenge.mov on the sidecar: a notice, and the
 * session carries on. */
export const ChallengeTestClipMissing: Story = {
  args: { testMode: true, sidecar: "noTestClip" },
  decorators: [muteTestClipLog],
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startLive(canvas);
    await userEvent.click(await canvas.findByRole("button", { name: "Check call" }));
    await expect(await canvas.findByRole("status")).toHaveTextContent(/Test clip not found/);
  },
};

/** An analysis capture running: the feed with the mode's hint and End & analyze. */
export const AnalysisCapture: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startAnalysis(canvas, /Drop shot analysis/);
    await expect(canvas.getByRole("button", { name: /End & analyze/ })).toBeVisible();
  },
};

/** The drop shot result (still a design mock in the component). */
export const DropShotResult: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startAnalysis(canvas, /Drop shot analysis/);
    await userEvent.click(canvas.getByRole("button", { name: /End & analyze/ }));
    await expect(await canvas.findByText("Drop shot placement", {}, { timeout: 5000 })).toBeVisible();
  },
};

/** The serve speed result (still a design mock in the component). */
export const ServeSpeedResult: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await startAnalysis(canvas, /Serve speed analysis/);
    await userEvent.click(canvas.getByRole("button", { name: /End & analyze/ }));
    await expect(await canvas.findByText("Serve detected", {}, { timeout: 5000 })).toBeVisible();
    await waitFor(() => expect(canvas.getByText("42.8")).toBeVisible());
  },
};
