import { emptyConnection, signedInViewer } from "./_shared.mjs";

// You (Mika) own Shibaura Pickleball Club. On its home page, /clubs/shibaura-pc,
// "Edit in place" in the header outlines the club's name and description;
// click one to edit it, and Save writes it (updateClub) and the header shows
// it at once. Edits last until the scenario is activated again. Only an owner
// gets the button; club admins manage members but don't edit the club.
const CLUB_ID = "Club_shibaura-owner";
const SLUG = "shibaura-pc";
const ME = "User_mika";

const initial = {
  name: "Shibaura Pickleball Club",
  description:
    "Weeknight open play and weekend doubles at Shibaura Sports Court.\nAll levels welcome; rated sessions on Thursdays.",
};
let club = { ...initial };
function reset() {
  club = { ...initial };
}

export default {
  description:
    "You own Shibaura Pickleball Club: Edit in place on its home page (/clubs/shibaura-pc) lets you rename it and rewrite its description.",
  start: `/clubs/${SLUG}`,
  reset,
  mocks: {
    Query: {
      viewer: {},
      club: (_source, args) => (args.slug === SLUG || args.id === CLUB_ID ? { id: CLUB_ID } : null),
    },
    Viewer: signedInViewer({ userId: ME }),
    Club: (source) =>
      source.id === CLUB_ID
        ? {
            id: CLUB_ID,
            slug: SLUG,
            name: () => club.name,
            description: () => club.description,
            shareLink: null,
            chargesEnabled: false,
            exemptMembersFromPayment: false,
            eventsInboxAddress: null,
            eventsForwardingAddress: null,
            viewerMembership: {
              id: "Mb_mika_owner",
              status: "Active",
              isAdmin: true,
              isOwner: true,
              user: { id: ME },
              club: { id: CLUB_ID },
            },
            stats: { totalMembers: 42, activeParticipants: 18, topPlayersMedianSkill: 24.5, retentionRate: 0.62 },
            events: emptyConnection,
          }
        : {},
    Mutation: {
      // The owner's edits, as the server applies them: only the fields sent.
      updateClub: (_source, { input }) => {
        if (input.clubId !== CLUB_ID) return { errors: [{ message: "Club not found" }], club: null };
        if (input.name != null) club = { ...club, name: input.name };
        if (input.description != null) club = { ...club, description: input.description };
        return { errors: null, club: { id: CLUB_ID, name: club.name, description: club.description } };
      },
    },
  },
};
