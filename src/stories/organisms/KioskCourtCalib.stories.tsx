import type { Meta, StoryObj } from "@storybook/react-vite";
import { expect, fireEvent, fn, userEvent, waitFor, within } from "storybook/test";
import { make as KioskCourtCalibStory } from "./KioskCourtCalibStory.gen";
import { must } from "../support";
// @ts-expect-error compiled ReScript, no types
import * as Court from "../../lib/kiosk/KioskCourt.re.mjs";

// The kiosk's court-setup overlay: four points are picked on the court diagram
// and tapped in the picture, the court appears with every point a reticle to
// drag onto its painted mark, the wireframe re-fits live, and Confirm sends the
// anchors to the analysis sidecar to solve the camera pose. The feed here is a
// synthetic court camera (a canvas stream; no real camera) and the sidecar is
// a stand-in, so Confirm never reaches a real localhost:3003. Anchors come
// from localStorage, as they do after a confirmed setup.
const meta = {
  title: "Organisms/KioskCourtCalib",
  component: KioskCourtCalibStory,
  parameters: { layout: "fullscreen" },
  argTypes: {
    anchors: { control: "inline-radio", options: ["none", "wholeCourt", "kitchenOnly"] },
    sidecar: { control: "inline-radio", options: ["online", "offline", "rejectsCourt", "suggests"] },
  },
  args: { anchors: "none", sidecar: "online", onDone: fn() },
} satisfies Meta<typeof KioskCourtCalibStory>;

export default meta;
type Story = StoryObj<typeof meta>;

// The overlay's SVG works in native 1080p pixels over the letterboxed video.
const toClient = (svg: Element, x: number, y: number) => {
  const r = svg.getBoundingClientRect();
  const s = Math.min(r.width / 1920, r.height / 1080);
  return { clientX: r.left + (r.width - 1920 * s) / 2 + x * s, clientY: r.top + (r.height - 1080 * s) / 2 + y * s };
};

// A reticle's invisible touch target, found through its label ("FAR L").
const reticle = async (root: HTMLElement, label: string) =>
  waitFor(() => {
    // A label may carry a state suffix ("NET R ?" restored, "NET R HIDDEN").
    const text = [...root.querySelectorAll("svg text")].find(
      (t) => t.textContent === label || t.textContent?.startsWith(label + " "),
    );
    const target = text?.parentElement?.querySelector("circle.cursor-grab");
    if (!target) throw new Error(`no reticle ${label}`);
    return target;
  });

// A reticle's centre on screen (where its point is).
const reticleCentre = (target: Element) => {
  const box = target.getBoundingClientRect();
  return { clientX: box.x + box.width / 2, clientY: box.y + box.height / 2 };
};

// Where the synthetic court camera (StoryFixturesServices.baselineCamera)
// paints a landmark, in native px.
const painted = (name: string): [number, number] => {
  const hw = 3.05, hl = 6.705;
  const h = Court.solveHomography([
    [[-hw, hl], [380, 1010]],
    [[hw, hl], [1540, 1010]],
    [[hw, -hl], [1185, 318]],
    [[-hw, -hl], [735, 318]],
  ]);
  return must(Court.projectVisible(h, Court.worldOf(name)), `landmark ${name}`);
};

// Tap to place: pick a point on the court diagram (or take the one offered),
// then tap the picture at (x, y) native px.
const pick = async (root: HTMLElement, label: string) => {
  const diagram = await within(root).findByRole("group", { name: "Court diagram" });
  await userEvent.click(within(diagram).getByRole("button", { name: label }));
};
const tapPicture = (root: HTMLElement, x: number, y: number) => {
  const svg = must(root.querySelector("svg"), "calibration overlay");
  fireEvent.pointerDown(svg, toClient(svg, x, y));
  fireEvent.pointerUp(must(svg.parentElement, "overlay surface"));
};
const place = async (root: HTMLElement, label: string, name: string, off: [number, number] = [0, 0]) => {
  await pick(root, label);
  const [x, y] = painted(name);
  tapPicture(root, x + off[0], y + off[1]);
};

// A drag moves the point by the finger's travel: pressed on the point, let go
// over (x, y).
const drag = async (root: HTMLElement, label: string, x: number, y: number) => {
  const target = await reticle(root, label);
  const svg = must(root.querySelector("svg"), "calibration overlay");
  const surface = must(svg.parentElement, "overlay surface");
  fireEvent.pointerDown(target, reticleCentre(target));
  fireEvent.pointerMove(surface, toClient(svg, x, y));
  fireEvent.pointerUp(surface);
};

