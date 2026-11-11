// How each round of a session is drawn: a pinned choice stands (the reset
// button's mixed round is forced); the rest follow the women checked in — an
// automatic mixed round every 2nd round when they can mix every court, every
// 3rd when they can mix the top court, never with fewer than two.
import { describe, expect, it } from "vitest";
import * as MixedRounds from "../../src/lib/rating/MixedRounds.re.mjs";
import { makePlayer, type Player } from "../solver/fixtures";

const players = (men: number, women: number): Player[] => [
  ...Array.from({ length: men }, (_, i) => makePlayer(i, { gender: "Male" })),
  ...Array.from({ length: women }, (_, j) => makePlayer(men + j, { gender: "Female" })),
];

// Whether each round of an automatic session is mixed, over `rounds` rounds,
// when every automatic round comes out mixed.
function session(pool: Player[], courts: number, rounds: number): boolean[] {
  const mixed: boolean[] = [];
  for (let r = 0; r < rounds; r++) {
    mixed.push(MixedRounds.decide(undefined, true, mixed, pool, courts) === "Automatic");
  }
  return mixed;
}

describe("how many courts the women can mix", () => {
  it("needs two women per court in play for every court", () => {
    expect(MixedRounds.supply(players(8, 8), 4)).toBe("EveryCourt");
    expect(MixedRounds.supply(players(9, 7), 4)).toBe("TopCourts");
    expect(MixedRounds.supply(players(14, 2), 4)).toBe("TopCourts");
    expect(MixedRounds.supply(players(15, 1), 4)).toBe("NoMixing");
  });

  it("counts only the courts the checked-in players can fill", () => {
    // 10 players fill two of the four courts, and four women mix both.
    expect(MixedRounds.supply(players(6, 4), 4)).toBe("EveryCourt");
  });
});

describe("automatic mixed rounds", () => {
  it("mix every 2nd round when the women can mix every court", () => {
    expect(session(players(8, 8), 4, 6)).toEqual([false, true, false, true, false, true]);
  });

  it("mix every 3rd round when the women can mix the top court", () => {
    expect(session(players(10, 4), 4, 7)).toEqual([false, false, true, false, false, true, false]);
  });

  it("never mix with fewer than two women", () => {
    expect(session(players(11, 1), 3, 6)).toEqual([false, false, false, false, false, false]);
  });

  it("count from the last mixed round, whatever made it mixed", () => {
    // Round 1 was pinned mixed: the next is due two rounds later, not at round 3.
    const pool = players(10, 4);
    expect(MixedRounds.decide(true, true, [], pool, 4)).toBe("Forced");
    const mixed = [true];
    for (let r = 1; r < 5; r++) mixed.push(MixedRounds.decide(undefined, true, mixed, pool, 4) === "Automatic");
    expect(mixed).toEqual([true, false, false, true, false]);
  });

  it("stay due after a round that could not be mixed", () => {
    // Round 3 was due but its women couldn't be promoted: round 4 tries again.
    const pool = players(10, 4);
    expect(MixedRounds.decide(undefined, true, [false, false], pool, 4)).toBe("Automatic");
    expect(MixedRounds.decide(undefined, true, [false, false, false], pool, 4)).toBe("Automatic");
  });

  it("are off when the organizer turns them off, but a pinned round stands", () => {
    const pool = players(8, 8);
    expect(MixedRounds.decide(undefined, false, [false, false, false], pool, 4)).toBe("Unmixed");
    expect(MixedRounds.decide(true, false, [], pool, 4)).toBe("Forced");
    expect(MixedRounds.decide(false, true, [false, false, false], pool, 4)).toBe("Unmixed");
  });
});
