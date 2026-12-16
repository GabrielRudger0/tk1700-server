// injetor_minerio.js - reforca os minerios dos chunks JA GERADOS, so no subsolo.
// O bioma da SUPERFICIE manda em tudo que esta embaixo (inclusive cavernas).
// So troca minecraft:stone e minecraft:deepslate. Nunca remove minerio.
//
// Comandos (precisa ser operador):
//   /tkminerio iniciar | pausar | status
// Funciona em qualquer mundo: varre a area dentro da borda e so mexe em chunk ja gerado.
// Cada chunk feito recebe uma barreira no lugar do bedrock (x0, -64, z0); rodar de novo
// nunca dobra o minerio e ainda pega os chunks gerados depois.

;(function () {
  const BlockTags = Java.loadClass('net.minecraft.tags.BlockTags')
  const BlockPos = Java.loadClass('net.minecraft.core.BlockPos')
  const Registries = Java.loadClass('net.minecraft.core.registries.Registries')
  const TagKey = Java.loadClass('net.minecraft.tags.TagKey')
  const ResourceLocation = Java.loadClass('net.minecraft.resources.ResourceLocation')
  const Heightmap = Java.loadClass('net.minecraft.world.level.levelgen.Heightmap$Types')
  const Blocks = Java.loadClass('net.minecraft.world.level.block.Blocks')


  const ChunkStatus = Java.loadClass('net.minecraft.world.level.chunk.ChunkStatus')
  const BUSCAS_POR_PASSO = 40
  const TAMANHO_MAXIMO = 12000 // borda maior que isso = borda nao configurada
  const CHAVE = 'tkminerio_feitos'
  const ATIVO = 'tkminerio_ativo'
  const TICKS_POR_CHUNK = 4   // 4 = 5 chunks por segundo. Aumente se der lag.
  const TETO_CONSTRUIDO = 50 // em chunks com jogadores, nada acima desta altura
  // 2 = avisa o jogador; 16 = nao consulta os vizinhos (consultar na beira gera terreno)
  const SEM_VIZINHOS = 18
  const PROFUNDIDADE = 5      // nao mexe nos 5 blocos logo abaixo da superficie

  // alvo em relacao ao Minecraft normal (1 = normal)
  const COMUM = { rica: 2.0, pobre: 0.5, jaRica: 1.125, jaPobre: 0.125 }
  const RARO = { rica: 1.0, pobre: 0.0, jaRica: 1.0, jaPobre: 0.0 }

  // [recurso, tipo, bloco, tentativas por chunk, tamanho do veio, forma, yMin, yMax, somemNoAr]
  const VEIOS = [
    ['carvao', COMUM, 'coal', 30, 17, 'u', 136, 319, false],
    ['carvao', COMUM, 'coal', 20, 17, 't', 0, 192, true],
    ['ferro', COMUM, 'iron', 90, 9, 't', 80, 384, false],
    ['ferro', COMUM, 'iron', 10, 9, 't', -24, 56, false],
    ['ferro', COMUM, 'iron', 10, 4, 'u', -64, 72, false],
    // cobre fica de fora: o sorteio ja poe mais cobre que as metas (pequeno + grande em todo lugar)
    ['ouro', COMUM, 'gold', 4, 9, 't', -64, 32, true],
    ['ouro', COMUM, 'gold', 0.5, 9, 'u', -64, -48, true],
    ['diamante', RARO, 'diamond', 7, 4, 't', -144, 16, true],
    ['diamante', RARO, 'diamond', 2, 8, 'u', -64, -4, true],
    ['diamante', RARO, 'diamond', 1 / 9, 12, 't', -144, 16, true],
    ['diamante', RARO, 'diamond', 4, 8, 't', -144, 16, true],
    ['redstone', RARO, 'redstone', 4, 8, 'u', -64, 15, false],
    ['redstone', RARO, 'redstone', 8, 8, 't', -96, -32, false],
    ['lapis', RARO, 'lapis', 2, 7, 't', -32, 32, false],
    ['lapis', RARO, 'lapis', 4, 7, 'u', -64, 64, true],
    ['esmeralda', RARO, 'emerald', 100, 3, 't', -16, 480, false]
  ]

  const BLOCOS_POR_VEIO = { 3: 1.5, 4: 2.0, 7: 4.4, 8: 5.4, 9: 6.6, 10: 8.0, 12: 11.5, 17: 22.9 }

  let area = null
  let achados = 0
  let contador = 0
  let colocados = {}

  const tags = {}
  VEIOS.forEach(v => {
    tags[v[0]] = TagKey.create(Registries.BIOME, new ResourceLocation('riqueza', 'rico/' + v[0]))
  })

  // ATENCAO: dentro de funcoes use sempre let. No Rhino (KubeJS) um const dentro de laco
  // fica preso no primeiro valor.
  // area = chunks dentro da borda do mundo, percorridos em ordem fixa
  function carregarArea(server) {
    let borda = server.overworld().getWorldBorder()
    let lado = borda.getSize()
    if (lado > TAMANHO_MAXIMO) return false
    let x0 = Math.floor((borda.getCenterX() - lado / 2) / 16)
    let z0 = Math.floor((borda.getCenterZ() - lado / 2) / 16)
    let largura = Math.ceil((borda.getCenterX() + lado / 2) / 16) - x0
    let altura = Math.ceil((borda.getCenterZ() + lado / 2) / 16) - z0
    area = { x0: x0, z0: z0, largura: largura, total: largura * altura }
    return true
  }

  // le o chunk do disco sem gerar terreno
  function jaGerado(level, cx, cz) {
    let c = level.getChunkSource().getChunk(cx, cz, ChunkStatus.EMPTY, true)
    return c !== null && String(c.getStatus()).indexOf('full') >= 0
  }

  // sem o datapack do sorteio, tudo viraria "area pobre"
  function temSorteio(server) {
    let biomas = server.registryAccess().registryOrThrow(Registries.BIOME)
    return biomas.getTag(tags['ferro']).isPresent()
  }

  // holder.is(...) e ambiguo no Rhino; por isso a lista de tags
  function biomaTem(level, x, y, z, tag) {
    return level.getBiome(new BlockPos(x, y, z)).tags().toList().contains(tag)
  }

  function sortearY(forma, min, max) {
    let faixa = max - min
    if (forma === 'u') return min + Math.floor(Math.random() * (faixa + 1))
    return min + Math.floor((Math.random() + Math.random()) * faixa / 2)
  }

  // estado.is(tag) e ambiguo no Rhino; por isso a lista de tags
  function ehTerreno(estado) {
    if (estado.is(Blocks.GRAVEL) || estado.is(Blocks.SANDSTONE) || estado.is(Blocks.RED_SANDSTONE) ||
      estado.is(Blocks.CLAY) || estado.is(Blocks.CALCITE)) return true
    let t = estado.getTags().toList()
    return t.contains(BlockTags.BASE_STONE_OVERWORLD) || t.contains(BlockTags.DIRT) ||
      t.contains(BlockTags.SAND) || t.contains(BlockTags.TERRACOTTA)
  }

  // em chunk com jogadores: so troca pedra cercada de terreno ou minerio (nunca parede de base)
  function enterrado(level, p) {
    let viz = [p.above(), p.below(), p.north(), p.south(), p.east(), p.west()]
    for (let j = 0; j < 6; j++) {
      let e = level.getBlockState(viz[j])
      if (!ehTerreno(e) && String(e.getBlock().getDescriptionId()).indexOf('_ore') < 0) return false
    }
    return true
  }

  function encostaNoAr(level, p) {
    return level.getBlockState(p.above()).isAir() || level.getBlockState(p.below()).isAir() ||
      level.getBlockState(p.north()).isAir() || level.getBlockState(p.south()).isAir() ||
      level.getBlockState(p.east()).isAir() || level.getBlockState(p.west()).isAir()
  }

  function processarChunk(level, cx, cz, construido) {
    level.getChunk(cx, cz)
    let x0 = cx * 16, z0 = cz * 16

    // marca gravada no proprio chunk (junto com o minerio): nunca dobra, mesmo apos queda
    // do servidor, lista refeita ou contador perdido
    let marca = new BlockPos(x0, -64, z0)
    if (level.getBlockState(marca).is(Blocks.BARRIER)) return
    level.setBlock(marca, Blocks.BARRIER.defaultBlockState(), SEM_VIZINHOS)

    // chao natural de cada coluna: desce por folhas, troncos, agua e construcoes de madeira
    let chao = {}
    function alturaChao(x, z) {
      let k = (x - x0) * 16 + (z - z0)
      if (chao[k] === undefined) {
        let h = level.getHeight(Heightmap.OCEAN_FLOOR, x, z) - 1
        while (h > -60 && !ehTerreno(level.getBlockState(new BlockPos(x, h, z)))) h--
        chao[k] = h
      }
      return chao[k]
    }
    let tagsChao = {}
    function superficieTem(x, z, recurso) {
      let k = (x - x0) * 16 + (z - z0)
      if (tagsChao[k] === undefined) tagsChao[k] = level.getBiome(new BlockPos(x, alturaChao(x, z), z)).tags().toList()
      return tagsChao[k].contains(tags[recurso])
    }

    VEIOS.forEach(v => {
      let recurso = v[0], tipo = v[1], tentativas = v[3], tamanho = v[4]
      let inteiro = Math.floor(tentativas)
      let n = inteiro + (Math.random() < tentativas - inteiro ? 1 : 0)
      let pedra = Blocks[v[2].toUpperCase() + '_ORE'].defaultBlockState()
      let funda = Blocks['DEEPSLATE_' + v[2].toUpperCase() + '_ORE'].defaultBlockState()

      for (let i = 0; i < n; i++) {
        let x = x0 + Math.floor(Math.random() * 16)
        let z = z0 + Math.floor(Math.random() * 16)
        let y = sortearY(v[5], v[6], v[7])
        if (y < -63 || y > 318) continue
        let topo = alturaChao(x, z)
        if (y > topo - PROFUNDIDADE) continue
        if (construido && y > TETO_CONSTRUIDO) continue

        let superficieRica = superficieTem(x, z, recurso)
        let aquiRico = biomaTem(level, x, y, z, tags[recurso])
        let falta = (superficieRica ? tipo.rica : tipo.pobre) - (aquiRico ? tipo.jaRica : tipo.jaPobre)
        if (falta <= 0) continue
        let vezes = Math.floor(falta) + (Math.random() < falta - Math.floor(falta) ? 1 : 0)

        for (let r = 0; r < vezes; r++) {
          // veio com a mesma media de blocos do veio do Minecraft, crescendo a partir do centro
          let media = BLOCOS_POR_VEIO[tamanho]
          let meta = Math.floor(media) + (Math.random() < media - Math.floor(media) ? 1 : 0)
          let celulas = [[x, y, z]]
          let usadas = {}
          usadas[x + ',' + y + ',' + z] = true
          let voltas = 0
          while (celulas.length < meta && voltas++ < 300) {
            let base = celulas[Math.floor(Math.random() * celulas.length)]
            let eixo = Math.floor(Math.random() * 3)
            let q = [base[0], base[1], base[2]]
            q[eixo] += Math.random() < 0.5 ? -1 : 1
            if (q[0] < x0 || q[0] > x0 + 15 || q[2] < z0 || q[2] > z0 + 15 || q[1] < -63) continue
            if (q[1] > topo - PROFUNDIDADE || (construido && q[1] > TETO_CONSTRUIDO)) continue
            let chaveQ = q[0] + ',' + q[1] + ',' + q[2]
            if (usadas[chaveQ]) continue
            usadas[chaveQ] = true
            celulas.push(q)
          }
          for (let b = 0; b < meta && b < celulas.length; b++) {
            let p = new BlockPos(celulas[b][0], celulas[b][1], celulas[b][2])
            let atual = level.getBlockState(p)
            let ehPedra = atual.is(Blocks.STONE), ehFunda = atual.is(Blocks.DEEPSLATE)
            let lx = celulas[b][0] - x0, lz = celulas[b][2] - z0
            let naBeira = lx === 0 || lx === 15 || lz === 0 || lz === 15
            // olhar vizinho de outro chunk pode gerar terreno: na beira, pula
            let olhaVizinho = v[8] || construido
            if ((ehPedra || ehFunda) && !(olhaVizinho && naBeira) &&
              !(v[8] && encostaNoAr(level, p)) && !(construido && !enterrado(level, p))) {
              level.setBlock(p, ehPedra ? pedra : funda, SEM_VIZINHOS)
              colocados[recurso] = (colocados[recurso] || 0) + 1
            }
          }
        }
      }
    })
  }

  function resumo(server) {
    let feitos = server.persistentData.getInt(CHAVE)
    let total = area === null ? 0 : area.total
    return 'Injetor de minerio: ' + feitos + '/' + total + ' posicoes, ' + achados + ' chunks gerados' +
      (server.persistentData.getBoolean(ATIVO) ? ' (rodando)' : ' (parado)') +
      ' | blocos nesta sessao: ' + JSON.stringify(colocados)
  }

  // NAO force o carregamento (setChunkForced): isso faz o jogo gerar terreno em volta.
  ServerEvents.tick(event => {
    let server = event.server
    if (!server.persistentData.getBoolean(ATIVO)) return
    if (++contador % TICKS_POR_CHUNK !== 0) return
    try {
    if (area === null && !carregarArea(server)) return
    let level = server.overworld()
    let i = server.persistentData.getInt(CHAVE)
    // procura o proximo chunk ja gerado, poucos por vez para nao travar
    let buscas = 0
    while (i < area.total && buscas < BUSCAS_POR_PASSO &&
      !jaGerado(level, area.x0 + i % area.largura, area.z0 + Math.floor(i / area.largura))) {
      i++
      buscas++
    }
    server.persistentData.putInt(CHAVE, i)
    if (buscas === BUSCAS_POR_PASSO) return
    if (i >= area.total) {
      server.persistentData.putBoolean(ATIVO, false)
      console.info('TERMINOU. ' + resumo(server))
      server.tell('Injetor de minerio terminou.')
      return
    }
    let cx = area.x0 + i % area.largura, cz = area.z0 + Math.floor(i / area.largura)
    server.persistentData.putInt(CHAVE, i + 1)
    try {
      // jogadores passaram mais de 10 segundos ali: pode ter construcao
      processarChunk(level, cx, cz, level.getChunk(cx, cz).getInhabitedTime() > 200)
      level.getChunk(cx, cz).setUnsaved(true)
      achados++
      if (achados % 200 === 0) console.info(resumo(server))
    } catch (e) {
      server.persistentData.putBoolean(ATIVO, false)
      console.error('Injetor parou no chunk ' + cx + ',' + cz + ': ' + e)
      server.tell('Injetor de minerio parou com erro. Veja o log.')
    }
    } catch (e) {
      server.persistentData.putBoolean(ATIVO, false)
      console.error('Injetor parou: ' + e)
      server.tell('Injetor de minerio parou com erro. Veja o log.')
    }
  })

  ServerEvents.commandRegistry(event => {
    let Commands = event.commands
    function sub(nome, acao) {
      return Commands.literal(nome).executes(ctx => {
        let server = ctx.source.server
        let msg
        if (!carregarArea(server)) msg = 'Injetor: a borda do mundo nao esta configurada.'
        else if (!temSorteio(server)) msg = 'Injetor: este mundo nao tem o datapack "riqueza".'
        else {
          acao(server)
          msg = resumo(server)
        }
        console.info(msg)
        server.tell(msg)
        return 1
      })
    }
    event.register(Commands.literal('tkminerio')
      .requires(s => s.hasPermission(2))
      .then(sub('iniciar', s => {
        // depois de terminar, iniciar de novo varre tudo outra vez (pega chunks novos)
        if (s.persistentData.getInt(CHAVE) >= area.total) s.persistentData.putInt(CHAVE, 0)
        s.persistentData.putBoolean(ATIVO, true)
      }))
      .then(sub('pausar', s => s.persistentData.putBoolean(ATIVO, false)))
      .then(sub('status', s => {})))
  })
})()
