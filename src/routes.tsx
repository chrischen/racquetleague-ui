import type { RouteObject } from "react-router-dom";
import { redirect } from "react-router-dom";
import { RootErrorBoundary } from "./components/shared/RootErrorBoundary";

const mainRoutes: RouteObject[] =
  [
    {
      index: true,
      lazy: () => import("./components/pages/Events.gen"),
      handle: "src/components/pages/Events.gen.tsx",
      // HydrateFallbackElement: <>Loading Fallback...</>
    },
    {
      path: "events",
      lazy: () => import("./components/routes/PkViewerEventsRoute.gen"),
      handle: "src/components/routes/PkViewerEventsRoute.gen.tsx",
    },
    {
      path: "notifications",
      lazy: () => import("./components/routes/NotificationsRoute.gen"),
      handle: "src/components/routes/NotificationsRoute.gen.tsx",
    },
    {
      // The viewer's conversation with one person; :userId is their node id.
      path: "messages/:userId",
      lazy: () => import("./components/routes/MessageThreadRoute.gen"),
      handle: "src/components/routes/MessageThreadRoute.gen.tsx",
    },
    {
      // A court kiosk clip's QR download (tails apps/PROTOCOL.md §6): the
      // QR code holds www.pkuru.com/c/<share id>.
      path: "c/:shareId",
      lazy: () => import("./components/routes/ClipShareRoute.gen"),
      handle: "src/components/routes/ClipShareRoute.gen.tsx",
    },
    {
      // Pickle Tails (the kiosk app): its privacy policy, support and
      // third-party notices, the pages its App Store listing and Settings
      // open.
      path: "privacy",
      lazy: () => import("./components/routes/PrivacyRoute.gen"),
      handle: "src/components/routes/PrivacyRoute.gen.tsx",
    },
    {
      path: "support",
      lazy: () => import("./components/routes/SupportRoute.gen"),
      handle: "src/components/routes/SupportRoute.gen.tsx",
    },
    {
      path: "licences",
      lazy: () => import("./components/routes/LicencesRoute.gen"),
      handle: "src/components/routes/LicencesRoute.gen.tsx",
    },
    {
      // The American spelling, sent on.
      path: "licenses",
      loader: ({ params }: { params: { lang?: string } }) =>
        redirect(params.lang ? `/${params.lang}/licences` : "/licences", 301),
    },
    {
      path: "availability",
      lazy: () => import("./components/routes/AvailabilityRoute.gen"),
      handle: "src/components/routes/AvailabilityRoute.gen.tsx",
    },
    {
      path: "device",
      lazy: () => import("./components/routes/DeviceRoute.gen"),
      handle: "src/components/routes/DeviceRoute.gen.tsx",
    },
    {
      path: "e/:activitySlug/map",
      lazy: () => import("./components/routes/EventsMapRoute.gen"),
      handle: "src/components/routes/EventsMapRoute.gen.tsx",
    },
    {
      // The sidebar renders every browse surface inside a sport, so the clubs
      // listing and availability read their activity from the URL. The
      // unscoped /clubs and /availability paths above stay for old links.
      path: "e/:activitySlug/clubs",
      lazy: () => import("./components/routes/ClubsListRoute.gen"),
      handle: "src/components/routes/ClubsListRoute.gen.tsx",
    },
    {
      path: "e/:activitySlug/availability",
      lazy: () => import("./components/routes/AvailabilityRoute.gen"),
      handle: "src/components/routes/AvailabilityRoute.gen.tsx",
    },
    {
      // The play queues of a region's venues (pickleball's, for now).
      path: "e/:activitySlug/matchmaking",
      lazy: () => import("./components/routes/MatchmakingRoute.gen"),
      handle: "src/components/routes/MatchmakingRoute.gen.tsx",
    },
    {
      path: "e/:activitySlug",
      lazy: () => import("./components/pages/Events.gen"),
      handle: "src/components/pages/Events.gen.tsx",
      // HydrateFallbackElement: <>Loading Fallback...</>
    },
    {
      path: "locations/:locationId",
      lazy: () => import("./components/routes/PkLocationRoute.gen"),
      handle: "src/components/routes/PkLocationRoute.gen.tsx"
    },
    // {
    //   path: "locations",
    //   // Declaring handle allows the server to pull the scripts needed based on
    //   // the entrypoint to avoid waterfall loading of dependencies
    //   lazy: () => import("./components/routes/DefaultLayoutContentRoute.gen"),
    //   handle: "src/components/routes/DefaultLayoutContentRoute.gen.tsx",
    //   children: []
    // },
    {
      path: "clubs",
      lazy: () => import("./components/routes/ClubsRoute.gen"),
      handle: "src/components/routes/ClubsRoute.gen.tsx",
      children: [
        {
          index: true,
          lazy: () => import("./components/routes/ClubsListRoute.gen"),
          handle: "src/components/routes/ClubsListRoute.gen.tsx",
        },
        {
          path: ":slug",
          lazy: () => import("./components/routes/ClubRoute.gen"),
          handle: "src/components/routes/ClubRoute.gen.tsx",
        },
        {
          path: ":slug/events",
          lazy: () => import("./components/routes/ClubEventsRoute.gen"),
          handle: "src/components/routes/ClubEventsRoute.gen.tsx",
          children: [
            {
              index: true,
              lazy: () => import("./components/routes/ClubEventsListRoute.gen"),
              handle: "src/components/routes/ClubEventsListRoute.gen.tsx",
            },
          ],
        },
        {
          path: ":slug/members",
          lazy: () => import("./components/routes/ClubMembersRoute.gen"),
          handle: "src/components/routes/ClubMembersRoute.gen.tsx",
        },
        {
          // The play queue was briefly a page of its own; it is a card on
          // the club's page now.
          path: ":slug/queue",
          loader: ({ params }) =>
            redirect(`${params.lang ? `/${params.lang}` : ""}/clubs/${params.slug}`),
        },
      ],
    },
    {
      // Declaring handle allows the server to pull the scripts needed based on
      // the entrypoint to avoid waterfall loading of dependencies
      lazy: () => import("./components/routes/DefaultLayoutContentRoute.gen"),
      handle: "src/components/routes/DefaultLayoutContentRoute.gen.tsx",
      children: [
        {
          // Where emailed confirmation links land: receiving emails, and
          // better-auth's change of account email (?purpose=change-email).
          path: "verify-email",
          lazy: () => import("./components/routes/VerifyEmailRoute.gen"),
          handle: "src/components/routes/VerifyEmailRoute.gen.tsx",
        },
        {
          path: "locations/create",
          lazy: () => import("./components/routes/CreateLocationRoute.gen"),
          handle: "src/components/routes/CreateLocationRoute.gen.tsx",

        },
        {
          path: "pickleball-tokyo-guide",
          lazy: () => import("./components/routes/PickleballTokyoRoute.gen"),
          handle: "src/components/routes/PickleballTokyoRoute.gen.tsx",
        },
        {
          path: "fairplay-guide",
          lazy: () => import("./components/routes/FairPlayGuideRoute.gen"),
          handle: "src/components/routes/FairPlayGuideRoute.gen.tsx",
        },
        {
          path: "event-manager-guide",
          lazy: () => import("./components/routes/EventManagerGuideRoute.gen"),
          handle: "src/components/routes/EventManagerGuideRoute.gen.tsx",
        },
      ]
    },
    // {
    //   path: "members",
    //   lazy: () => import("./components/routes/UsersRoute.jsx"),
    //   // Declaring handle allows the server to pull the scripts needed based on
    //   // the entrypoint to avoid waterfall loading of dependencies
    //   handle: "src/components/routes/UsersRoute.tsx",
    //
    // },
    {
      path: "events/:eventId",
      lazy: () => import("./components/routes/PkEventRoute.gen"),
      handle: "src/components/routes/PkEventRoute.gen.tsx",
      HydrateFallbackElement: <>Loading Fallback...</>
    },
    // The create routes render as a modal over the page they were opened from
    // (ModalRouteOutlet keeps that page mounted), so they sit at this level
    // rather than under the feed or a club: nothing but the modal renders here.
    {
      path: "events/create",
      lazy: () => import("./components/routes/CreateEventRoute.gen"),
      handle: "src/components/routes/CreateEventRoute.gen.tsx",
      children: [
        {
          path: ":locationId",
          lazy: () => import("./components/routes/CreateLocationEventRoute.gen"),
          handle: "src/components/routes/CreateLocationEventRoute.gen.tsx",
        },
      ]
    },
    {
      path: "clubs/:slug/events/create",
      lazy: () => import("./components/routes/ClubCreateEventRoute.gen"),
      handle: "src/components/routes/ClubCreateEventRoute.gen.tsx",
    },
    {
      path: "events/copy/:eventId/:locationId",
      lazy: () => import("./components/routes/CopyEventRoute.gen"),
      handle: "src/components/routes/CopyEventRoute.gen.tsx",
    },
    {
      path: "events/update/:eventId/:locationId",
      lazy: () => import("./components/routes/UpdateEventRoute.gen"),
      handle: "src/components/routes/UpdateEventRoute.gen.tsx",
    },
    {
      // League rankings render full-bleed (no DefaultLayoutContent card) so
      // the leaderboard design sits flush inside the app shell.
      path: "league",
      children: [
        {
          path: ":activitySlug",
          lazy: () => import("./components/routes/LeagueRoute.gen"),
          handle: "src/components/routes/LeagueRoute.gen.tsx",
          children: [
            {
              path: "",
              lazy: () => import("./components/routes/LeagueRankingsRoute.gen"),
              handle: "src/components/routes/LeagueRankingsRoute.gen.tsx",
            },
            {
              path: ":ns",
              lazy: () => import("./components/routes/LeagueRankingsRoute.gen"),
              handle: "src/components/routes/LeagueRankingsRoute.gen.tsx",
            },
            {
              path: ":clubSlug/:ns",
              lazy: () => import("./components/routes/LeagueRankingsRoute.gen"),
              handle: "src/components/routes/LeagueRankingsRoute.gen.tsx",
            },
            {
              path: ":clubSlug/p/:userId",
              lazy: () => import("./components/routes/LeaguePlayerRoute.gen"),
              handle: "src/components/routes/LeaguePlayerRoute.gen.tsx",
            },
            {
              path: "p/:userId",
              lazy: () => import("./components/routes/LeaguePlayerRoute.gen"),
              handle: "src/components/routes/LeaguePlayerRoute.gen.tsx",
            },
            {
              path: "games",
              lazy: () => import("./components/routes/FindGamesRoute.gen"),
              handle: "src/components/routes/FindGamesRoute.gen.tsx",
            },
            {
              path: "about",
              lazy: () => import("./components/routes/LeagueAboutRoute.gen"),
              handle: "src/components/routes/LeagueAboutRoute.gen.tsx",
            },
          ]
        },
        {
          // The league event page keeps the padded content card.
          path: "events/:eventId/:activitySlug",
          lazy: () => import("./components/routes/DefaultLayoutContentRoute.gen"),
          handle: "src/components/routes/DefaultLayoutContentRoute.gen.tsx",
          children: [
            {
              index: true,
              lazy: () => import("./components/routes/LeagueEventRoute.gen"),
              handle: "src/components/routes/LeagueEventRoute.gen.tsx",
            },
          ]
        },
      ]
    },
    {
      path: "settings",
      // Declaring handle allows the server to pull the scripts needed based on
      // the entrypoint to avoid waterfall loading of dependencies
      lazy: () => import("./components/routes/DefaultLayoutContentRoute.gen"),
      handle: "src/components/routes/DefaultLayoutContentRoute.gen.tsx",
      children: [
        {
          path: "profile",
          lazy: () => import("./components/routes/SettingsProfileRoute.gen"),
          handle: "src/components/routes/SettingsProfileRoute.gen.tsx",

        },
      ]
    },
    {
      path: "round-robin",
      lazy: () => import("./components/routes/RoundRobinRoute.gen"),
      handle: "src/components/routes/RoundRobinRoute.gen.tsx",
    },
    {
      path: "*",
      lazy: () => import("./components/routes/NotFoundRoute.gen"),
      handle: "src/components/routes/NotFoundRoute.gen.tsx",
    },
  ];

