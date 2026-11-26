items = { $count ->
    [one] { $count } предмет
   *[other] { $count } предмета
}
gender = { $g ->
    [male] он
    [female] она
   *[other] оно
}
