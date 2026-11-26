# golden: locale=ru
# golden: args=count=1.0
golden = { $count ->
    [one] один
    [few] два
    [many] много
   *[other] дробь
}
