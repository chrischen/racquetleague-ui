/* @sourceLoc ClubQueuePage.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  @live type joinPlayQueueInput = RelaySchemaAssets_graphql.input_JoinPlayQueueInput
  @live
  type rec response_joinPlayQueue_errors = {
    message: string,
  }
  @live
  and response_joinPlayQueue_event = {
    @live id: string,
  }
  @live
  and response_joinPlayQueue_playQueue_tickets_players = {
    gender: option<RelaySchemaAssets_graphql.enum_Gender>,
    @live id: string,
    lineUsername: option<string>,
    picture: option<string>,
  }
  @live
  and response_joinPlayQueue_playQueue_tickets = {
    categories: array<RelaySchemaAssets_graphql.enum_PlayQueueCategory>,
    dupr: bool,
    @live id: string,
    players: array<response_joinPlayQueue_playQueue_tickets_players>,
    queuedAt: Util.Datetime.t,
  }
  @live
  and response_joinPlayQueue_playQueue_viewerTicket = {
    @live id: string,
  }
  @live
  and response_joinPlayQueue_playQueue = {
    @live id: string,
    tickets: array<response_joinPlayQueue_playQueue_tickets>,
    viewerTicket: option<response_joinPlayQueue_playQueue_viewerTicket>,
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
    json`{"joinPlayQueueInput":{},"__root":{"input":{"r":"joinPlayQueueInput"}}}`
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
    json`{"__root":{"joinPlayQueue_playQueue_tickets_queuedAt":{"c":"Util.Datetime"}}}`
  )
  @live
  let wrapResponseConverterMap = {
    "Util.Datetime": Util.Datetime.serialize,
  }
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
    json`{"__root":{"joinPlayQueue_playQueue_tickets_queuedAt":{"c":"Util.Datetime"}}}`
  )
  @live
  let responseConverterMap = {
    "Util.Datetime": Util.Datetime.parse,
  }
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
  external gender_toString: RelaySchemaAssets_graphql.enum_Gender => string = "%identity"
  @live
  external gender_input_toString: RelaySchemaAssets_graphql.enum_Gender_input => string = "%identity"
  @live
  let gender_decode = (enum: RelaySchemaAssets_graphql.enum_Gender): option<RelaySchemaAssets_graphql.enum_Gender_input> => {
    switch enum {
      | FutureAddedValue(_) => None
      | valid => Some(Obj.magic(valid))
    }
  }
  @live
  let gender_fromString = (str: string): option<RelaySchemaAssets_graphql.enum_Gender_input> => {
    gender_decode(Obj.magic(str))
  }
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
type operationType = RescriptRelay.mutationNode<relayOperationNode>


let node: operationType = %raw(json` (function(){
var v0 = [
  {
    "defaultValue": null,
    "kind": "LocalArgument",
    "name": "input"
  }
],
v1 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "id",
  "storageKey": null
},
v2 = [
  (v1/*: any*/)
],
v3 = [
  {
    "alias": null,
    "args": [
      {
        "kind": "Variable",
        "name": "input",
        "variableName": "input"
      }
    ],
    "concreteType": "JoinPlayQueueResult",
    "kind": "LinkedField",
    "name": "joinPlayQueue",
    "plural": false,
    "selections": [
      {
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
      {
        "alias": null,
        "args": null,
        "concreteType": "Event",
        "kind": "LinkedField",
        "name": "event",
        "plural": false,
        "selections": (v2/*: any*/),
        "storageKey": null
      },
      {
        "alias": null,
        "args": null,
        "concreteType": "PlayQueue",
        "kind": "LinkedField",
        "name": "playQueue",
        "plural": false,
        "selections": [
          (v1/*: any*/),
          {
            "alias": null,
            "args": null,
            "concreteType": "PlayQueueTicket",
            "kind": "LinkedField",
            "name": "viewerTicket",
            "plural": false,
            "selections": (v2/*: any*/),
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
              (v1/*: any*/),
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
                "name": "categories",
                "storageKey": null
              },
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
                "concreteType": "User",
                "kind": "LinkedField",
                "name": "players",
                "plural": true,
                "selections": [
                  (v1/*: any*/),
                  {
                    "alias": null,
                    "args": null,
                    "kind": "ScalarField",
                    "name": "lineUsername",
                    "storageKey": null
                  },
                  {
                    "alias": null,
                    "args": null,
                    "kind": "ScalarField",
                    "name": "picture",
                    "storageKey": null
                  },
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
        ],
        "storageKey": null
      }
    ],
    "storageKey": null
  }
];
return {
  "fragment": {
    "argumentDefinitions": (v0/*: any*/),
    "kind": "Fragment",
    "metadata": null,
    "name": "ClubQueuePageJoinMutation",
    "selections": (v3/*: any*/),
    "type": "Mutation",
    "abstractKey": null
  },
  "kind": "Request",
  "operation": {
    "argumentDefinitions": (v0/*: any*/),
    "kind": "Operation",
    "name": "ClubQueuePageJoinMutation",
    "selections": (v3/*: any*/)
  },
  "params": {
    "cacheID": "4a0f7e2a8a55e92ca17c9a0ec6fa9018",
    "id": null,
    "metadata": {},
    "name": "ClubQueuePageJoinMutation",
    "operationKind": "mutation",
    "text": "mutation ClubQueuePageJoinMutation(\n  $input: JoinPlayQueueInput!\n) {\n  joinPlayQueue(input: $input) {\n    errors {\n      message\n    }\n    event {\n      id\n    }\n    playQueue {\n      id\n      viewerTicket {\n        id\n      }\n      tickets {\n        id\n        dupr\n        categories\n        queuedAt\n        players {\n          id\n          lineUsername\n          picture\n          gender\n        }\n      }\n    }\n  }\n}\n"
  }
};
})() `)


