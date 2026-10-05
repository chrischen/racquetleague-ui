/* @sourceLoc DuprSubmissionPanel.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  @live
  type rec response_withdrawDuprMatch_errors = {
    message: string,
  }
  @live
  and response_withdrawDuprMatch_submissions = {
    error: option<string>,
    identifier: string,
    losers: array<string>,
    score: option<array<float>>,
    status: RelaySchemaAssets_graphql.enum_DuprSubmissionStatus,
    winners: array<string>,
  }
  @live
  and response_withdrawDuprMatch = {
    errors: option<array<response_withdrawDuprMatch_errors>>,
    submissions: option<array<response_withdrawDuprMatch_submissions>>,
  }
  @live
  type response = {
    withdrawDuprMatch: response_withdrawDuprMatch,
  }
  @live
  type rawResponse = response
  @live
  type variables = {
    eventId: string,
    identifier: string,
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
  @live
  external duprSubmissionStatus_toString: RelaySchemaAssets_graphql.enum_DuprSubmissionStatus => string = "%identity"
  @live
  external duprSubmissionStatus_input_toString: RelaySchemaAssets_graphql.enum_DuprSubmissionStatus_input => string = "%identity"
  @live
  let duprSubmissionStatus_decode = (enum: RelaySchemaAssets_graphql.enum_DuprSubmissionStatus): option<RelaySchemaAssets_graphql.enum_DuprSubmissionStatus_input> => {
    switch enum {
      | FutureAddedValue(_) => None
      | valid => Some(Obj.magic(valid))
    }
  }
  @live
  let duprSubmissionStatus_fromString = (str: string): option<RelaySchemaAssets_graphql.enum_DuprSubmissionStatus_input> => {
    duprSubmissionStatus_decode(Obj.magic(str))
  }
}

type relayOperationNode
type operationType = RescriptRelay.mutationNode<relayOperationNode>


let node: operationType = %raw(json` (function(){
var v0 = [
  {
    "defaultValue": null,
    "kind": "LocalArgument",
    "name": "eventId"
  },
  {
    "defaultValue": null,
    "kind": "LocalArgument",
    "name": "identifier"
  }
],
v1 = [
  {
    "alias": null,
    "args": [
      {
        "kind": "Variable",
        "name": "eventId",
        "variableName": "eventId"
      },
      {
        "kind": "Variable",
        "name": "identifier",
        "variableName": "identifier"
      }
    ],
    "concreteType": "DuprSubmitResult",
    "kind": "LinkedField",
    "name": "withdrawDuprMatch",
    "plural": false,
    "selections": [
      {
        "alias": null,
        "args": null,
        "concreteType": "DuprMatchSubmission",
        "kind": "LinkedField",
        "name": "submissions",
        "plural": true,
        "selections": [
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "identifier",
            "storageKey": null
          },
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "status",
            "storageKey": null
          },
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "error",
            "storageKey": null
          },
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "winners",
            "storageKey": null
          },
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "losers",
            "storageKey": null
          },
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "score",
            "storageKey": null
          }
        ],
        "storageKey": null
      },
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
    "argumentDefinitions": (v0/*: any*/),
    "kind": "Fragment",
    "metadata": null,
    "name": "DuprSubmissionPanelWithdrawMutation",
    "selections": (v1/*: any*/),
    "type": "Mutation",
    "abstractKey": null
  },
  "kind": "Request",
  "operation": {
    "argumentDefinitions": (v0/*: any*/),
    "kind": "Operation",
    "name": "DuprSubmissionPanelWithdrawMutation",
    "selections": (v1/*: any*/)
  },
  "params": {
    "cacheID": "24315456e19a90421f18efde876b6076",
    "id": null,
    "metadata": {},
    "name": "DuprSubmissionPanelWithdrawMutation",
    "operationKind": "mutation",
    "text": "mutation DuprSubmissionPanelWithdrawMutation(\n  $eventId: ID!\n  $identifier: String!\n) {\n  withdrawDuprMatch(eventId: $eventId, identifier: $identifier) {\n    submissions {\n      identifier\n      status\n      error\n      winners\n      losers\n      score\n    }\n    errors {\n      message\n    }\n  }\n}\n"
  }
};
})() `)


