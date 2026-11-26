-brand = Aurora
title = Магазин { -brand }
greeting = Привет, { $name }!
items = { $count ->
    [one] { $count } товар в корзине
    [few] { $count } товара в корзине
    [many] { $count } товаров в корзине
   *[other] { $count } товара в корзине
}
total = Итого: { NUMBER($total, style: "currency", currency: "EUR") }
discount = Скидка: { NUMBER($discount, style: "percent") }
placed = Оформлен { DATETIME($date, dateStyle: "medium", timeStyle: "short") }
checkout = Оформить
    .hint = К оплате { NUMBER($total, style: "currency", currency: "EUR") }
