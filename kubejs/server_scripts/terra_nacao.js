// Compra de terreno com pontos de nacao (substitui a compra do Nation Addon, que esta quebrada:
// o addon procura um metodo do OPAC que nao existe nesta versao e todo claim dele falha).
//   /tkterra          -> compra o chunk onde voce esta, pagando pontos da sua nacao
//   /tkterra preco    -> mostra o custo e os pontos da nacao
//   /tkterra soltar   -> libera um chunk seu (sem devolver pontos)
//   /tkterra nome [texto] -> nome das suas areas no mapa (sem texto: nome da nacao)
// O claim fica no nome do jogador, pelo proprio OPAC (respeita limites e protecao normais).
// Custo = base + porChunk * (chunks que o jogador ja tem), limitado entre minimo e maximo.
// Os valores vem da config do Nation Addon (nation_addon_opac-common.toml, secao [claims]).
const TerraDados = Java.loadClass('org.nation_addon_opac.data.NairSavedData')
const TerraOpac = Java.loadClass('xaero.pac.common.server.api.OpenPACServerAPI')
const TerraCfg = Java.loadClass('org.nation_addon_opac.config.NairConfig')
const TerraOpcoes = Java.loadClass('xaero.pac.common.server.player.config.api.PlayerConfigOptions')

function terraConfig() {
  var cfg = { base: 3, porChunk: 1, minimo: 1, maximo: 50 }
  try {
    cfg.base = TerraCfg.CLAIM_COST_BASE.get()
    cfg.porChunk = TerraCfg.CLAIM_COST_PER_CHUNK.get()
    cfg.minimo = TerraCfg.CLAIM_COST_MIN.get()
    cfg.maximo = TerraCfg.CLAIM_COST_MAX.get()
  } catch (e) {
    console.warn('[terra_nacao] nao li a config do Nation Addon, usando padroes: ' + e)
  }
  return cfg
}
function terraContexto(ctx) {
  var src = ctx.source
  var p = src.player
  if (p == null) { src.sendSystemMessage(Text.red('Use dentro do jogo.')); return null }
  var dados = TerraDados.get(src.server)
  var nacao = dados.getNationOf(p.uuid)
  if (nacao == null) { src.sendSystemMessage(Text.red('Voce nao esta em uma nacao.')); return null }
  var claims = TerraOpac.get(src.server).getServerClaimsManager()
  // No KubeJS level.dimension ja vem como ResourceLocation (ou ResourceKey, conforme a versao).
  var dk = p.level.dimension
  var dim = (dk != null && typeof dk.location === 'function') ? dk.location() : dk
  var cx = Math.floor(p.getX()) >> 4
  var cz = Math.floor(p.getZ()) >> 4
  var info = claims.getPlayerInfo(p.uuid)
  var qtd = info == null ? 0 : info.getClaimCount()
  var cfg = terraConfig()
  var custo = Math.max(cfg.minimo, Math.min(cfg.maximo, cfg.base + cfg.porChunk * qtd))
  return { src: src, p: p, dados: dados, nacao: nacao, claims: claims, dim: dim, cx: cx, cz: cz, custo: custo, qtd: qtd }
}

function terraComprar(ctx) {
  var src = ctx.source
  try {
    var c = terraContexto(ctx)
    if (c == null) return 0
    var dono = c.claims.get(c.dim, c.cx, c.cz)
    if (dono != null) {
      src.sendSystemMessage(Text.red(String(dono.getPlayerId()) === String(c.p.uuid) ? 'Este chunk ja e seu.' : 'Este chunk ja tem dono.'))
      return 0
    }
    var pontos = c.dados.getNationPoints(c.nacao.id)
    if (pontos < c.custo) {
      src.sendSystemMessage(Text.red('Pontos insuficientes: custa ' + c.custo + ', a nacao tem ' + pontos + '.'))
      return 0
    }
    var res = c.claims.tryToClaim(c.dim, c.p.uuid, 0, c.cx, c.cz, c.cx, c.cz, false)
    var tipo = res.getResultType()
    if (!tipo.success) {
      src.sendSystemMessage(Text.red('O OPAC recusou: ').append(tipo.message))
      return 0
    }
    c.dados.addNationPoints(c.nacao.id, -c.custo)
    c.dados.setDirty()
    var resto = c.dados.getNationPoints(c.nacao.id)
    src.sendSystemMessage(Text.gold('Chunk (' + c.cx + ', ' + c.cz + ') comprado por ' + c.custo + ' pontos. ' + c.nacao.name + ' ficou com ' + resto + '.'))
    console.info('[terra_nacao] ' + c.p.username + ' comprou ' + c.dim + ' ' + c.cx + ',' + c.cz + ' por ' + c.custo + ' (' + c.nacao.name + ': ' + resto + ')')
    return 1
  } catch (e) {
    src.sendSystemMessage(Text.red('Falhou: ' + e))
    console.error('[terra_nacao] compra falhou: ' + e)
    return 0
  }
}

