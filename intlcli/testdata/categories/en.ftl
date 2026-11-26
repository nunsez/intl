items = { $count ->
    [one] { $count } item
   *[other] { $count } items
}
