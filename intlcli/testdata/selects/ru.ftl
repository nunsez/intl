items = { $count ->
    [one] { $count } предмет
    [few] { $count } предмета
    [many] { $count } предметов
   *[other] { $count } предмета
}

status = { $state ->
    [open] Открыто
   *[other] Неизвестно
}

mood = { $mood ->
    [happy] Радостно
    [sad] Грустно
   *[other] Нейтрально
}

place = { $place }
