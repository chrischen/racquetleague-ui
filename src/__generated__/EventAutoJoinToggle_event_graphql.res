/* @sourceLoc EventAutoJoinToggle.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  type rec fragment_viewerAutoJoin_elsewhereEvent = {
    @live id: string,
    title: option<string>,
  }
  and fragment_viewerAutoJoin = {
    available: bool,
    elsewhereEvent: option<fragment_viewerAutoJoin_elsewhereEvent>,
    error: option<string>,
    status: option<RelaySchemaAssets_graphql.enum_AutoJoinStatus>,
    unavailableReason: option<string>,
  }
  type fragment = {
    @live id: string,
    viewerAutoJoin: option<fragment_viewerAutoJoin>,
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
  RescriptRelay.fragmentRefs<[> | #EventAutoJoinToggle_event]> => fragmentRef = "%identity"

module Utils = {
  @@warning("-33")
  open Types
  @live
  external autoJoinStatus_toString: RelaySchemaAssets_graphql.enum_AutoJoinStatus => string = "%identity"
  @live
  external autoJoinStatus_input_toString: RelaySchemaAssets_graphql.enum_AutoJoinStatus_input => string = "%identity"
  @live
  let autoJoinStatus_decode = (enum: RelaySchemaAssets_graphql.enum_AutoJoinStatus): option<RelaySchemaAssets_graphql.enum_AutoJoinStatus_input> => {
    switch enum {
      | FutureAddedValue(_) => None
      | valid => Some(Obj.magic(valid))
    }
  }
  @live
  let autoJoinStatus_fromString = (str: string): option<RelaySchemaAssets_graphql.enum_AutoJoinStatus_input> => {
    autoJoinStatus_decode(Obj.magic(str))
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
};
return {
  "argumentDefinitions": [],
  "kind": "Fragment",
  "metadata": null,
  "name": "EventAutoJoinToggle_event",
  "selections": [
    (v0/*: any*/),
    {
      "alias": null,
      "args": null,
      "concreteType": "EventAutoJoin",
      "kind": "LinkedField",
      "name": "viewerAutoJoin",
      "plural": false,
      "selections": [
        {
          "alias": null,
          "args": null,
          "kind": "ScalarField",
          "name": "available",
          "storageKey": null
        },
        {
          "alias": null,
          "args": null,
          "kind": "ScalarField",
          "name": "unavailableReason",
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
          "concreteType": "Event",
          "kind": "LinkedField",
          "name": "elsewhereEvent",
          "plural": false,
          "selections": [
            (v0/*: any*/),
            {
              "alias": null,
              "args": null,
              "kind": "ScalarField",
              "name": "title",
              "storageKey": null
            }
          ],
          "storageKey": null
        }
      ],
      "storageKey": null
    }
  ],
  "type": "Event",
  "abstractKey": null
};
})() `)

