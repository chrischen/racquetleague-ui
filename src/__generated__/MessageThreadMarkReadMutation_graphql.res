/* @sourceLoc MessageThread.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  @live
  type rec response_markDirectMessagesRead_errors = {
    message: string,
  }
  @live
  and response_markDirectMessagesRead = {
    errors: option<array<response_markDirectMessagesRead_errors>>,
  }
  @live
  type response = {
    markDirectMessagesRead: response_markDirectMessagesRead,
  }
  @live
  type rawResponse = response
  @live
  type variables = {
    lastReadMessageId: string,
    withUserId: string,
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
    json`{}`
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
    json`{}`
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
}

type relayOperationNode
type operationType = RescriptRelay.mutationNode<relayOperationNode>


let node: operationType = %raw(json` (function(){
var v0 = {
  "defaultValue": null,
  "kind": "LocalArgument",
  "name": "lastReadMessageId"
},
v1 = {
  "defaultValue": null,
  "kind": "LocalArgument",
  "name": "withUserId"
},
v2 = [
  {
    "alias": null,
    "args": [
      {
        "kind": "Variable",
        "name": "lastReadMessageId",
        "variableName": "lastReadMessageId"
      },
      {
        "kind": "Variable",
        "name": "withUserId",
        "variableName": "withUserId"
      }
    ],
    "concreteType": "MarkDirectMessagesReadResult",
    "kind": "LinkedField",
    "name": "markDirectMessagesRead",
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
      }
    ],
    "storageKey": null
  }
];
return {
  "fragment": {
    "argumentDefinitions": [
      (v0/*: any*/),
      (v1/*: any*/)
    ],
    "kind": "Fragment",
    "metadata": null,
    "name": "MessageThreadMarkReadMutation",
    "selections": (v2/*: any*/),
    "type": "Mutation",
    "abstractKey": null
  },
  "kind": "Request",
  "operation": {
    "argumentDefinitions": [
      (v1/*: any*/),
      (v0/*: any*/)
    ],
    "kind": "Operation",
    "name": "MessageThreadMarkReadMutation",
    "selections": (v2/*: any*/)
  },
  "params": {
    "cacheID": "6594e09cb1eaeae3ff449cb6bb5a7ddb",
    "id": null,
    "metadata": {},
    "name": "MessageThreadMarkReadMutation",
    "operationKind": "mutation",
    "text": "mutation MessageThreadMarkReadMutation(\n  $withUserId: ID!\n  $lastReadMessageId: ID!\n) {\n  markDirectMessagesRead(withUserId: $withUserId, lastReadMessageId: $lastReadMessageId) {\n    errors {\n      message\n    }\n  }\n}\n"
  }
};
})() `)


