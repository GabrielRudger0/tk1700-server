// Aplica a tabela de pesos do KG Weight uma unica vez por mundo.
// Roda quando o primeiro jogador entra num mundo novo (os pesos ficam salvos no mundo,
// entao um mundo novo comeca sem nenhum). A tabela esta em
// kubejs/data/totalen_peso/functions/aplicar.mcfunction
// Para refazer manualmente: /function totalen_peso:aplicar (mao vazia)
const FLAG = 'totalen_pesos_aplicados_v3'

// Pesos dos mods adicionados depois da tabela principal. Ficam aqui (e nao no .mcfunction)
// porque cada item e conferido no registro antes: um id inexistente num .mcfunction
// faz a funcao inteira deixar de carregar. Para incluir mais itens, acrescente aqui e
// troque PESOS_EXTRAS_FLAG (ex.: _v2) para reaplicar nos mundos que ja existem.
const PESOS_EXTRAS_FLAG = 'totalen_pesos_extras_v1'
const PESOS_EXTRAS = {
  // culturas e frutas (mesmo peso do trigo/batata da tabela principal)
  'corn_delight:corn': 0.1, 'delightful:cactus_flesh': 0.1, 'delightful:cantaloupe_slice': 0.1,
  'delightful:salmonberries': 0.1, 'expandeddelight:asparagus': 0.1, 'expandeddelight:chili_pepper': 0.1,
  'expandeddelight:peanut': 0.1, 'expandeddelight:raw_cinnamon': 0.1, 'expandeddelight:sweet_potato': 0.1,
  'farmersdelight:cabbage': 0.1, 'farmersdelight:cabbage_leaf': 0.1, 'farmersdelight:onion': 0.1,
  'farmersdelight:rice': 0.1, 'farmersdelight:tomato': 0.1, 'fruitsdelight:bayberry': 0.1,
  'fruitsdelight:blueberry': 0.1, 'fruitsdelight:cranberry': 0.1, 'fruitsdelight:fig': 0.1,
  'fruitsdelight:hawberry': 0.1, 'fruitsdelight:kiwi': 0.1, 'fruitsdelight:lemon': 0.1,
  'fruitsdelight:lychee': 0.1, 'fruitsdelight:mango': 0.1, 'fruitsdelight:mangosteen': 0.1,
  'fruitsdelight:orange': 0.1, 'fruitsdelight:peach': 0.1, 'fruitsdelight:pear': 0.1,
  'fruitsdelight:persimmon': 0.1, 'fruitsdelight:pineapple': 0.1, 'fruitsdelight:durian': 0.5,
  'fruitsdelight:hamimelon': 0.5, 'supplementaries:flax': 0.1,
  // blocos do Nether trazidos pelo sorteio (pedra = 1 na tabela principal)
  'minecraft:glowstone': 1, 'minecraft:glowstone_dust': 0.1, 'minecraft:blackstone': 1, 'minecraft:shroomlight': 0.5,
  // veiculos e pecas do DragN's Livestock (canhao de campanha = 250 na tabela principal)
  'dragnlivestock:covered_wagon': 120, 'dragnlivestock:livestock_wagon': 120, 'dragnlivestock:lumber_wagon': 100,
  'dragnlivestock:coupe': 100, 'dragnlivestock:cabriolet': 80, 'dragnlivestock:goods_cart': 60,
  'dragnlivestock:transport_cart': 60, 'dragnlivestock:mining_cart': 60, 'dragnlivestock:sleigh': 60,
  'dragnlivestock:dog_sled': 30, 'dragnlivestock:plow': 80, 'dragnlivestock:mower': 80,
  'dragnlivestock:wagon_body': 30, 'dragnlivestock:wagon_wheel': 10, 'dragnlivestock:wagon_wheel_frame': 10,
  'dragnlivestock:wagon_axel': 8, 'dragnlivestock:wagon_cover': 5, 'dragnlivestock:wagon_harness': 3
}
const PESOS_REGISTRO = Java.loadClass('net.minecraftforge.registries.ForgeRegistries').ITEMS
const PESOS_RL = Java.loadClass('net.minecraft.resources.ResourceLocation')

function pesosAplicarExtras(server, nome) {
  var aplicados = 0
  var pulados = []
  Object.keys(PESOS_EXTRAS).forEach(id => {
    if (!PESOS_REGISTRO.containsKey(new PESOS_RL(id))) { pulados.push(id); return }
    server.runCommandSilent('item replace entity ' + nome + ' weapon.mainhand with ' + id)
    server.runCommandSilent('execute as ' + nome + ' run kgweight setheld ' + PESOS_EXTRAS[id])
    aplicados++
  })
  server.runCommandSilent('item replace entity ' + nome + ' weapon.mainhand with minecraft:air')
  console.info('[pesos_auto] pesos extras aplicados: ' + aplicados + (pulados.length ? ' | itens inexistentes pulados: ' + pulados.join(', ') : ''))
}

PlayerEvents.loggedIn(event => {
  var server = event.server
  var player = event.player
  try {
    var faltaTabela = !server.persistentData.getBoolean(FLAG)
    var faltaExtras = !server.persistentData.getBoolean(PESOS_EXTRAS_FLAG)
    if (!faltaTabela && !faltaExtras) return

    // As duas etapas usam a mao principal do jogador; so rodam se estiver vazia.
    if (!player.mainHandItem.isEmpty()) {
      console.warn('[pesos_auto] mao ocupada, pesos adiados para o proximo login')
      return
    }

    if (faltaTabela) {
      // "execute as" mantem o nivel de permissao do servidor, entao funciona mesmo sem ser op.
      server.runCommandSilent('execute as ' + player.username + ' run function totalen_peso:aplicar')
      server.persistentData.putBoolean(FLAG, true)
      console.info('[pesos_auto] tabela de pesos aplicada por ' + player.username)
    }
    if (faltaExtras) {
      pesosAplicarExtras(server, player.username)
      server.persistentData.putBoolean(PESOS_EXTRAS_FLAG, true)
    }
  } catch (e) {
    console.error('[pesos_auto] falhou: ' + e)
  }
})

console.info('[pesos_auto] carregado')
