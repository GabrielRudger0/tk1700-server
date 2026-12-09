// Faz as comidas dos mods novos apodrecerem no prazo "padrao" (categoria totalen_spoil:standard).
// Percorre os itens registrados e marca os comestiveis desses mods.
const PODRE_MODS = ['delightful', 'expandeddelight', 'corn_delight', 'fruitsdelight', 'naturalist', 'dragnlivestock']
// carregado fora do evento: 'const' dentro do evento dava 'redeclaration' no Rhino
const PODRE_REGISTRO = Java.loadClass('net.minecraftforge.registries.ForgeRegistries').ITEMS

ServerEvents.tags('item', event => {
  try {
    var podreReg = PODRE_REGISTRO
    var podreTotal = 0
    podreReg.getKeys().forEach(chave => {
      if (PODRE_MODS.indexOf(String(chave.getNamespace())) < 0) return
      if (!podreReg.getValue(chave).isEdible()) return
      event.add('totalen_spoil:standard', String(chave))
      podreTotal++
    })
    console.info('[apodrecer_extras] comidas novas marcadas: ' + podreTotal)
  } catch (e) {
    console.error('[apodrecer_extras] falhou: ' + e)
  }
})