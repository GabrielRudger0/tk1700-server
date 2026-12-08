// priority: 0
// Fome mais rapida: adiciona um gasto passivo de exaustao a todos os jogadores.
// No jogo base a fome so cai com acoes (correr, pular, minerar, lutar).
// Aqui ela tambem cai com o simples passar do tempo, em qualquer situacao.
//
// Referencia: 4.0 de exaustao = 1 ponto de fome (depois de gasta a saciedade).
//   0.02 por segundo = 1.2 por minuto = ~1 ponto de fome a cada 3,3 minutos parado.
// Para ajustar, mude apenas DRENO_POR_SEGUNDO e use /reload.

const DRENO_POR_SEGUNDO = 0.02
const INTERVALO_TICKS = 20      // 20 ticks = 1 segundo

let contador = 0

ServerEvents.tick(event => {
  contador++
  if (contador < INTERVALO_TICKS) return
  contador = 0

  event.server.players.forEach(player => {
    try {
      if (player.isCreative() || player.isSpectator()) return
      if (!player.isAlive()) return
      player.addExhaustion(DRENO_POR_SEGUNDO)
    } catch (e) {
      console.error('[fome.js] falha ao aplicar a fome em ' + player.username + ': ' + e)
    }
  })
})

console.info('[fome.js] carregado: dreno passivo de ' + DRENO_POR_SEGUNDO + ' de exaustao por segundo')
