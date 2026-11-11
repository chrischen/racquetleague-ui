/* @sourceLoc EnableFeatureFromUrl.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  @live type enableFeatureInput = RelaySchemaAssets_graphql.input_EnableFeatureInput
  @live
  type rec response_enableFeature_errors = {
    message: string,
  }
  @live
  and response_enableFeature_viewer = {
    features: array<RelaySchemaAssets_graphql.enum_Feature>,
    @live id: string,
  }
  @live
  and response_enableFeature = {
    errors: option<array<response_enableFeature_errors>>,
    viewer: option<response_enableFeature_viewer>,
  }
  @live
  type response = {
    enableFeature: response_enableFeature,
  }
  @live
  type rawResponse = response
  @live
  type variables = {
    input: enableFeatureInput,
  }
}

module Internal = {
  @live
  let variablesConverter: Js.Dict.t<Js.Dict.t<Js.Dict.t<string>>> = %raw(
    json`{"enableFeatureInput":{},"__root":{"input":{"r":"enableFeatureInput"}}}`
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
  external feature_toString: RelaySchemaAssets_graphql.enum_Feature => string = "%identity"
  @live
  external feature_input_toString: RelaySchemaAssets_graphql.enum_Feature_input => string = "%identity"
  @live
  let feature_decode = (enum: RelaySchemaAssets_graphql.enum_Feature): option<RelaySchemaAssets_graphql.enum_Feature_input> => {
    switch enum {
      | FutureAddedValue(_) => None
      | valid => Some(Obj.magic(valid))
    }
  }
  @live
  let feature_fromString = (str: string): option<RelaySchemaAssets_graphql.enum_Feature_input> => {
    feature_decode(Obj.magic(str))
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
    "alias": null,
    "args": [
      {
        "kind": "Variable",
        "name": "input",
        "variableName": "input"
      }
    ],
    "concreteType": "EnableFeatureResult",
    "kind": "LinkedField",
    "name": "enableFeature",
    "plural": false,
    "selections": [
      {
        "alias": null,
        "args": null,
        "concreteType": "User",
        "kind": "LinkedField",
        "name": "viewer",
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
            "name": "features",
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
    "name": "EnableFeatureFromUrlMutation",
    "selections": (v1/*: any*/),
    "type": "Mutation",
    "abstractKey": null
  },
  "kind": "Request",
  "operation": {
    "argumentDefinitions": (v0/*: any*/),
    "kind": "Operation",
    "name": "EnableFeatureFromUrlMutation",
    "selections": (v1/*: any*/)
  },
  "params": {
    "cacheID": "73040d54db6254dff488e2ef78a4afb4",
    "id": null,
    "metadata": {},
    "name": "EnableFeatureFromUrlMutation",
    "operationKind": "mutation",
    "text": "mutation EnableFeatureFromUrlMutation(\n  $input: EnableFeatureInput!\n) {\n  enableFeature(input: $input) {\n    viewer {\n      id\n      features\n    }\n    errors {\n      message\n    }\n  }\n}\n"
  }
};
})() `)


