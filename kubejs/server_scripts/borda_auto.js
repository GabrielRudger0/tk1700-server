// Define a borda do mundo uma unica vez, na primeira vez que um mundo novo e ligado.
// A borda e quadrada (2400 = -1200 a 1200); o retangulo real (leste-oeste 1200, norte-sul 1100)
// e aplicado por limite_mapa.js.
// Se mudar a borda a mao depois, o script nao sobrescreve.
// A flag _v2 faz mundos criados com a borda antiga (2200) receberem a nova uma vez.
const BORDA_TAMANHO = 2400
const BORDA_FLAG = 'totalen_borda_aplicada_v2'

ServerEvents.loaded(event => {
  const server = event.server
  try {
    if (server.persistentData.getBoolean(BORDA_FLAG)) return
    server.runCommandSilent('worldborder center 0 0')
    server.runCommandSilent('worldborder set ' + BORDA_TAMANHO)
    server.persistentData.putBoolean(BORDA_FLAG, true)
    console.info('[borda_auto] borda definida: ' + BORDA_TAMANHO + ' blocos, centro 0 0')
  } catch (e) {
    console.error('[borda_auto] falhou: ' + e)
  }
})
