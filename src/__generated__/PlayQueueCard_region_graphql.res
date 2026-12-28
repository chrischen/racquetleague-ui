/* @sourceLoc PlayQueueCard.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  type rec fragment_playQueue = {
    fragmentRefs: RescriptRelay.fragmentRefs<[ | #PlayQueueCard_queue]>,
  }
  and fragment_practiceQueue = {
    fragmentRefs: RescriptRelay.fragmentRefs<[ | #PlayQueueCard_queue]>,
  }
  type fragment = {
    @live id: string,
    playQueue: option<fragment_playQueue>,
    practiceQueue: option<fragment_practiceQueue>,
  }
}

module Internal = {
  @live
  type fragmentRaw
  @live
  let fragmentConverter: Js.Dict.t<Js.Dict.t<Js.Dict.t<string>>> = %raw(
    json`{"__root":{"practiceQueue":{"f":""},"playQueue":{"f":""}}}`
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
  RescriptRelay.fragmentRefs<[> | #PlayQueueCard_region]> => fragmentRef = "%identity"

module Utils = {
  @@warning("-33")
  open Types
}

type relayOperationNode
type operationType = RescriptRelay.fragmentNode<relayOperationNode>


let node: operationType = %raw(json` (function(){
var v0 = [
  {
    "args": null,
    "kind": "FragmentSpread",
    "name": "PlayQueueCard_queue"
  }
];
return {
  "argumentDefinitions": [],
  "kind": "Fragment",
  "metadata": null,
  "name": "PlayQueueCard_region",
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
      "concreteType": "PlayQueue",
      "kind": "LinkedField",
      "name": "playQueue",
      "plural": false,
      "selections": (v0/*: any*/),
      "storageKey": null
    },
    {
      "alias": null,
      "args": null,
      "concreteType": "PlayQueue",
      "kind": "LinkedField",
      "name": "practiceQueue",
      "plural": false,
      "selections": (v0/*: any*/),
      "storageKey": null
    }
  ],
  "type": "PlayQueueRegion",
  "abstractKey": null
};
})() `)

