// Da peso (KG Weight) a TODOS os itens do jogo que ainda nao tem regra.
// Roda a cada vez que o servidor liga e so preenche o que falta: a tabela principal
// (totalen_peso:aplicar), os PESOS_EXTRAS do pesos_auto.js e qualquer /kgweight setheld
// feito a mao continuam valendo e nunca sao sobrescritos.
// Os pesos saem das regras abaixo (tags, tipo do item e nome), na mesma escala da tabela:
// pedra 1 kg, lingote 1, minerio 2, bloco de metal 9, tora 0,5, tabua 0,25, gema 0,1.
// Para reaplicar depois de mudar regras: /kgweight clear (apaga tudo), relogar com a mao
// vazia para a tabela voltar, e /tkpesos preencher.
//
// Tambem faz o KG Weight ignorar o NBT dos itens: sem isso, comida com data de validade
// (Spoiled), itens encantados, pocoes, armadura tingida etc. teriam chave diferente da
// regra e ficariam sem peso.
const PT_REG = Java.loadClass('net.minecraftforge.registries.ForgeRegistries').ITEMS
const PT_BUILTIN = Java.loadClass('net.minecraft.core.registries.BuiltInRegistries')
const PT_REGISTRIES = Java.loadClass('net.minecraft.core.registries.Registries')
const PT_TAGKEY = Java.loadClass('net.minecraft.tags.TagKey')
const PT_RL = Java.loadClass('net.minecraft.resources.ResourceLocation')
const PT_STACK = Java.loadClass('net.minecraft.world.item.ItemStack')
const PT_DADOS = Java.loadClass('com.codex.kgweight.weight.WeightRulesSavedData')
const PT_HANDLER = Java.loadClass('com.codex.kgweight.weight.PlayerWeightHandler')
const PT_ARMOR = Java.loadClass('net.minecraft.world.item.ArmorItem')
const PT_BLOCKITEM = Java.loadClass('net.minecraft.world.item.BlockItem')
const PT_SWORD = Java.loadClass('net.minecraft.world.item.SwordItem')
const PT_DIGGER = Java.loadClass('net.minecraft.world.item.DiggerItem')
const PT_TIERED = Java.loadClass('net.minecraft.world.item.TieredItem')
const PT_BOW = Java.loadClass('net.minecraft.world.item.BowItem')
const PT_CROSSBOW = Java.loadClass('net.minecraft.world.item.CrossbowItem')
const PT_SHIELD = Java.loadClass('net.minecraft.world.item.ShieldItem')
const PT_TRIDENT = Java.loadClass('net.minecraft.world.item.TridentItem')
const PT_SPAWNEGG = Java.loadClass('net.minecraft.world.item.SpawnEggItem')
const PT_POTION = Java.loadClass('net.minecraft.world.item.PotionItem')
const PT_BUCKET = Java.loadClass('net.minecraft.world.item.BucketItem')
const PT_MINECART = Java.loadClass('net.minecraft.world.item.MinecartItem')
const PT_HORSEARMOR = Java.loadClass('net.minecraft.world.item.HorseArmorItem')

// Itens de criativo/tecnicos: ficam sem peso.
const PT_PULAR = /(^|:)(air|barrier|light|structure_block|structure_void|jigsaw|command_block|chain_command_block|repeating_command_block|command_block_minecart|debug_stick|knowledge_book|bedrock|spawner|end_portal_frame|petrified_oak_slab)$|_spawn_egg$|^musketmod:.*_(aiming|loading|loaded)/