/** A tap selects a placed corner without moving it — even off-centre on its
 * touch target and with the finger wobbling a few pixels; a mark comes off
 * with Reset (or ⌫), and the point is back on the diagram to place. */
export const TapAndRemove: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    const svg = must(canvasElement.querySelector("svg"), "calibration overlay");
    const surface = must(svg.parentElement, "overlay surface");
    await place(canvasElement, "FAR L", "far_baseline_left");
    await expect(await canvas.findByRole("button", { name: "Anchor 3 more" })).toBeDisabled();
    const target = await reticle(canvasElement, "FAR L");
    const before = { x: target.getAttribute("cx"), y: target.getAttribute("cy") };
    const at = reticleCentre(target);
    fireEvent.pointerDown(target, { clientX: at.clientX + 14, clientY: at.clientY - 10 });
    fireEvent.pointerMove(surface, { clientX: at.clientX + 17, clientY: at.clientY - 7 });
    fireEvent.pointerUp(surface);
    const after = await reticle(canvasElement, "FAR L");
    await expect({ x: after.getAttribute("cx"), y: after.getAttribute("cy") }).toEqual(before);
    await userEvent.click(await canvas.findByRole("button", { name: /^Reset/ }));
    await expect(await canvas.findByRole("button", { name: "Anchor 4 more" })).toBeInTheDocument();
    await place(canvasElement, "FAR L", "far_baseline_left");
    await expect(await canvas.findByRole("button", { name: "Anchor 3 more" })).toBeInTheDocument();
    fireEvent.pointerDown(await reticle(canvasElement, "FAR L"));
    fireEvent.pointerUp(surface);
    await userEvent.keyboard("{Backspace}");
    await expect(await canvas.findByRole("button", { name: "Anchor 4 more" })).toBeInTheDocument();
  },
};

/** First setup: no court is drawn over the picture. The court diagram offers
 * a point (any other may be picked); Confirm needs four. */
export const FirstSetup: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(canvas.getByRole("button", { name: "Anchor 4 more" })).toBeDisabled();
    const diagram = await canvas.findByRole("group", { name: "Court diagram" });
    await expect(within(diagram).getByRole("button", { name: "FAR L" })).toHaveAttribute("aria-pressed", "true");
    await expect(canvasElement.querySelector("circle.cursor-grab")).toBeNull();
    await pick(canvasElement, "NK C");
    await expect(within(diagram).getByRole("button", { name: "NK C" })).toHaveAttribute("aria-pressed", "true");
  },
};

/** Tap to place: four points, each tapped roughly where it is in the picture
 * (the diagram offers the next one after each tap), bring up the fitted court
 * — every landmark a reticle to drag — and the diagram goes. */
export const TapToPlace: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await canvas.findByRole("group", { name: "Court diagram" });
    const rough: [string, [number, number]][] = [
      ["far_baseline_left", [9, -6]],
      ["far_baseline_right", [-7, 8]],
      ["near_kitchen_right", [12, 5]],
    ];
    for (const [name, [dx, dy]] of rough) {
      const [x, y] = painted(name);
      tapPicture(canvasElement, x + dx, y + dy);
    }
    await expect(await canvas.findByRole("button", { name: "Anchor 1 more" })).toBeDisabled();
    await place(canvasElement, "NEAR L", "near_baseline_left", [-10, -4]);
    await expect(await canvas.findByRole("button", { name: "Confirm court (4 anchored)" })).toBeEnabled();
    await expect(canvas.queryByRole("group", { name: "Court diagram" })).toBeNull();
    // The rest ride the fit, near their painted marks.
    const net = await reticle(canvasElement, "NET R");
    const [nx, ny] = painted("net_right");
    await expect(Math.hypot(Number(net.getAttribute("cx")) - nx, Number(net.getAttribute("cy")) - ny)).toBeLessThan(30);
  },
};

/** A tap may go on as a drag: the point follows the finger's travel from
 * where it was put, and a placed point drags as before. */
