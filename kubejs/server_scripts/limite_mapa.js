// Limite leste-oeste do mapa (a borda do jogo e quadrada; norte-sul fica com o /worldborder).
// Quem passar de LIMITE_X e trazido de volta. Criativo e espectador passam livremente.
const LIMITE_X = 600
let limiteContador = 0

ServerEvents.tick(event => {
  limiteContador++
  if (limiteContador < 10) return
  limiteContador = 0
  event.server.players.forEach(player => {
    try {
      if (player.isCreative() || player.isSpectator()) return
      if (Math.abs(player.x) <= LIMITE_X) return
      let destino = Math.floor(Math.sign(player.x) * (LIMITE_X - 8))
      let alvo = player.vehicle != null
        ? 'execute as ' + player.username + ' on vehicle at @s run tp @s ' + destino + ' ~ ~'
        : 'execute as ' + player.username + ' at @s run tp @s ' + destino + ' ~ ~'
      event.server.runCommandSilent(alvo)
      event.server.runCommandSilent('title ' + player.username + ' actionbar {"text":"Fim das cartas conhecidas","color":"red"}')
    } catch (e) {
      console.error('[limite_mapa] ' + e)
    }
  })
})

console.info('[limite_mapa] carregado: leste-oeste de -' + LIMITE_X + ' a ' + LIMITE_X)
