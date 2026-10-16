// Card brands as Stripe names them on a card (PaymentMethod.card.brand:
// "visa", "diners", ...), for the player's eyes, and the organizer-side
// refusal the backend reports when an event's account cannot take one
// (Event.blockedCardBrands, CARD_BRAND_NOT_ACCEPTED:<brand>).

let displayName = (brand: string): string =>
  switch brand {
  | "visa" => "Visa"
  | "mastercard" => "Mastercard"
  | "amex" => "American Express"
  | "jcb" => "JCB"
  | "diners" => "Diners Club"
  | "discover" => "Discover"
  | "unionpay" => "UnionPay"
  | other => other->String.charAt(0)->String.toUpperCase ++ other->String.sliceToEnd(~start=1)
  }

// "JCB, Diners Club, or Discover" in the viewer's language; plain commas where
// Intl.ListFormat is missing.
let listNames: (array<string>, string) => string = %raw(`function (names, locale) {
  try {
    return new Intl.ListFormat(locale, { style: "long", type: "disjunction" }).format(names)
  } catch (_) {
    return names.join(", ")
  }
}`)

// The brand a CARD_BRAND_NOT_ACCEPTED error names, if that is the error.
let refusedBrandOf = (message: string): option<string> =>
  switch message->String.split(":") {
  | ["CARD_BRAND_NOT_ACCEPTED", brand] => Some(brand)
  | _ => None
  }
