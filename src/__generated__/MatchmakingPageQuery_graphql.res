/* @sourceLoc MatchmakingPage.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  type rec response_location_playQueue = {
    @live id: string,
  }
  and response_location_practiceQueue = {
    @live id: string,
  }
  and response_location = {
    @live id: string,
    name: option<string>,
    playQueue: option<response_location_playQueue>,
    practiceQueue: option<response_location_practiceQueue>,
    fragmentRefs: RescriptRelay.fragmentRefs<[ | #PlayQueueCard_location]>,
  }
  and response_playQueueRegion_playQueue = {
    @live id: string,
  }
  and response_playQueueRegion_practiceQueue = {
    @live id: string,
  }
  and response_playQueueRegion_venues_location = {
    @live id: string,
    name: option<string>,
  }
  and response_playQueueRegion_venues = {
    location: response_playQueueRegion_venues_location,
    waiting: int,
  }
  and response_playQueueRegion = {
    @live id: string,
    playQueue: option<response_playQueueRegion_playQueue>,
    practiceQueue: option<response_playQueueRegion_practiceQueue>,
    venues: array<response_playQueueRegion_venues>,
    waiting: int,
    fragmentRefs: RescriptRelay.fragmentRefs<[ | #PlayQueueCard_region]>,
  }
  and response_viewer_user = {
    @live id: string,
  }
  and response_viewer = {
    user: option<response_viewer_user>,
    fragmentRefs: RescriptRelay.fragmentRefs<[ | #PlayQueueCard_viewer]>,
  }
  type response = {
    location: option<response_location>,
    playQueueRegion: response_playQueueRegion,
    viewer: option<response_viewer>,
  }
  @live
  type rawResponse = response
  @live
  type variables = {
    hasVenue: bool,
    venue: string,
  }
  @live
  type refetchVariables = {
    hasVenue: option<bool>,
    venue: option<string>,
  }
  @live let makeRefetchVariables = (
    ~hasVenue=?,
    ~venue=?,
  ): refetchVariables => {
    hasVenue: hasVenue,
    venue: venue
  }

}


type queryRef

module Internal = {
  @live
  let variablesConverter: Js.Dict.t<Js.Dict.t<Js.Dict.t<string>>> = %raw(
    json`{}`
  )
  @live
  let variablesConverterMap = ()
  @live
  let convertVariables = v => v->RescriptRelay.convertObj(
    variablesConverter,
    variablesConverterMap,
    Js.undefined
  )
  @live
  type wrapResponseRaw
  @live
  let wrapResponseConverter: Js.Dict.t<Js.Dict.t<Js.Dict.t<string>>> = %raw(
    json`{"__root":{"viewer":{"f":""},"playQueueRegion":{"f":""},"location":{"f":""}}}`
  )
  @live
  let wrapResponseConverterMap = ()
  @live
  let convertWrapResponse = v => v->RescriptRelay.convertObj(
    wrapResponseConverter,
    wrapResponseConverterMap,
    Js.null
  )
  @live
  type responseRaw
  @live
  let responseConverter: Js.Dict.t<Js.Dict.t<Js.Dict.t<string>>> = %raw(
    json`{"__root":{"viewer":{"f":""},"playQueueRegion":{"f":""},"location":{"f":""}}}`
  )
  @live
  let responseConverterMap = ()
  @live
  let convertResponse = v => v->RescriptRelay.convertObj(
    responseConverter,
    responseConverterMap,
    Js.undefined
  )
  type wrapRawResponseRaw = wrapResponseRaw
  @live
  let convertWrapRawResponse = convertWrapResponse
  type rawResponseRaw = responseRaw
  @live
  let convertRawResponse = convertResponse
  type rawPreloadToken<'response> = {source: Js.Nullable.t<RescriptRelay.Observable.t<'response>>}
  external tokenToRaw: queryRef => rawPreloadToken<Types.response> = "%identity"
}
module Utils = {
  @@warning("-33")
  open Types
}

type relayOperationNode
type operationType = RescriptRelay.queryNode<relayOperationNode>


let node: operationType = %raw(json` (function(){
var v0 = {
  "defaultValue": null,
  "kind": "LocalArgument",
  "name": "hasVenue"
},
v1 = {
  "defaultValue": null,
  "kind": "LocalArgument",
  "name": "venue"
},
v2 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "id",
  "storageKey": null
},
v3 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "waiting",
  "storageKey": null
},
v4 = [
  (v2/*: any*/)
],
v5 = {
  "alias": null,
  "args": null,
  "concreteType": "PlayQueue",
  "kind": "LinkedField",
  "name": "playQueue",
  "plural": false,
  "selections": (v4/*: any*/),
  "storageKey": null
},
v6 = {
  "alias": null,
  "args": null,
  "concreteType": "PlayQueue",
  "kind": "LinkedField",
  "name": "practiceQueue",
  "plural": false,
  "selections": (v4/*: any*/),
  "storageKey": null
},
v7 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "name",
  "storageKey": null
},
v8 = {
  "alias": null,
  "args": null,
  "concreteType": "Location",
  "kind": "LinkedField",
  "name": "location",
  "plural": false,
  "selections": [
    (v2/*: any*/),
    (v7/*: any*/)
  ],
  "storageKey": null
},
v9 = {
  "alias": null,
  "args": null,
  "concreteType": "PlayQueueVenue",
  "kind": "LinkedField",
  "name": "venues",
  "plural": true,
  "selections": [
    (v3/*: any*/),
    (v8/*: any*/)
  ],
  "storageKey": null
},
v10 = [
  {
    "kind": "Variable",
    "name": "id",
    "variableName": "venue"
  }
],
v11 = [
  {
    "alias": null,
    "args": null,
    "kind": "ScalarField",
    "name": "localDate",
    "storageKey": null
  },
  {
    "alias": null,
    "args": null,
    "concreteType": "AvailabilityInterval",
    "kind": "LinkedField",
    "name": "intervals",
    "plural": true,
    "selections": [
      {
        "alias": null,
        "args": null,
        "kind": "ScalarField",
        "name": "startHour",
        "storageKey": null
      },
      {
        "alias": null,
        "args": null,
        "kind": "ScalarField",
        "name": "endHour",
        "storageKey": null
      }
    ],
    "storageKey": null
  }
],
v12 = {
  "alias": null,
  "args": null,
  "concreteType": "PlayQueueAvailabilityDay",
  "kind": "LinkedField",
  "name": "availability",
  "plural": true,
  "selections": (v11/*: any*/),
  "storageKey": null
},
v13 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "lineUsername",
  "storageKey": null
},
v14 = [
  (v2/*: any*/),
  {
    "alias": null,
    "args": null,
    "kind": "ScalarField",
    "name": "practice",
    "storageKey": null
  },
  {
    "alias": null,
    "args": null,
    "kind": "ScalarField",
    "name": "minPlayers",
    "storageKey": null
  },
  {
    "alias": null,
    "args": null,
    "kind": "ScalarField",
    "name": "maxWaitMinutes",
    "storageKey": null
  },
  (v8/*: any*/),
  {
    "alias": null,
    "args": null,
    "kind": "ScalarField",
    "name": "viewerChoice",
    "storageKey": null
  },
  {
    "alias": null,
    "args": null,
    "kind": "ScalarField",
    "name": "dates",
    "storageKey": null
  },
  {
    "alias": null,
    "args": null,
    "concreteType": "PlayQueueAvailabilityDay",
    "kind": "LinkedField",
    "name": "viewerAvailability",
    "plural": true,
    "selections": (v11/*: any*/),
    "storageKey": null
  },
  {
    "alias": null,
    "args": null,
    "concreteType": "PlayQueueTicket",
    "kind": "LinkedField",
    "name": "viewerTicket",
    "plural": false,
    "selections": [
      (v2/*: any*/),
      {
        "alias": null,
        "args": null,
        "kind": "ScalarField",
        "name": "queuedAt",
        "storageKey": null
      },
      {
        "alias": null,
        "args": null,
        "kind": "ScalarField",
        "name": "categories",
        "storageKey": null
      },
      {
        "alias": null,
        "args": null,
        "kind": "ScalarField",
        "name": "dupr",
        "storageKey": null
      },
      (v12/*: any*/),
      {
        "alias": null,
        "args": null,
        "concreteType": "User",
        "kind": "LinkedField",
        "name": "players",
        "plural": true,
        "selections": [
          (v2/*: any*/),
          (v13/*: any*/),
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "picture",
            "storageKey": null
          }
        ],
        "storageKey": null
      },
      {
        "alias": null,
        "args": null,
        "concreteType": "Event",
        "kind": "LinkedField",
        "name": "event",
        "plural": false,
        "selections": [
          (v2/*: any*/),
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "startDate",
            "storageKey": null
          },
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "endDate",
            "storageKey": null
          },
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "tags",
            "storageKey": null
          },
          {
            "alias": null,
            "args": [
              {
                "kind": "Literal",
                "name": "first",
                "value": 10
              }
            ],
            "concreteType": "EventRsvpConnection",
            "kind": "LinkedField",
            "name": "rsvps",
            "plural": false,
            "selections": [
              {
                "alias": null,
                "args": null,
                "concreteType": "EventRsvpEdge",
                "kind": "LinkedField",
                "name": "edges",
                "plural": true,
                "selections": [
                  {
                    "alias": null,
                    "args": null,
                    "concreteType": "Rsvp",
                    "kind": "LinkedField",
                    "name": "node",
                    "plural": false,
                    "selections": [
                      (v2/*: any*/),
                      {
                        "alias": null,
                        "args": null,
                        "kind": "ScalarField",
                        "name": "listType",
                        "storageKey": null
                      },
                      {
                        "alias": null,
                        "args": null,
                        "concreteType": "User",
                        "kind": "LinkedField",
                        "name": "user",
                        "plural": false,
                        "selections": [
                          (v2/*: any*/),
                          (v13/*: any*/)
                        ],
                        "storageKey": null
                      }
                    ],
                    "storageKey": null
                  }
                ],
                "storageKey": null
              }
            ],
            "storageKey": "rsvps(first:10)"
          }
        ],
        "storageKey": null
      }
    ],
    "storageKey": null
  },
  {
    "alias": null,
    "args": null,
    "concreteType": "PlayQueueTicket",
    "kind": "LinkedField",
    "name": "tickets",
    "plural": true,
    "selections": [
      (v2/*: any*/),
      {
        "alias": null,
        "args": null,
        "concreteType": "User",
        "kind": "LinkedField",
        "name": "players",
        "plural": true,
        "selections": (v4/*: any*/),
        "storageKey": null
      },
      (v12/*: any*/)
    ],
    "storageKey": null
  }
],
v15 = {
  "alias": null,
  "args": null,
  "concreteType": "PlayQueue",
  "kind": "LinkedField",
  "name": "playQueue",
  "plural": false,
  "selections": (v14/*: any*/),
  "storageKey": null
},
v16 = {
  "alias": null,
  "args": null,
  "concreteType": "PlayQueue",
  "kind": "LinkedField",
  "name": "practiceQueue",
  "plural": false,
  "selections": (v14/*: any*/),
  "storageKey": null
};
return {
  "fragment": {
    "argumentDefinitions": [
      (v0/*: any*/),
      (v1/*: any*/)
    ],
    "kind": "Fragment",
    "metadata": null,
    "name": "MatchmakingPageQuery",
    "selections": [
      {
        "alias": null,
        "args": null,
        "concreteType": "PlayQueueRegion",
        "kind": "LinkedField",
        "name": "playQueueRegion",
        "plural": false,
        "selections": [
          (v2/*: any*/),
          (v3/*: any*/),
          (v5/*: any*/),
          (v6/*: any*/),
          {
            "args": null,
            "kind": "FragmentSpread",
            "name": "PlayQueueCard_region"
          },
          (v9/*: any*/)
        ],
        "storageKey": null
      },
      {
        "condition": "hasVenue",
        "kind": "Condition",
        "passingValue": true,
        "selections": [
          {
            "alias": null,
            "args": (v10/*: any*/),
            "concreteType": "Location",
            "kind": "LinkedField",
            "name": "location",
            "plural": false,
            "selections": [
              (v2/*: any*/),
              (v7/*: any*/),
              (v5/*: any*/),
              (v6/*: any*/),
              {
                "args": null,
                "kind": "FragmentSpread",
                "name": "PlayQueueCard_location"
              }
            ],
            "storageKey": null
          }
        ]
      },
      {
        "alias": null,
        "args": null,
        "concreteType": "Viewer",
        "kind": "LinkedField",
        "name": "viewer",
        "plural": false,
        "selections": [
          {
            "alias": null,
            "args": null,
            "concreteType": "User",
            "kind": "LinkedField",
            "name": "user",
            "plural": false,
            "selections": (v4/*: any*/),
            "storageKey": null
          },
          {
            "args": null,
            "kind": "FragmentSpread",
            "name": "PlayQueueCard_viewer"
          }
        ],
        "storageKey": null
      }
    ],
    "type": "Query",
    "abstractKey": null
  },
  "kind": "Request",
  "operation": {
    "argumentDefinitions": [
      (v1/*: any*/),
      (v0/*: any*/)
    ],
    "kind": "Operation",
    "name": "MatchmakingPageQuery",
    "selections": [
      {
        "alias": null,
        "args": null,
        "concreteType": "PlayQueueRegion",
        "kind": "LinkedField",
        "name": "playQueueRegion",
        "plural": false,
        "selections": [
          (v2/*: any*/),
          (v3/*: any*/),
          (v15/*: any*/),
          (v16/*: any*/),
          (v9/*: any*/)
        ],
        "storageKey": null
      },
      {
        "condition": "hasVenue",
        "kind": "Condition",
        "passingValue": true,
        "selections": [
          {
            "alias": null,
            "args": (v10/*: any*/),
            "concreteType": "Location",
            "kind": "LinkedField",
            "name": "location",
            "plural": false,
            "selections": [
              (v2/*: any*/),
              (v7/*: any*/),
              (v15/*: any*/),
              (v16/*: any*/)
            ],
            "storageKey": null
          }
        ]
      },
      {
        "alias": null,
        "args": null,
        "concreteType": "Viewer",
        "kind": "LinkedField",
        "name": "viewer",
        "plural": false,
        "selections": [
          {
            "alias": null,
            "args": null,
            "concreteType": "User",
            "kind": "LinkedField",
            "name": "user",
            "plural": false,
            "selections": [
              (v2/*: any*/),
              {
                "alias": null,
                "args": null,
                "concreteType": "DuprLink",
                "kind": "LinkedField",
                "name": "dupr",
                "plural": false,
                "selections": [
                  {
                    "alias": null,
                    "args": null,
                    "kind": "ScalarField",
                    "name": "access",
                    "storageKey": null
                  },
                  {
                    "alias": null,
                    "args": null,
                    "kind": "ScalarField",
                    "name": "needsReconnect",
                    "storageKey": null
                  }
                ],
                "storageKey": null
              }
            ],
            "storageKey": null
          },
          {
            "alias": null,
            "args": null,
            "concreteType": "User",
            "kind": "LinkedField",
            "name": "profile",
            "plural": false,
            "selections": [
              (v2/*: any*/),
              {
                "alias": null,
                "args": null,
                "kind": "ScalarField",
                "name": "gender",
                "storageKey": null
              }
            ],
            "storageKey": null
          }
        ],
        "storageKey": null
      }
    ]
  },
  "params": {
    "cacheID": "a19e4823a1b5475f4dd378c104e4c6ff",
    "id": null,
    "metadata": {},
    "name": "MatchmakingPageQuery",
    "operationKind": "query",
    "text": "query MatchmakingPageQuery(\n  $venue: ID!\n  $hasVenue: Boolean!\n) {\n  playQueueRegion {\n    id\n    waiting\n    playQueue {\n      id\n    }\n    practiceQueue {\n      id\n    }\n    ...PlayQueueCard_region\n    venues {\n      waiting\n      location {\n        id\n        name\n      }\n    }\n  }\n  location(id: $venue) @include(if: $hasVenue) {\n    id\n    name\n    playQueue {\n      id\n    }\n    practiceQueue {\n      id\n    }\n    ...PlayQueueCard_location\n  }\n  viewer {\n    user {\n      id\n    }\n    ...PlayQueueCard_viewer\n  }\n}\n\nfragment PlayQueueCard_location on Location {\n  id\n  playQueue {\n    ...PlayQueueCard_queue\n    id\n  }\n  practiceQueue {\n    ...PlayQueueCard_queue\n    id\n  }\n}\n\nfragment PlayQueueCard_queue on PlayQueue {\n  id\n  practice\n  minPlayers\n  maxWaitMinutes\n  location {\n    id\n    name\n  }\n  viewerChoice\n  dates\n  viewerAvailability {\n    localDate\n    intervals {\n      startHour\n      endHour\n    }\n  }\n  viewerTicket {\n    id\n    queuedAt\n    categories\n    dupr\n    availability {\n      localDate\n      intervals {\n        startHour\n        endHour\n      }\n    }\n    players {\n      id\n      lineUsername\n      picture\n    }\n    event {\n      id\n      startDate\n      endDate\n      tags\n      rsvps(first: 10) {\n        edges {\n          node {\n            id\n            listType\n            user {\n              id\n              lineUsername\n            }\n          }\n        }\n      }\n    }\n  }\n  tickets {\n    id\n    players {\n      id\n    }\n    availability {\n      localDate\n      intervals {\n        startHour\n        endHour\n      }\n    }\n  }\n}\n\nfragment PlayQueueCard_region on PlayQueueRegion {\n  id\n  playQueue {\n    ...PlayQueueCard_queue\n    id\n  }\n  practiceQueue {\n    ...PlayQueueCard_queue\n    id\n  }\n}\n\nfragment PlayQueueCard_viewer on Viewer {\n  user {\n    id\n    dupr {\n      access\n      needsReconnect\n    }\n  }\n  profile {\n    id\n    gender\n  }\n}\n"
  }
};
})() `)

let load: (
  ~environment: RescriptRelay.Environment.t,
  ~variables: Types.variables,
  ~fetchPolicy: RescriptRelay.fetchPolicy=?,
  ~fetchKey: string=?,
  ~networkCacheConfig: RescriptRelay.cacheConfig=?,
) => queryRef = (
  ~environment,
  ~variables,
  ~fetchPolicy=?,
  ~fetchKey=?,
  ~networkCacheConfig=?,
) =>
  RescriptRelay.loadQuery(
    environment,
    node,
    variables->Internal.convertVariables,
    {
      fetchKey,
      fetchPolicy,
      networkCacheConfig,
    },
  )
  
let queryRefToObservable = token => {
  let raw = token->Internal.tokenToRaw
  raw.source->Js.Nullable.toOption
}
  
let queryRefToPromise = token => {
  Js.Promise.make((~resolve, ~reject as _) => {
    switch token->queryRefToObservable {
    | None => resolve(Error())
    | Some(o) =>
      open RescriptRelay.Observable
      let _: subscription = o->subscribe(makeObserver(~complete=() => resolve(Ok())))
    }
  })
}
