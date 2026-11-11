// Mixed rounds: a mixed round mixes every team the seated women allow, court 1
// first, and the teams it cannot mix are on the weakest courts. It never takes
// a seat from a player who is owed one (byes come first).

import { beforeAll, describe, expect, it } from "vitest";
import * as MixedRounds from "../../src/lib/rating/MixedRounds.re.mjs";
import * as CostModel from "../../src/lib/rating/solver/CostModel.re.mjs";
import * as HighsBindings from "../../src/lib/rating/solver/HighsBindings.re.mjs";
import * as SolverPrng from "../../src/lib/rating/solver/SolverPrng.re.mjs";
import * as SolverRound from "../../src/lib/rating/solver/SolverRound.re.mjs";
import * as SolverRounds from "../../src/lib/rating/solver/SolverRounds.re.mjs";
import { makePlayer, toRound, type Match, type Player } from "./fixtures";

let highs: unknown;

beforeAll(async () => {
  highs = await HighsBindings.load();
}, 60_000);

type Violation = { TAG: string; teamPlayerIds?: string[] };
type SolvedMatch = { match: Match; fallbackReasons: Violation[] };
type Entity = { match: Match };

const isWoman = (p: Player) => p.gender === "Female";
const unmixedTeams = (m: { match: Match }) => [m.match[0], m.match[1]].filter((team) => !team.some(isWoman)).length;
const seated = (matches: { match: Match }[]) => matches.flatMap((m) => [...m.match[0], ...m.match[1]]);
const womenSeated = (matches: { match: Match }[]) => seated(matches).filter(isWoman).length;

// Men rated above the women on the whole, with some overlap: the pools whose
// strongest players are all men, where court 1 used to be the one left unmixed.
// `settled` gives every rating a small sigma, so Competitive+ bands by level
// rather than calibrating.
function pool(men: number, women: number, seed: number, settled = false): Player[] {
  let s = seed;
  const rnd = () => (s = (s * 9301 + 49297) % 233280) / 233280;
  const sigma = () => (settled ? 1.5 : 3 + rnd() * 2);
  return [
    ...Array.from({ length: men }, (_, i) => makePlayer(i, { gender: "Male", mu: 28 + rnd() * 10, sigma: sigma() })),
    ...Array.from({ length: women }, (_, j) =>
      makePlayer(men + j, { gender: "Female", mu: 22 + rnd() * 8, sigma: sigma() }),
    ),
  ];
}

const womenPerCourt = (matches: { match: Match }[]) =>
  matches.map((m) => [...m.match[0], ...m.match[1]].filter(isWoman).length);

const PRESETS: Record<string, (players: Player[]) => unknown> = {
  "Competitive+": (players) => CostModel.adaptiveWeights(players),
  "Round Robin": () => CostModel.weightsForStrategy("SolverRoundRobin"),
  "Random Balanced": () => CostModel.weightsForStrategy("SolverRandomBalanced"),
};

async function solveMixed(
  players: Player[],
  courts: number,
  opts: { weights?: unknown; rounds?: unknown[]; courtOrder?: string; seed?: number } = {},
): Promise<{ matches: SolvedMatch[]; byePlayerIds: string[] }> {
  return await SolverRound.generateRound(
    players,
    opts.rounds ?? [],
    opts.weights ?? CostModel.adaptiveWeights(players),
    courts,
    SolverPrng.make(opts.seed ?? 1),
    undefined,
    undefined,
    undefined,
    undefined,
    true,
    5.0,
    highs,
    opts.courtOrder,
  );
}

