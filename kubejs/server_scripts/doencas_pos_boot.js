// Corrige a incompatibilidade entre o mod "disease" e o Villager Recruits.
//
// O disease cria as doencas do mundo quando o mundo carrega (AddItemsProcedure.onWorldLoad), usando o comando
// "createnewdisease". Nesse momento o Recruits ainda nao guardou o servidor (isso so acontece em ServerStartingEvent)
// e o evento de comando dele lanca NullPointerException: todos os comandos falham, nenhuma doenca e criada,
// mas o disease marca "Started" mesmo assim e nunca tenta de novo.
//
// Aqui, alguns segundos depois de o servidor ligar, se o mundo ficou sem nenhuma doenca, zeramos o "Started" e rodamos
// a mesma rotina do disease. Se ja existirem doencas, nao faz nada (seguro repetir a cada boot).
const DoencaVariaveis = Java.loadClass('net.mcreator.disease.network.DiseaseModVariables$MapVariables')
const DoencaRotina = Java.loadClass('net.mcreator.disease.procedures.AddItemsProcedure')

// ServerEvents.loaded do KubeJS dispara antes de o Recruits guardar o servidor, entao esperamos alguns segundos
// de jogo (ticks) e rodamos uma unica vez.
var doencaTicks = 0
var doencaFeito = false

ServerEvents.tick(event => {
  if (doencaFeito) return
  doencaTicks++
  if (doencaTicks < 200) return
  doencaFeito = true
  try {
    var mundoDoenca = event.server.overworld()
    var varsDoenca = DoencaVariaveis.get(mundoDoenca)
    var nomesDoenca = String(varsDoenca.NamesOfDiesases).replace(/,/g, '').trim()
    if (nomesDoenca.length > 0) {
      console.info('[doencas_pos_boot] doencas ja existem, nada a fazer')
      return
    }
    varsDoenca.Started = false
    DoencaRotina.execute(mundoDoenca)
    varsDoenca.markSyncDirty()
    console.info('[doencas_pos_boot] doencas criadas apos o boot: ' + varsDoenca.NamesOfDiesases)
  } catch (e) {
    console.error('[doencas_pos_boot] falhou: ' + e)
  }
})

console.info('[doencas_pos_boot] carregado')
