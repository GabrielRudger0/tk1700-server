// Limite do mapa em retangulo (a borda do jogo e quadrada; aqui ela fica em 2400 e este script
// aperta o norte-sul). Quem passar de LIMITE_X ou LIMITE_Z e trazido de volta.
// Criativo e espectador passam livremente.
const LIMITE_X = 1200
const LIMITE_Z = 1100
let limiteContador = 0

ServerEvents.tick(event => {
  limiteContador++
  if (limiteContador < 10) return
  limiteContador = 0
  event.server.players.forEach(player => {
    try {
      if (player.isCreative() || player.isSpectator()) return
      let foraX = Math.abs(player.x) > LIMITE_X
      let foraZ = Math.abs(player.z) > LIMITE_Z
      if (!foraX && !foraZ) return
      let destinoX = foraX ? '' + Math.floor(Math.sign(player.x) * (LIMITE_X - 8)) : '~'
      let destinoZ = foraZ ? '' + Math.floor(Math.sign(player.z) * (LIMITE_Z - 8)) : '~'
      let alvo = player.vehicle != null
        ? 'execute as ' + player.username + ' on vehicle at @s run tp @s ' + destinoX + ' ~ ' + destinoZ
        : 'execute as ' + player.username + ' at @s run tp @s ' + destinoX + ' ~ ' + destinoZ
      event.server.runCommandSilent(alvo)
      event.server.runCommandSilent('title ' + player.username + ' actionbar {"text":"Fim das cartas conhecidas","color":"red"}')
    } catch (e) {
      console.error('[limite_mapa] ' + e)
    }
  })
})

console.info('[limite_mapa] carregado: leste-oeste de -' + LIMITE_X + ' a ' + LIMITE_X + ', norte-sul de -' + LIMITE_Z + ' a ' + LIMITE_Z)