describe("a mixed round", () => {
  it("mixes court 1 first and leaves the weakest court the one team without a woman", async () => {
    // 9 men and 7 women on 4 courts: 8 teams, 7 women, so exactly one team
    // can't have a woman. 16 players is past the shortlist threshold, which
    // used to drop every three-men-and-a-woman foursome and give up a whole
    // all-men court instead.
    for (const [preset, weightsFor] of Object.entries(PRESETS)) {
      for (let seed = 1; seed <= 4; seed++) {
        const players = pool(9, 7, seed);
        const { matches } = await solveMixed(players, 4, { weights: weightsFor(players), seed });
        const perCourt = matches.map(unmixedTeams);
        expect(perCourt, `${preset} seed ${seed}`).toEqual([0, 0, 0, 1]);
        // Reported, on the court where it happened.
        expect(matches[3].fallbackReasons.filter((r) => r.TAG === "NotGenderMixed")).toHaveLength(1);
      }
    }
  });

  it("fully mixes the top courts before giving a woman to the courts below", async () => {
    // Four women on three courts: courts 1 and 2 mixed, court 3 all men (not
    // a woman apiece on courts 2 and 3). A fifth woman then goes to court 3.
    for (let seed = 1; seed <= 4; seed++) {
      const four = await solveMixed(pool(10, 4, seed, true), 3, { seed });
      expect(womenPerCourt(four.matches), `4 women, seed ${seed}`).toEqual([2, 2, 0]);
      expect(four.matches.map(unmixedTeams)).toEqual([0, 0, 2]);

      const five = await solveMixed(pool(9, 5, seed, true), 3, { seed });
      expect(womenPerCourt(five.matches), `5 women, seed ${seed}`).toEqual([2, 2, 1]);
    }
  });

  it("puts the strongest women on court 1 once Competitive+ is banding by level", async () => {
    // Like the men: the two strongest women on court 1, the next two on court
    // 2, and so on down.
    for (const [men, women, courts] of [
      [8, 8, 4],
      [10, 4, 3],
      [12, 12, 6],
    ]) {
      for (let seed = 1; seed <= 3; seed++) {
        const players = pool(men, women, seed, true);
        const rank = new Map(
          players
            .filter(isWoman)
            .sort((a, b) => b.rating.mu - a.rating.mu)
            .map((p, i) => [p.id, i + 1]),
        );
        const { matches } = await solveMixed(players, courts, { seed });
        const ranks = matches.flatMap((m) =>
          [...m.match[0], ...m.match[1]]
            .filter(isWoman)
            .map((p) => rank.get(p.id)!)
            .sort((a, b) => a - b),
        );
        expect(ranks, `${men}M/${women}F seed ${seed}`).toEqual([...ranks].sort((a, b) => a - b));
        expect(ranks.slice(0, 2)).toEqual([1, 2]);
      }
    }
  });

  it("bands a mixed Competitive+ round while ratings are still calibrating", async () => {
    // Unsettled ratings put Competitive+ in its calibration phase, which mixes
    // levels. A mixed round bands anyway, like the legacy engine's: the
    // strongest men and women on court 1, then down the courts.
    for (const [men, women, courts] of [
      [8, 8, 4],
      [10, 4, 3],
    ]) {
      for (let seed = 1; seed <= 3; seed++) {
        const players = pool(men, women, seed).map((p) => ({ ...p, rating: { ...p.rating, sigma: 6 } }));
        expect(CostModel.adaptiveBlend(CostModel.readinessRatio(players))).toBeLessThan(0.5);
        const rankWithin = (gender: string) =>
          new Map(
            players
              .filter((p) => p.gender === gender)
              .sort((a, b) => b.rating.mu - a.rating.mu)
              .map((p, i) => [p.id, i + 1]),
          );
        const womenRank = rankWithin("Female");
        const menRank = rankWithin("Male");
        const outcome = await SolverRounds.generateSingleRound(
          0,
          [],
          players,
          "SolverCompetitivePlus",
          courts,
          new Date(0),
          undefined,
          undefined,
          undefined,
          undefined,
          true,
          `calibrating-${seed}`,
          5.0,
          undefined,
        );
        const matches = outcome.matches as Entity[];
        const ranksOn = (m: Entity, ranks: Map<string, number>) =>
          [...m.match[0], ...m.match[1]].filter((p) => ranks.has(p.id)).map((p) => ranks.get(p.id)!).sort((a, b) => a - b);
        const womenRanks = matches.flatMap((m) => ranksOn(m, womenRank));
        expect(womenRanks, `${men}M/${women}F seed ${seed}`).toEqual([...womenRanks].sort((a, b) => a - b));
        expect(womenRanks.slice(0, 2)).toEqual([1, 2]);
        expect(ranksOn(matches[0], menRank), `${men}M/${women}F seed ${seed}`).toEqual([1, 2]);
      }
    }
  });

  it("mixes every court of a large pool when the women allow", async () => {
    // Past 28 players the candidates come from rating windows. On ratings
    // alone the strongest men's windows hold no women, so the top court could
    // never be mixed; the gender-interleaved windows fix that.
    for (const [men, women] of [
      [18, 12],
      [20, 12],
    ]) {
      for (let seed = 1; seed <= 2; seed++) {
        const players = pool(men, women, seed);
        const { matches } = await solveMixed(players, 6, { seed });
        expect(matches).toHaveLength(6);
        expect(womenSeated(matches), `${men}M/${women}F seed ${seed}`).toBe(12);
        expect(matches.map(unmixedTeams), `${men}M/${women}F seed ${seed}`).toEqual([0, 0, 0, 0, 0, 0]);
      }
    }
  });

  it("seats a man who sat out last round before mixing another team", async () => {
    // 9 men and 4 women on 2 courts. Last round five men sat out, so all five
    // are owed a seat now: only three seats are left, the women take them (they
    // mix more than men would), and one team stays all men.
    const men = Array.from({ length: 9 }, (_, i) => makePlayer(i, { gender: "Male", mu: 30 }));
    const women = Array.from({ length: 4 }, (_, j) => makePlayer(9 + j, { gender: "Female", mu: 26 }));
    const lastRound = toRound([
      [
        [men[5], women[0]],
        [men[6], women[1]],
      ],
      [
        [men[7], women[2]],
        [men[8], women[3]],
      ],
    ]);
    const { matches } = await solveMixed([...men, ...women], 2, { rounds: [lastRound] });

    const ids = new Set(seated(matches).map((p) => p.id));
    for (const owed of men.slice(0, 5)) expect(ids.has(owed.id)).toBe(true);
    expect(womenSeated(matches)).toBe(3);
    expect(matches.map(unmixedTeams)).toEqual([0, 1]);
  });

  it("lists the mixed courts first even when courts are shuffled", async () => {
    for (let seed = 1; seed <= 4; seed++) {
      const players = pool(9, 7, seed);
      const { matches } = await solveMixed(players, 4, { courtOrder: "ShuffledCourts", seed });
      expect(matches.map(unmixedTeams), `seed ${seed}`).toEqual([0, 0, 0, 1]);
    }
  });
});

