// Receitas para itens que ficaram sem forma de obter (mobs hostis desligados / mod sem receita).

const PADROES_BANDEIRA = [
  'cerscent', 'cerscent_up', 'cerscent_down', 'cerscent_left', 'cerscent_right',
  'double_cersent', 'double_cersent_up', 'ayyildiz', 'ayyildiz_up', 'ayyildiz_down', 'ayyildiz_left',
  'uc_ay', 'selcuklu_yildiz', 'selcuklu_eagle', 'osman_bey', 'orhan_bey', 'ertugurul_bey', 'timur_bey',
  'bozkurt', 'kirim', 'ak_koyunlu', 'kara_koyunlu', 'cerkez', 'cuman', 'eyyubi_eagle', 'mogul', 'zulfiqar',
  'hamsa', 'latin_cross', 'jerusalem_cross', 'patriarch_cross', 'rus_cross', 'button_cross', 'byzantine',
  'fleur_de_lis', 'austrian_eagle', 'lion', 'hungary', 'roman_eagle', 'crown', 'crown_top', 'japan',
  'korean', 'temple', 'ankh', 'aye_of_horus', 'pyramid', 'dharma', 'hjulkors', 'gye_nyame', 'mjolnir',
  'persian_lion', 'anchor', 'recruits_horse', 'apostolic_cross'
]

ServerEvents.recipes(event => {
  // Padroes de bandeira (mod banners): papel no cortador de pedra, escolhe o padrao.
  PADROES_BANDEIRA.forEach(p => {
    event.stonecutting(`banners:${p}_pattern`, 'minecraft:paper').id(`totalen:padrao/${p}`)
  })

  // Carga de fogo sem blaze (bala de canhao explosiva do Colonial Cannons).
  event.shapeless(Item.of('minecraft:fire_charge', 3), [
    'minecraft:gunpowder', 'minecraft:flint', '#minecraft:coals'
  ]).id('totalen:carga_de_fogo')

  // Roupas "kraken": prismarinho (so de guardioes) trocado por bolsa de tinta.
  event.replaceInput({ id: 'colonial_clothing:dust_coat_kraken_recipe' }, 'minecraft:prismarine_shard', 'minecraft:ink_sac')
  event.replaceInput({ id: 'colonial_clothing:sunhat_kraken_recipe' }, 'minecraft:prismarine_shard', 'minecraft:ink_sac')
})
