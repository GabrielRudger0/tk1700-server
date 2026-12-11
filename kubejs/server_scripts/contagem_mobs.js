// contagem_mobs.js
// /tkmobs           -> conta os mobs carregados no overworld, por categoria e por tipo (OP)
// /tkmobs perto     -> conta os mobs num raio de 128 blocos de cada jogador
// So le; nao muda nada no mundo.

const TkmRaio = 128

function tkmContar(entidades, filtro) {
  const porTipo = {}
  const porCat = {}
  let total = 0
  const it = entidades.iterator()
  while (it.hasNext()) {
    const e = it.next()
    if (e == null || e.isRemoved() || e.isPlayer()) continue
    const cat = String(e.getType().getCategory().getName())
    if (cat === 'misc') continue // itens no chao, barcos, navios, flechas...
    if (filtro && !filtro(e)) continue
    const id = String(e.getType().builtInRegistryHolder().key().location())
    porTipo[id] = (porTipo[id] || 0) + 1
    porCat[cat] = (porCat[cat] || 0) + 1
    total++
  }
  return { porTipo: porTipo, porCat: porCat, total: total }
}

function tkmResumo(r, max) {
  const cats = Object.keys(r.porCat).sort((a, b) => r.porCat[b] - r.porCat[a])
    .map(c => c + ' ' + r.porCat[c]).join(', ')
  const tipos = Object.keys(r.porTipo).sort((a, b) => r.porTipo[b] - r.porTipo[a])
  const linhas = tipos.slice(0, max).map(t => '  ' + r.porTipo[t] + 'x ' + t)
  if (tipos.length > max) linhas.push('  ... +' + (tipos.length - max) + ' tipos')
  return { cats: cats, linhas: linhas, tipos: tipos }
}

ServerEvents.commandRegistry(event => {
  const { commands: Commands } = event
  event.register(Commands.literal('tkmobs')
    .requires(s => s.hasPermission(2))
    .executes(ctx => {
      const level = ctx.source.server.overworld()
      const r = tkmContar(level.getAllEntities(), null)
      const s = tkmResumo(r, 15)
      ctx.source.sendSystemMessage(Text.gold('Mobs carregados no overworld: ' + r.total))
      ctx.source.sendSystemMessage(Text.yellow('Por categoria: ' + s.cats))
      s.linhas.forEach(l => ctx.source.sendSystemMessage(Text.white(l)))
      console.info('[tkmobs] total=' + r.total + ' | ' + s.cats)
      s.tipos.forEach(t => console.info('[tkmobs]   ' + r.porTipo[t] + 'x ' + t))
      return 1
    })
    .then(Commands.literal('perto').executes(ctx => {
      const server = ctx.source.server
      const level = server.overworld()
      const jogadores = server.getPlayerList().getPlayers()
      if (jogadores.isEmpty()) { ctx.source.sendSystemMessage(Text.red('Nenhum jogador online.')); return 0 }
      jogadores.forEach(p => {
        if (p.level() !== level) return
        const px = p.getX(), pz = p.getZ()
        const r = tkmContar(level.getAllEntities(), e => {
          const dx = e.getX() - px, dz = e.getZ() - pz
          return dx * dx + dz * dz <= TkmRaio * TkmRaio
        })
        const s = tkmResumo(r, 10)
        ctx.source.sendSystemMessage(Text.gold(p.getName().getString() + ' (raio ' + TkmRaio + '): ' + r.total + ' mobs | ' + s.cats))
        s.linhas.forEach(l => ctx.source.sendSystemMessage(Text.white(l)))
        console.info('[tkmobs perto] ' + p.getName().getString() + ' total=' + r.total + ' | ' + s.cats)
        s.tipos.forEach(t => console.info('[tkmobs perto]   ' + r.porTipo[t] + 'x ' + t))
      })
      return 1
    })))
})