// Nome exato -> kg (vale antes de qualquer outra regra).
const PT_EXATO = {
  'minecraft:chest': 5, 'minecraft:trapped_chest': 5, 'minecraft:barrel': 5, 'minecraft:ender_chest': 30,
  'minecraft:furnace': 10, 'minecraft:blast_furnace': 20, 'minecraft:smoker': 10, 'minecraft:crafting_table': 5,
  'minecraft:cauldron': 10, 'minecraft:hopper': 5, 'minecraft:bell': 10, 'minecraft:iron_bars': 0.5,
  'minecraft:chain': 0.5, 'minecraft:ladder': 0.3, 'minecraft:scaffolding': 0.5, 'minecraft:torch': 0.1,
  'minecraft:soul_torch': 0.1, 'minecraft:redstone_torch': 0.1, 'minecraft:lantern': 0.5, 'minecraft:soul_lantern': 0.5,
  'minecraft:campfire': 3, 'minecraft:soul_campfire': 3, 'minecraft:bucket': 1, 'minecraft:saddle': 5,
  'minecraft:lead': 0.2, 'minecraft:name_tag': 0.01, 'minecraft:paper': 0.01, 'minecraft:book': 0.3,
  'minecraft:writable_book': 0.3, 'minecraft:written_book': 0.3, 'minecraft:enchanted_book': 0.3,
  'minecraft:map': 0.01, 'minecraft:filled_map': 0.01, 'minecraft:compass': 0.2, 'minecraft:recovery_compass': 0.2,
  'minecraft:clock': 0.2, 'minecraft:spyglass': 0.5, 'minecraft:glass_bottle': 0.2, 'minecraft:experience_bottle': 0.3,
  'minecraft:honey_bottle': 0.3, 'minecraft:bowl': 0.1, 'minecraft:stick': 0.05, 'minecraft:flint': 0.05,
  'minecraft:clay_ball': 0.2, 'minecraft:brick': 0.5, 'minecraft:nether_brick': 0.5, 'minecraft:snowball': 0.1,
  'minecraft:ender_pearl': 0.1, 'minecraft:sugar': 0.01, 'minecraft:totem_of_undying': 0.5, 'minecraft:elytra': 2,
  'minecraft:brewing_stand': 3, 'minecraft:enchanting_table': 30, 'minecraft:lectern': 5, 'minecraft:loom': 5,
  'minecraft:grindstone': 20, 'minecraft:stonecutter': 10, 'minecraft:smithing_table': 10,
  'minecraft:cartography_table': 5, 'minecraft:fletching_table': 5, 'minecraft:composter': 3,
  'minecraft:beehive': 5, 'minecraft:bee_nest': 3, 'minecraft:armor_stand': 3, 'minecraft:item_frame': 0.5,
  'minecraft:glow_item_frame': 0.5, 'minecraft:painting': 1, 'minecraft:flower_pot': 0.5, 'minecraft:jukebox': 10,
  'minecraft:note_block': 5, 'minecraft:piston': 3, 'minecraft:sticky_piston': 3, 'minecraft:dispenser': 5,
  'minecraft:dropper': 5, 'minecraft:observer': 3, 'minecraft:tnt': 4, 'minecraft:lodestone': 20,
  'minecraft:respawn_anchor': 20, 'minecraft:conduit': 5, 'minecraft:beacon': 10, 'minecraft:shears': 0.3,
  'minecraft:flint_and_steel': 0.2, 'minecraft:fishing_rod': 0.5, 'minecraft:carrot_on_a_stick': 0.5,
  'minecraft:warped_fungus_on_a_stick': 0.5, 'minecraft:brush': 0.2, 'minecraft:goat_horn': 0.3,
  'minecraft:egg': 0.06, 'minecraft:turtle_egg': 0.1, 'minecraft:sniffer_egg': 2, 'minecraft:dragon_egg': 10,
  'minecraft:cake': 1, 'minecraft:melon': 3, 'minecraft:pumpkin': 3, 'minecraft:carved_pumpkin': 3,
  'minecraft:jack_o_lantern': 3, 'minecraft:hay_block': 5, 'minecraft:dried_kelp_block': 2,
  'minecraft:sponge': 0.5, 'minecraft:wet_sponge': 2, 'minecraft:snow_block': 0.5, 'minecraft:snow': 0.1,
  'minecraft:ice': 1, 'minecraft:packed_ice': 1, 'minecraft:blue_ice': 1, 'minecraft:obsidian': 3,
  'minecraft:crying_obsidian': 3, 'minecraft:netherite_scrap': 1, 'minecraft:ancient_debris': 3,
  // navios do Small Ships: pesados de proposito, navio nao e coisa de bolso
  'smallships:cannon': 150, 'smallships:cannon_ball': 6, 'smallships:grape_shot': 3, 'smallships:chained_shot': 4,
  'smallships:iron_scantlings': 5, 'smallships:copper_plating': 5, 'smallships:cotton_sails': 3,
  'smallships:fine_grain_powder': 0.05, 'smallships:dockyard': 20,
  'salt:salt_lamp': 2, 'salt:salt_cluster': 0.5, 'salt:large_salt_bud': 0.3, 'salt:medium_salt_bud': 0.2,
  'salt:small_salt_bud': 0.1
}

