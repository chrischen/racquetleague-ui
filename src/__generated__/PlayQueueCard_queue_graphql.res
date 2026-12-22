/* @sourceLoc PlayQueueCard.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  type rec fragment_location = {
    @live id: string,
    name: option<string>,
  }
  and fragment_tickets_availability_intervals = {
    endHour: int,
    startHour: int,
  }
  and fragment_tickets_availability = {
    intervals: array<fragment_tickets_availability_intervals>,
    localDate: string,
  }
  and fragment_tickets_players = {
    @live id: string,
  }
  and fragment_tickets = {
    availability: array<fragment_tickets_availability>,
    @live id: string,
    players: array<fragment_tickets_players>,
  }
  and fragment_viewerAvailability_intervals = {
    endHour: int,
    startHour: int,
  }
  and fragment_viewerAvailability = {
    intervals: array<fragment_viewerAvailability_intervals>,
    localDate: string,
  }
  and fragment_viewerTicket_availability_intervals = {
    endHour: int,
    startHour: int,
  }
  and fragment_viewerTicket_availability = {
    intervals: array<fragment_viewerTicket_availability_intervals>,
    localDate: string,
  }
  and fragment_viewerTicket_event_rsvps_edges_node_user = {
    @live id: string,
    lineUsername: option<string>,
  }
  and fragment_viewerTicket_event_rsvps_edges_node = {
    @live id: string,
    listType: option<int>,
    user: option<fragment_viewerTicket_event_rsvps_edges_node_user>,
  }
  and fragment_viewerTicket_event_rsvps_edges = {
    node: option<fragment_viewerTicket_event_rsvps_edges_node>,
  }
  and fragment_viewerTicket_event_rsvps = {
    edges: option<array<option<fragment_viewerTicket_event_rsvps_edges>>>,
  }
  and fragment_viewerTicket_event = {
    endDate: option<Util.Datetime.t>,
    @live id: string,
    rsvps: option<fragment_viewerTicket_event_rsvps>,
    startDate: option<Util.Datetime.t>,
    tags: option<array<string>>,
  }
  and fragment_viewerTicket_players = {
    @live id: string,
    lineUsername: option<string>,
    picture: option<string>,
  }
  and fragment_viewerTicket_windows = {
    endDate: Util.Datetime.t,
    startDate: Util.Datetime.t,
  }
  and fragment_viewerTicket = {
    anytime: bool,
    availability: array<fragment_viewerTicket_availability>,
    categories: array<RelaySchemaAssets_graphql.enum_PlayQueueCategory>,
    dupr: bool,
    event: option<fragment_viewerTicket_event>,
    @live id: string,
    players: array<fragment_viewerTicket_players>,
    queuedAt: Util.Datetime.t,
    windows: array<fragment_viewerTicket_windows>,
  }
  type fragment = {
    dates: array<string>,
    @live id: string,
    location: option<fragment_location>,
    maxWaitMinutes: int,
    minPlayers: int,
    practice: bool,
    tickets: array<fragment_tickets>,
    viewerAvailability: array<fragment_viewerAvailability>,
    viewerChoice: option<int>,
    viewerTicket: option<fragment_viewerTicket>,
  }
}

module Internal = {
  @live
  type fragmentRaw
  @live
  let fragmentConverter: Js.Dict.t<Js.Dict.t<Js.Dict.t<string>>> = %raw(
    json`{"__root":{"viewerTicket_windows_startDate":{"c":"Util.Datetime"},"viewerTicket_windows_endDate":{"c":"Util.Datetime"},"viewerTicket_queuedAt":{"c":"Util.Datetime"},"viewerTicket_event_startDate":{"c":"Util.Datetime"},"viewerTicket_event_endDate":{"c":"Util.Datetime"}}}`
  )
  @live
  let fragmentConverterMap = {
    "Util.Datetime": Util.Datetime.parse,
  }
  @live
  let convertFragment = v => v->RescriptRelay.convertObj(
    fragmentConverter,
    fragmentConverterMap,
    Js.undefined
  )
}

type t
type fragmentRef
external getFragmentRef:
  RescriptRelay.fragmentRefs<[> | #PlayQueueCard_queue]> => fragmentRef = "%identity"

module Utils = {
  @@warning("-33")
  open Types
  @live
  external playQueueCategory_toString: RelaySchemaAssets_graphql.enum_PlayQueueCategory => string = "%identity"
  @live
  external playQueueCategory_input_toString: RelaySchemaAssets_graphql.enum_PlayQueueCategory_input => string = "%identity"
  @live
  let playQueueCategory_decode = (enum: RelaySchemaAssets_graphql.enum_PlayQueueCategory): option<RelaySchemaAssets_graphql.enum_PlayQueueCategory_input> => {
    switch enum {
      | FutureAddedValue(_) => None
      | valid => Some(Obj.magic(valid))
    }
  }
  @live
  let playQueueCategory_fromString = (str: string): option<RelaySchemaAssets_graphql.enum_PlayQueueCategory_input> => {
    playQueueCategory_decode(Obj.magic(str))
  }
}

type relayOperationNode
type operationType = RescriptRelay.fragmentNode<relayOperationNode>


let node: operationType = %raw(json` (function(){
var v0 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "id",
  "storageKey": null
},
v1 = [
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
v2 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "startDate",
  "storageKey": null
},
v3 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "endDate",
  "storageKey": null
},
v4 = {
  "alias": null,
  "args": null,
  "concreteType": "PlayQueueAvailabilityDay",
  "kind": "LinkedField",
  "name": "availability",
  "plural": true,
  "selections": (v1/*: any*/),
  "storageKey": null
},
v5 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "lineUsername",
  "storageKey": null
};
return {
  "argumentDefinitions": [],
  "kind": "Fragment",
  "metadata": null,
  "name": "PlayQueueCard_queue",
  "selections": [
    (v0/*: any*/),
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
    {
      "alias": null,
      "args": null,
      "concreteType": "Location",
      "kind": "LinkedField",
      "name": "location",
      "plural": false,
      "selections": [
        (v0/*: any*/),
        {
          "alias": null,
          "args": null,
          "kind": "ScalarField",
          "name": "name",
          "storageKey": null
        }
      ],
      "storageKey": null
    },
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
      "selections": (v1/*: any*/),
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
        (v0/*: any*/),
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
        {
          "alias": null,
          "args": null,
          "kind": "ScalarField",
          "name": "anytime",
          "storageKey": null
        },
        {
          "alias": null,
          "args": null,
          "concreteType": "PlayQueueWindow",
          "kind": "LinkedField",
          "name": "windows",
          "plural": true,
          "selections": [
            (v2/*: any*/),
            (v3/*: any*/)
          ],
          "storageKey": null
        },
        (v4/*: any*/),
        {
          "alias": null,
          "args": null,
          "concreteType": "User",
          "kind": "LinkedField",
          "name": "players",
          "plural": true,
          "selections": [
            (v0/*: any*/),
            (v5/*: any*/),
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
            (v0/*: any*/),
            (v2/*: any*/),
            (v3/*: any*/),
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
                        (v0/*: any*/),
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
                            (v0/*: any*/),
                            (v5/*: any*/)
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
        (v0/*: any*/),
        {
          "alias": null,
          "args": null,
          "concreteType": "User",
          "kind": "LinkedField",
          "name": "players",
          "plural": true,
          "selections": [
            (v0/*: any*/)
          ],
          "storageKey": null
        },
        (v4/*: any*/)
      ],
      "storageKey": null
    }
  ],
  "type": "PlayQueue",
  "abstractKey": null
};
})() `)

