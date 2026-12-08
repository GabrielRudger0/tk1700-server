// Aplica a tabela de pesos do KG Weight uma unica vez por mundo.
// Roda quando o primeiro jogador entra num mundo novo (os pesos ficam salvos no mundo,
// entao um mundo novo comeca sem nenhum). A tabela esta em
// kubejs/data/totalen_peso/functions/aplicar.mcfunction
// Para refazer manualmente: /function totalen_peso:aplicar (mao vazia)
const FLAG = 'totalen_pesos_aplicados_v3'

PlayerEvents.loggedIn(event => {
  const server = event.server
  const player = event.player
  try {
    if (server.persistentData.getBoolean(FLAG)) return

    // A funcao usa a mao principal do jogador; so roda se estiver vazia.
    if (!player.mainHandItem.isEmpty()) {
      console.warn('[pesos_auto] mao ocupada, tabela de pesos adiada para o proximo login')
      return
    }

    // "execute as" mantem o nivel de permissao do servidor, entao funciona mesmo sem ser op.
    server.runCommandSilent('execute as ' + player.username + ' run function totalen_peso:aplicar')
    server.persistentData.putBoolean(FLAG, true)
    console.info('[pesos_auto] tabela de pesos aplicada por ' + player.username)
  } catch (e) {
    console.error('[pesos_auto] falhou: ' + e)
  }
})

console.info('[pesos_auto] carregado')