// Tag -> kg, na ordem: a primeira que bater vale.
const PT_TAGS = [
  ['forge:nuggets', 0.1], ['forge:ingots', 1], ['forge:raw_materials', 1], ['forge:storage_blocks', 9],
  ['forge:ores', 2], ['forge:gems', 0.1], ['forge:dusts', 0.1],
  ['minecraft:boats', 20], ['minecraft:chest_boats', 25], ['minecraft:music_discs', 0.2], ['minecraft:arrows', 0.02],
  ['minecraft:beds', 3], ['minecraft:banners', 0.5], ['minecraft:candles', 0.1], ['minecraft:rails', 0.5],
  ['minecraft:anvil', 50],
  ['minecraft:logs', 0.5], ['minecraft:planks', 0.25],
  ['minecraft:wooden_slabs', 0.125], ['minecraft:wooden_stairs', 0.4], ['minecraft:wooden_doors', 1],
  ['minecraft:wooden_trapdoors', 0.5], ['minecraft:wooden_fences', 0.3], ['minecraft:fence_gates', 0.5],
  ['minecraft:wooden_buttons', 0.05], ['minecraft:wooden_pressure_plates', 0.15], ['minecraft:hanging_signs', 0.3],
  ['minecraft:signs', 0.2], ['minecraft:buttons', 0.1], ['minecraft:doors', 3], ['minecraft:trapdoors', 1.5],
  ['minecraft:slabs', 0.5], ['minecraft:stairs', 0.75], ['minecraft:walls', 1], ['minecraft:fences', 0.5],
  ['minecraft:wool_carpets', 0.05], ['minecraft:wool', 0.25], ['minecraft:terracotta', 1],
  ['minecraft:leaves', 0.1], ['minecraft:saplings', 0.1], ['minecraft:flowers', 0.05],
  ['forge:glass_panes', 0.2], ['forge:glass', 0.5],
  ['forge:sand', 1], ['forge:gravel', 1], ['minecraft:dirt', 1],
  ['forge:seeds', 0.01], ['forge:crops', 0.1], ['forge:dyes', 0.05], ['forge:string', 0.01],
  ['forge:feathers', 0.01], ['forge:leather', 0.2], ['forge:bones', 0.1], ['forge:gunpowder', 0.05],
  ['forge:rods/wooden', 0.05], ['forge:eggs', 0.06], ['forge:slimeballs', 0.1], ['forge:mushrooms', 0.05]
]

// Navios do Small Ships por tipo (o nome e <madeira>_<tipo>).
const PT_NAVIOS = [['war_galley', 250], ['galleon', 400], ['caravel', 250], ['brigg', 250], ['galley', 200],
  ['drakkar', 150], ['dhow', 150], ['cog', 150], ['rowboat', 30]]

// Armadura: peso base pelo material, vezes o fator do encaixe.
const PT_MATERIAL = { leather: 1, chainmail: 4, iron: 5, gold: 5, diamond: 5, netherite: 6, turtle: 2 }
const PT_ENCAIXE = { head: 0.5, chest: 1, legs: 0.8, feet: 0.4 }

function ptTagSets() {
  var sets = []
  PT_TAGS.forEach(par => {
    var ids = {}
    try {
      var chave = PT_TAGKEY.create(PT_REGISTRIES.ITEM, new PT_RL(par[0]))
      PT_BUILTIN.ITEM.getTagOrEmpty(chave).forEach(h => { ids[String(PT_REG.getKey(h.value()))] = true })
    } catch (e) { console.warn('[pesos_todos] tag ' + par[0] + ': ' + e) }
    sets.push([ids, par[1], par[0]])
  })
  return sets
}

