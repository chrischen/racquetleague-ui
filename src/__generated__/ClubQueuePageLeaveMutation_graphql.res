/* @sourceLoc ClubQueuePage.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  @live
  type rec response_leavePlayQueue_errors = {
    message: string,
  }
  @live
  and response_leavePlayQueue_playQueue_tickets_players = {
    gender: option<RelaySchemaAssets_graphql.enum_Gender>,
    @live id: string,
    lineUsername: option<string>,
    picture: option<string>,
  }
  @live
  and response_leavePlayQueue_playQueue_tickets = {
    categories: array<RelaySchemaAssets_graphql.enum_PlayQueueCategory>,
    dupr: bool,
    @live id: string,
    players: array<response_leavePlayQueue_playQueue_tickets_players>,
    queuedAt: Util.Datetime.t,
  }
  @live
  and response_leavePlayQueue_playQueue_viewerTicket = {
    @live id: string,
  }
  @live
  and response_leavePlayQueue_playQueue = {
    @live id: string,
    tickets: array<response_leavePlayQueue_playQueue_tickets>,
    viewerTicket: option<response_leavePlayQueue_playQueue_viewerTicket>,
  }
  @live
  and response_leavePlayQueue = {
    errors: option<array<response_leavePlayQueue_errors>>,
    playQueue: option<response_leavePlayQueue_playQueue>,
  }
  @live
  type response = {
    leavePlayQueue: response_leavePlayQueue,
  }
  @live
  type rawResponse = response
  @live
  type variables = {
    queueId: string,
  }
}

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
    json`{"__root":{"leavePlayQueue_playQueue_tickets_queuedAt":{"c":"Util.Datetime"}}}`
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
    json`{"__root":{"leavePlayQueue_playQueue_tickets_queuedAt":{"c":"Util.Datetime"}}}`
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
    "name": "queueId"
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
  {
    "alias": null,
    "args": [
      {
        "kind": "Variable",
        "name": "queueId",
        "variableName": "queueId"
      }
    ],
    "concreteType": "LeavePlayQueueResult",
    "kind": "LinkedField",
    "name": "leavePlayQueue",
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
            "selections": [
              (v1/*: any*/)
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
    "name": "ClubQueuePageLeaveMutation",
    "selections": (v2/*: any*/),
    "type": "Mutation",
    "abstractKey": null
  },
  "kind": "Request",
  "operation": {
    "argumentDefinitions": (v0/*: any*/),
    "kind": "Operation",
    "name": "ClubQueuePageLeaveMutation",
    "selections": (v2/*: any*/)
  },
  "params": {
    "cacheID": "79262a842d5b22d5766962b68dec7eda",
    "id": null,
    "metadata": {},
    "name": "ClubQueuePageLeaveMutation",
    "operationKind": "mutation",
    "text": "mutation ClubQueuePageLeaveMutation(\n  $queueId: ID!\n) {\n  leavePlayQueue(queueId: $queueId) {\n    errors {\n      message\n    }\n    playQueue {\n      id\n      viewerTicket {\n        id\n      }\n      tickets {\n        id\n        dupr\n        categories\n        queuedAt\n        players {\n          id\n          lineUsername\n          picture\n          gender\n        }\n      }\n    }\n  }\n}\n"
  }
};
})() `)


