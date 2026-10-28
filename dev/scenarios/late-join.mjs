import { worldMocks } from "./_invites-world.mjs";

// Joining after the cancellation deadline. Saki's Sunday Social Mixer has a
// deadline eight days before it starts, so it has already passed, and you
// (Mika) aren't on it. Open /events/Event_sunday-social and press Claim
// spot: you're in, and for the next 30 minutes you can still leave, as the
// server allows. Leave event stays live and the banner counts the minutes
// down, without a reload.
export default {
  description:
    "Saki's Sunday mixer is past its cancellation deadline: Claim spot, and Leave event stays available for 30 minutes after joining (/events/Event_sunday-social).",
  start: "/events/Event_sunday-social",
  mocks: worldMocks({
    moreGames: true,
    thursdayInvite: null,
    sunday: { invited: false, cancelHours: 8 * 24 },
    inbox: [],
  }),
};
