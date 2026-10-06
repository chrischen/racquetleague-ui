/* @sourceLoc PkEventPage.res */
/* @generated */
%%raw("/* @generated */")
module Types = {
  @@warning("-30")

  @live
  type rec response_confirmRsvpPaymentAuthentication_errors = {
    message: string,
  }
  @live
  and response_confirmRsvpPaymentAuthentication_payment = {
    chargeable: bool,
    @live id: string,
    status: int,
    fragmentRefs: RescriptRelay.fragmentRefs<[ | #PaymentIndicator_payment]>,
  }
  @live
  and response_confirmRsvpPaymentAuthentication = {
    clientSecret: option<string>,
    connectedAccountId: option<string>,
    errors: option<array<response_confirmRsvpPaymentAuthentication_errors>>,
    payment: option<response_confirmRsvpPaymentAuthentication_payment>,
    step: option<RelaySchemaAssets_graphql.enum_AuthenticationStep>,
  }
  @live
  type response = {
    confirmRsvpPaymentAuthentication: response_confirmRsvpPaymentAuthentication,
  }
  @live
  type rawResponse = response
  @live
  type variables = {
    paymentIntentId?: string,
    rsvpId: string,
    setupIntentId?: string,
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
    json`{"__root":{"confirmRsvpPaymentAuthentication_payment":{"f":""}}}`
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
    json`{"__root":{"confirmRsvpPaymentAuthentication_payment":{"f":""}}}`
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
  external authenticationStep_toString: RelaySchemaAssets_graphql.enum_AuthenticationStep => string = "%identity"
  @live
  external authenticationStep_input_toString: RelaySchemaAssets_graphql.enum_AuthenticationStep_input => string = "%identity"
  @live
  let authenticationStep_decode = (enum: RelaySchemaAssets_graphql.enum_AuthenticationStep): option<RelaySchemaAssets_graphql.enum_AuthenticationStep_input> => {
    switch enum {
      | FutureAddedValue(_) => None
      | valid => Some(Obj.magic(valid))
    }
  }
  @live
  let authenticationStep_fromString = (str: string): option<RelaySchemaAssets_graphql.enum_AuthenticationStep_input> => {
    authenticationStep_decode(Obj.magic(str))
  }
}

type relayOperationNode
type operationType = RescriptRelay.mutationNode<relayOperationNode>


let node: operationType = %raw(json` (function(){
var v0 = {
  "defaultValue": null,
  "kind": "LocalArgument",
  "name": "paymentIntentId"
},
v1 = {
  "defaultValue": null,
  "kind": "LocalArgument",
  "name": "rsvpId"
},
v2 = {
  "defaultValue": null,
  "kind": "LocalArgument",
  "name": "setupIntentId"
},
v3 = [
  {
    "kind": "Variable",
    "name": "paymentIntentId",
    "variableName": "paymentIntentId"
  },
  {
    "kind": "Variable",
    "name": "rsvpId",
    "variableName": "rsvpId"
  },
  {
    "kind": "Variable",
    "name": "setupIntentId",
    "variableName": "setupIntentId"
  }
],
v4 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "step",
  "storageKey": null
},
v5 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "clientSecret",
  "storageKey": null
},
v6 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "connectedAccountId",
  "storageKey": null
},
v7 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "id",
  "storageKey": null
},
v8 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "status",
  "storageKey": null
},
v9 = {
  "alias": null,
  "args": null,
  "kind": "ScalarField",
  "name": "chargeable",
  "storageKey": null
},
v10 = {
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
};
return {
  "fragment": {
    "argumentDefinitions": [
      (v0/*: any*/),
      (v1/*: any*/),
      (v2/*: any*/)
    ],
    "kind": "Fragment",
    "metadata": null,
    "name": "PkEventPageConfirmAuthenticationMutation",
    "selections": [
      {
        "alias": null,
        "args": (v3/*: any*/),
        "concreteType": "AuthenticatePaymentResult",
        "kind": "LinkedField",
        "name": "confirmRsvpPaymentAuthentication",
        "plural": false,
        "selections": [
          (v4/*: any*/),
          (v5/*: any*/),
          (v6/*: any*/),
          {
            "alias": null,
            "args": null,
            "concreteType": "Payment",
            "kind": "LinkedField",
            "name": "payment",
            "plural": false,
            "selections": [
              (v7/*: any*/),
              (v8/*: any*/),
              (v9/*: any*/),
              {
                "args": null,
                "kind": "FragmentSpread",
                "name": "PaymentIndicator_payment"
              }
            ],
            "storageKey": null
          },
          (v10/*: any*/)
        ],
        "storageKey": null
      }
    ],
    "type": "Mutation",
    "abstractKey": null
  },
  "kind": "Request",
  "operation": {
    "argumentDefinitions": [
      (v1/*: any*/),
      (v2/*: any*/),
      (v0/*: any*/)
    ],
    "kind": "Operation",
    "name": "PkEventPageConfirmAuthenticationMutation",
    "selections": [
      {
        "alias": null,
        "args": (v3/*: any*/),
        "concreteType": "AuthenticatePaymentResult",
        "kind": "LinkedField",
        "name": "confirmRsvpPaymentAuthentication",
        "plural": false,
        "selections": [
          (v4/*: any*/),
          (v5/*: any*/),
          (v6/*: any*/),
          {
            "alias": null,
            "args": null,
            "concreteType": "Payment",
            "kind": "LinkedField",
            "name": "payment",
            "plural": false,
            "selections": [
              (v7/*: any*/),
              (v8/*: any*/),
              (v9/*: any*/),
              {
                "alias": null,
                "args": null,
                "kind": "ScalarField",
                "name": "currency",
                "storageKey": null
              }
            ],
            "storageKey": null
          },
          (v10/*: any*/)
        ],
        "storageKey": null
      }
    ]
  },
  "params": {
    "cacheID": "ec86b03d665756d80335c63b1ec41a6f",
    "id": null,
    "metadata": {},
    "name": "PkEventPageConfirmAuthenticationMutation",
    "operationKind": "mutation",
    "text": "mutation PkEventPageConfirmAuthenticationMutation(\n  $rsvpId: ID!\n  $setupIntentId: String\n  $paymentIntentId: String\n) {\n  confirmRsvpPaymentAuthentication(rsvpId: $rsvpId, setupIntentId: $setupIntentId, paymentIntentId: $paymentIntentId) {\n    step\n    clientSecret\n    connectedAccountId\n    payment {\n      id\n      status\n      chargeable\n      ...PaymentIndicator_payment\n    }\n    errors {\n      message\n    }\n  }\n}\n\nfragment PaymentIndicator_payment on Payment {\n  status\n  currency\n}\n"
  }
};
})() `)


