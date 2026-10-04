/* @sourceLoc MessageThread.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  @live
  type rec response_markInboxRead_viewerMetadata = {
    @live id: string,
    unreadInboxCount: int,
  }
  @live
  and response_markInboxRead = {
    viewerMetadata: option<response_markInboxRead_viewerMetadata>,
  }
  @live
  type response = {
    markInboxRead: response_markInboxRead,
  }
  @live
  type rawResponse = response
  @live
  type variables = {
    lastReadMessageId: string,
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
var v0 = [
  {
    "defaultValue": null,
    "kind": "LocalArgument",
    "name": "lastReadMessageId"
  }
],
v1 = [
  {
    "alias": null,
    "args": [
      {
        "kind": "Variable",
        "name": "lastReadMessageId",
        "variableName": "lastReadMessageId"
      }
    ],
    "concreteType": "MarkInboxReadResult",
    "kind": "LinkedField",
    "name": "markInboxRead",
    "plural": false,
    "selections": [
      {
        "alias": null,
        "args": null,
        "concreteType": "ViewerMetadata",
        "kind": "LinkedField",
        "name": "viewerMetadata",
        "plural": false,
        "selections": [
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "id",
            "storageKey": null
          },
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "unreadInboxCount",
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
    "name": "MessageThreadMarkReadMutation",
    "selections": (v1/*: any*/),
    "type": "Mutation",
    "abstractKey": null
  },
  "kind": "Request",
  "operation": {
    "argumentDefinitions": (v0/*: any*/),
    "kind": "Operation",
    "name": "MessageThreadMarkReadMutation",
    "selections": (v1/*: any*/)
  },
  "params": {
    "cacheID": "a4e0b7127b7067890b3c82a0e30d5917",
    "id": null,
    "metadata": {},
    "name": "MessageThreadMarkReadMutation",
    "operationKind": "mutation",
    "text": "mutation MessageThreadMarkReadMutation(\n  $lastReadMessageId: ID!\n) {\n  markInboxRead(lastReadMessageId: $lastReadMessageId) {\n    viewerMetadata {\n      id\n      unreadInboxCount\n    }\n  }\n}\n"
  }
};
})() `)