export const routes: RouteObject[] = [
  {
    path: "/defertest",
    lazy: () => import("./components/routes/DeferTestRoute.re.mjs"),
    handle: "src/components/routes/DeferTestRoute.re.mjs",
    // HydrateFallbackElement: <>Loading Fallback...</>,
  },
  {
    path: "/:lang?",
    lazy: () => import("./components/shared/Lang.gen"),
    // Component: (await import("./components/shared/LangProvider.gen")).make,

    handle: "src/components/shared/Lang.gen.tsx",
    // HydrateFallbackElement: <>Loading Fallback...</>,
    // errorElement: <RootErrorBoundary/>,
    children: [
      /* {
        index: true,
        lazy: () => import("./components/routes/DefaultLayoutRoute.gen"),
        handle: "src/components/routes/DefaultLayoutRoute.gen.tsx",
      }, */
      {
        path: "",
        // path: "",
        // Declaring handle allows the server to pull the scripts needed based on
        // the entrypoint to avoid waterfall loading of dependencies
        lazy: () => import("./components/routes/PkuruLayoutRoute.gen"),
        handle: "src/components/routes/PkuruLayoutRoute.gen.tsx",
        // HydrateFallbackElement: <>Loading Fallback...</>,
        children: mainRoutes
      },
      {
        path: "oauth-login",
        lazy: () => import("./components/routes/LoginRoute.gen"),
        handle: "src/components/routes/LoginRoute.gen.tsx",
      },
      {
        // Courtside camera kiosk. Renders full screen outside the app shell.
        path: "kiosk",
        lazy: () => import("./components/routes/KioskRoute.gen"),
        handle: "src/components/routes/KioskRoute.gen.tsx",
      },
      {
        // Matchmaking convergence lab: runs the real solver presets against a
        // hidden ground truth. Full screen, outside the app shell.
        path: "matchmaking-lab",
        lazy: () => import("./components/routes/MatchmakingLabRoute.gen"),
        handle: "src/components/routes/MatchmakingLabRoute.gen.tsx",
      },
      {
        // Infographic-style write-up of the lab's findings, with the lab's
        // charts inlined against the precomputed run. Full screen, outside
        // the app shell.
        // The article's original slug, kept as a permanent redirect so any
        // link shared before the rename still lands.
        path: "matchmaking-report",
        loader: ({ params }: { params: { lang?: string } }) =>
          redirect(
            params.lang
              ? `/${params.lang}/why-you-cant-get-better-at-rec-play`
              : "/why-you-cant-get-better-at-rec-play",
            301,
          ),
      },
      {
        path: "why-you-cant-get-better-at-rec-play",
        lazy: () => import("./components/routes/MatchmakingReportRoute.gen"),
        handle: "src/components/routes/MatchmakingReportRoute.gen.tsx",
      },
      {
        path: "league/events/:eventId/:activitySlug/manager",
        lazy: () => import("./components/routes/EventManagerRoute.gen"),
        handle: "src/components/routes/EventManagerRoute.gen.tsx",
      },
      {
        path: "league",
        // Declaring handle allows the server to pull the scripts needed based on
        // the entrypoint to avoid waterfall loading of dependencies
        lazy: () => import("./components/routes/LeagueLayoutRoute.gen"),
        handle: "src/components/routes/LeagueLayoutRoute.gen.tsx",
        HydrateFallbackElement: <>Loading Fallback...</>,
        children: [
          {
            path: "oauth-login",
            lazy: () => import("./components/routes/LoginRoute.gen"),
            handle: "src/components/routes/LoginRoute.gen.tsx",
          },
          {
            path: "*",
            lazy: () => import("./components/routes/NotFoundRoute.gen"),
            handle: "src/components/routes/NotFoundRoute.gen.tsx",
          }
        ]
      }
    ]
  },
  {
    path: "*",
    lazy: () => import("./components/routes/NotFoundRoute.gen"),
    handle: "src/components/routes/NotFoundRoute.gen.tsx",
  }
];
