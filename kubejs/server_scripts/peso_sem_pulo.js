// Bloqueia o pulo quando o KG Weight ja deixou o jogador pelo menos PULO_LIMITE_PENALIDADE mais lento.
// Le o modificador "KgWeight movement slowdown" do atributo de velocidade e, acima do limite,
// aplica Jump Boost com amplificador 128 (que impede o pulo). Abaixo do limite, remove o efeito.
const PULO_LIMITE_PENALIDADE = 0.50      // 0.50 = 50% de lentidao
const PULO_NOME_MODIFICADOR = 'KgWeight movement slowdown'
const PULO_INTERVALO_TICKS = 10
const PULO_DURACAO_EFEITO_S = 3          // renovado a cada intervalo; some sozinho se o script parar

let PuloAttributes = Java.loadClass('net.minecraft.world.entity.ai.attributes.Attributes')
let PuloEfeitos = Java.loadClass('net.minecraft.world.effect.MobEffects')
const puloBloqueados = {}               // uuid -> true, so limpamos o efeito que NOS aplicamos
let puloContador = 0
let puloAvisouErro = false

function puloPenalidade(player) {
  let attr = player.getAttribute(PuloAttributes.MOVEMENT_SPEED)
  if (attr == null) return 0
  let total = 0
  attr.getModifiers().forEach(mod => {
    if (String(mod.getName()) === PULO_NOME_MODIFICADOR && mod.getAmount() < 0) {
      total = Math.max(total, -mod.getAmount())
    }
  })
  return total
}

ServerEvents.tick(event => {
  puloContador++
  if (puloContador < PULO_INTERVALO_TICKS) return
  puloContador = 0
  event.server.players.forEach(player => {
    try {
      let id = String(player.uuid)
      let pesado = player.isAlive() && !player.isCreative() && !player.isSpectator() &&
        puloPenalidade(player) >= PULO_LIMITE_PENALIDADE
      if (pesado) {
        event.server.runCommandSilent('effect give ' + player.username + ' minecraft:jump_boost ' +
          PULO_DURACAO_EFEITO_S + ' 128 true')
        if (!puloBloqueados[id]) console.info('[peso_sem_pulo] pulo bloqueado para ' + player.username)
        puloBloqueados[id] = true
      } else if (puloBloqueados[id]) {
        // so remove o efeito que este script aplicou (amplificador 128); Salto de pocao fica
        let pulo = player.getEffect(PuloEfeitos.JUMP)
        if (pulo != null && (pulo.getAmplifier() >= 128 || pulo.getAmplifier() < 0)) player.removeEffect(PuloEfeitos.JUMP)
        delete puloBloqueados[id]
        console.info('[peso_sem_pulo] pulo liberado para ' + player.username)
      }
    } catch (e) {
      if (!puloAvisouErro) { console.error('[peso_sem_pulo] falhou: ' + e); puloAvisouErro = true }
    }
  })
})

console.info('[peso_sem_pulo] carregado: pulo bloqueado a partir de ' + (PULO_LIMITE_PENALIDADE * 100) + '% de lentidao')
