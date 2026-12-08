// Define a borda do mundo uma unica vez, na primeira vez que um mundo novo e ligado.
// Norte-sul: -1100 a 1100. O limite leste-oeste (600) fica em limite_mapa.js.
// Se mudar a borda a mao depois, o script nao sobrescreve.
const BORDA_TAMANHO = 2200
const BORDA_FLAG = 'totalen_borda_aplicada'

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
