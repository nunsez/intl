items = { $count ->
    [one] { $count } item
   *[other] { $count } items
}

status = { $state ->
    [open] Open
    [closed] Closed
   *[other] Unknown
}

mood = { $mood ->
    [happy] Happy
   *[other] Neutral
}

place = { $place ->
    [home] Home
   *[other] Away
}
