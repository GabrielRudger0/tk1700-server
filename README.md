# 🛡️ Totalen Krieg 1700 — Servidor

> Pacote completo do servidor dedicado: mods, configurações, scripts de regras próprias, mundo e ferramentas para sortear um mapa novo com recursos distribuídos por bioma.

![Minecraft](https://img.shields.io/badge/Minecraft-1.20.1-62b47a?style=for-the-badge)
![Forge](https://img.shields.io/badge/Forge-47.4.29-e04e2b?style=for-the-badge)
![Java](https://img.shields.io/badge/Java-17-f89820?style=for-the-badge)
![Mods](https://img.shields.io/badge/Mods-58-blue?style=for-the-badge)
![Jogadores](https://img.shields.io/badge/Jogadores-10-8a2be2?style=for-the-badge)
![Acesso](https://img.shields.io/badge/Acesso-Whitelist-red?style=for-the-badge)

> 🔒 Repositório privado: os arquivos `.jar` pertencem aos autores dos mods.
> Para o pacote dos jogadores, veja o [tk1700-modpack](https://github.com/GabrielRudger0/tk1700-modpack) e o opcional [tk1700-modpack-complementares](https://github.com/GabrielRudger0/tk1700-modpack-complementares).

---

## 🚀 Instalar em outro computador

1. Instale o **Java 17** (Temurin 17). O instalador vem no zip, em `Auxiliares`; no GitHub ele não está, baixe em [adoptium.net](https://adoptium.net).
2. A pasta `libraries` já vem junto: **não precisa** rodar o instalador do Forge.
3. O `run.bat` usa o Java instalado; se não abrir, confira o caminho do Java nele.
4. O `eula.txt` já vem aceito. Ao rodar o servidor você concorda com o [EULA da Mojang](https://aka.ms/MinecraftEULA).
5. O **mundo atual** vem junto. Para um mapa novo, veja [Sortear um mundo novo](#-sortear-um-mundo-novo).
6. `whitelist.json` e `ops.json` vêm junto. Para novos jogadores: `whitelist add <nick>`.
7. Ligue com o **`run.bat`** (Windows) ou `run.sh` (Linux) e espere o `Done`. Para desligar, digite `stop`.

---

## 📁 O que tem no repositório

| Pasta / arquivo | Para quê |
|---|---|
| `mods/` | 58 mods do servidor (veja a [lista](#-lista-completa-de-mods)) |
| `config/` | Configuração de cada mod |
| `defaultconfigs/` | Padrões aplicados a mundos novos (Recruits, Workers, Spice of Life) |
| `kubejs/` | Regras próprias em JavaScript e datapacks (fome, peso, apodrecimento, borda) |
| `world/` | O mundo atual, com o datapack `riqueza` e as `serverconfig` |
| `Ferramentas/` | Scripts de sorteio de mundo e de exportação |
| `Auxiliares/` | Instalador do Forge 1.20.1-47.4.29 |
| `libraries/` | Bibliotecas do Forge (~160 MB), já prontas |
| `run.bat` · `run.sh` | Iniciar o servidor |
| `sortear.bat` | Criar um mundo novo com recursos sorteados |
| `exportar.bat` | Gerar os pacotes do servidor e dos jogadores |
| `user_jvm_args.txt` | Memória e flags do Java |
| `server.properties` | Configuração do servidor |
| `whitelist.json` · `ops.json` | Lista de acesso e operadores |

---

## ⚙️ Configuração do servidor

| Item | Valor |
|---|---|
| **Nome (MOTD)** | `⚔ TOTALEN KRIEG 1700 ⚔` — *Comércio • Diplomacia • Guerra* |
| **Porta do jogo** | `25565` (TCP) |
| **Voz (Simple Voice Chat)** | `24454` (**UDP**) |
| **Máximo de jogadores** | 10 |
| **Modo / dificuldade** | Sobrevivência, normal |
| **PvP** | ✅ Ligado |
| **Whitelist** | ✅ Obrigatória (`enforce-whitelist`) |
| **online-mode** | ✅ Contas originais |
| **Nether** | ❌ Desativado |
| **Monstros** | ❌ Não nascem (`spawn-monsters=false`) |
| **Proteção do spawn** | 0 |
| **Distância de visão / simulação** | 8 / 6 chunks |
| **Memória** | `-Xms1G -Xmx4G` com flags G1GC (em `user_jvm_args.txt`) |

> 🌐 Para jogar de fora da rede, libere no roteador a porta **25565 (TCP)** e a **24454 (UDP)** para o voice chat.

---

## 🗺️ Mundo e fronteiras

| Regra | Como funciona |
|---|---|
| **Continentes e ilhas** | Desenhados pelo sorteio (`sortear_riqueza.ps1` + *MoreDensityFunctions*): **3 continentes** (1 grande e 2 médios, com penínsulas, golfos e mares internos) e **7 a 10 ilhas**, 2 delas polares. Mar em volta de todo o mapa. Formato diferente a cada sorteio |
| **Relevo** | Interior baixo e suave, com **uma cordilheira** em cada continente. **Picos altos são raros**: cerca de metade dos continentes ganha um maciço com picos nevados |
| **Clima realista** | Equador no centro do mapa (`Z = 0`) e frio nos dois polos (norte e sul). Do equador para fora: **selva → savana → deserto → temperado → taiga → tundra e neve**. A umidade segue a latitude e a distância do mar; o litoral baixo e úmido vira pântano ou mangue. Faixa `190`, ondulação `0.25` e posição `0`, ajustados na 2ª etapa do sorteio em `world/temperaturebands.prop` (o `bandPositionShift` do `config/temperaturebands-common.toml` é sobrescrito) |
| **Biomas** | Os biomas de fantasia do Terralith (ilhas flutuantes, ametista, luar, cogumelos, picos de gelo etc.) são trocados por parecidos realistas. Cerca de 100 dos 129 biomas possíveis aparecem por mundo. Praias com **coqueiros** (*Ecologics*). Vale só para mundos novos |
| **Borda do mundo** | `worldborder` de **2400 blocos**, centro `0 0`, definida automaticamente uma única vez por `borda_auto.js` (a flag `_v2` reaplica uma vez em mundos que tinham a borda antiga de 2200) |
| **Limite do mapa** | Retângulo de **2400 × 2200 blocos** (leste-oeste ±1200, norte-sul ±1100), com `limite_mapa.js`. Quem passa é trazido de volta, com o aviso *"Fim das cartas conhecidas"* |
| **Tamanho máximo** | `max-world-size=5000` |
| **Vilas** | Mais frequentes que no padrão: `kubejs/data/minecraft/worldgen/structure_set/villages.json` com `spacing` 16 e `separation` 5 (padrão do jogo: 34 e 8). Em testes com 6 seeds na área jogável saíram de 2 a 10 vilas (média ~7), contra 0 a 3 no padrão. Só vale para chunks novos; Recruits e Workers precisam de aldeões |

Criativo e espectador atravessam os limites livremente.

---

## 🧠 Regras próprias (KubeJS)

Scripts em `kubejs/server_scripts/`. Use `/reload` para aplicar mudanças.

| Script | Efeito |
|---|---|
| **`fome.js`** | Fome passiva: `0.02` de exaustão por segundo, cerca de 1 ponto de fome a cada ~3,3 min parado. Ajuste em `DRENO_POR_SEGUNDO` |
| **`pesos_auto.js`** | Aplica a **tabela de pesos** do KG Weight uma vez por mundo, quando o 1º jogador entra com a **mão vazia** |
| **`pesos_todos.js`** | Dá peso a **todos** os itens que ainda não têm (por tag, tipo e nome, na mesma escala da tabela) toda vez que o servidor liga, e faz o KG Weight ignorar NBT. Nunca sobrescreve a tabela. `/tkpesos preencher` (OP) roda na hora |
| **`peso_sem_pulo.js`** | Quem estiver com **50% ou mais de lentidão** por peso **não consegue pular** (Jump Boost 128) |
| **`apodrecer_extras.js`** | Faz as comidas de Delightful, Expanded Delight, Corn Delight, Fruits Delight e Naturalist apodrecerem no prazo padrão |
| **`borda_auto.js`** | Define a borda do mundo (2400) na primeira vez que um mundo novo é ligado |
| **`limite_mapa.js`** | Limite do mapa: leste-oeste ±1200, norte-sul ±1100 |
| **`doencas_pos_boot.js`** | Conserta o *disease* com o Recruits: o *disease* cria as doenças ao carregar o mundo, mas o Recruits ainda não está pronto e o comando falha. O script espera ~10 s depois de ligar e cria as doenças se o mundo ficou sem nenhuma |
| **`contagem_mobs.js`** | `/tkmobs` (OP) conta os mobs carregados no overworld por categoria e tipo; `/tkmobs perto` conta num raio de 128 blocos de cada jogador. Só lê, não muda nada |
| **`receitas_extras.js`** | Receitas para itens sem receita: padrões de estandarte no cortador de pedra (papel), bola de fogo e tinta no lugar do fragmento de prismarinho nas roupas *kraken* |

Em `kubejs/startup_scripts/`, o **`doencas_sem_trava.js`** impede que mobs peguem doença do *disease*: um mob doente sem jogador por perto fazia o mod entrar em loop e o servidor travava (watchdog de 60 s). Mobs que já estavam doentes são curados ao carregar. Exige reiniciar o servidor.

### ⚖️ Peso (KG Weight)
Definido em `kubejs/data/totalen_peso/functions/aplicar.mcfunction`:
- Modo **stage**: **−5% de velocidade a cada 50 kg** (o padrão do mod é a cada 100 kg).
- Estado de carga de armas (`loaded`, `loadingStage`, `gun_experience`) é ignorado, para a arma carregada pesar igual.
- Tabela completa de pesos por item no mesmo arquivo (~250 linhas).
- Refazer manualmente: `/function totalen_peso:aplicar` (com a mão vazia).

### 🍖 Apodrecimento (Spoiled)
Datapack `kubejs/data/totalen_spoil/` com 5 categorias de prazo: `perishable`, `prepared`, `preserved`, `standard` e `tomato`. Barris reduzem a taxa de apodrecimento a **25%**.

### 🌡️ Frio e calor (Tough As Nails)
A temperatura está **ligada** (`config/toughasnails/temperature.toml`, `enable_temperature = true`; o mesmo arquivo vai no modpack). Níveis: gelado, frio, neutro, quente e muito quente.
- **Bioma:** cada bioma está numa lista (`kubejs/data/toughasnails/tags/worldgen/biome/`). Todos os biomas do Terralith estão listados; o que não está em lista usa a temperatura base dele. Abaixo da superfície (Y 50 e abaixo do solo) é sempre neutro.
- **Roupa:** cada peça das listas `heating_armor` (aquece) e `cooling_armor` (refresca), em `kubejs/data/toughasnails/tags/items/`, conta 1; **2 peças = 1 nível**, 4 peças = 2 níveis (1 peça sozinha não faz nada). Aquecem: armadura de lã, **couro**, casacos, sobretudos, jaquetas e o *papakha* do Colonial Clothing. Refrescam: armadura de folha, camisa, colete e chapéus (*sunhat*, *slouch*, tricórnio, *sugarloaf*) do Colonial Clothing e o capacete de durian. Calças, culotes, *morion* e *shako* não mudam nada.
- **Ajustar:** edite os `.json` dessas pastas. As listas de roupa valem com `/reload`; as de bioma e o liga/desliga da temperatura exigem **reiniciar o servidor**.
- **Nether e End:** seguem as listas do próprio mod (o Nether é muito quente).

---

## 🎲 Sortear um mundo novo

O sorteio desenha o **mapa** (continentes, ilhas, cordilheiras e clima, veja *Mundo e fronteiras* acima) e decide **quais grupos de biomas são ricos em cada recurso**. Fora deles o recurso fica raro ou ausente, o que cria motivo para comércio e guerra entre as regiões. A semente do mundo é a mesma do sorteio, então cada sorteio dá um mapa diferente.

### Passo a passo
1. **Servidor desligado.** Rode **`sortear.bat`** e confirme com `S`. O mundo atual é movido para `mundos_antigos/` (nada se perde).
2. O script sorteia o mapa e os recursos e grava o datapack em `world/datapacks/riqueza`.
3. Ligue pelo **`run.bat`**, espere o `Done`, **não entre no jogo**, digite `stop` e feche.
4. Rode o **`sortear.bat` de novo** para ajustar o clima (faixas de temperatura).
5. Ligue o servidor: o mundo está pronto. 🎉

### 🔍 Ver o mapa antes (opcional)
`powershell -ExecutionPolicy Bypass -File Ferramentas\previa_mundo.ps1` gera o mundo numa **cópia** do servidor (em `%LOCALAPPDATA%\tk1700_previa`, sem tocar no mundo de verdade nem na porta 25565), pré-gera o mapa com o Chunky e desenha em `Ferramentas/previas/`:
- `mapa_<semente>.png`: relevo visto de cima;
- `mapa_<semente>_biomas.png`: biomas por cor, com legenda;
- vilas marcadas com **bolas vermelhas** nas duas imagens.

Leva uns 25 minutos e usa 3 GB de RAM. Gostou? Crie o mundo de verdade com `novo_mundo.ps1 -Semente <semente>`. `-SoDesenhar` só redesenha a última prévia.

### O que é sorteado

| Tipo | Recursos | Regra |
|---|---|---|
| **Comuns** | Carvão, ferro, cobre, ouro | Ricos em **3 grupos** de bioma; nos demais ficam a **12,5%** da quantidade |
| **Raros** | Diamante, redstone, lápis, esmeralda | Ricos em **2 grupos**; **ausentes** nos demais |
| **Quartzo** | Quartzo (o Nether é fechado) | Gerado no overworld como recurso raro |
| **Sal** | Sal (mod Salt) | Só nos grupos sorteados |
| **Culturas** | Repolho, cebola, cenoura, batata, tomate, beterraba, arroz (Farmer's Delight) | Só nos grupos plausíveis para cada uma |

**Grupos de bioma** (incluem os biomas do Terralith): floresta, taiga, selva, savana, badlands, montanha, colinas, praia, rio, mar, deserto, planície, pântano e neve.

O sorteio é **equilibrado**: dá preferência aos grupos com menos recursos, para nenhum acumular tudo. Cada recurso usa uma semente própria derivada da semente geral, então acrescentar um recurso novo não embaralha os antigos.

### Parâmetros do `sortear_riqueza.ps1`

| Parâmetro | Padrão | Significado |
|---|---|---|
| `-Semente` | aleatória | Use um número para **repetir** um sorteio |
| `-GruposPorRecurso` | 3 | Grupos ricos por recurso comum, sal e cultura |
| `-GruposRaros` | 2 | Grupos ricos por recurso raro |
| `-DensidadeRica` | 1.0 | Multiplicador do minério comum nos grupos ricos |
| `-DensidadePobre` | 0.125 | Fração do minério comum fora dos grupos ricos |
| `-DensidadeRaros` | 1.0 | Multiplicador dos raros nos grupos ricos |
| `-DensidadePobreRaros` | 0.0 | Fração dos raros fora dos grupos ricos |
| `-Forcar` | — | Roda mesmo com mundo gerado (só afeta chunks novos) |

> ⚠️ O sorteio exige o **Terralith** instalado (usa `ore_diamond_medium`). Os moldes dos minérios ficam em `Ferramentas/moldes/`.

---

## 🧩 Lista completa de mods

### 🛠️ Exclusivos do servidor

| Mod | Versão | O que faz |
|---|---|---|
| **LuckPerms** | 5.4.102 | Sistema de permissões e grupos |
| **Simple Backups** | 3.1.24 | Backups automáticos: **a cada 2 horas**, backup completo com `save-all`, mantém os **10** mais recentes |
| **spark** | 1.10.53 | Profiler para medir desempenho e achar lag |

### 🌍 Geração de mundo
**Continents** 26.2 · **Terralith** 2.5.4 · **Temperature Bands** 3.0.2 · **Chunky** 1.3.146 (pré-gera chunks) · **Lithostitched** 1.4.12 · **MoreDensityFunctions** 2.2.1 · **Ecologics** 2.2.7 (coqueiros e conchas na praia, nogueiras e esquilos na planície, pinguins na neve; **precisa estar nos jogadores também**)

### 🏰 Facções, claims e guerra
| Mod | Versão | O que faz |
|---|---|---|
| **Villager Recruits** | 1.15.2 | Facções, diplomacia, **claim de território com proteção**, **cerco**, recrutas e mapa próprio |
| **Villager Workers** | 2.1.0 | Trabalhadores contratáveis (fazenda, madeira, mineração, cozinha, mercado e mais), construídos sobre o Recruits |
| **InControl** | 9.5.1 | Controle de spawns |

Os dois primeiros são do mesmo autor de Small Ships e Banners e **precisam estar nos jogadores também**. Tudo é pago em **esmeraldas** (`RecruitCurrency`).

**Como funciona**
- 🛡️ **Facção:** criar custa **10** esmeraldas. Limite de **10 jogadores** e **150 recrutas** por facção.
- 🗺️ **Claim:** território de 5x5 chunks por **64** esmeraldas, com **15** por chunk extra, até **50 chunks**. Pelo código do mod, quem não é da facção não quebra, coloca nem interage por padrão (lido no bytecode; **ainda não testado em jogo**). Criativo com permissão de OP passa. Existe um mapa próprio, com claims e névoa de guerra.
- ⚔️ **Cerco:** exige **10 recrutas** e **10 minutos** para conquistar. Só pode começar **com o dono do claim online** (`SiegeRequiresOwnerOnline`).
- 🤝 **Diplomacia:** aliado, neutro, inimigo e embargo, pela tela da facção.
- 🧑‍🌾 **Workers:** a área de trabalho só pode ser colocada em **claim da própria facção**. Contratar custa de 10 (fazendeiro e pescador) a 30 esmeraldas (mercador, entregador e artesão).
- 🪖 **Recrutas:** até **25 por jogador**; contratar custa a partir de 4 esmeraldas (recruta comum), mais caro para arqueiros e cavaleiros.

**Configurações aplicadas** (em `defaultconfigs/recruits-server.toml` e `workers-server.toml`, valem para mundo novo)

| Chave | Padrão do mod | Aqui |
|---|---|---|
| `MaxPlayersInFaction` | 5 | **10** |
| `MaxRecruitsForPlayer` | 100 | **25** |
| `MaxNPCsInFaction` | 500 | **150** |
| `ShouldRecruitPatrolsSpawn` | true | **false** (sem patrulhas aleatórias) |
| `OverrideIronGolemSpawn` | true | **false** (golems vanilla nas vilas) |
| `RecruitsChunkLoading` | true | **false** (recruta não segura chunks) |
| `SiegeRequiresOwnerOnline` | false | **true** |
| `ShouldWorkAreaOnlyBeInFactionClaim` (Workers) | false | **true** |
| `VillagerBreedMixinEnabled` (Workers) | true | **false** |
| `BuildMode` (Workers) | FREE | FREE (o cliente pode usar scans locais) |

Em mundo já criado, o arquivo que vale é `world/serverconfig/<mod>-server.toml`.

**InControl — spawns negados:** mobs hostis em geral, além de fantasma (*phantom*), slime, cubo de magma, hoglin e piglin bruto.

### ⚔️ Era colonial e transporte
**Musket Mod** 1.5.4 · **Colonial Cannons** 1.0.2 · **Colonial Clothing** 1.20.1 · **Banners** 1.0.1 · **Immersive Paintings** 0.6.13 · **Small Ships** 2.0.2 · **Craftable Horse Armors** · **Craftable Saddles** 1.0.0

### ❄️ Sobrevivência
| Mod | Versão | Configuração destacada |
|---|---|---|
| **Serene Seasons** | 9.1.0.3 | Estações com **8 dias** por subestação (início: começo da primavera); só no Overworld; clima e neve variam com a estação |
| **Tough As Nails** | 9.2.0.171 | Sede ligada: sem correr nem regenerar vida com sede |
| **Spoiled** | 2.2.2 | Prazo padrão de **30 atualizações**; barril a 25% |
| **Salt** | 1.2.6 | Sal como recurso sorteado |
| **Spice of Life: Carrot Edition** | 1.15.1 | Começa com **6 corações**, +1 a cada marco (6, 12, 18, 24, 32 e 40 alimentos diferentes) |
| **KG Weight** | 3.1.0 | −5% de velocidade a cada 50 kg |
| **Inventory Lock** | 1.0.2 | Começa com **18 slots** liberados |
| **Naturalist** | 4.0.3 | Nova fauna |
| **DragN's Livestock Overhaul** | 3.9.4 | Reformulação dos animais de fazenda |
| **disease** | 11 | Doenças (o jar não traz descrição) |

### 🍽️ Culinária
**Farmer's Delight** 1.3.4 · **Delightful** 3.8.1 · **Expanded Delight** 0.3.2 · **Fruits Delight** 1.1.4 · **Corn Delight** 1.2.11 · **Craftable Slime Balls** 1.0.0

### 🧰 Utilidades
**Simple Voice Chat** 2.6.27 · **JEI** 15.75.0.244 · **Xaero's Minimap** 26.6.0 · **Xaero's World Map** 1.47.0 · **Supplementaries** 3.1.45 · **Emotecraft** 2.2.7 · **Patchouli** 85 (livros de guia dos mods) · **Wakes** 1.4.1 (ondulações na água; precisa estar no servidor para os jogadores com o pacote complementar entrarem)

### ⚡ Desempenho
**ModernFix** 5.28.9 · **Ferrite Core** 6.0.1

### 📚 Bibliotecas
**Architectury** 9.2.14 · **GeckoLib 4** 4.8.6 · **Kotlin for Forge** 4.13.0 · **KubeJS** 2001.6.5 · **Rhino** 2001.2.3 · **Moonlight Lib** 2.16.39 · **Player Animator** 1.0.2 · **GlitchCore** 0.0.1.1 · **Fzzy Config** 0.7.7 · **MezzConfig** 0.7.1 · **Mysterious Mountain Lib** 1.7.0

> ℹ️ O **Embeddium** (otimização gráfica) é **só do cliente** e não está nesta pasta. Ele vai no pacote dos jogadores.

---

## 🧰 Ferramentas

| Arquivo | Função |
|---|---|
| `sortear.bat` → `novo_mundo.ps1` | Cria mundo novo em duas etapas (guarda o antigo em `mundos_antigos/`) |
| `Ferramentas/sortear_riqueza.ps1` | Sorteia o mapa e a riqueza por bioma e gera o datapack |
| `Ferramentas/previa_mundo.ps1` | Gera o mundo numa cópia e desenha relevo, biomas e vilas em `Ferramentas/previas/` |
| `exportar.bat` → `exportar.ps1` | Gera os pacotes `servidor` e `jogadores` na pasta `Exportar` (sem zip) |

O pacote do **servidor** leva o mundo, whitelist e ops, e deixa de fora logs, o banco do LuckPerms e o resultado do último sorteio. O pacote dos **jogadores** leva os mods (sem LuckPerms, spark e Simple Backups, mas com o Embeddium), só o `inventory_lock-common.toml` na `config` e o instalador do Forge.

> ⚠️ O `exportar.ps1` **gera um README próprio** para o pacote do servidor. Se rodar a exportação, esse arquivo pode ser sobrescrito pela versão resumida.

---

## ❓ Problemas comuns

- **Não abre o `run.bat`** → confira o Java 17 e o caminho em `JAVA_TK`.
- **"O servidor está ligado"** ao sortear → digite `stop`, feche a janela e tente de novo.
- **Não consegue mover a pasta `world`** → feche janelas do Explorador abertas nela.
- **Jogador não entra** → falta o nick na whitelist: `whitelist add <nick>`.
- **Sem voz** → libere a porta UDP `24454`.
- **Lag** → rode `/spark profiler` e veja o relatório.
- **Log com `NullPointerException` em `FactionEvents.onTypeCommandEvent` ao ligar** → é esperado: o *disease* roda comandos ao carregar o mundo, antes de o Recruits estar pronto. O `doencas_pos_boot.js` cria as doenças depois (procure `[doencas_pos_boot] doencas criadas` no log do KubeJS). Os erros em si podem ficar.
- **Erros do *DragN's Livestock Overhaul* no log** (`tfc:`, `medievalembroidery:`, itens desconhecidos) → ele traz receitas, loot e avanços para mods que não estão no servidor. Só as partes que dependem desses mods são ignoradas.
- **Pesos não aplicados** → o 1º jogador precisa entrar com a **mão vazia** num mundo novo.

---

## 📜 Créditos e licenças

Cada mod pertence aos seus autores e segue a própria licença (vários são *All Rights Reserved*). Este repositório reúne os arquivos para uso privado no servidor **Totalen Krieg 1700**.

---

<p align="center">🛡️ <b>Totalen Krieg 1700</b> — comércio, diplomacia e guerra. ⚔️</p>