function terraPreco(ctx) {
  var src = ctx.source
  try {
    var c = terraContexto(ctx)
    if (c == null) return 0
    var pontos = c.dados.getNationPoints(c.nacao.id)
    src.sendSystemMessage(Text.gold('Proximo chunk custa ' + c.custo + ' pontos. ' + c.nacao.name + ' tem ' + pontos + '. Voce tem ' + c.qtd + ' chunks.'))
    return 1
  } catch (e) {
    src.sendSystemMessage(Text.red('Falhou: ' + e))
    return 0
  }
}

function terraSoltar(ctx) {
  var src = ctx.source
  try {
    var c = terraContexto(ctx)
    if (c == null) return 0
    var dono = c.claims.get(c.dim, c.cx, c.cz)
    if (dono == null || String(dono.getPlayerId()) !== String(c.p.uuid)) {
      src.sendSystemMessage(Text.red('Este chunk nao e seu.'))
      return 0
    }
    var res = c.claims.tryToUnclaim(c.dim, c.p.uuid, c.cx, c.cz, c.cx, c.cz, false)
    var tipo = res.getResultType()
    if (!tipo.success) {
      src.sendSystemMessage(Text.red('O OPAC recusou: ').append(tipo.message))
      return 0
    }
    src.sendSystemMessage(Text.gold('Chunk (' + c.cx + ', ' + c.cz + ') liberado. Pontos nao sao devolvidos.'))
    console.info('[terra_nacao] ' + c.p.username + ' liberou ' + c.dim + ' ' + c.cx + ',' + c.cz)
    return 1
  } catch (e) {
    src.sendSystemMessage(Text.red('Falhou: ' + e))
    console.error('[terra_nacao] soltar falhou: ' + e)
    return 0
  }
}

// Muda o nome das suas areas no mapa (opcao "Claimed Area Name" do OPAC).
// Sem texto usa o nome da sua nacao.
function terraNome(ctx, texto) {
  var src = ctx.source
  try {
    var p = src.player
    if (p == null) { src.sendSystemMessage(Text.red('Use dentro do jogo.')); return 0 }
    var nome = texto
    if (nome == null) {
      var nacao = TerraDados.get(src.server).getNationOf(p.uuid)
      if (nacao == null) { src.sendSystemMessage(Text.red('Voce nao esta em uma nacao. Use /tkterra nome <texto>.')); return 0 }
      nome = String(nacao.name)
    }
    nome = String(nome).trim()
    var cfg = TerraOpac.get(src.server).getPlayerConfigs().getLoadedConfig(p.uuid)
    var res = cfg.tryToSet(TerraOpcoes.CLAIMS_NAME, nome)
    if (String(res) !== 'SUCCESS') {
      src.sendSystemMessage(Text.red('O OPAC recusou o nome (' + res + '). Tente um nome mais curto ou sem simbolos.'))
      return 0
    }
    src.sendSystemMessage(Text.gold('Suas areas agora aparecem no mapa como: ' + nome))
    console.info('[terra_nacao] ' + p.username + ' renomeou as areas para "' + nome + '"')
    return 1
  } catch (e) {
    src.sendSystemMessage(Text.red('Falhou: ' + e))
    console.error('[terra_nacao] nome falhou: ' + e)
    return 0
  }
}

ServerEvents.commandRegistry(event => {
  const { commands: Commands, arguments: Arguments } = event
  event.register(Commands.literal('tkterra')
    .executes(ctx => terraComprar(ctx))
    .then(Commands.literal('preco').executes(ctx => terraPreco(ctx)))
    .then(Commands.literal('soltar').executes(ctx => terraSoltar(ctx)))
    .then(Commands.literal('nome')
      .executes(ctx => terraNome(ctx, null))
      .then(Commands.argument('texto', Arguments.GREEDY_STRING.create(event))
        .executes(ctx => terraNome(ctx, Arguments.GREEDY_STRING.getResult(ctx, 'texto'))))))
})

console.info('[terra_nacao] carregado: /tkterra [preco|soltar|nome]')