export const DraggingHandles: Story = {
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await canvas.findByRole("group", { name: "Court diagram" });
    const svg = must(canvasElement.querySelector("svg"), "calibration overlay");
    const surface = must(svg.parentElement, "overlay surface");
    fireEvent.pointerDown(svg, toClient(svg, 700, 300));
    fireEvent.pointerMove(surface, toClient(svg, 735, 318));
    fireEvent.pointerUp(surface);
    const far = await reticle(canvasElement, "FAR L");
    await expect(Number(far.getAttribute("cx"))).toBeCloseTo(735, 0);
    await place(canvasElement, "FAR R", "far_baseline_right", [20, 20]);
    await drag(canvasElement, "FAR R", 1185, 318);
    await expect(await canvas.findByRole("button", { name: "Anchor 2 more" })).toBeDisabled();
    await expect(canvas.getByRole("button", { name: "Close magnifier" })).toBeVisible();
  },
};

/** A calibration on file (six anchors): the fit sits on the painted court,
 * the dashed box is the analysis region Challenge clips are cropped to, and
 * Confirm solves the pose (answered by the stand-in sidecar). */
export const WholeCourtAnchored: Story = {
  args: { anchors: "wholeCourt" },
  play: async ({ canvasElement, args }) => {
    const canvas = within(canvasElement);
    await expect(canvas.getByText("ANALYSIS REGION")).toBeInTheDocument();
    await userEvent.click(canvas.getByRole("button", { name: "Confirm court (6 anchored)" }));
    await waitFor(() => expect(args.onDone).toHaveBeenCalledTimes(1));
  },
};

/** Restored corners (the last confirmation) are unverified: each reads " ?"
 * until it is kept or dragged.  Keep vouches for it where it stands; Hidden
 * marks a corner a player covers; Confirm sends every corner's state. */
export const RestoredCorners: Story = {
  args: { anchors: "wholeCourt" },
  play: async ({ canvasElement, args }) => {
    const canvas = within(canvasElement);
    const labelOf = async (name: string) =>
      (await reticle(canvasElement, name)).parentElement?.querySelector("text")?.textContent;
    await waitFor(async () => expect(await labelOf("NET R")).toBe("NET R ?"));
    await expect(await canvas.findByText(/restored from last time/)).toBeInTheDocument();
    const sent: string[] = [];
    const prior = window.fetch;
    window.fetch = (input, init) => {
      if (typeof init?.body === "string") sent.push(init.body);
      return prior(input, init);
    };
    try {
      const surface = must(must(canvasElement.querySelector("svg"), "calibration overlay").parentElement, "overlay surface");
      fireEvent.pointerDown(await reticle(canvasElement, "NET R"));
      fireEvent.pointerUp(surface);
      await userEvent.click(await canvas.findByRole("button", { name: /^Keep/ }));
      await waitFor(async () => expect(await labelOf("NET R")).toBe("NET R"));
      await userEvent.click(await canvas.findByRole("button", { name: /^Hidden/ }));
      await waitFor(async () => expect(await labelOf("NET R")).toBe("NET R HIDDEN"));
      await userEvent.click(await canvas.findByRole("button", { name: /^Hidden/ }));
      await waitFor(async () => expect(await labelOf("NET R")).toBe("NET R"));
      await userEvent.click(await canvas.findByRole("button", { name: /^Hidden/ }));
      // A drag places a restored corner now.
      const svg = must(canvasElement.querySelector("svg"), "calibration overlay");
      const far = await reticle(canvasElement, "FAR L");
      const box = far.getBoundingClientRect();
      fireEvent.pointerDown(far, { clientX: box.x + box.width / 2, clientY: box.y + box.height / 2 });
      fireEvent.pointerMove(surface, { clientX: box.x + box.width / 2 + 12, clientY: box.y + box.height / 2 + 9 });
      fireEvent.pointerUp(surface);
      await waitFor(async () => expect(await labelOf("FAR L")).toBe("FAR L"));
      void svg;
      await userEvent.click(canvas.getByRole("button", { name: /^Confirm court/ }));
      await waitFor(() => expect(args.onDone).toHaveBeenCalledTimes(1));
    } finally {
      window.fetch = prior;
    }
    const confirm = sent.map((b) => JSON.parse(b)).find((b) => String(b.query).includes("setKioskCourt"));
    const corners: { name: string; state?: string }[] = must(confirm, "setKioskCourt request").variables.c;
    const states = Object.fromEntries(corners.map((c) => [c.name, c.state]));
    await expect(states["net_right"]).toBe("occluded");
    await expect(states["far_baseline_left"]).toBe("anchored");
    await expect(Object.values(states).filter((s) => s === "restored").length).toBe(corners.length - 2);
  },
};

/** The screen opens with nothing restored and the court detector finds the
 * court: its points arrive as violet "AI" suggestions that must each be kept
 * or dragged, exactly like restored ones; Confirm reports the untouched ones
 * as `auto`. */
