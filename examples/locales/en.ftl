-brand = Aurora
title = { -brand } shop
greeting = Hello, { $name }!
items = { $count ->
    [one] { $count } item in your cart
   *[other] { $count } items in your cart
}
total = Total: { NUMBER($total, style: "currency", currency: "EUR") }
discount = Discount: { NUMBER($discount, style: "percent") }
placed = Placed on { DATETIME($date, dateStyle: "medium", timeStyle: "short") }
checkout = Checkout
    .hint = You will pay { NUMBER($total, style: "currency", currency: "EUR") }
