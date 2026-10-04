/* @sourceLoc ClubEventsMerge.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  @live type mergeEventsInput = RelaySchemaAssets_graphql.input_MergeEventsInput
  @live
  type rec response_mergeEvents_errors = {
    message: string,
  }
  @live
  and response_mergeEvents_event = {
    details: option<string>,
    endDate: option<Util.Datetime.t>,
    @live id: string,
    maxRsvps: option<int>,
    startDate: option<Util.Datetime.t>,
    title: option<string>,
  }
  @live
  and response_mergeEvents = {
    errors: option<array<response_mergeEvents_errors>>,
    event: option<response_mergeEvents_event>,
  }
  @live
  type response = {
    mergeEvents: response_mergeEvents,
  }
  @live
  type rawResponse = response
  @live
  type variables = {
    input: mergeEventsInput,
  }
}

module Internal = {
  @live
  let variablesConverter: Js.Dict.t<Js.Dict.t<Js.Dict.t<string>>> = %raw(
    json`{"mergeEventsInput":{},"__root":{"input":{"r":"mergeEventsInput"}}}`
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
    json`{"__root":{"mergeEvents_event_startDate":{"c":"Util.Datetime"},"mergeEvents_event_endDate":{"c":"Util.Datetime"}}}`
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
    json`{"__root":{"mergeEvents_event_startDate":{"c":"Util.Datetime"},"mergeEvents_event_endDate":{"c":"Util.Datetime"}}}`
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
    "concreteType": "MergeEventsResult",
    "kind": "LinkedField",
    "name": "mergeEvents",
    "plural": false,
    "selections": [
      {
        "alias": null,
        "args": null,
        "concreteType": "Event",
        "kind": "LinkedField",
        "name": "event",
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
            "name": "title",
            "storageKey": null
          },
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
            "name": "maxRsvps",
            "storageKey": null
          },
          {
            "alias": null,
            "args": null,
            "kind": "ScalarField",
            "name": "details",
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
    "name": "ClubEventsMergeMutation",
    "selections": (v1/*: any*/),
    "type": "Mutation",
    "abstractKey": null
  },
  "kind": "Request",
  "operation": {
    "argumentDefinitions": (v0/*: any*/),
    "kind": "Operation",
    "name": "ClubEventsMergeMutation",
    "selections": (v1/*: any*/)
  },
  "params": {
    "cacheID": "788224cb7c46c1b268f682f6f0675d40",
    "id": null,
    "metadata": {},
    "name": "ClubEventsMergeMutation",
    "operationKind": "mutation",
    "text": "mutation ClubEventsMergeMutation(\n  $input: MergeEventsInput!\n) {\n  mergeEvents(input: $input) {\n    event {\n      id\n      title\n      startDate\n      endDate\n      maxRsvps\n      details\n    }\n    errors {\n      message\n    }\n  }\n}\n"
  }
};
})() `)