export const SuggestedCorners: Story = {
  args: { anchors: "none", sidecar: "suggests" },
  play: async ({ canvasElement, args }) => {
    const canvas = within(canvasElement);
    const labelOf = async (name: string) =>
      (await reticle(canvasElement, name)).parentElement?.querySelector("text")?.textContent;
    await waitFor(async () => expect(await labelOf("NET R")).toBe("NET R AI"), { timeout: 10000 });
    await expect(await canvas.findByText(/suggested by the court detector/)).toBeInTheDocument();
    await expect(await canvas.findByText(/Suggested court: 12 of 14/)).toBeInTheDocument();
    const sent: string[] = [];
    const prior = window.fetch;
    window.fetch = (input, init) => {
      if (typeof init?.body === "string") sent.push(init.body);
      return prior(input, init);
    };
    try {
      const surface = must(must(canvasElement.querySelector("svg"), "calibration overlay").parentElement, "overlay surface");
      fireEvent.pointerDown(await reticle(canvasElement, "NET R"));
      fireEvent.pointerUp(surface);
      await userEvent.click(await canvas.findByRole("button", { name: /^Keep/ }));
      await waitFor(async () => expect(await labelOf("NET R")).toBe("NET R"));
      const far = await reticle(canvasElement, "FAR L");
      const box = far.getBoundingClientRect();
      fireEvent.pointerDown(far, { clientX: box.x + box.width / 2, clientY: box.y + box.height / 2 });
      fireEvent.pointerMove(surface, { clientX: box.x + box.width / 2 + 12, clientY: box.y + box.height / 2 + 9 });
      fireEvent.pointerUp(surface);
      await waitFor(async () => expect(await labelOf("FAR L")).toBe("FAR L"));
      await userEvent.click(canvas.getByRole("button", { name: /^Confirm court/ }));
      await waitFor(() => expect(args.onDone).toHaveBeenCalledTimes(1));
    } finally {
      window.fetch = prior;
    }
    const confirm = sent.map((b) => JSON.parse(b)).find((b) => String(b.query).includes("setKioskCourt"));
    const corners: { name: string; state?: string }[] = must(confirm, "setKioskCourt request").variables.c;
    const states = Object.fromEntries(corners.map((c) => [c.name, c.state]));
    await expect(states["net_right"]).toBe("anchored");
    await expect(states["far_baseline_left"]).toBe("anchored");
    await expect(Object.values(states).filter((s) => s === "auto").length).toBe(corners.length - 2);
  },
};

/** A court is restored and its host still follows its marks (here to a row
 * near the top of the frame). Suggest replaces the court with the detector's:
 * its unchecked points stay where the detector put them — the host's marks
 * are the old court's, not theirs. */
export const SuggestOverRestored: Story = {
  args: { anchors: "wholeCourt", sidecar: "suggests", followsElsewhere: true },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    const svg = must(canvasElement.querySelector("svg"), "calibration overlay");
    const followedY = toClient(svg, 0, 150).clientY;
    const y = async (label: string) => reticleCentre(await reticle(canvasElement, label)).clientY;
    // The restored court goes where the host follows it.
    await waitFor(async () => expect(Math.abs((await y("FAR L")) - followedY)).toBeLessThan(2), { timeout: 10000 });
    await userEvent.click(canvas.getByRole("button", { name: "Suggest" }));
    await expect(await canvas.findByText(/Suggested court: 12 of 14/, undefined, { timeout: 10000 })).toBeInTheDocument();
    const suggestedY = toClient(svg, ...painted("far_baseline_left")).clientY;
    await waitFor(async () => expect(Math.abs((await y("FAR L")) - suggestedY)).toBeLessThan(12));
    // Stills keep coming with the old court's marks: the suggestion holds.
    await new Promise((done) => setTimeout(done, 1200));
    await expect(Math.abs((await y("FAR L")) - suggestedY)).toBeLessThan(12);
    await expect(Math.abs((await y("NEAR R")) - followedY)).toBeGreaterThan(40);
  },
};

/** Touching a reticle opens the magnifier: the live frame around the point,
 * pixelated, with the fitted lines and a crosshair; ± steps the zoom. */
export const Magnifier: Story = {
  args: { anchors: "wholeCourt" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    fireEvent.pointerDown(await reticle(canvasElement, "NET R"));
    fireEvent.pointerUp(must(must(canvasElement.querySelector("svg"), "calibration overlay").parentElement, "overlay surface"));
    await userEvent.click(await canvas.findByRole("button", { name: "Zoom in" }));
    await expect(await canvas.findByText(/×12/)).toBeVisible();
  },
};

