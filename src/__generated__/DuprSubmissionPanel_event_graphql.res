/* @sourceLoc DuprSubmissionPanel.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  type rec fragment_duprSubmissions = {
    error: option<string>,
    identifier: string,
    losers: array<string>,
    score: option<array<float>>,
    status: RelaySchemaAssets_graphql.enum_DuprSubmissionStatus,
    winners: array<string>,
  }
  type fragment = {
    duprSubmissions: option<array<fragment_duprSubmissions>>,
    @live id: string,
  }
}

module Internal = {
  @live
  type fragmentRaw
  @live
  let fragmentConverter: Js.Dict.t<Js.Dict.t<Js.Dict.t<string>>> = %raw(
    json`{}`
  )
  @live
  let fragmentConverterMap = ()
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
  RescriptRelay.fragmentRefs<[> | #DuprSubmissionPanel_event]> => fragmentRef = "%identity"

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
type operationType = RescriptRelay.fragmentNode<relayOperationNode>


let node: operationType = %raw(json` {
  "argumentDefinitions": [],
  "kind": "Fragment",
  "metadata": null,
  "name": "DuprSubmissionPanel_event",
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
      "concreteType": "DuprMatchSubmission",
      "kind": "LinkedField",
      "name": "duprSubmissions",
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
    }
  ],
  "type": "Event",
  "abstractKey": null
} `)