describe("automatic mixed rounds", () => {
  // They promote women, who tend to be rated lower, to the top court: the round
  // is drawn as usual, then the two strongest women playing join the two
  // strongest men on court 1, if that makes an even game.
  const SLOPE = 0.038187317186283626;
  const muOf = (dupr: number) => (dupr - 3.539018142582235) / SLOPE + 25;
  // Men and women around set DUPR levels, settled ratings.
  function levels(men: number, women: number, menDupr: number, womenDupr: number, seed: number): Player[] {
    let s = seed;
    const rnd = () => (s = (s * 9301 + 49297) % 233280) / 233280;
    return [
      ...Array.from({ length: men }, (_, i) =>
        makePlayer(i, { gender: "Male", mu: muOf(menDupr - 0.2 + rnd() * 0.4), sigma: 1.5 }),
      ),
      ...Array.from({ length: women }, (_, j) =>
        makePlayer(men + j, { gender: "Female", mu: muOf(womenDupr - 0.2 + rnd() * 0.4), sigma: 1.5 }),
      ),
    ];
  }

  type Outcome = { genderMixed: boolean; matches: Entity[]; byePlayerIds: string[] };
  const draw = async (players: Player[], courts: number, format: string, seed: string): Promise<Outcome> =>
    await SolverRounds.generateSingleRound(
      0,
      [],
      players,
      "SolverCompetitivePlus",
      courts,
      new Date(0),
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      seed,
      5.0,
      format,
    );
  const ids = (ps: Player[]) => ps.map((p) => p.id).sort();
  const strongest = (ps: Player[], gender: string) =>
    ps.filter((p) => p.gender === gender).sort((a, b) => b.rating.mu - a.rating.mu).slice(0, 2);
  const courtsOf = (matches: Entity[]) =>
    matches.map((m) => [m.match[0], m.match[1]].map((t) => ids(t).join("+")).sort().join(" v ")).sort();

  it("puts the two strongest women playing on court 1 with the two strongest men", async () => {
    for (let seed = 1; seed <= 3; seed++) {
      const out = await draw(pool(10, 5, seed, true), 3, "Automatic", `promote-${seed}`);
      expect(out.genderMixed, `seed ${seed}`).toBe(true);
      const playing = seated(out.matches);
      const court1 = out.matches[0].match;
      expect(ids([...court1[0], ...court1[1]])).toEqual(
        ids([...strongest(playing, "Male"), ...strongest(playing, "Female")]),
      );
      // A man and a woman on each team.
      for (const team of court1) expect(team.filter(isWoman)).toHaveLength(1);
    }
  });

  it("seats exactly the players the regular draw seats", async () => {
    // 10 men and 3 women on 2 courts: five sit out. Nobody plays, or sits
    // out, to make court 1 mixed; the third woman is not put on a court to
    // give a team a woman.
    for (let seed = 1; seed <= 3; seed++) {
      const players = pool(10, 3, seed, true);
      const regular = await draw(players, 2, "Unmixed", `seats-${seed}`);
      const automatic = await draw(players, 2, "Automatic", `seats-${seed}`);
      expect(ids(seated(automatic.matches)), `seed ${seed}`).toEqual(ids(seated(regular.matches)));
      expect([...automatic.byePlayerIds].sort()).toEqual([...regular.byePlayerIds].sort());
    }
  });

  it("keeps the regular round when the top court would not be an even game", async () => {
    // Men around 4.5, women around 2.5: the promoted court would span two
    // DUPR points.
    const players = levels(8, 4, 4.5, 2.5, 1);
    const regular = await draw(players, 3, "Unmixed", "uneven");
    const automatic = await draw(players, 3, "Automatic", "uneven");
    expect(automatic.genderMixed).toBe(false);
    expect(courtsOf(automatic.matches)).toEqual(courtsOf(regular.matches));
  });

  const plan =
    (courts: number) =>
    (_roundIndex: number, players: Player[], decided: boolean[]): string =>
      MixedRounds.decide(undefined, true, decided, players, courts);

  async function generate(players: Player[], courts: number, strategy: string, rounds: number) {
    return await SolverRounds.generateRounds(
      rounds,
      players,
      [],
      strategy,
      courts,
      new Date(0),
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      undefined,
      "mixed-plan",
      5.0,
      plan(courts),
    );
  }

  it("come every 2nd round with women for every court, every 3rd with fewer", async () => {
    const plenty = (await generate(pool(8, 8, 1), 4, "SolverCompetitivePlus", 6)).rounds as Outcome[];
    expect(plenty.map((r) => r.genderMixed)).toEqual([false, true, false, true, false, true]);
    const few = (await generate(pool(10, 3, 2), 3, "SolverCompetitivePlus", 6)).rounds as Outcome[];
    expect(few.map((r) => r.genderMixed)).toEqual([false, false, true, false, false, true]);
    for (const r of [...plenty, ...few].filter((r) => r.genderMixed)) {
      expect(unmixedTeams(r.matches[0])).toBe(0);
    }
  });

  it("leave a session's rounds as drawn while the top court can't be even", async () => {
    const rounds = (await generate(levels(8, 4, 4.5, 2.5, 2), 3, "SolverCompetitivePlus", 5)).rounds as Outcome[];
    expect(rounds).toHaveLength(5);
    expect(rounds.map((r) => r.genderMixed)).toEqual([false, false, false, false, false]);
  });

  it("are drawn as usual on the legacy engine, which can't judge the top court", async () => {
    const result = await generate(pool(8, 8, 3), 4, "CompetitivePlus", 4);
    expect((result.rounds as Outcome[]).map((r) => r.genderMixed)).toEqual([false, false, false, false]);
  });
});
