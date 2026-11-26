# golden: locale=en
# golden: args=count=1
golden = { $count ->
    [one] { $count } item
   *[other] { $count } items
}
