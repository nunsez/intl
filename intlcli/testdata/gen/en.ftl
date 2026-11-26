-brand = Acme

cart-items = { $count ->
    [one] { $count } item from { -brand }
   *[other] { $count } items from { -brand }
}

total = Total: { NUMBER($amount, style: "currency", currency: "USD") } for { $count } items

gender = { $gender ->
    [male] He liked it
   *[other] They liked it
}

summary = { cart-items }: { gender }

place = { $place ->
    [0] nobody
   *[other] number { $place }
}

type = a { $match } match

plain = Nothing to fill in

labeled = Labeled
    .title = A label

attrs-only =
    .title = Only an attribute
