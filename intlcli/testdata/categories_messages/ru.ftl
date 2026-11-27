items = { $count ->
    [one] { $count } предмет
   *[other] { $count } предмета
}

files = { $count ->
    [one] { $count } файл
    [many] { $count } файлов
   *[other] { $count } файла
}
