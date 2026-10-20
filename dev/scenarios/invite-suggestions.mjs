import { duprWorld } from "./_dupr-world.mjs";
import { me as mika } from "./_invites-world.mjs";

// The "Invite suggestions" card on /settings/profile (InviteSuggestionsCard):
// whether organizers see you, Mika, among the players they're suggested to
// invite. You start on Anyone, the default; picking Nobody (or Anyone again)
// is saved at once. The choice lasts until you activate the scenario again.
// The rest of the page is the DUPR-linked settings.
const world = duprWorld({ linked: true });
let suggestForInvites = true;

function reset() {
  world.reset();
  suggestForInvites = true;
}

const userMock = world.mocks.User;

export default {
  description:
    "Settings with the Invite suggestions card: you start on Anyone; picking Nobody (or Anyone again) is saved at once and kept until you activate the scenario again.",
  start: "/settings/profile",
  pages: [{ label: "Invite suggestions on the settings page", path: "/settings/profile" }],
  reset,
  mocks: {
    ...world.mocks,
    // Only you see your own choice; anyone else's reads as null.
    User: (source) => ({
      ...userMock(source),
      suggestForInvites: source.id === mika.id ? suggestForInvites : null,
    }),
    Mutation: {
      ...world.mocks.Mutation,
      setSuggestForInvites: (_source, { input }) => {
        suggestForInvites = input.enabled;
        return { viewer: { id: mika.id }, errors: null };
      },
    },
  },
};
