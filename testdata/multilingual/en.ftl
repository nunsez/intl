-brand = Aurora
welcome = Welcome to { -brand }
nav = { $section ->
    [home] Home
    [cart] Cart
   *[other] Menu
}
items = { $count ->
    [one] { $count } item
   *[other] { $count } items
}
legacy = { $count ->
    [one] { $count } legacy item
   *[other] { $count } legacy items
}
cart = Cart
    .summary = { $count ->
        [one] { $count } item in the cart
       *[other] { $count } items in the cart
    }
footer = English footer
