items = { $count ->
    [one] { $count } item
   *[other] { $count } items
}
gender = { $g ->
    [male] he
    [female] she
   *[other] they
}
