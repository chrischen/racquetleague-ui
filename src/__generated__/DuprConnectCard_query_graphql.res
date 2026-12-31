/* @sourceLoc DuprConnectCard.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  type rec fragment_viewer_profile_dupr = {
    access: RelaySchemaAssets_graphql.enum_DuprAccess,
    doubles: option<float>,
    doublesReliability: option<float>,
    doublesReliable: bool,
    duprId: string,
    needsReconnect: bool,
    singles: option<float>,
    singlesReliable: bool,
    syncedAt: option<Util.Datetime.t>,
  }
  and fragment_viewer_profile = {
    dupr: option<fragment_viewer_profile_dupr>,
    @live id: string,
  }
  and fragment_viewer = {
    profile: option<fragment_viewer_profile>,
  }
  type fragment = {
    duprSsoUrl: option<string>,
    viewer: option<fragment_viewer>,
  }
}

module Internal = {
  @live
  type fragmentRaw
  @live
  let fragmentConverter: Js.Dict.t<Js.Dict.t<Js.Dict.t<string>>> = %raw(
    json`{"__root":{"viewer_profile_dupr_syncedAt":{"c":"Util.Datetime"}}}`
  )
  @live
  let fragmentConverterMap = {
    "Util.Datetime": Util.Datetime.parse,
  }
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
  RescriptRelay.fragmentRefs<[> | #DuprConnectCard_query]> => fragmentRef = "%identity"

module Utils = {
  @@warning("-33")
  open Types
  @live
  external duprAccess_toString: RelaySchemaAssets_graphql.enum_DuprAccess => string = "%identity"
  @live
  external duprAccess_input_toString: RelaySchemaAssets_graphql.enum_DuprAccess_input => string = "%identity"
  @live
  let duprAccess_decode = (enum: RelaySchemaAssets_graphql.enum_DuprAccess): option<RelaySchemaAssets_graphql.enum_DuprAccess_input> => {
    switch enum {
      | FutureAddedValue(_) => None
      | valid => Some(Obj.magic(valid))
    }
  }
  @live
  let duprAccess_fromString = (str: string): option<RelaySchemaAssets_graphql.enum_DuprAccess_input> => {
    duprAccess_decode(Obj.magic(str))
  }
}

type relayOperationNode
type operationType = RescriptRelay.fragmentNode<relayOperationNode>


let node: operationType = %raw(json` {
  "argumentDefinitions": [],
  "kind": "Fragment",
  "metadata": null,
  "name": "DuprConnectCard_query",
  "selections": [
    {
      "alias": null,
      "args": null,
      "kind": "ScalarField",
      "name": "duprSsoUrl",
      "storageKey": null
    },
    {
      "alias": null,
      "args": null,
      "concreteType": "Viewer",
      "kind": "LinkedField",
      "name": "viewer",
      "plural": false,
      "selections": [
        {
          "alias": null,
          "args": null,
          "concreteType": "User",
          "kind": "LinkedField",
          "name": "profile",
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
              "concreteType": "DuprLink",
              "kind": "LinkedField",
              "name": "dupr",
              "plural": false,
              "selections": [
                {
                  "alias": null,
                  "args": null,
                  "kind": "ScalarField",
                  "name": "duprId",
                  "storageKey": null
                },
                {
                  "alias": null,
                  "args": null,
                  "kind": "ScalarField",
                  "name": "doubles",
                  "storageKey": null
                },
                {
                  "alias": null,
                  "args": null,
                  "kind": "ScalarField",
                  "name": "singles",
                  "storageKey": null
                },
                {
                  "alias": null,
                  "args": null,
                  "kind": "ScalarField",
                  "name": "doublesReliable",
                  "storageKey": null
                },
                {
                  "alias": null,
                  "args": null,
                  "kind": "ScalarField",
                  "name": "singlesReliable",
                  "storageKey": null
                },
                {
                  "alias": null,
                  "args": null,
                  "kind": "ScalarField",
                  "name": "doublesReliability",
                  "storageKey": null
                },
                {
                  "alias": null,
                  "args": null,
                  "kind": "ScalarField",
                  "name": "syncedAt",
                  "storageKey": null
                },
                {
                  "alias": null,
                  "args": null,
                  "kind": "ScalarField",
                  "name": "access",
                  "storageKey": null
                },
                {
                  "alias": null,
                  "args": null,
                  "kind": "ScalarField",
                  "name": "needsReconnect",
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
  "type": "Query",
  "abstractKey": null
} `)

