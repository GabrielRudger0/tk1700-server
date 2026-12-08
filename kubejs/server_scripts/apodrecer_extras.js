// Faz as comidas dos mods novos apodrecerem no prazo "padrao" (categoria totalen_spoil:standard).
// Percorre os itens registrados e marca os comestiveis desses mods.
const PODRE_MODS = ['delightful', 'expandeddelight', 'corn_delight', 'fruitsdelight', 'naturalist']

ServerEvents.tags('item', event => {
  try {
    const registro = Java.loadClass('net.minecraftforge.registries.ForgeRegistries').ITEMS
    let total = 0
    registro.getKeys().forEach(chave => {
      if (PODRE_MODS.indexOf(String(chave.getNamespace())) < 0) return
      if (!registro.getValue(chave).isEdible()) return
      event.add('totalen_spoil:standard', String(chave))
      total++
    })
    console.info('[apodrecer_extras] comidas novas marcadas: ' + total)
  } catch (e) {
    console.error('[apodrecer_extras] falhou: ' + e)
  }
})