// A reticle's centre in native px (its touch target sits on the point).
const centre = async (root: HTMLElement, label: string) => {
  const target = await reticle(root, label);
  return { x: Number(target.getAttribute("cx")), y: Number(target.getAttribute("cy")) };
};

// Selects a reticle the way a tap does, opening the magnifier on it.
const select = async (root: HTMLElement, label: string) => {
  const surface = must(must(root.querySelector("svg"), "calibration overlay").parentElement, "overlay surface");
  fireEvent.pointerDown(await reticle(root, label));
  fireEvent.pointerUp(surface);
};

// One tap on a loupe button (the arrows act on the press).
const tap = (button: HTMLElement) => {
  fireEvent.pointerDown(button);
  fireEvent.pointerUp(button);
};

/** The magnifier's arrows step the selected point by one native pixel (¼
 * with the quarter-pixel toggle), and the arrow keys do the same (⌥ for a
 * quarter): a nudged point is anchored, like a dragged one. */
export const NudgeArrows: Story = {
  args: { anchors: "wholeCourt" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    const labelOf = async (name: string) =>
      (await reticle(canvasElement, name)).parentElement?.querySelector("text")?.textContent;
    await select(canvasElement, "NET R");
    const start = await centre(canvasElement, "NET R");
    tap(await canvas.findByRole("button", { name: "Nudge right" }));
    await waitFor(async () => expect((await centre(canvasElement, "NET R")).x).toBeCloseTo(start.x + 1, 5));
    await expect(await labelOf("NET R")).toBe("NET R");
    await userEvent.click(canvas.getByRole("button", { name: "Quarter-pixel steps" }));
    tap(canvas.getByRole("button", { name: "Nudge down" }));
    await waitFor(async () => expect((await centre(canvasElement, "NET R")).y).toBeCloseTo(start.y + 0.25, 5));
    await userEvent.keyboard("{ArrowLeft}");
    await waitFor(async () => expect((await centre(canvasElement, "NET R")).x).toBeCloseTo(start.x, 5));
  },
};

/** Dragging inside the magnifier pans the frame under its crosshair: the
 * frame follows the finger, so the point moves the other way by the drag over
 * the zoom (16 screen px at ×8 = 2 native px). */
export const LoupeDrag: Story = {
  args: { anchors: "wholeCourt" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await select(canvasElement, "NET R");
    await canvas.findByRole("button", { name: "Close magnifier" });
    const start = await centre(canvasElement, "NET R");
    const loupe = must(canvasElement.querySelector("canvas")?.parentElement, "magnifier");
    fireEvent.pointerDown(loupe, { clientX: 100, clientY: 100 });
    fireEvent.pointerMove(loupe, { clientX: 116, clientY: 92 });
    fireEvent.pointerUp(loupe);
    await waitFor(async () => {
      const now = await centre(canvasElement, "NET R");
      expect(now.x).toBeCloseTo(start.x - 2, 5);
      expect(now.y).toBeCloseTo(start.y + 1, 5);
    });
  },
};

/** Only the kitchen corners anchored from a close camera: the fit throws the
 * near baseline behind the camera, and the overlay warns before Confirm. */
export const UnstableFit: Story = {
  args: { anchors: "kitchenOnly" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await expect(canvas.getByText(/Fit is unstable/)).toBeVisible();
    await expect(canvas.getByRole("button", { name: "Confirm court (4 anchored)" })).toBeEnabled();
  },
};

/** The sidecar solved the pose and rejected it: its message shows in red and
 * the overlay stays open. */
export const PoseRejected: Story = {
  args: { anchors: "wholeCourt", sidecar: "rejectsCourt" },
  play: async ({ canvasElement, args }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("button", { name: "Confirm court (6 anchored)" }));
    await expect(await canvas.findByText(/Pose solve failed/)).toBeVisible();
    await expect(args.onDone).not.toHaveBeenCalled();
  },
};

/** Nothing listening on :3003 (the sidecar isn't running). */
export const SidecarOffline: Story = {
  args: { anchors: "wholeCourt", sidecar: "offline" },
  play: async ({ canvasElement }) => {
    const canvas = within(canvasElement);
    await userEvent.click(canvas.getByRole("button", { name: "Confirm court (6 anchored)" }));
    await expect(await canvas.findByText("tails server unreachable at http://localhost:3003")).toBeVisible();
  },
};
