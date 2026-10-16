// The event manager's player numbers: by when each player joined, so a number
// stays put while ratings sync and RSVPs and walk-ins come and go. Matches
// carry snapshots of their players, so the numbers are put back on them for
// display.
import { describe, expect, it, vi } from "vitest";
import * as Numbers from "../../src/lib/rating/PlayerNumbers.re.mjs";
import * as Persistence from "../../src/components/organisms/EventManagerPersistence.re.mjs";
import { makePlayer, type Player } from "../solver/fixtures";

// Node has no IndexedDB, so the store's persister reports every save as a
// storage failure. The in-memory store these tests read is unaffected.
// Hoisted above the imports: the persister starts as the module loads.
vi.hoisted(() => {
  vi.spyOn(console, "error").mockImplementation(() => undefined);
  vi.spyOn(console, "warn").mockImplementation(() => undefined);
});

type JoinKey = { id: string; joinedAt?: number; rsvpId?: number };

const rsvp = (id: string, joinedAt?: number, rsvpId?: number): JoinKey => ({ id, joinedAt, rsvpId });
const guest = (id: string, joinedAt?: number): JoinKey => ({ id, joinedAt, rsvpId: undefined });

const assign = (rsvps: JoinKey[], guests: JoinKey[] = []): Record<string, number> =>
  Numbers.assign(rsvps, guests) as Record<string, number>;

describe("numbering by join order", () => {
  it("numbers RSVPs by join time, whatever order they arrive in", () => {
    expect(assign([rsvp("c", 300, 3), rsvp("a", 100, 1), rsvp("b", 200, 2)])).toEqual({ a: 1, b: 2, c: 3 });
  });

  it("breaks a tie on join time by rsvpId", () => {
    expect(assign([rsvp("late", 100, 9), rsvp("early", 100, 4), rsvp("first", 50, 12)])).toEqual({
      first: 1,
      early: 2,
      late: 3,
    });
  });

  it("keeps the connection's order when RSVPs carry no times", () => {
    expect(assign([rsvp("z"), rsvp("m"), rsvp("a")])).toEqual({ z: 1, m: 2, a: 3 });
  });

  it("counts a timeless RSVP as joining before any recorded time", () => {
    expect(assign([rsvp("timed", 100, 1), rsvp("timeless")], [guest("g", 50)])).toEqual({
      timeless: 1,
      g: 2,
      timed: 3,
    });
  });

  it("slots walk-ins in among the RSVPs by when they were added", () => {
    expect(assign([rsvp("a", 100, 1), rsvp("b", 300, 2)], [guest("guest-Kaito", 200)])).toEqual({
      a: 1,
      "guest-Kaito": 2,
      b: 3,
    });
  });

  it("gives an RSVP made after a walk-in the next number instead of moving the walk-in", () => {
    const before = assign([rsvp("a", 100, 1)], [guest("guest-Kaito", 200)]);
    const after = assign([rsvp("a", 100, 1), rsvp("b", 300, 2)], [guest("guest-Kaito", 200)]);
    expect(before).toEqual({ a: 1, "guest-Kaito": 2 });
    expect(after).toEqual({ ...before, b: 3 });
  });

  it("puts walk-ins saved without a time after everyone else, in their saved order", () => {
    expect(
      assign(
        [rsvp("a", 100, 1), rsvp("b", 900, 2)],
        [guest("guest-Old2"), guest("guest-New", 500), guest("guest-Old1")],
      ),
    ).toEqual({ a: 1, "guest-New": 2, b: 3, "guest-Old2": 4, "guest-Old1": 5 });
  });

  it("keeps walk-ins added together in the order they were entered", () => {
    expect(assign([], [guest("guest-B", 100), guest("guest-A", 100)])).toEqual({ "guest-B": 1, "guest-A": 2 });
  });

  it("does not depend on ratings or on the order players are kept in", () => {
    const keys = [rsvp("a", 100, 1), rsvp("b", 200, 2), rsvp("c", 300, 3)];
    expect(assign([...keys].reverse())).toEqual(assign(keys));
  });

  it("numbers an id met twice once, leaving no gap", () => {
    expect(assign([rsvp("a", 100, 1), rsvp("a", 200, 2), rsvp("b", 300, 3)])).toEqual({ a: 1, b: 2 });
  });
});

describe("who is listed", () => {
  it("lists the going list and pending requests, not invites, cancellations or declines", () => {
    expect(Numbers.isListed(undefined)).toBe(true); // going (no list type)
    expect(Numbers.isListed(0)).toBe(true); // going, waitlist overflow included
    expect(Numbers.isListed(1)).toBe(true); // pending
    expect(Numbers.isListed(2)).toBe(false); // invited
    expect(Numbers.isListed(3)).toBe(false); // cancelled
    expect(Numbers.isListed(4)).toBe(false); // declined
  });
});

describe("restamping rounds", () => {
  const match = (id: string, players: Player[]) => ({
    id,
    match: [
      [players[0], players[1]],
      [players[2], players[3]],
    ],
    score: undefined,
    createdAt: new Date(0),
    synced: false,
  });

  // Drawn earlier, when the numbers were a rating rank.
  const drawn = [0, 1, 2, 3].map((i) => makePlayer(i, { id: `p${i}` })).map((p, i) => ({ ...p, intId: 10 + i }));

  it("puts the current numbers on the players a match carries", () => {
    const current = drawn.map((p, i) => ({ ...p, intId: i + 1 }));
    const [[m]] = Numbers.restamp([[match("m", drawn)]], current);
    const numbers = [...m.match[0], ...m.match[1]].map((p: Player) => p.intId);
    expect(numbers).toEqual([1, 2, 3, 4]);
    // Only the number changes.
    expect(m.match[0][0]).toEqual({ ...drawn[0], intId: 1 });
  });

  it("leaves a player no longer listed with the number they were drawn with", () => {
    const current = drawn.slice(1).map((p, i) => ({ ...p, intId: i + 1 }));
    const [[m]] = Numbers.restamp([[match("m", drawn)]], current);
    expect(m.match[0].map((p: Player) => p.intId)).toEqual([10, 1]);
  });

  it("hands back matches with nothing to change as they were", () => {
    const rounds = [[match("m", drawn)]];
    const [[m]] = Numbers.restamp(rounds, drawn);
    expect(m).toBe(rounds[0][0]);
  });
});

describe("saved walk-in join times", () => {
  const guests = [makePlayer(0, { id: "guest-Kaito Mori" }), makePlayer(1, { id: "guest-Lisa Brown" })];

  it("round-trips with the guest list", () => {
    const joinTimes = { "guest-Kaito Mori": 1_760_521_920_000, "guest-Lisa Brown": 1_760_522_160_000 };
    Persistence.saveGuestPlayers("event-guests", guests, joinTimes);
    expect(Persistence.loadGuestPlayers("event-guests").map((p: Player) => p.id)).toEqual(guests.map((p) => p.id));
    expect(Persistence.loadGuestJoinTimes("event-guests")).toEqual(joinTimes);
  });

  it("loads guests saved before times were kept with none", () => {
    Persistence.eventStore.setRow("eventState", "event-legacy-guests", {
      guestPlayers: JSON.stringify([]),
    });
    expect(Persistence.loadGuestJoinTimes("event-legacy-guests")).toEqual({});
  });
});
