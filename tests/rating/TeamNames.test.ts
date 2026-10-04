// EventManager's team names: a team nobody has named is called after its
// players, and names are saved with the teams so they survive a reload.
import { describe, expect, it, vi } from "vitest";
import { autoName } from "../../src/components/organisms/TeamManagementModal.re.mjs";
import * as Persistence from "../../src/components/organisms/EventManagerPersistence.re.mjs";
import { makePlayer } from "../solver/fixtures";

// Node has no IndexedDB, so the store's persister reports every save as a
// storage failure. The in-memory store these tests read is unaffected.
// Hoisted above the imports: the persister starts as the module loads.
vi.hoisted(() => {
  vi.spyOn(console, "error").mockImplementation(() => undefined);
  vi.spyOn(console, "warn").mockImplementation(() => undefined);
});

describe("autoName", () => {
  it("joins first names", () => {
    expect(autoName(["Kenji Tanaka", "Yuki Sato"])).toBe("Kenji & Yuki");
  });

  it("lists three or more with commas", () => {
    expect(autoName(["Daniel Kim", "Sarah Johnson", "Tom Wilson"])).toBe("Daniel, Sarah & Tom");
  });

  it("adds a last initial when first names clash", () => {
    expect(autoName(["Kenji Tanaka", "Kenji Watanabe"])).toBe("Kenji T. & Kenji W.");
  });

  it("keeps single-word names whole", () => {
    expect(autoName(["はると", "Mei"])).toBe("はると & Mei");
    expect(autoName(["Kenji"])).toBe("Kenji");
    expect(autoName([])).toBe("");
  });
});

describe("saved team names", () => {
  const teams = [
    [makePlayer(0, { id: "p0" }), makePlayer(1, { id: "p1" })],
    [makePlayer(2, { id: "p2" }), makePlayer(3, { id: "p3" })],
  ];

  it("round-trips named and unnamed teams with the teams", () => {
    Persistence.saveTeams("event-names", teams, ["Night Owls", undefined]);
    expect(Persistence.loadTeams("event-names").map((team: { id: string }[]) => team.map((p) => p.id))).toEqual([
      ["p0", "p1"],
      ["p2", "p3"],
    ]);
    expect(Persistence.loadTeamNames("event-names")).toEqual(["Night Owls", undefined]);
  });

  it("keeps anti-team names apart from team names", () => {
    Persistence.saveAntiTeams("event-anti", teams.slice(0, 1), [undefined]);
    Persistence.saveTeams("event-anti", teams, ["A", "B"]);
    expect(Persistence.loadAntiTeamNames("event-anti")).toEqual([undefined]);
    expect(Persistence.loadTeamNames("event-anti")).toEqual(["A", "B"]);
  });

  it("loads teams saved before names were kept as unnamed", () => {
    Persistence.eventStore.setRow("eventState", "event-legacy", {
      teams: JSON.stringify([[]]),
    });
    expect(Persistence.loadTeamNames("event-legacy")).toEqual([]);
  });
});