function ptPeso(id, item, sets) {
  if (PT_PULAR.test(id) || item instanceof PT_SPAWNEGG) return [0, 'pulado']
  if (PT_EXATO[id] != null) return [PT_EXATO[id], 'exato']
  var ns = id.split(':')[0]
  var nome = id.split(':')[1]
  if (ns === 'smallships') {
    for (var n = 0; n < PT_NAVIOS.length; n++) if (nome.endsWith('_' + PT_NAVIOS[n][0])) return [PT_NAVIOS[n][1], 'navio']
  }
  for (var i = 0; i < sets.length; i++) if (sets[i][0][id]) return [sets[i][1], 'tag ' + sets[i][2]]
  if (/nugget/.test(nome)) return [0.1, 'nome']
  if (/anvil/.test(nome)) return [50, 'nome']
  if (item instanceof PT_ARMOR) {
    var slot = 'chest'
    try { slot = String(item.getEquipmentSlot().getName()) } catch (e) { }
    var fator = PT_ENCAIXE[slot] != null ? PT_ENCAIXE[slot] : 1
    if (ns === 'colonial_clothing') {
      // roupa de tecido; o morriao e de metal
      return [/morion/.test(nome) ? 2 : Math.max(0.2, Math.round(1.5 * fator * 10) / 10), 'roupa']
    }
    var mat = ''
    try { mat = String(item.getMaterial().getName()).toLowerCase() } catch (e) { }
    var base = 3
    Object.keys(PT_MATERIAL).forEach(k => { if (mat.indexOf(k) >= 0) base = PT_MATERIAL[k] })
    return [Math.round(base * fator * 10) / 10, 'armadura']
  }
  if (item instanceof PT_HORSEARMOR) return [/leather/.test(nome) ? 3 : 15, 'armadura de cavalo']
  if (item instanceof PT_SHIELD) return [4, 'escudo']
  if (item instanceof PT_CROSSBOW) return [3, 'besta']
  if (item instanceof PT_BOW) return [1, 'arco']
  if (item instanceof PT_TRIDENT) return [2, 'tridente']
  if (item instanceof PT_SWORD) return [/wooden/.test(nome) ? 1 : 1.5, 'espada']
  if (item instanceof PT_DIGGER) {
    if (/wooden/.test(nome)) return [1, 'ferramenta']
    return [/(axe|pickaxe)$/.test(nome) ? 2 : 1.5, 'ferramenta']
  }
  if (item instanceof PT_TIERED) return [1.5, 'ferramenta']
  if (item instanceof PT_MINECART) return [/^minecart$/.test(nome) ? 20 : 25, 'carrinho']
  if (item instanceof PT_BUCKET) return [11, 'balde cheio']
  if (id === 'minecraft:milk_bucket' || /_bucket$/.test(nome)) return [/milk|powder_snow/.test(nome) ? 6 : 11, 'balde cheio']
  if (item instanceof PT_POTION) return [0.3, 'pocao']
  var pilha = 64
  try { pilha = item.getMaxStackSize() } catch (e) { }
  if (item.isEdible()) return [pilha <= 1 ? 0.5 : (pilha <= 16 ? 0.4 : 0.2), 'comida']
  if (item instanceof PT_BLOCKITEM) return [pilha <= 1 ? 3 : 1, 'bloco']
  return [pilha <= 1 ? 1 : (pilha <= 16 ? 0.3 : 0.1), 'outro']
}

function ptPreencher(server, origem) {
  var level = server.overworld()
  var dados = PT_DADOS.get(level)
  var regras = dados.rules()

  // Ignorar todo o NBT: o KG Weight so aceita regras "name:", "path:" e "contains:<texto>";
  // toda chave de NBT tem ao menos uma letra ou digito, entao isto cobre tudo.
  var ignorados = {}
  regras.ignoredNbtRules().forEach(r => { ignorados[String(r).toLowerCase()] = true })
  var novasIgnoradas = 0
  'abcdefghijklmnopqrstuvwxyz0123456789'.split('').forEach(c => {
    if (!ignorados['contains:' + c]) { regras.addIgnoredNbtRule('contains:' + c); novasIgnoradas++ }
  })

  var sets = ptTagSets()
  var novos = 0, jaTinham = 0, pulados = 0
  var porCategoria = {}
  var linhas = []
  PT_REG.getValues().forEach(item => {
    var id = String(PT_REG.getKey(item))
    var pilha = new PT_STACK(item)
    if (pilha.isEmpty()) return
    if (regras.getEntry(pilha).isPresent()) { jaTinham++; return }
    var r = ptPeso(id, item, sets)
    if (!(r[0] > 0)) { pulados++; return }
    regras.setItemWeight(pilha, r[0], true)
    novos++
    porCategoria[r[1]] = (porCategoria[r[1]] || 0) + 1
    linhas.push(id + '=' + r[0])
  })
  dados.setDirty()
  PT_HANDLER.refreshAll(level)

  console.info('[pesos_todos] ' + origem + ': ' + novos + ' itens receberam peso, ' + jaTinham + ' ja tinham, ' +
    pulados + ' sem peso (criativo/tecnico). Regras de NBT ignorado novas: ' + novasIgnoradas)
  if (novos > 0) {
    console.info('[pesos_todos] por categoria: ' + Object.keys(porCategoria).sort().map(k => k + ' ' + porCategoria[k]).join(', '))
    for (var i = 0; i < linhas.length; i += 40) console.info('[pesos_todos] ' + linhas.slice(i, i + 40).join(' '))
  }
  return novos
}

ServerEvents.loaded(event => {
  try { ptPreencher(event.server, 'servidor ligado') } catch (e) { console.error('[pesos_todos] falhou: ' + e) }
})

ServerEvents.commandRegistry(event => {
  const { commands: Commands } = event
  event.register(Commands.literal('tkpesos')
    .requires(src => src.hasPermission(2))
    .then(Commands.literal('preencher').executes(ctx => {
      try {
        var n = ptPreencher(ctx.source.server, 'comando')
        ctx.source.sendSystemMessage(Text.gold(n + ' itens receberam peso. Detalhes no log do KubeJS.'))
        return 1
      } catch (e) {
        ctx.source.sendSystemMessage(Text.red('Falhou: ' + e))
        return 0
      }
    })))
})

console.info('[pesos_todos] carregado: /tkpesos preencher')
