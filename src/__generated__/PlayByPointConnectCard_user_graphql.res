/* @sourceLoc PlayByPointConnectCard.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  type rec fragment_playByPointLink_autoJoinEvents = {
    @live id: string,
    startDate: option<Util.Datetime.t>,
    timezone: option<string>,
    title: option<string>,
  }
  and fragment_playByPointLink = {
    autoJoinEvents: array<fragment_playByPointLink_autoJoinEvents>,
    email: string,
    error: option<string>,
    lastSyncedAt: option<Util.Datetime.t>,
    status: RelaySchemaAssets_graphql.enum_PlayByPointLinkStatus,
  }
  type fragment = {
    features: array<RelaySchemaAssets_graphql.enum_Feature>,
    @live id: string,
    playByPointLink: option<fragment_playByPointLink>,
  }
}

module Internal = {
  @live
  type fragmentRaw
  @live
  let fragmentConverter: Js.Dict.t<Js.Dict.t<Js.Dict.t<string>>> = %raw(
    json`{"__root":{"playByPointLink_lastSyncedAt":{"c":"Util.Datetime"},"playByPointLink_autoJoinEvents_startDate":{"c":"Util.Datetime"}}}`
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
  RescriptRelay.fragmentRefs<[> | #PlayByPointConnectCard_user]> => fragmentRef = "%identity"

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
  @live
  external playByPointLinkStatus_toString: RelaySchemaAssets_graphql.enum_PlayByPointLinkStatus => string = "%identity"
  @live
  external playByPointLinkStatus_input_toString: RelaySchemaAssets_graphql.enum_PlayByPointLinkStatus_input => string = "%identity"
  @live
  let playByPointLinkStatus_decode = (enum: RelaySchemaAssets_graphql.enum_PlayByPointLinkStatus): option<RelaySchemaAssets_graphql.enum_PlayByPointLinkStatus_input> => {
    switch enum {
      | FutureAddedValue(_) => None
      | valid => Some(Obj.magic(valid))
    }
  }
  @live
  let playByPointLinkStatus_fromString = (str: string): option<RelaySchemaAssets_graphql.enum_PlayByPointLinkStatus_input> => {
    playByPointLinkStatus_decode(Obj.magic(str))
  }
}

type relayOperationNode
type operationType = RescriptRelay.fragmentNode<relayOperationNode>


%%private(let makeNode = (rescript_graphql_node_PlayByPointConnectCardRefetchQuery): operationType => {
  ignore(rescript_graphql_node_PlayByPointConnectCardRefetchQuery)
  %raw(json`(function(){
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
  "metadata": {
    "refetch": {
      "connection": null,
      "fragmentPathInResult": [
        "node"
      ],
      "operation": rescript_graphql_node_PlayByPointConnectCardRefetchQuery,
      "identifierInfo": {
        "identifierField": "id",
        "identifierQueryVariableName": "id"
      }
    }
  },
  "name": "PlayByPointConnectCard_user",
  "selections": [
    (v0/*: any*/),
    {
      "alias": null,
      "args": null,
      "kind": "ScalarField",
      "name": "features",
      "storageKey": null
    },
    {
      "alias": null,
      "args": null,
      "concreteType": "PlayByPointLink",
      "kind": "LinkedField",
      "name": "playByPointLink",
      "plural": false,
      "selections": [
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
          "name": "email",
          "storageKey": null
        },
        {
          "alias": null,
          "args": null,
          "kind": "ScalarField",
          "name": "lastSyncedAt",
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
          "name": "autoJoinEvents",
          "plural": true,
          "selections": [
            (v0/*: any*/),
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
              "name": "timezone",
              "storageKey": null
            }
          ],
          "storageKey": null
        }
      ],
      "storageKey": null
    }
  ],
  "type": "User",
  "abstractKey": null
};
})()`)
})
let node: operationType = makeNode(PlayByPointConnectCardRefetchQuery_graphql.node)

