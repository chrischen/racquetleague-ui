/* @sourceLoc ClubPlayQueue.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  @live type joinPlayQueueInput = RelaySchemaAssets_graphql.input_JoinPlayQueueInput
  @live type playQueueWindowInput = RelaySchemaAssets_graphql.input_PlayQueueWindowInput
  @live
  type rec response_joinPlayQueue_errors = {
    message: string,
  }
  @live
  and response_joinPlayQueue_event = {
    @live id: string,
  }
  @live
  and response_joinPlayQueue_playQueue = {
    fragmentRefs: RescriptRelay.fragmentRefs<[ | #ClubPlayQueue_queue]>,
  }
  @live
  and response_joinPlayQueue = {
    errors: option<array<response_joinPlayQueue_errors>>,
    event: option<response_joinPlayQueue_event>,
    playQueue: option<response_joinPlayQueue_playQueue>,
  }
  @live
  type response = {
    joinPlayQueue: response_joinPlayQueue,
  }
  @live
  type rawResponse = response
  @live
  type variables = {
    input: joinPlayQueueInput,
  }
}

module Internal = {
  @live
  let variablesConverter: Js.Dict.t<Js.Dict.t<Js.Dict.t<string>>> = %raw(
    json`{"joinPlayQueueInput":{"windows":{"r":"playQueueWindowInput"}},"playQueueWindowInput":{},"__root":{"input":{"r":"joinPlayQueueInput"}}}`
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
    json`{"__root":{"joinPlayQueue_playQueue":{"f":""}}}`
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
    json`{"__root":{"joinPlayQueue_playQueue":{"f":""}}}`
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
}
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
  @live
  external playQueueDay_toString: RelaySchemaAssets_graphql.enum_PlayQueueDay => string = "%identity"
  @live
  external playQueueDay_input_toString: RelaySchemaAssets_graphql.enum_PlayQueueDay_input => string = "%identity"
  @live
  let playQueueDay_decode = (enum: RelaySchemaAssets_graphql.enum_PlayQueueDay): option<RelaySchemaAssets_graphql.enum_PlayQueueDay_input> => {
    switch enum {
      | FutureAddedValue(_) => None
      | valid => Some(Obj.magic(valid))
    }
  }
  @live
  let playQueueDay_fromString = (str: string): option<RelaySchemaAssets_graphql.enum_PlayQueueDay_input> => {
    playQueueDay_decode(Obj.magic(str))
  }
}

type relayOperationNode
type operationType = RescriptRelay.mutationNode<relayOperationNode>


let node: operationType = %raw(json` (function(){
var v0 = [
  {
    "defaultValue": null,
    "kind": "LocalArgument",
    "name": "input"
  }
],
v1 = [
  {
    "kind": "Variable",
    "name": "input",
    "variableName": "input"
  }
],
v2 = {
  "alias": null,
  "args": null,
  "concreteType": "Error",
  "kind": "LinkedField",
  "name": "errors",
  "plural": true,
  "selections": [
    {
      "alias": null,
      "args": null,
      "kind": "ScalarField",
      "name": "message",
      "storageKey": null
    }
  ],
  "storageKey": null
},
v3 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "id",
  "storageKey": null
},
v4 = [
  (v3/*: any*/)
],
v5 = {
  "alias": null,
  "args": null,
  "concreteType": "Event",
  "kind": "LinkedField",
  "name": "event",
  "plural": false,
  "selections": (v4/*: any*/),
  "storageKey": null
},
v6 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "startDate",
  "storageKey": null
},
v7 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "endDate",
  "storageKey": null
},
v8 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "lineUsername",
  "storageKey": null
};
return {
  "fragment": {
    "argumentDefinitions": (v0/*: any*/),
    "kind": "Fragment",
    "metadata": null,
    "name": "ClubPlayQueueJoinMutation",
    "selections": [
      {
        "alias": null,
        "args": (v1/*: any*/),
        "concreteType": "JoinPlayQueueResult",
        "kind": "LinkedField",
        "name": "joinPlayQueue",
        "plural": false,
        "selections": [
          (v2/*: any*/),
          (v5/*: any*/),
          {
            "alias": null,
            "args": null,
            "concreteType": "PlayQueue",
            "kind": "LinkedField",
            "name": "playQueue",
            "plural": false,
            "selections": [
              {
                "args": null,
                "kind": "FragmentSpread",
                "name": "ClubPlayQueue_queue"
              }
            ],
            "storageKey": null
          }
        ],
        "storageKey": null
      }
    ],
    "type": "Mutation",
    "abstractKey": null
  },
  "kind": "Request",
  "operation": {
    "argumentDefinitions": (v0/*: any*/),
    "kind": "Operation",
    "name": "ClubPlayQueueJoinMutation",
    "selections": [
      {
        "alias": null,
        "args": (v1/*: any*/),
        "concreteType": "JoinPlayQueueResult",
        "kind": "LinkedField",
        "name": "joinPlayQueue",
        "plural": false,
        "selections": [
          (v2/*: any*/),
          (v5/*: any*/),
          {
            "alias": null,
            "args": null,
            "concreteType": "PlayQueue",
            "kind": "LinkedField",
            "name": "playQueue",
            "plural": false,
            "selections": [
              (v3/*: any*/),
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
                  (v3/*: any*/),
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
                "concreteType": "PlayQueueTicket",
                "kind": "LinkedField",
                "name": "viewerTicket",
                "plural": false,
                "selections": [
                  (v3/*: any*/),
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
                    "concreteType": "PlayQueueWindow",
                    "kind": "LinkedField",
                    "name": "windows",
                    "plural": true,
                    "selections": [
                      (v6/*: any*/),
                      (v7/*: any*/)
                    ],
                    "storageKey": null
                  },
                  {
                    "alias": null,
                    "args": null,
                    "concreteType": "User",
                    "kind": "LinkedField",
                    "name": "players",
                    "plural": true,
                    "selections": [
                      (v3/*: any*/),
                      (v8/*: any*/),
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
                      (v3/*: any*/),
                      (v6/*: any*/),
                      (v7/*: any*/),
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
                                  (v3/*: any*/),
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
                                      (v3/*: any*/),
                                      (v8/*: any*/)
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
                  (v3/*: any*/),
                  {
                    "alias": null,
                    "args": null,
                    "concreteType": "User",
                    "kind": "LinkedField",
                    "name": "players",
                    "plural": true,
                    "selections": (v4/*: any*/),
                    "storageKey": null
                  }
                ],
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
    "cacheID": "14634ae1af8c31e056f25b9787894a3c",
    "id": null,
    "metadata": {},
    "name": "ClubPlayQueueJoinMutation",
    "operationKind": "mutation",
    "text": "mutation ClubPlayQueueJoinMutation(\n  $input: JoinPlayQueueInput!\n) {\n  joinPlayQueue(input: $input) {\n    errors {\n      message\n    }\n    event {\n      id\n    }\n    playQueue {\n      ...ClubPlayQueue_queue\n      id\n    }\n  }\n}\n\nfragment ClubPlayQueue_queue on PlayQueue {\n  id\n  practice\n  minPlayers\n  maxWaitMinutes\n  location {\n    id\n    name\n  }\n  viewerChoice\n  viewerTicket {\n    id\n    queuedAt\n    categories\n    dupr\n    windows {\n      startDate\n      endDate\n    }\n    players {\n      id\n      lineUsername\n      picture\n    }\n    event {\n      id\n      startDate\n      endDate\n      tags\n      rsvps(first: 10) {\n        edges {\n          node {\n            id\n            listType\n            user {\n              id\n              lineUsername\n            }\n          }\n        }\n      }\n    }\n  }\n  tickets {\n    id\n    players {\n      id\n    }\n  }\n}\n"
  }
};
})() `)


