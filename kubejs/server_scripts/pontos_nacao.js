// Comando de admin para dar (ou tirar) pontos de nacao do Nation Addon.
//   /tkpontos <quantidade>            -> para a sua propria nacao
//   /tkpontos <quantidade> <nacao>    -> pelo nome ou pela sigla (sem diferenciar maiusculas)
// Quantidade negativa tira pontos. Pontos positivos pagam primeiro a divida de guerra, se houver
// (regra do proprio mod). So OP (nivel 2+).
const PontosDados = Java.loadClass('org.nation_addon_opac.data.NairSavedData')

function pontosAchar(dados, texto) {
  var alvo = String(texto).trim().toLowerCase()
  var achada = null
  dados.getAllNations().forEach(n => {
    if (achada != null) return
    if (String(n.name).toLowerCase() === alvo || String(n.abbr).toLowerCase() === alvo ||
        String(n.abbreviation).toLowerCase() === alvo) achada = n
  })
  return achada
}

function pontosDar(ctx, qtd, textoNacao) {
  var src = ctx.source
  try {
    var dados = PontosDados.get(src.server)
    var nacao = null
    if (textoNacao == null) {
      var p = src.player
      if (p == null) { src.sendSystemMessage(Text.red('No console, informe a nacao: /tkpontos <quantidade> <nacao>')); return 0 }
      nacao = dados.getNationOf(p.uuid)
      if (nacao == null) { src.sendSystemMessage(Text.red('Voce nao esta em uma nacao.')); return 0 }
    } else {
      nacao = pontosAchar(dados, textoNacao)
      if (nacao == null) { src.sendSystemMessage(Text.red('Nacao nao encontrada: ' + textoNacao)); return 0 }
    }
    dados.addNationPoints(nacao.id, qtd)
    dados.setDirty()
    var total = dados.getNationPoints(nacao.id)
    src.sendSystemMessage(Text.gold((qtd >= 0 ? '+' : '') + qtd + ' pontos para ' + nacao.name + ' [' + nacao.abbr + ']. Total: ' + total))
    console.info('[pontos_nacao] ' + src.textName + ' deu ' + qtd + ' pontos a ' + nacao.name + ' (total ' + total + ')')
    return 1
  } catch (e) {
    src.sendSystemMessage(Text.red('Falhou: ' + e))
    console.error('[pontos_nacao] falhou: ' + e)
    return 0
  }
}

ServerEvents.commandRegistry(event => {
  const { commands: Commands, arguments: Arguments } = event
  event.register(Commands.literal('tkpontos')
    .requires(src => src.hasPermission(2))
    .then(Commands.argument('quantidade', Arguments.INTEGER.create(event))
      .executes(ctx => pontosDar(ctx, Arguments.INTEGER.getResult(ctx, 'quantidade'), null))
      .then(Commands.argument('nacao', Arguments.GREEDY_STRING.create(event))
        .executes(ctx => pontosDar(ctx, Arguments.INTEGER.getResult(ctx, 'quantidade'), Arguments.GREEDY_STRING.getResult(ctx, 'nacao'))))))
})

console.info('[pontos_nacao] carregado: /tkpontos <quantidade> [nacao]')
