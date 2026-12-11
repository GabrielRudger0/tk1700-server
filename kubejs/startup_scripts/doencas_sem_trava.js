// Impede o mod "disease" de travar o servidor.
//
// Quando um animal/mob esta com o efeito disease:ill, o mod chama GetRandomPlayerProcedure,
// que e um "while" que so termina ao sortear um jogador do mundo. Sem nenhum jogador naquela
// dimensao (servidor recem-ligado, todos sairam, ou todos em outra dimensao) o loop nunca
// acaba e o watchdog derruba o servidor ("A single server tick took 60.00 seconds").
//
// Solucao: a doenca so pega em JOGADORES. Mobs nao recebem mais o efeito, e mobs que ja
// estavam doentes no mundo salvo sao curados quando carregam. Jogadores continuam ficando
// doentes normalmente (o loop nao trava porque o proprio jogador esta no mundo).
//
// Fica em startup_scripts porque ForgeEvents so funciona aqui; mudar exige reiniciar o servidor.
const DstEfeitos = Java.loadClass('net.minecraftforge.registries.ForgeRegistries').MOB_EFFECTS
const DstRL = Java.loadClass('net.minecraft.resources.ResourceLocation')
const DstPlayer = Java.loadClass('net.minecraft.world.entity.player.Player')
const DstLiving = Java.loadClass('net.minecraft.world.entity.LivingEntity')
const DstResult = Java.loadClass('net.minecraftforge.eventbus.api.Event$Result')

var dstDoenca = null
function dstEfeito() {
  if (dstDoenca == null) dstDoenca = DstEfeitos.getValue(new DstRL('disease', 'ill'))
  return dstDoenca
}

// Bloqueia o efeito em qualquer entidade que nao seja jogador.
ForgeEvents.onEvent('net.minecraftforge.event.entity.living.MobEffectEvent$Applicable', event => {
  try {
    var ent = event.getEntity()
    if (ent instanceof DstPlayer) return
    var inst = event.getEffectInstance()
    if (inst != null && inst.getEffect() === dstEfeito()) event.setResult(DstResult.DENY)
  } catch (e) {
    console.error('[doencas_sem_trava] applicable: ' + e)
  }
})

// Cura mobs que ja estavam doentes no mundo salvo, assim que carregam.
ForgeEvents.onEvent('net.minecraftforge.event.entity.EntityJoinLevelEvent', event => {
  try {
    var ent = event.getEntity()
    if (!(ent instanceof DstLiving) || ent instanceof DstPlayer) return
    if (event.getLevel().isClientSide()) return
    var ef = dstEfeito()
    if (ef != null && ent.hasEffect(ef)) {
      ent.removeEffect(ef)
      console.info('[doencas_sem_trava] curado ao carregar: ' + ent.getType() + ' em ' + ent.blockPosition())
    }
  } catch (e) {
    console.error('[doencas_sem_trava] join: ' + e)
  }
})

console.info('[doencas_sem_trava] carregado: disease:ill so pega em jogadores')
