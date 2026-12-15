// Define a borda do mundo uma unica vez, na primeira vez que um mundo novo e ligado.
// A borda e quadrada (3400 = -1700 a 1700); o retangulo real (leste-oeste 1700, norte-sul 1550)
// e aplicado por limite_mapa.js.
// Se mudar a borda a mao depois, o script nao sobrescreve.
// A flag _v4 faz mundos que ficaram sem a borda (ou com a antiga) receberem a nova uma vez.
//
// IMPORTANTE: nao usar "worldborder" por comando aqui. O Villager Recruits ainda nao guardou o servidor
// quando o KubeJS carrega (isso so acontece em ServerStartingEvent) e o evento de comando dele lanca NullPointerException:
// o comando e cancelado em silencio e a borda ficava no padrao (60 milhoes). Por isso a borda e definida
// direto na API, alguns segundos depois do boot, e a flag so e gravada se o tamanho conferir.
const BORDA_TAMANHO = 3400
const BORDA_FLAG = 'totalen_borda_aplicada_v4'

var bordaTicks = 0
var bordaFeito = false

ServerEvents.tick(event => {
  if (bordaFeito) return
  bordaTicks++
  if (bordaTicks < 100) return
  bordaFeito = true
  const server = event.server
  try {
    if (server.persistentData.getBoolean(BORDA_FLAG)) return
    var wb = server.overworld().getWorldBorder()
    wb.setCenter(0, 0)
    wb.setSize(BORDA_TAMANHO)
    if (wb.getSize() == BORDA_TAMANHO) {
      server.persistentData.putBoolean(BORDA_FLAG, true)
      console.info('[borda_auto] borda definida: ' + BORDA_TAMANHO + ' blocos, centro 0 0')
    } else {
      console.error('[borda_auto] tamanho nao conferiu: ' + wb.getSize() + ' (tentara de novo no proximo boot)')
    }
  } catch (e) {
    console.error('[borda_auto] falhou: ' + e)
  }
})