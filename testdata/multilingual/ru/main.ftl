-brand = Аврора
welcome = Добро пожаловать в { -brand }
nav = { $section ->
    [home] Главная
    [cart] Корзина
   *[other] Меню
}
items = { $count ->
    [one] { $count } предмет
    [few] { $count } предмета
    [many] { $count } предметов
   *[other] { $count } предмета
}
cart = Корзина
    .summary = { $count ->
        [one] { $count } предмет в корзине
        [few] { $count } предмета в корзине
        [many] { $count } предметов в корзине
       *[other] { $count } предмета в корзине
    }
