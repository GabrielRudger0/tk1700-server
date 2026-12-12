# sortear_riqueza.ps1
# Sorteia quais GRUPOS DE BIOMAS sao ricos em cada recurso e escreve um datapack de geracao
# em ForgeServer\world\datapacks\riqueza. Cada execucao gera um sorteio diferente.
#
# USO (com o servidor DESLIGADO e o mundo apagado):
#   1. Apague a pasta ForgeServer\world
#   2. powershell -ExecutionPolicy Bypass -File sortear_riqueza.ps1
#   3. Ligue o servidor. O mundo novo nasce com o sorteio aplicado.
#
# Recursos sorteados:
#   comuns (overworld): carvao, ferro, cobre, ouro  -> ricos em 3 grupos, "pobres" nos demais
#   raros  (overworld): diamante, redstone, lapis, esmeralda -> ricos em 2 grupos, ausentes nos demais
#   sal (mod Salt) e 7 culturas do Farmer's Delight -> so aparecem nos grupos sorteados
#   quartzo (Nether fechado): gerado no overworld como recurso raro
#   pedra luminosa, blackstone e shroomlight (Nether fechado): idem, raros no subsolo
#
# ATENCAO: o arquivo e ASCII de proposito (sem acentos), para o PowerShell 5.1 ler certo.

param(
  [string]$Servidor = (Join-Path $PSScriptRoot '..'),
  [int]$Semente = -1,                 # -1 = aleatoria. Use um numero para repetir um sorteio.
  [double]$DensidadePobre = 0.125,    # fracao do minerio comum/quartzo nos biomas pobres (0 = nenhum)
  [double]$DensidadeRica = 1.0,       # multiplicador do minerio comum/quartzo nos biomas ricos
  [int]$GruposPorRecurso = 3,         # em quantos grupos cada recurso comum/sal/cultura e rico
  [int]$GruposRaros = 2,              # em quantos grupos cada recurso raro e rico
  [double]$DensidadeRaros = 1.0,      # multiplicador dos raros nos grupos ricos (1 = igual ao jogo base)
  [double]$DensidadePobreRaros = 0.0, # fracao dos raros fora dos grupos ricos (0 = nenhum)
  [int]$MapaX = 0,                    # meio mapa leste-oeste; 0 = le de mapa.json
  [int]$MapaZ = 0,                    # meio mapa norte-sul; 0 = le de mapa.json
  [int]$MargemMar = 60,               # mar minimo entre a terra e a borda do mapa
  [int]$CanalMin = 40,                # mar minimo entre os continentes
  [int]$MarIlhas = 40,                # mar minimo entre uma ilha e qualquer outra terra
  [int]$NumContinentes = 4,           # 1 a 4
  [double]$EscCont = 1.8,             # tamanho inicial dos continentes (encolhe se nao couber)
  [double]$TerraMinCont = 0.22,       # fracao minima de terra so com os continentes
  [double]$ChanceCordilheira = 0.2,   # chance de cada continente ter uma cordilheira (0 a 1)
  [double]$FatorCulturas = 6.0,       # multiplica a frequencia das culturas silvestres do Farmer's Delight (1 = jogo base)
  [double]$Rugosidade3D = 0.4,        # 1 = ruido 3D do jogo (morros de +-10 blocos); menor = terreno mais liso
  [double]$AlvoTerra = 0.42,          # alvo de terra total estimada (o minimo exigido e 30%)
  [switch]$Forcar                    # permite rodar mesmo com mundo ja gerado (nao afeta chunks existentes)
)

$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding $false
$VersaoSorteio = '2026-12-12c'   # muda sempre que a sequencia de sorteios muda (a mesma semente so repete o mapa na mesma versao)

# tamanho do mapa: um unico lugar (mapa.json), usado tambem por novo_mundo.ps1 e previa_mundo.ps1.
# limite_mapa.js e borda_auto.js (KubeJS) nao leem o arquivo: ajuste-os a mao se mudar o mapa.
$cfgMapa = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'mapa.json') -Raw | ConvertFrom-Json
if ($MapaX -le 0) { $MapaX = [int]$cfgMapa.MapaX }
if ($MapaZ -le 0) { $MapaZ = [int]$cfgMapa.MapaZ }
if ($NumContinentes -lt 1 -or $NumContinentes -gt 4) { throw "NumContinentes deve ser 1, 2, 3 ou 4." }
if ($DensidadePobre -lt 0 -or $DensidadeRica -lt 0 -or $DensidadeRaros -lt 0 -or $DensidadePobreRaros -lt 0) { throw "As densidades nao podem ser negativas." }
if ($AlvoTerra -lt 0.30 -or $AlvoTerra -gt 0.6) { throw "AlvoTerra deve ficar entre 0.30 e 0.60." }

$srv = (Resolve-Path -LiteralPath $Servidor).Path
$world = Join-Path $srv 'world'
$moldes = Join-Path $PSScriptRoot 'moldes'

if ((Test-Path -LiteralPath (Join-Path $world 'level.dat')) -and -not $Forcar) {
  Write-Error "O mundo ja foi gerado ($world\level.dat existe). Apague a pasta 'world' antes, ou use -Forcar (so vale para chunks novos)."
  exit 1
}

if ($Semente -lt 0) { $Semente = Get-Random -Minimum 1 -Maximum 2147483647 }
# Semente POR RECURSO: cada recurso sorteia com uma sequencia aleatoria derivada de
# (semente + nome do recurso). Assim, acrescentar um recurso novo nao embaralha os antigos.
function HashTexto([string]$texto) {
  $h = [uint32]2166136261            # FNV-1a de 32 bits
  foreach ($b in [System.Text.Encoding]::UTF8.GetBytes($texto)) {
    $h = [uint32](([uint64]($h -bxor $b) * 16777619) % 4294967296)
  }
  return [int]($h % 2147483647)
}

# ---------- grupos de biomas ----------
# Cada grupo lista tags de bioma. As tags minecraft:is_* incluem os biomas do Terralith.
# Tags externas entram como "opcionais" para nao quebrar se alguma nao existir.
$grupos = [ordered]@{
  floresta  = @('#minecraft:is_forest')
  taiga     = @('#minecraft:is_taiga')
  selva     = @('#minecraft:is_jungle')
  savana    = @('#minecraft:is_savanna')
  badlands  = @('#minecraft:is_badlands')
  montanha  = @('#minecraft:is_mountain')
  colinas   = @('#minecraft:is_hill')
  praia     = @('#minecraft:is_beach')
  rio       = @('#minecraft:is_river')
  mar       = @('#minecraft:is_ocean')
  deserto   = @('minecraft:desert', '#c:desert')
  planicie  = @('#forge:is_plains', '#c:plains')
  pantano   = @('#forge:is_swamp', '#c:swamp')
  neve      = @('#forge:is_snowy', '#c:snowy', '#c:icy')
}
$todos = @($grupos.Keys)

# ---------- recursos ----------
$minerios = [ordered]@{
  carvao = @('ore_coal_upper', 'ore_coal_lower')
  ferro  = @('ore_iron_upper', 'ore_iron_middle', 'ore_iron_small')
  cobre  = @('ore_copper', 'ore_copper_large')
  ouro   = @('ore_gold', 'ore_gold_lower', 'ore_gold_extra')
}
# ore_diamond_medium e do Terralith (data/minecraft), por isso exige o Terralith instalado
$raros = [ordered]@{
  diamante  = @('ore_diamond', 'ore_diamond_medium', 'ore_diamond_large', 'ore_diamond_buried')
  redstone  = @('ore_redstone', 'ore_redstone_lower')
  lapis     = @('ore_lapis', 'ore_lapis_buried')
  esmeralda = @('ore_emerald')
}

# culturas do Farmer's Delight: nome do arquivo de modificador, feature e grupos plausiveis
$culturas = [ordered]@{
  repolho    = @{ arq = 'wild_cabbages';  feat = 'patch_wild_cabbages';  pool = @('praia','floresta','planicie','colinas','taiga','rio') }
  cebola     = @{ arq = 'wild_onions';    feat = 'patch_wild_onions';    pool = @('planicie','floresta','colinas','savana','badlands','montanha') }
  cenoura    = @{ arq = 'wild_carrots';   feat = 'patch_wild_carrots';   pool = @('planicie','floresta','colinas','savana','taiga') }
  batata     = @{ arq = 'wild_potatoes';  feat = 'patch_wild_potatoes';  pool = @('neve','taiga','montanha','colinas','planicie') }
  tomate     = @{ arq = 'wild_tomatoes';  feat = 'patch_wild_tomatoes';  pool = @('savana','deserto','badlands','selva','planicie','praia') }
  beterraba  = @{ arq = 'wild_beetroots'; feat = 'patch_wild_beetroots'; pool = @('praia','rio','planicie','colinas','pantano') }
  arroz      = @{ arq = 'wild_rice';      feat = 'patch_wild_rice';      pool = @('pantano','selva','rio','praia','floresta') }
}

# ---------- sorteio equilibrado ----------
# Escolhe k grupos do pool dando preferencia aos que tem menos recursos ate agora,
# com desempate aleatorio. Assim nenhum grupo acumula tudo.
function Escolher([string]$nome, [string[]]$pool, [int]$k, $carga) {
  $k = [Math]::Min($k, $pool.Count)
  $rng = New-Object System.Random (HashTexto "$Semente|$nome")
  $ordem = $pool | Sort-Object { $carga[$_] * 1000 + $rng.NextDouble() }
  $escolhidos = @($ordem | Select-Object -First $k)
  foreach ($g in $escolhidos) { $carga[$g]++ }
  return $escolhidos
}

$cargaGeral = @{}; foreach ($g in $todos) { $cargaGeral[$g] = 0 }
$ricos = [ordered]@{}   # recurso -> grupos
# ORDEM DO SORTEIO: o equilibrio entre grupos depende de quem foi sorteado antes.
# Para um recurso novo NAO alterar os antigos, acrescente-o ao FINAL desta lista.
# (recursos de $minerios/$raros que faltarem aqui entram no final, em ordem alfabetica)
$ordemGeral = @('carvao','ferro','cobre','ouro','diamante','redstone','lapis','esmeralda','sal','quartzo','pedra_luminosa','blackstone','shroomlight')
$ordemGeral += @(($minerios.Keys + $raros.Keys) | Where-Object { $ordemGeral -notcontains $_ } | Sort-Object)
foreach ($m in $ordemGeral) {
  $k = if ($raros.Contains($m) -or @('quartzo','pedra_luminosa','blackstone','shroomlight') -contains $m) { $GruposRaros } else { $GruposPorRecurso }
  # os 4 raros do overworld so saem de grupos largos (nada de mar/praia/rio/neve: diamante so no mar nao serve)
  $pool = if ($raros.Contains($m)) { @($todos | Where-Object { @('mar','praia','rio','neve') -notcontains $_ }) } else { $todos }
  $ricos[$m] = Escolher $m $pool $k $cargaGeral
}
# culturas: contador proprio, compartilhado entre elas, para nenhum grupo acumular todas
$cargaCulturas = @{}; foreach ($g in $todos) { $cargaCulturas[$g] = 0 }
foreach ($c in $culturas.Keys) {
  $ricos[$c] = Escolher $c $culturas[$c].pool $GruposPorRecurso $cargaCulturas
}
# ---------- escrita ----------
$pack = Join-Path $world 'datapacks\riqueza'
if (Test-Path -LiteralPath $pack) { [System.IO.Directory]::Delete($pack, $true) }
function Gravar([string]$rel, [string]$conteudo) {
  $p = Join-Path $pack $rel
  New-Item -ItemType Directory -Force -Path (Split-Path $p) | Out-Null
  [System.IO.File]::WriteAllText($p, $conteudo, $utf8)
}
function Lista([string[]]$itens) { '[' + (($itens | ForEach-Object { '"' + $_ + '"' }) -join ', ') + ']' }

Gravar 'pack.mcmeta' '{ "pack": { "pack_format": 15, "description": "Riqueza sorteada por bioma" } }'


# tags dos grupos
foreach ($g in $todos) {
  $vals = $grupos[$g] | ForEach-Object { '    { "id": "' + $_ + '", "required": false }' }
  Gravar "data\riqueza\tags\worldgen\biome\grupo\$g.json" ("{`n  `"replace`": false,`n  `"values`": [`n" + ($vals -join ",`n") + "`n  ]`n}`n")
}
# tags dos recursos ricos
foreach ($rec in $ricos.Keys) {
  $vals = $ricos[$rec] | ForEach-Object { '    "#riqueza:grupo/' + $_ + '"' }
  Gravar "data\riqueza\tags\worldgen\biome\rico\$rec.json" ("{`n  `"replace`": false,`n  `"values`": [`n" + ($vals -join ",`n") + "`n  ]`n}`n")
}

# clones dos minerios (ids novos, para a remocao dos originais nao apagar os clones).
# O fator escala a quantidade: count inteiro e multiplicado; rarity_filter e ajustado;
# count em objeto (ex.: uniform) e compensado com um rarity_filter novo.
function Clonar([string]$molde, [double]$fator) {
  $j = Get-Content -LiteralPath (Join-Path $moldes "$molde.json") -Raw | ConvertFrom-Json
  $novo = @()
  $temRaridade = @($j.placement | Where-Object { $_.type -eq 'minecraft:rarity_filter' }).Count -gt 0
  foreach ($p in $j.placement) {
    if ($p.type -eq 'minecraft:rarity_filter') {
      $p.chance = [int][Math]::Max(1, [Math]::Round($p.chance / $fator, [MidpointRounding]::AwayFromZero))
    } elseif ($p.type -eq 'minecraft:count' -and ($p.count -is [int] -or $p.count -is [long]) -and $fator -ge 1.0 -and -not $temRaridade) {
      $p.count = [int][Math]::Round($p.count * $fator, [MidpointRounding]::AwayFromZero)
    }
    $novo += $p
  }
  # fator < 1 sem rarity_filter no molde: mantem o count e sorteia o chunk (1 em 1/fator),
  # assim a fracao fica exata (ex.: count 7 x 0,125 vira 7 com chance 1 em 8, nao 1).
  if (-not $temRaridade -and $fator -lt 1.0) {
    $r = New-Object psobject -Property @{ type = 'minecraft:rarity_filter'; chance = [int][Math]::Max(1, [Math]::Round(1.0 / $fator, [MidpointRounding]::AwayFromZero)) }
    $novo = @($r) + $novo
  }
  $j.placement = $novo
  return ($j | ConvertTo-Json -Depth 20)
}
# Escreve clones e modificadores de um recurso. Devolve os ids originais (a remover) e os clones pobres.
function EscreverRecurso([string]$rec, [string[]]$feats, [double]$densRica, [double]$densPobre) {
  $ricasIds = @(); $pobresIds = @(); $remover = @()
  foreach ($f in $feats) {
    $nome = $f -replace '^ore_', ''
    $remover += "minecraft:$f"
    Gravar "data\riqueza\worldgen\placed_feature\${nome}_rico.json" (Clonar $f $densRica)
    $ricasIds += "riqueza:${nome}_rico"
    if ($densPobre -gt 0) {
      Gravar "data\riqueza\worldgen\placed_feature\${nome}_pobre.json" (Clonar $f $densPobre)
      $pobresIds += "riqueza:${nome}_pobre"
    }
  }
  Gravar "data\riqueza\forge\biome_modifier\rico_$rec.json" ("{`n  `"type`": `"forge:add_features`",`n  `"biomes`": `"#riqueza:rico/$rec`",`n  `"features`": " + (Lista $ricasIds) + ",`n  `"step`": `"underground_ores`"`n}`n")
  return @{ remover = $remover; pobres = $pobresIds }
}

function EscreverRemocao([string]$arquivo, [string]$biomas, [string[]]$ids) {
  Gravar "data\riqueza\forge\biome_modifier\$arquivo.json" ("{`n  `"type`": `"forge:remove_features`",`n  `"biomes`": `"$biomas`",`n  `"features`": " + (Lista $ids) + ",`n  `"steps`": [`"underground_ores`"]`n}`n")
}
function EscreverPobres([string]$arquivo, [string]$biomas, [string[]]$ids) {
  if ($ids.Count -eq 0) { return }
  Gravar "data\riqueza\forge\biome_modifier\$arquivo.json" ("{`n  `"type`": `"forge:add_features`",`n  `"biomes`": `"$biomas`",`n  `"features`": " + (Lista $ids) + ",`n  `"step`": `"underground_ores`"`n}`n")
}

# overworld: comuns
$rem = @(); $pob = @()
foreach ($m in $minerios.Keys) { $r = EscreverRecurso $m $minerios[$m] $DensidadeRica $DensidadePobre; $rem += $r.remover; $pob += $r.pobres }
# overworld: raros
foreach ($m in $raros.Keys) { $r = EscreverRecurso $m $raros[$m] $DensidadeRaros $DensidadePobreRaros; $rem += $r.remover; $pob += $r.pobres }
EscreverRemocao 'remover_minerios_vanilla' '#minecraft:is_overworld' $rem
EscreverPobres 'pobre_minerios' '#minecraft:is_overworld' $pob
# quartzo no overworld: o jogo so tem a versao do Nether (em netherrack), entao criamos
# uma feature propria que substitui pedra e deepslate. So existe nos grupos ricos.
Gravar 'data\riqueza\worldgen\configured_feature\quartzo_overworld.json' @"
{
  "type": "minecraft:ore",
  "config": {
    "size": 10,
    "discard_chance_on_air_exposure": 0.0,
    "targets": [
      { "target": { "predicate_type": "minecraft:tag_match", "tag": "minecraft:stone_ore_replaceables" }, "state": { "Name": "minecraft:nether_quartz_ore" } },
      { "target": { "predicate_type": "minecraft:tag_match", "tag": "minecraft:deepslate_ore_replaceables" }, "state": { "Name": "minecraft:nether_quartz_ore" } }
    ]
  }
}
"@
Gravar 'data\riqueza\worldgen\placed_feature\quartzo_overworld.json' @"
{
  "feature": "riqueza:quartzo_overworld",
  "placement": [
    { "type": "minecraft:count", "count": 6 },
    { "type": "minecraft:in_square" },
    { "type": "minecraft:height_range", "height": { "type": "minecraft:trapezoid", "min_inclusive": { "absolute": -32 }, "max_inclusive": { "absolute": 64 } } },
    { "type": "minecraft:biome" }
  ]
}
"@
EscreverPobres 'rico_quartzo' '#riqueza:rico/quartzo' @('riqueza:quartzo_overworld')

# blocos do Nether trazidos ao overworld (Nether fechado), so nos grupos sorteados
function EscreverBlocoNether([string]$rec, [string]$bloco, [int]$tam, [int]$qtd, [int]$min, [int]$max) {
  Gravar "data\riqueza\worldgen\configured_feature\${rec}_overworld.json" @"
{
  "type": "minecraft:ore",
  "config": {
    "size": $tam,
    "discard_chance_on_air_exposure": 0.0,
    "targets": [
      { "target": { "predicate_type": "minecraft:tag_match", "tag": "minecraft:stone_ore_replaceables" }, "state": { "Name": "$bloco" } },
      { "target": { "predicate_type": "minecraft:tag_match", "tag": "minecraft:deepslate_ore_replaceables" }, "state": { "Name": "$bloco" } }
    ]
  }
}
"@
  Gravar "data\riqueza\worldgen\placed_feature\${rec}_overworld.json" @"
{
  "feature": "riqueza:${rec}_overworld",
  "placement": [
    { "type": "minecraft:count", "count": $qtd },
    { "type": "minecraft:in_square" },
    { "type": "minecraft:height_range", "height": { "type": "minecraft:trapezoid", "min_inclusive": { "absolute": $min }, "max_inclusive": { "absolute": $max } } },
    { "type": "minecraft:biome" }
  ]
}
"@
  EscreverPobres "rico_$rec" "#riqueza:rico/$rec" @("riqueza:${rec}_overworld")
}
EscreverBlocoNether 'pedra_luminosa' 'minecraft:glowstone' 6 3 -48 32
EscreverBlocoNether 'blackstone' 'minecraft:blackstone' 33 2 -32 64
EscreverBlocoNether 'shroomlight' 'minecraft:shroomlight' 4 2 -56 16

# sal: o mod usa a tag salt:has_rock_salt_deposits; substituimos o conteudo dela
Gravar 'data\salt\tags\worldgen\biome\has_rock_salt_deposits.json' "{`n  `"replace`": true,`n  `"values`": [ `"#riqueza:rico/sal`" ]`n}`n"

# culturas do Farmer's Delight: sobrescreve o modificador de cada cultura
# FatorCulturas: o jogo base poe uma mancha a cada 20-120 chunks (so nos grupos ricos): na previa quase nao apareceu.
# A feature original e lida do jar, o rarity_filter e dividido pelo fator e a copia vai para riqueza:cultura_*.
Add-Type -AssemblyName System.IO.Compression.FileSystem
$jarFD = Get-ChildItem -LiteralPath (Join-Path $srv 'mods') -Filter '*.jar' | Where-Object { $_.Name -match '^farmers[_-]?delight[-_]' } | Select-Object -First 1
$zipFD = $null
if ($jarFD -and $FatorCulturas -gt 1.0) { $zipFD = [System.IO.Compression.ZipFile]::OpenRead($jarFD.FullName) }
function ClonarCultura($zip, [string]$feat, [double]$fator) {
  $e = $zip.GetEntry("data/farmersdelight/worldgen/placed_feature/$feat.json")
  if (-not $e) { return $null }
  $l = New-Object System.IO.StreamReader($e.Open()); $j = $l.ReadToEnd() | ConvertFrom-Json; $l.Close()
  $achou = $false
  foreach ($p in $j.placement) {
    if ($p.type -eq 'minecraft:rarity_filter') { $p.chance = [int][Math]::Max(1, [Math]::Round($p.chance / $fator, [MidpointRounding]::AwayFromZero)); $achou = $true }
  }
  if (-not $achou) { return $null }
  return ($j | ConvertTo-Json -Depth 20)
}
foreach ($c in $culturas.Keys) {
  $d = $culturas[$c]
  $featId = 'farmersdelight:' + $d.feat
  if ($zipFD) {
    $js = ClonarCultura $zipFD $d.feat $FatorCulturas
    if ($js) { Gravar ("data\riqueza\worldgen\placed_feature\cultura_" + $d.feat + ".json") $js; $featId = 'riqueza:cultura_' + $d.feat }
    else { Write-Warning "Nao consegui ampliar $($d.feat): fica com a frequencia original." }
  }
  Gravar ("data\farmersdelight\forge\biome_modifier\" + $d.arq + '.json') ("{`n  `"type`": `"farmersdelight:add_features_by_filter`",`n  `"allowed_biomes`": `"#riqueza:rico/$c`",`n  `"features`": `"$featId`",`n  `"step`": `"vegetal_decoration`"`n}`n")
}
if ($zipFD) { $zipFD.Dispose() }

# ---------- mapa: 3 continentes + ilhas (mod More Density Functions) ----------
# Substitui o "continents" do jogo/Continents: so existe terra nos lobulos sorteados abaixo.
# Cada continente e a uniao de varias elipses (lobulos), para o contorno nao parecer uma elipse;
# as ilhas sao elipses menores. Tudo fica dentro do mapa (limite_mapa.js: X +-1700, Z +-1550),
# com mar entre as terras e em volta de tudo. A mesma semente gera o mesmo mapa na mesma versao do script.
if (-not (Test-Path -LiteralPath (Join-Path $srv 'mods'))) { throw "Pasta mods nao encontrada em $srv" }
if (-not (Get-ChildItem -LiteralPath (Join-Path $srv 'mods') -Filter 'moredensityfunctions*.jar')) {
  throw "Mod More Density Functions nao encontrado em $srv\mods"
}
$Folga     = 1.2               # o ruido do litoral empurra a costa para fora da elipse
$Passo     = 40                # grade usada so para medir o mar entre as terras
$rngMapa = New-Object System.Random (HashTexto "$Semente|mapa")
# Estimativa da fracao de terra: amostra o mapa numa grade e conta os pontos cuja "distancia" ao
# lobulo mais proximo (com golfos) e menor que o limiar de costa. Calibrado com a previa real.
Add-Type -TypeDefinition @"
using System;
public static class TkTerraEstimada {
  public static double Fracao(double[] x, double[] z, double[] a, double[] b, double[] ang,
                              double[] gx, double[] gz, double[] ga, double[] gb, double[] gang,
                              double mapaX, double mapaZ, double passo, double lim) {
    long terra = 0, total = 0;
    for (double px = -mapaX; px <= mapaX; px += passo) for (double pz = -mapaZ; pz <= mapaZ; pz += passo) {
      total++;
      double d = 1e9;
      for (int i = 0; i < x.Length; i++) {
        double r = ang[i] * Math.PI / 180, c = Math.Cos(r), s = Math.Sin(r), dx = px - x[i], dz = pz - z[i];
        double u = (dx * c + dz * s) / a[i], v = (-dx * s + dz * c) / b[i];
        double q = Math.Sqrt(u * u + v * v); if (q < d) d = q;
      }
      for (int i = 0; i < gx.Length; i++) {
        double r = gang[i] * Math.PI / 180, c = Math.Cos(r), s = Math.Sin(r), dx = px - gx[i], dz = pz - gz[i];
        double u = (dx * c + dz * s) / ga[i], v = (-dx * s + dz * c) / gb[i];
        double q = Math.Sqrt(u * u + v * v);
        if (q < 1.0) { double loc = 1.8 - 0.8 * q; if (loc > d) d = loc; }
      }
      if (d < lim) terra++;
    }
    return (double)terra / total;
  }
}
"@
# Grade de posse da terra em C# (rapida): cada celula de 40 blocos guarda o numero do dono (0 = mar).
Add-Type -TypeDefinition @"
using System;
public static class TkGrade {
  public static int[] Celulas(double[] x, double[] z, double[] a, double[] b, double[] ang, int dono,
                              double x0, double z0, double passo, int nx, int nz, double folga) {
    var g = new int[nx * nz];
    for (int i = 0; i < x.Length; i++) {
      double r = ang[i] * Math.PI / 180, c = Math.Cos(r), s = Math.Sin(r);
      double ex = Math.Sqrt(a[i]*c*(a[i]*c) + b[i]*s*(b[i]*s)) * folga, ez = Math.Sqrt(a[i]*s*(a[i]*s) + b[i]*c*(b[i]*c)) * folga;
      int i0 = Math.Max(0, (int)Math.Floor((x[i] - ex - x0) / passo)), i1 = Math.Min(nx - 1, (int)Math.Ceiling((x[i] + ex - x0) / passo));
      int j0 = Math.Max(0, (int)Math.Floor((z[i] - ez - z0) / passo)), j1 = Math.Min(nz - 1, (int)Math.Ceiling((z[i] + ez - z0) / passo));
      for (int ii = i0; ii <= i1; ii++) for (int jj = j0; jj <= j1; jj++) {
        double dx = x0 + ii * passo - x[i], dz = z0 + jj * passo - z[i];
        double u = (dx * c + dz * s) / a[i], v = (-dx * s + dz * c) / b[i];
        if (Math.Sqrt(u*u + v*v) < folga && g[ii * nz + jj] == 0) g[ii * nz + jj] = dono;
      }
    }
    return g;
  }
  public static bool Encosta(int[] novas, int[] baseG, int nx, int nz, int raio) {
    for (int i = 0; i < nx; i++) for (int j = 0; j < nz; j++) {
      int d = novas[i * nz + j]; if (d == 0) continue;
      for (int di = -raio; di <= raio; di++) for (int dj = -raio; dj <= raio; dj++) {
        if (di*di + dj*dj > raio*raio) continue;
        int ii = i + di, jj = j + dj; if (ii < 0 || jj < 0 || ii >= nx || jj >= nz) continue;
        int o = baseG[ii * nz + jj]; if (o != 0 && o != d) return true;
      }
    }
    return false;
  }
  public static void Juntar(int[] baseG, int[] novas) { for (int k = 0; k < novas.Length; k++) if (novas[k] != 0 && baseG[k] == 0) baseG[k] = novas[k]; }
}
"@
$GX0 = -$MapaX - 400.0; $GZ0 = -$MapaZ - 400.0
$GNX = [int][Math]::Ceiling((2 * $MapaX + 800) / $Passo) + 1; $GNZ = [int][Math]::Ceiling((2 * $MapaZ + 800) / $Passo) + 1
function GradeNova { New-Object 'int[]' ($GNX * $GNZ) }
function CelulasG($lobs, [int]$dono) {
  $L = @($lobs)
  [TkGrade]::Celulas([double[]]@($L | % { $_.x }), [double[]]@($L | % { $_.z }), [double[]]@($L | % { $_.comprido }), [double[]]@($L | % { $_.largo }), [double[]]@($L | % { $_.angulo }), $dono, $GX0, $GZ0, [double]$Passo, $GNX, $GNZ, [double]$Folga)
}
function EncostaG($novas, $base, [double]$minimo) { [TkGrade]::Encosta($novas, $base, $GNX, $GNZ, [int][Math]::Ceiling($minimo / $Passo)) }
function JuntarG($base, $novas) { [TkGrade]::Juntar($base, $novas) }
function TerraEstimada($lobs, $gols, [double]$lim) {
  $L = @($lobs); $G = @($gols)
  [TkTerraEstimada]::Fracao([double[]]@($L | % { $_.x }), [double[]]@($L | % { $_.z }), [double[]]@($L | % { $_.comprido }), [double[]]@($L | % { $_.largo }), [double[]]@($L | % { $_.angulo }),
    [double[]]@($G | % { $_.x }), [double[]]@($G | % { $_.z }), [double[]]@($G | % { $_.comprido }), [double[]]@($G | % { $_.largo }), [double[]]@($G | % { $_.angulo }),
    [double]$MapaX, [double]$MapaZ, 20.0, $lim)
}

function Lobulo($x, $z, $a, $b, $ang, $dono) {
  @{ x = [double]$x; z = [double]$z; comprido = [double]$a; largo = [double]$b; angulo = [double]$ang; dono = $dono }
}
function DistLobulo($lb, [double]$px, [double]$pz) {
  $r = $lb.angulo * [Math]::PI / 180; $c = [Math]::Cos($r); $s = [Math]::Sin($r)
  $dx = $px - $lb.x; $dz = $pz - $lb.z
  $u = ($dx * $c + $dz * $s) / $lb.comprido; $v = (-$dx * $s + $dz * $c) / $lb.largo
  [Math]::Sqrt($u * $u + $v * $v)
}
function Extensao($lb) {
  $r = $lb.angulo * [Math]::PI / 180; $c = [Math]::Cos($r); $s = [Math]::Sin($r)
  @(([Math]::Sqrt([Math]::Pow($lb.comprido * $c, 2) + [Math]::Pow($lb.largo * $s, 2)) * $Folga),
    ([Math]::Sqrt([Math]::Pow($lb.comprido * $s, 2) + [Math]::Pow($lb.largo * $c, 2)) * $Folga))
}
function CabeNoMapa($lb) {
  $e = Extensao $lb
  ([Math]::Abs($lb.x) + $e[0] -le $MapaX - $MargemMar) -and ([Math]::Abs($lb.z) + $e[1] -le $MapaZ - $MargemMar)
}
# 3 continentes em volta do centro (angulo inicial sorteado, cerca de 120 graus entre eles).
# Um e grande e os outros dois medios; a direcao do corpo principal e livre (0 a 180 graus);
# os lobulos extras nascem colados em qualquer lobulo ja existente (formam bracos e penisulas
# em cadeia); e as vezes uma "mordida" de mar abre um golfo ou mar interno.
# O mapa precisa ter no minimo 30% de terra (estimada pela grade): os continentes entram com no minimo
# TerraMinCont e as ilhas completam ate AlvoTerra. Se nao chegar a 30%, o sorteio e refeito.
$ajusteN = if ($NumContinentes -ge 4) { 0.84 } else { 1.0 }   # 4 continentes: cada um um pouco menor para todos caberem
$Esc = $MapaZ / 1100.0          # posicoes e distancias em relacao ao mapa de referencia (1100 de meio-mapa norte-sul)
$KCosta = 1.08                 # o litoral do Tectonic fica ~8% mais longe do centro do lobulo (previa 1362909582: terra real 35% abaixo da estimada)
$LimiarCosta = 1.10             # distancia do lobulo que conta como terra (calibrado com a previa real)
$AlcancePolar = 800 * $Esc      # pelo menos um continente chega perto dos polos (faixa de neve)
$donosCont = @('A', 'B', 'C', 'D')
# Os continentes sao colocados UM DE CADA VEZ (o grande primeiro), cada um fugindo dos ja colocados
# (mar minimo CanalMin). Se o conjunto nao chega na terra minima ou no alcance polar, recomeca.
function NovoContinente($dono, [double]$tamC) {
  $px = [int](($rngMapa.NextDouble() * 2 - 1) * ($MapaX - 350 * $Esc / 1.4))
  $pz = [int](($rngMapa.NextDouble() * 2 - 1) * ($MapaZ - 350 * $Esc / 1.4))
  $angP = if ($rngMapa.NextDouble() -lt 0.5) { $rngMapa.Next(65, 116) } else { $rngMapa.Next(0, 180) }
  $principal = Lobulo $px $pz ($tamC * $rngMapa.Next(400, 541)) ($tamC * $rngMapa.Next(210, 311)) $angP $dono
  $meus = @($principal)
  $extras = $rngMapa.Next(4, 7)
  for ($e = 0; $e -lt $extras; $e++) {
    $pai = $meus[$rngMapa.Next($meus.Count)]
    $a = $rngMapa.NextDouble() * 2 * [Math]::PI
    $dd = $pai.comprido * (0.55 + 0.35 * $rngMapa.NextDouble())
    $f2 = 0.5 + 0.3 * $rngMapa.NextDouble()
    $meus += Lobulo ($pai.x + $dd * [Math]::Cos($a)) ($pai.z + $dd * [Math]::Sin($a)) ($pai.comprido * $f2) ($pai.largo * $f2 * (0.7 + 0.4 * $rngMapa.NextDouble())) ($rngMapa.Next(0, 180)) $dono
  }
  $gol = $null
  if ($rngMapa.NextDouble() -lt 0.5) {
    $a = $rngMapa.NextDouble() * 2 * [Math]::PI; $dd = $principal.comprido * (0.4 + 0.4 * $rngMapa.NextDouble())
    $gol = Lobulo ($px + $dd * [Math]::Cos($a)) ($pz + $dd * [Math]::Sin($a)) ($tamC * $rngMapa.Next(120, 221)) ($tamC * $rngMapa.Next(70, 141)) ($rngMapa.Next(0, 180)) "golfo$dono"
  }
  @{ lobulos = $meus; golfo = $gol }
}
$cronoSorteio = [Diagnostics.Stopwatch]::StartNew()
$lobulos = $null; $golfos = @(); $terra = $null; $terraAtual = 0.0; $nIlhas = 0; $nPolares = 0
$mapaOk = $false
for ($tentMapa = 1; $tentMapa -le 4 -and -not $mapaOk; $tentMapa++) {
  $lobulos = $null; $golfos = @(); $terra = $null; $melhorFr = 0.0; $validos = 0; $maxFr = 0.0
  for ($rodada = 0; $rodada -lt 60 -and $validos -lt 12; $rodada++) {
    $escalaTent = [Math]::Pow(0.97, [Math]::Floor($rodada / 6))      # encolhe devagar se nao fecha
    $grande = $rngMapa.Next($NumContinentes)
    $ordem = @($grande) + @(0..($NumContinentes - 1) | Where-Object { $_ -ne $grande })
    $tent = @(); $golfosTent = @(); $celAcum = GradeNova; $ok = $true
    foreach ($k in $ordem) {
      $dono = $donosCont[$k]
      $fator = if ($k -eq $grande) { 1.1 + 0.165 * $rngMapa.NextDouble() } else { 0.79 + 0.18 * $rngMapa.NextDouble() }
      $colocou = $false
      for ($q = 0; $q -lt 80 -and -not $colocou; $q++) {
        $cand = NovoContinente $dono ($escalaTent * $EscCont * $fator * $ajusteN)
        if (@($cand.lobulos | Where-Object { -not (CabeNoMapa $_) }).Count -gt 0) { continue }
        $cel = CelulasG $cand.lobulos ($k + 1)
        if (EncostaG $cel $celAcum $CanalMin) { continue }
        $tent += $cand.lobulos; if ($cand.golfo) { $golfosTent += $cand.golfo }
        JuntarG $celAcum $cel
        $colocou = $true
      }
      if (-not $colocou) { $ok = $false; break }
    }
    if (-not $ok) { continue }
    $fr = TerraEstimada $tent $golfosTent $LimiarCosta
    if ($fr -gt $maxFr) { $maxFr = $fr }
    if ($fr -lt $TerraMinCont) { continue }
    $alcance = ($tent | ForEach-Object { [Math]::Abs($_.z) + (Extensao $_)[1] / $Folga } | Measure-Object -Maximum).Maximum
    if ($rodada -lt 40 -and $alcance -lt $AlcancePolar) { continue }
    $validos++
    if ($fr -gt $melhorFr) { $melhorFr = $fr; $lobulos = $tent; $terra = $celAcum; $golfos = $golfosTent }   # fica com o conjunto que tem mais terra
  }
  Write-Host ("Tentativa {0}: continentes: {1} conjuntos validos, melhor com {2}% de terra ({3}s)" -f $tentMapa, $validos, [Math]::Round(100 * $melhorFr, 1), [int]$cronoSorteio.Elapsed.TotalSeconds)
  if (-not $lobulos) { Write-Host ("  continentes nao fecharam (maior terra vista: {0}%); refazendo" -f [Math]::Round(100 * $maxFr, 1)); continue }
  $alcSel = ($lobulos | ForEach-Object { [Math]::Abs($_.z) + (Extensao $_)[1] / $Folga } | Measure-Object -Maximum).Maximum
  if ($alcSel -lt $AlcancePolar) { Write-Warning "Nenhum continente chega perto dos polos neste sorteio (exigencia relaxada)." }

  # ilhas: de 7 a 10. As duas primeiras sao polares (uma ao norte, outra ao sul). Quando a terra esta
  # abaixo do alvo, as ilhas seguintes saem grandes (tipo Madagascar) para fechar a conta sem passar de 10.
  $querIlhas = $rngMapa.Next(7, 11); $nIlhas = 0; $nPolares = 0
  $sinalPolar = $rngMapa.Next(2) * 2 - 1
  $terraAtual = TerraEstimada $lobulos $golfos $LimiarCosta
  for ($t = 0; $t -lt 4000 -and $nIlhas -lt $querIlhas; $t++) {
    $dono = "I$($nIlhas + 1)"
    $polar = $nIlhas -lt 2
    if ($polar) {
      $sinal = if ($nIlhas -eq 0) { $sinalPolar } else { -$sinalPolar }
      $iz = $sinal * $rngMapa.Next([int](740 * $Esc), [int](860 * $Esc) + 1)
      $ca = $rngMapa.Next([int](110 * $Esc), [int](199 * $Esc)); $cb = $rngMapa.Next([int](72 * $Esc), [int](133 * $Esc))
    } else {
      $iz = $rngMapa.Next(-$MapaZ, $MapaZ + 1)
      $grandes = ($AlvoTerra - $terraAtual) -gt (0.02 * ($querIlhas - $nIlhas))
      if ($grandes) { $ca = $rngMapa.Next(300, 520); $cb = $rngMapa.Next(160, 280) }
      elseif ($rngMapa.NextDouble() -lt 0.4) { $ca = $rngMapa.Next([int](132 * $Esc), [int](221 * $Esc)); $cb = $rngMapa.Next([int](77 * $Esc), [int](144 * $Esc)) }
      else { $ca = $rngMapa.Next([int](55 * $Esc), [int](111 * $Esc)); $cb = $rngMapa.Next([int](38 * $Esc), [int](78 * $Esc)) }
    }
    $ilha = Lobulo ($rngMapa.Next(-$MapaX, $MapaX + 1)) $iz $ca $cb ($rngMapa.Next(0, 180)) $dono
    if (-not (CabeNoMapa $ilha)) { continue }
    $dentroGolfo = $false   # um golfo apagaria a ilha (o golfo vira mar por cima de tudo)
    foreach ($g in $golfos) { if ((DistLobulo $g $ilha.x $ilha.z) -lt 1.3) { $dentroGolfo = $true } }
    if ($dentroGolfo) { continue }
    $celIlha = CelulasG @($ilha) (10 + $nIlhas)
    if (EncostaG $celIlha $terra $MarIlhas) { continue }
    $lobulos += $ilha; $nIlhas++; if ($polar) { $nPolares++ }
    JuntarG $terra $celIlha
    $terraAtual = TerraEstimada $lobulos $golfos $LimiarCosta
  }
  Write-Host ("  ilhas prontas em {0}s: {1} ilhas ({2} polares), terra estimada {3}%" -f [int]$cronoSorteio.Elapsed.TotalSeconds, $nIlhas, $nPolares, [Math]::Round(100 * $terraAtual, 1))
  if ($nIlhas -lt 7 -or $nPolares -lt 2) { Write-Host "  poucas ilhas ou sem as 2 polares; refazendo"; continue }
  if ($terraAtual -lt 0.30) { Write-Host "  terra abaixo de 30%; refazendo"; continue }
  $mapaOk = $true
}
if (-not $mapaOk) { throw "Nao consegui sortear um mapa valido (continentes, 7+ ilhas, 2 polares, 30% de terra) em 4 tentativas; rode de novo (outra semente) ou diminua CanalMin, MargemMar, MarIlhas ou TerraMinCont." }
Write-Host ("Terra estimada: {0}% (minimo 30%), {1} ilhas ({2} polares)" -f ([Math]::Round(100 * $terraAtual, 1)), $nIlhas, $nPolares)
$FormaGrande = 0.35   # baias, cabos e peninsulas
$RecorteFino = 0.15   # detalhe do litoral
function Num([double]$v) { $v.ToString('0.########', [Globalization.CultureInfo]::InvariantCulture) }
function Op([string]$tipo, $a, $b) { '{"type":"minecraft:' + $tipo + '","argument1":' + $a + ',"argument2":' + $b + '}' }
function Gradiente([string]$e, [double]$de, [double]$ate, [double]$vDe, [double]$vAte) {
  '{"type":"moredfs:' + $e + '_clamped_gradient","from_' + $e + '":' + (Num $de) + ',"to_' + $e + '":' + (Num $ate) + ',"from_value":' + (Num $vDe) + ',"to_value":' + (Num $vAte) + '}'
}
function Relativo([string]$e, [double]$centro) { Op 'add' (Gradiente $e -4000 4000 -4000 4000) (Num (-$centro)) }
function Quadrado([string]$a) { '{"type":"minecraft:square","argument":' + $a + '}' }
function DistElipse($i) {
  $cos = [Math]::Cos($i.angulo * [Math]::PI / 180); $sen = [Math]::Sin($i.angulo * [Math]::PI / 180)
  $dx = Relativo 'x' $i.x; $dz = Relativo 'z' $i.z
  $eixoA = Op 'add' (Op 'mul' $dx (Num ($cos / $i.comprido))) (Op 'mul' $dz (Num ($sen / $i.comprido)))
  $eixoB = Op 'add' (Op 'mul' $dx (Num (-$sen / $i.largo))) (Op 'mul' $dz (Num ($cos / $i.largo)))
  '{"type":"moredfs:sqrt","argument":' + (Op 'add' (Quadrado $eixoA) (Quadrado $eixoB)) + '}'
}
$dist = $null; $distCont = $null
foreach ($i in $lobulos) {
  $d = DistElipse $i
  $dist = if ($dist) { Op 'min' $dist $d } else { $d }
  if ($donosCont -contains $i.dono) { $distCont = if ($distCont) { Op 'min' $distCont $d } else { $d } }
}
# golfos: dentro da "mordida" a distancia passa de 1 e vira mar (1.8 no centro, 1.0 na beira)
foreach ($g in $golfos) {
  $mordida = Op 'add' (Num 1.8) (Op 'mul' (Num -0.8) (DistElipse $g))
  $dist = Op 'max' $dist $mordida
  if ($distCont) { $distCont = Op 'max' $distCont $mordida }   # a umidade do interior tambem enxerga o golfo
}
function Ruido([string]$nome, [double]$forca) {
  Op 'mul' (Num $forca) ('{"type":"minecraft:noise","noise":"riqueza:' + $nome + '","xz_scale":1.0,"y_scale":0.0}')
}
# perto da borda do mapa a "distancia" cresce: garante mar em volta de tudo, mesmo com o ruido
$borda = Op 'add' (Op 'add' (Gradiente 'x' ($MapaX - 140) ($MapaX - 20) 0 2) (Gradiente 'x' (-$MapaX + 140) (-$MapaX + 20) 0 2)) `
                  (Op 'add' (Gradiente 'z' ($MapaZ - 140) ($MapaZ - 20) 0 2) (Gradiente 'z' (-$MapaZ + 140) (-$MapaZ + 20) 0 2))
Gravar 'data\riqueza\worldgen\noise\forma.json' '{"firstOctave":-8,"amplitudes":[1.0,0.8]}'
Gravar 'data\riqueza\worldgen\noise\litoral.json' '{"firstOctave":-6,"amplitudes":[1.0,0.8,0.5]}'
# flat_cache: o Tectonic chama isto em varios splines 3D; sem cache cada chamada refazia os ~30 lobulos (geracao 15x mais lenta)
Gravar 'data\riqueza\worldgen\density_function\ilhas_distancia.json' ('{"type":"minecraft:flat_cache","argument":' + (Op 'add' (Op 'add' $dist $borda) (Op 'add' (Ruido 'forma' $FormaGrande) (Ruido 'litoral' $RecorteFino))) + '}')
# distancia (0 = centro de um lobulo, 1 = litoral) -> continentalidade do jogo.
# O interior fica em "meio do continente" (0.25) e nao no "interior profundo", onde nascem os picos.
# O relevo do Terralith (offset/factor/jaggedness) foi medido numericamente: a altura da terra depende quase so da
# erosao, nao da continentalidade; e com continentalidade entre 0.03 e 0.12 o "factor" cai (terreno 3D solto:
# balancos e pedacos flutuantes). Por isso o interior fica em 0.15 a 0.25 (longe dessa faixa) e a descida ate a
# costa e curta. A faixa de costa/praia (-0.2 a -0.11) e larga, para a terra descer devagar ate a agua.
$pontos = @(@(0.0,0.25), @(0.4,0.2), @(0.74,0.14), @(0.765,-0.02), @(0.86,-0.09), @(0.92,-0.12), @(0.97,-0.15), @(1.02,-0.19), @(1.12,-0.3), @(1.3,-0.42), @(1.6,-0.62))
function Spline([string]$coord, $pontos) {
  $pts = ($pontos | ForEach-Object { '{"location":' + (Num $_[0]) + ',"value":' + (Num $_[1]) + ',"derivative":0.0}' }) -join ','
  '{"type":"minecraft:spline","spline":{"coordinate":"' + $coord + '","points":[' + $pts + ']}}'
}
# Cordilheira: uma faixa (cerca de 280 blocos de largura, com bordas suaves) ao longo do corpo principal de cada continente
# chega ao "interior profundo" e ganha erosao baixa -> picos de verdade (neve nas latitudes frias).
# O resto do continente continua baixo. So vale dentro da terra (mascara pela distancia do litoral).
$cord = $null; $nCord = 0
$rngCord = New-Object System.Random (HashTexto "$Semente|cordilheira")
foreach ($dn in $donosCont) {
  $pr = $lobulos | Where-Object { $_.dono -eq $dn } | Select-Object -First 1
  if (-not $pr -or $rngCord.NextDouble() -ge $ChanceCordilheira) { continue }   # nem todo continente tem cordilheira
  $nCord++
  $faixa = Lobulo $pr.x $pr.z ($pr.comprido * 0.62) (140 * $Esc) $pr.angulo "cord$dn"
  $d = DistElipse $faixa
  $cord = if ($cord) { Op 'min' $cord $d } else { $d }
}
# Picos (raros): em cerca de metade dos continentes, um macico ALONGADO (espinha de ~1000 x 340 blocos, antes cupula redonda) num ponto da
# cordilheira sobe mais (interior bem profundo + erosao minima) -> picos nevados/de pedra.
$macico = $null; $nMacicos = 0
$rngPico = New-Object System.Random (HashTexto "$Semente|picos")
foreach ($dn in $donosCont) {
  $pr = $lobulos | Where-Object { $_.dono -eq $dn } | Select-Object -First 1
  if (-not $pr -or $rngPico.NextDouble() -ge 0.5) { continue }
  $tt = ($rngPico.NextDouble() - 0.5) * $pr.comprido * 0.8
  $ra = $pr.angulo * [Math]::PI / 180
  $m = Lobulo ($pr.x + $tt * [Math]::Cos($ra)) ($pr.z + $tt * [Math]::Sin($ra)) (380 * $Esc) (120 * $Esc) $pr.angulo "pico$dn"
  $d = DistElipse $m
  $macico = if ($macico) { Op 'min' $macico $d } else { $d }
  $nMacicos++
}
# Com a cordilheira rara (20%), um mundo sem cordilheira e sem macico nao teria montanha nenhuma:
# garante um macico no primeiro continente nesse caso.
if ($nMacicos -eq 0 -and $nCord -eq 0) {
  $dnF = $donosCont | Select-Object -First 1
  $prF = $lobulos | Where-Object { $_.dono -eq $dnF } | Select-Object -First 1
  if ($prF) {
    $mF = Lobulo $prF.x $prF.z (380 * $Esc) (120 * $Esc) $prF.angulo "pico$dnF"
    $macico = DistElipse $mF; $nMacicos++
  }
}
if (-not $macico) { $macico = Num 9 }   # nenhum pico neste sorteio
Gravar 'data\riqueza\worldgen\density_function\macico.json' ('{"type":"minecraft:flat_cache","argument":' + (Op 'add' $macico (Ruido 'litoral' 0.2)) + '}')
Write-Host "Picos: $nMacicos macico(s)"
if (-not $cord) { $cord = Num 9 }   # nenhuma cordilheira neste sorteio
Write-Host "Cordilheiras: $nCord de $NumContinentes continentes"
Gravar 'data\riqueza\worldgen\density_function\cordilheira.json' ('{"type":"minecraft:flat_cache","argument":' + (Op 'add' $cord (Ruido 'litoral' 0.25)) + '}')
$baseCont = Spline 'riqueza:ilhas_distancia' $pontos
# Transicoes largas e suaves: uma queda brusca de continentalidade/erosao vira paredao de pedra no jogo.
$cordCont = Spline 'riqueza:cordilheira' @(@(0.0,0.5), @(0.6,0.4), @(1.0,0.28), @(1.6,0.1), @(2.2,-0.4))
$mascara  = Spline 'riqueza:ilhas_distancia' @(@(0.0,1.0), @(0.35,1.0), @(1.0,-1.0))   # tira a montanha aos poucos perto da costa
# Para a erosao a mascara e o contrario: perto da costa ela tem que ir para 0 (terreno plano), nunca para -1 (montanha)
$mascaraEro = Spline 'riqueza:ilhas_distancia' @(@(0.0,-1.0), @(0.4,-1.0), @(0.95,0.0), @(2.0,0.0))
Gravar 'data\minecraft\worldgen\density_function\overworld\continents.json' ('{"type":"minecraft:flat_cache","argument":{"type":"minecraft:cache_2d","argument":' + (Op 'max' (Op 'max' $baseCont (Op 'min' $cordCont $mascara)) (Op 'min' (Spline 'riqueza:macico' @(@(0.0,0.75), @(0.6,0.55), @(1.0,0.38), @(1.5,0.15), @(2.2,-1.0))) $mascara)) + '}}')

# ---------- Tectonic (opcional) ----------
# Se o jar do Tectonic estiver em mods, o relevo dele substitui o do Terralith/jogo base: ele nao le o
# "continents" do jogo, e sim tectonic:noise/raw_continents (escala propria: -0.47 mar fundo, -0.2 costa,
# -0.15..0 planicie, 0.1+ interior com "regioes" de relevo, ate 0.6). Aqui o nosso mapa de continentes e ilhas
# (a continentalidade acima) e traduzido para essa escala. Erosao e cristas ficam com o ruido do Tectonic.
# Fica sempre acima de -0.48: abaixo de -0.5 o Tectonic liga o gerador de ilhas proprio dele.
$jarTect = Get-ChildItem -LiteralPath (Join-Path $srv 'mods') -Filter 'tectonic*.jar' -ErrorAction SilentlyContinue | Select-Object -First 1
$usaTectonic = [bool]$jarTect
if ($usaTectonic) {
  # Medido numericamente nos splines do Tectonic (tect_eval): a altura depende mais da EROSAO que da continentalidade.
  #   erosao |e| ~0 = cume (150-190), 0.15 = 70-140, 0.3 = 77-114, >= 0.45 = planicie/colinas de "regiao" (Y ~65).
  #   raw -0.17 e abaixo = agua; raw -0.15 = linha da costa (Y ~64); raw 0.05 = interior (biomas de interior).
  # Litoral: raw desce devagar ate a agua (faixa de praia -0.13 a -0.19).
  $rawPts = @(@(0.0,0.05), @(0.5,0.05), @(0.7,0.01), @(0.82,-0.06), @(0.92,-0.13), @(0.98,-0.16), @(1.03,-0.19), @(1.1,-0.24), @(1.2,-0.33), @(1.35,-0.42), @(1.6,-0.47))
  $rawPts = $rawPts | ForEach-Object { ,@(($_[0] * $KCosta), $_[1]) }
  $rawBase = Spline 'riqueza:ilhas_distancia' $rawPts
  # Cordilheira e macicos (continentalidade do jogo > 0.25) ficam um pouco mais "interior" que a planicie.
  $rawCord = Spline 'minecraft:overworld/continents' @(@(-1.0,-0.5), @(0.2,-0.5), @(0.25,0.05), @(0.5,0.07), @(0.75,0.09))
  Gravar 'data\tectonic\worldgen\density_function\noise\raw_continents.json' ('{"type":"minecraft:flat_cache","argument":{"type":"minecraft:clamp","input":' + (Op 'max' $rawBase $rawCord) + ',"min":-0.48,"max":0.7}}')
  # Liquenes e lanternas dos rios subterraneos (Tectonic): cada tentativa amostra uma funcao de densidade que le o nosso
  # mapa sem cache (30 lobulos por amostra, 32 amostras por chunk) e deixava a geracao ~15x mais lenta. So enfeite: desligados.
  foreach ($enfeite in @(@('river_lichen', 'minecraft:glow_lichen'), @('river_lanterns', 'minecraft:glow_lichen'))) {
    Gravar ('data\tectonic\worldgen\placed_feature\' + $enfeite[0] + '.json') ('{"feature":"' + $enfeite[1] + '","placement":[{"type":"minecraft:count","count":0}]}')
  }  # Picos frios: no equador o topo das cordilheiras saia coberto de selva (rocky_jungle ate Y262). A temperatura
  # cai com a altitude (0 em Y110, -2.0 em Y200): acima de ~Y160 vira clima de pico nevado (frozen/jagged peaks).
  # A parte de ruido continua sendo a do Tectonic (e do Temperature Bands); so soma o gradiente de altura.
  Gravar 'data\minecraft\worldgen\density_function\overworld\temperature.json' '{"type":"minecraft:add","argument1":"tectonic:__constants/noise/temperature","argument2":{"type":"minecraft:y_clamped_gradient","from_y":110,"to_y":200,"from_value":0.0,"to_value":-2.0}}'  # Erosao: o ruido do Tectonic cai na faixa de montanha (|e| < 0.3) em quase metade do terreno. Aqui:
  #  - fora da cordilheira |e| nunca fica abaixo de 0.25 (colinas suaves, sem cume);
  #  - na cordilheira/macicos a erosao vai a ~0.08 no eixo (cadeia de cumes) e sobe nas bordas;
  #  - perto da costa ela sobe para 0.6 (plano, praia). O ruido original continua variando o resto.
  $ruidoEro = Op 'mul' (Num 2.0) '"tectonic:__constants/noise/erosion"'
  $baseEro = Op 'max' ('{"type":"minecraft:abs","argument":' + $ruidoEro + '}') (Num 0.25)
  $cordEro = Spline 'riqueza:cordilheira' @(@(0.0,0.08), @(0.45,0.12), @(0.9,0.26), @(1.3,0.4), @(1.8,0.6), @(2.6,1.0), @(3.0,1.0))
  $macEro  = Spline 'riqueza:macico' @(@(0.0,0.05), @(0.6,0.12), @(1.3,0.35), @(2.0,0.7), @(2.6,1.0), @(3.0,1.0))
  $costaPts = @(@(0.0,0.0), @(0.6,0.0), @(0.8,0.6), @(1.3,0.6), @(1.5,0.0))
  $costaPts = $costaPts | ForEach-Object { ,@(($_[0] * $KCosta), $_[1]) }
  $costaEro = Spline 'riqueza:ilhas_distancia' $costaPts
  Gravar 'data\tectonic\worldgen\density_function\noise\continent\erosion_raw.json' ('{"type":"minecraft:flat_cache","argument":' + (Op 'max' (Op 'min' (Op 'min' $baseEro $cordEro) $macEro) $costaEro) + '}')  # Escala do ruido de erosao/cristas: o padrao do Tectonic (0.25) faz feicoes de uns 4000 blocos, maiores que o
  # nosso mapa inteiro (3400): o mundo saiu um plano uniforme ao nivel do mar. Maior = feicoes menores.
  $cfgTect = Join-Path $srv 'config\tectonic.json'
  if (Test-Path -LiteralPath $cfgTect) {
    $c = [System.IO.File]::ReadAllText($cfgTect)
    $c = [regex]::Replace($c, '("erosion_scale"\s*:\s*)[-0-9.eE]+', '${1}1.0')
    $c = [regex]::Replace($c, '("ridge_scale"\s*:\s*)[-0-9.eE]+', '${1}0.6')
    $c = [regex]::Replace($c, '("jungle_pillars"\s*:\s*)(true|false)', '${1}false')
    [System.IO.File]::WriteAllText($cfgTect, $c, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "Tectonic: erosion_scale 1.0 e ridge_scale 0.6 gravados em config\tectonic.json"
  } else {
    Write-Warning "config\tectonic.json ainda nao existe (ele nasce no primeiro boot com o Tectonic): rode o sorteio de novo depois do primeiro boot."
  }
}
# ---------- umidade realista ----------
# O jogo sorteia seco/umido com um ruido solto (deserto colado em selva). Aqui a umidade segue
# a Terra: (1) latitude - chuvoso no equador (centro do mapa), faixa seca nos subtropicos,
# umido nas latitudes medias e seco nos polos (bordas norte/sul); (2) continentalidade - o
# interior dos continentes e mais seco que o litoral (ilhas sao umidas). Um pouco do ruido
# original continua, para os biomas nao virarem faixas retas.
# Combina com o clima do Temperature Bands com posShift 0 (quente em Z=0, frio em Z=+-MapaZ),
# que o novo_mundo.ps1 e o previa_mundo.ps1 ajustam.
$UmidadeRuido = 0.35
Gravar 'data\riqueza\worldgen\density_function\latitude.json' ('{"type":"minecraft:flat_cache","argument":{"type":"minecraft:abs","argument":' + (Op 'mul' (Gradiente 'z' -4000 4000 -4000 4000) (Num (1.0 / $MapaZ))) + '}}')
Gravar 'data\riqueza\worldgen\density_function\continente_distancia.json' ('{"type":"minecraft:flat_cache","argument":' + (Op 'add' $distCont (Ruido 'forma' $FormaGrande)) + '}')
#                 equador      tropical      subtropico seco             latitude media              frio          polo
$porLatitude = @(@(0.0,0.85), @(0.08,0.75), @(0.13,0.35), @(0.17,-0.2), @(0.22,-0.5), @(0.27,-0.4), @(0.31,0.0), @(0.37,0.25), @(0.47,0.25), @(0.56,0.1), @(0.7,-0.2), @(1.0,-0.2))
#                 interior      ->                         litoral      mar/ilhas
$porInterior = @(@(0.0,-0.25), @(0.4,-0.15), @(0.7,-0.03), @(0.9,0.08), @(1.1,0.1), @(3.0,0.1))
$umidade = Op 'add' (Op 'mul' (Num $UmidadeRuido) '{"type":"minecraft:shifted_noise","noise":"minecraft:vegetation","shift_x":"minecraft:shift_x","shift_y":0.0,"shift_z":"minecraft:shift_z","xz_scale":0.5,"y_scale":0.0}') `
                    (Op 'add' (Spline 'riqueza:latitude' $porLatitude) (Spline 'riqueza:continente_distancia' $porInterior))
Gravar 'data\minecraft\worldgen\density_function\overworld\vegetation.json' ('{"type":"minecraft:flat_cache","argument":{"type":"minecraft:clamp","input":' + $umidade + ',"min":-1.0,"max":1.0}}')
# ---------- relevo mais suave ----------
# A erosao decide se o terreno e plano (erosao alta) ou montanhoso (erosao baixa). O Terralith
# deriva o relevo e os biomas da "base_erosion"; aqui ela e comprimida e puxada para cima:
# montanhas altas ficam raras, colinas e planicies comuns. Ajuste nos dois numeros abaixo.
$ErosaoFator = 0.5    # 1 = jogo normal; menor = menos variacao
$ErosaoBase  = 0.12   # 0 = jogo normal; maior = mais plano
$ruidoErosao = Op 'mul' (Num $ErosaoFator) '{"type":"minecraft:shifted_noise","noise":"minecraft:erosion","shift_x":"minecraft:shift_x","shift_y":0.0,"shift_z":"minecraft:shift_z","xz_scale":0.4,"y_scale":0.0}'
$eroCord   = Spline 'riqueza:cordilheira' @(@(0.0,-0.65), @(0.35,-0.62), @(0.7,-0.45), @(1.0,-0.28), @(1.6,0.0), @(2.2,0.0))   # espinha de picos (erosao <= -0.78) no centro, encostas longas e suaves
$eroLitoral = Spline 'riqueza:ilhas_distancia' @(@(0.0,0.0), @(0.74,0.0), @(0.80,0.85), @(1.05,0.85), @(1.25,0.0))   # erosao alta na costa: terreno plano (praia, pantano)
# Terralith: arcos e espinhos (arch/total e spikes/tendrils) viram pedacos de rocha flutuando quando a erosao e a
# continentalidade passam pela faixa deles (clima quente + montanha). Aqui ficam desligados; as dunas continuam.
Gravar 'data\terralith\worldgen\density_function\overworld\arch\total.json' '{"type":"minecraft:constant","argument":-64.0}'
Gravar 'data\terralith\worldgen\density_function\overworld\spikes\tendrils.json' '{"type":"minecraft:constant","argument":-64.0}'
# Terreno liso e realista: o ruido 3D do jogo (base_3d_noise) cria morros de +-10 blocos em qualquer lugar,
# desnivel miudo, balancos e buracos. Aqui ele e reduzido (Rugosidade3D); o relevo grande continua vindo
# da continentalidade/erosao.
if (-not $usaTectonic) { Gravar 'data\minecraft\worldgen\density_function\overworld\base_3d_noise.json' ('{"type":"minecraft:mul","argument1":' + (Num $Rugosidade3D) + ',"argument2":{"type":"minecraft:old_blended_noise","smear_scale_multiplier":8.0,"xz_factor":80.0,"xz_scale":0.25,"y_factor":160.0,"y_scale":0.125}}') }
Gravar 'data\minecraft\worldgen\density_function\overworld\base_erosion.json' ('{"type":"minecraft:flat_cache","argument":{"type":"minecraft:clamp","input":' + (Op 'add' ('{"type":"minecraft:clamp","input":' + (Op 'add' (Num $ErosaoBase) $ruidoErosao) + ',"min":-0.2,"max":0.25}') (Op 'add' (Op 'add' (Op 'max' $eroCord $mascaraEro) $eroLitoral) (Op 'max' (Spline 'riqueza:macico' @(@(0.0,-0.7), @(0.6,-0.6), @(1.3,-0.25), @(2.0,0.0), @(2.6,0.0))) $mascaraEro))) + ',"min":-1.0,"max":1.0}}')

# a semente do mundo tambem decide o litoral e o relevo: fica igual a semente do sorteio,
# para o mapa sair igual a previa (previa_mundo.ps1) com a mesma semente
$props = Join-Path $srv 'server.properties'
if (Test-Path -LiteralPath $props) {
  $txt = [System.IO.File]::ReadAllText($props)
  if ($txt -match '(?m)^level-seed=') {
    $txt = [regex]::Replace($txt, '(?m)^level-seed=[^\r\n]*', "level-seed=$Semente")
  } else {
    $txt = $txt.TrimEnd("`r", "`n") + "`r`nlevel-seed=$Semente`r`n"
  }
  [System.IO.File]::WriteAllText($props, $txt, $utf8)
} else {
  Write-Warning "server.properties nao encontrado: ajuste level-seed=$Semente a mao, senao o mundo nao bate com o sorteio."
}

# ---------- biomas realistas ----------
# Troca os biomas de fantasia do Terralith por parecidos. So vale para mundo NOVO.
$trocas = [ordered]@{
  amethyst_canyon      = 'terralith:desert_canyon'
  amethyst_rainforest  = 'minecraft:jungle'
  moonlight_grove      = 'minecraft:forest'
  moonlight_valley     = 'minecraft:meadow'
  mirage_isles         = 'minecraft:plains'
  alpha_islands        = 'minecraft:forest'
  alpha_islands_winter = 'minecraft:snowy_taiga'
  warped_mesa          = 'minecraft:badlands'
  skylands_spring      = 'minecraft:deep_ocean'
  skylands_autumn      = 'minecraft:deep_ocean'
  skylands_summer      = 'minecraft:deep_lukewarm_ocean'
  skylands_winter      = 'minecraft:deep_cold_ocean'
  skylands             = 'minecraft:deep_ocean'
  scarlet_mountains    = 'terralith:rocky_mountains'
  emerald_peaks        = 'minecraft:jagged_peaks'
  'minecraft:mushroom_fields' = 'minecraft:deep_ocean'
  'minecraft:ice_spikes'      = 'minecraft:snowy_plains'
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$jarT = Get-ChildItem -LiteralPath (Join-Path $srv 'mods') -Filter 'Terralith*.jar' | Select-Object -First 1
if (-not $jarT) { throw "Jar do Terralith nao encontrado em $srv\mods" }
$zip = [System.IO.Compression.ZipFile]::OpenRead($jarT.FullName)
try {
  $leitor = New-Object System.IO.StreamReader($zip.GetEntry('data/minecraft/dimension/overworld.json').Open())
  $dimensao = $leitor.ReadToEnd(); $leitor.Close()
  $leitor = New-Object System.IO.StreamReader($zip.GetEntry('data/minecraft/worldgen/density_function/overworld/caves/entrances.json').Open())
  $entradas = $leitor.ReadToEnd(); $leitor.Close()
} finally { $zip.Dispose() }
foreach ($b in $trocas.Keys) {
  $id = if ($b.Contains(':')) { $b } else { 'terralith:' + $b }
  $dimensao = $dimensao.Replace('"' + $id + '"', '"' + $trocas[$b] + '"')
}
if ($dimensao -notmatch '"terralith:') { Write-Warning "O overworld.json lido do Terralith parece vazio ou diferente do esperado." }
# ---------- clima realista na lista de biomas ----------
# No jogo base a faixa mais quente e sempre deserto, e selva so nasce na faixa morna.
# Aqui: quente + umido vira selva/floresta tropical (equador); morno + muito seco vira deserto
# (desertos subtropicais). Os biomas secos da faixa quente continuam deserto/badlands.
$quenteUmido = @{
  'minecraft:desert' = 'minecraft:jungle'; 'terralith:desert_oasis' = 'terralith:tropical_jungle'
  'terralith:lush_desert' = 'minecraft:bamboo_jungle'; 'minecraft:badlands' = 'minecraft:jungle'
  'minecraft:wooded_badlands' = 'terralith:tropical_jungle'; 'terralith:bryce_canyon' = 'terralith:rocky_jungle'
  'minecraft:eroded_badlands' = 'terralith:rocky_jungle'; 'terralith:granite_cliffs' = 'terralith:jungle_mountains'
  'terralith:desert_canyon' = 'terralith:rocky_jungle'; 'terralith:painted_mountains' = 'terralith:jungle_mountains'
}
$quenteMeio = @{
  'minecraft:desert' = 'minecraft:savanna'; 'terralith:desert_oasis' = 'minecraft:sparse_jungle'
  'terralith:lush_desert' = 'minecraft:savanna'; 'minecraft:badlands' = 'minecraft:savanna'
  'minecraft:wooded_badlands' = 'minecraft:sparse_jungle'; 'terralith:bryce_canyon' = 'terralith:savanna_slopes'
  'minecraft:eroded_badlands' = 'terralith:fractured_savanna'; 'terralith:granite_cliffs' = 'terralith:savanna_slopes'
}
$mornoSeco = @{
  'terralith:hot_shrubland' = 'minecraft:desert'; 'minecraft:savanna_plateau' = 'terralith:sandstone_valley'
  'terralith:savanna_badlands' = 'terralith:desert_canyon'; 'minecraft:savanna' = 'minecraft:desert'
}
function FaixaParam([string]$params, [string]$nome) {
  $m = [regex]::Match($params, '"' + $nome + '"\s*:\s*\[\s*([-\d.eE]+)\s*,\s*([-\d.eE]+)\s*\]')
  if ($m.Success) { return @([double]::Parse($m.Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture), [double]::Parse($m.Groups[2].Value, [Globalization.CultureInfo]::InvariantCulture)) }
  $m = [regex]::Match($params, '"' + $nome + '"\s*:\s*([-\d.eE]+)')
  if ($m.Success) { $v = [double]::Parse($m.Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture); return @($v, $v) }
  return $null
}
$contClima = @{ selva = 0; meio = 0; deserto = 0 }
$dimensao = [regex]::Replace($dimensao, '"biome"\s*:\s*"([^"]+)"(\s*,\s*"parameters"\s*:\s*\{)([^{}]*)\}', {
  param($m)
  $bio = $m.Groups[1].Value; $par = $m.Groups[3].Value
  $tp = FaixaParam $par 'temperature'; $hu = FaixaParam $par 'humidity'
  $novo = $null
  if ($tp -and $hu) {
    if ($tp[0] -ge 0.55 -and $hu[0] -ge 0.3 -and $quenteUmido.ContainsKey($bio)) { $novo = $quenteUmido[$bio]; $contClima.selva++ }
    elseif ($tp[0] -ge 0.55 -and $hu[0] -ge 0.1 -and $quenteMeio.ContainsKey($bio)) { $novo = $quenteMeio[$bio]; $contClima.meio++ }
    elseif ($tp[0] -ge 0.2 -and $tp[1] -le 0.55 -and $mornoSeco.ContainsKey($bio) -and ($hu[1] -le -0.35 -or ($hu[1] -le -0.1 -and $bio -ne 'minecraft:savanna_plateau' -and $bio -ne 'minecraft:savanna'))) { $novo = $mornoSeco[$bio]; $contClima.deserto++ }
  }
  if ($novo) { '"biome": "' + $novo + '"' + $m.Groups[2].Value + $par + '}' } else { $m.Value }
}, [System.Text.RegularExpressions.RegexOptions]::Singleline)
if (($contClima.selva + $contClima.meio + $contClima.deserto) -eq 0 -or ([regex]::Matches($dimensao, '"biome"\s*:')).Count -lt 100) {
  Write-Warning "Nenhuma troca de clima casou (versao diferente do Terralith?). O mapa sairia sem selva/savana/deserto corrigidos."
}
Write-Host "Clima: $($contClima.selva) pontos viraram selva, $($contClima.meio) savana/selva rala, $($contClima.deserto) deserto subtropical"
Gravar 'data\minecraft\dimension\overworld.json' $dimensao

# ---------- menos buracos na superficie ----------
# Entradas de caverna (Terralith): o limite sobe de 0.37 para 0.5, so as mais fortes sobram.
$entradas2 = [regex]::Replace($entradas, '("argument1"\s*:\s*)0\.37\b', '${1}0.5')
if ($entradas2 -eq $entradas) { Write-Warning "Constante 0.37 das entradas de caverna nao encontrada (versao diferente do Terralith?); entradas ficam como estao." }
else { Gravar 'data\minecraft\worldgen\density_function\overworld\caves\entrances.json' $entradas2 }
# Tuneis de caverna do jogo (carver): probabilidade 0.15 -> 0.08 e nao passam de Y 120 (menos furos nas montanhas).
Gravar 'data\minecraft\worldgen\configured_carver\cave.json' '{"type":"minecraft:cave","config":{"probability":0.08,"y":{"type":"minecraft:uniform","min_inclusive":{"above_bottom":8},"max_inclusive":{"absolute":120}},"yScale":{"type":"minecraft:uniform","value":{"min_inclusive":0.1,"max_exclusive":0.9}},"lava_level":{"above_bottom":8},"replaceable":"#minecraft:overworld_carver_replaceables","horizontal_radius_multiplier":{"type":"minecraft:uniform","value":{"min_inclusive":0.7,"max_exclusive":1.4}},"vertical_radius_multiplier":{"type":"minecraft:uniform","value":{"min_inclusive":0.8,"max_exclusive":1.3}},"floor_level":{"type":"minecraft:uniform","value":{"min_inclusive":-1.0,"max_exclusive":-0.4}}}}'

# ---------- plantacoes e frutas dos mods extras ----------
# Cada uma so nasce nos grupos sorteados. O arquivo original e lido do jar e so o bioma muda.
$climas = @{
  tropical  = @('selva','savana','praia','floresta','pantano')
  temperado = @('floresta','planicie','colinas','taiga','rio')
  frio      = @('taiga','neve','montanha','colinas','pantano')
  seco      = @('savana','deserto','badlands','planicie','praia')
}
$extras = [ordered]@{
  fruitsdelight = [ordered]@{ apple='temperado'; bayberry='tropical'; blueberry='frio'; cranberry='frio'; durian='tropical'; fig='seco'; hamimelon='seco'; hawberry='temperado'; kiwi='temperado'; lemon='seco'; lychee='tropical'; mango='tropical'; mangosteen='tropical'; orange='tropical'; peach='temperado'; pear='temperado'; persimmon='temperado'; pineapple='tropical' }
  delightful      = [ordered]@{ salmonberries='frio'; mini_melon='temperado'; cantaloupe='seco' }
  expandeddelight = [ordered]@{ cinnamon_tree='tropical'; wild_asparagus='temperado'; wild_chili_pepper='seco'; wild_peanuts='seco'; wild_sweet_potato='tropical' }
  corn_delight    = [ordered]@{ wild_corn='seco' }
  supplementaries = [ordered]@{ wild_flax='temperado' }
}
foreach ($modid in $extras.Keys) {
  $jarX = Get-ChildItem -LiteralPath (Join-Path $srv 'mods') -Filter '*.jar' | Where-Object { $_.Name -match ('^' + $modid.Replace('_','[_-]?') + '[-_]') -and $_.Name -notmatch 'squared' } | Select-Object -First 1
  if (-not $jarX) { Write-Host "aviso: jar de $modid nao encontrado, pulando"; continue }
  $zip = [System.IO.Compression.ZipFile]::OpenRead($jarX.FullName)
  try {
    foreach ($nome in $extras[$modid].Keys) {
      $entrada = $zip.GetEntry("data/$modid/forge/biome_modifier/$nome.json")
      if (-not $entrada) { Write-Host "aviso: $modid/$nome nao existe no jar"; continue }
      $leitor = New-Object System.IO.StreamReader($entrada.Open())
      $j = $leitor.ReadToEnd() | ConvertFrom-Json; $leitor.Close()
      $ricos[$nome] = Escolher $nome $climas[$extras[$modid][$nome]] $GruposPorRecurso $cargaCulturas
      $vals = $ricos[$nome] | ForEach-Object { '    "#riqueza:grupo/' + $_ + '"' }
      Gravar "data\riqueza\tags\worldgen\biome\rico\$nome.json" ("{`n  `"replace`": false,`n  `"values`": [`n" + ($vals -join ",`n") + "`n  ]`n}`n")
      if ($j.PSObject.Properties['allowed_biomes']) { $j.allowed_biomes = "#riqueza:rico/$nome" } else { $j.biomes = "#riqueza:rico/$nome" }
      Gravar "data\$modid\forge\biome_modifier\$nome.json" ($j | ConvertTo-Json -Depth 10)
    }
  } finally { $zip.Dispose() }
}
# o Expanded Delight gera um segundo minerio de sal no mar; desligado para o sal seguir estrategico
Gravar 'data\expandeddelight\forge\biome_modifier\salt_ore.json' '{ "type": "forge:none" }'

# ---------- relatorio ----------
$linhas = @()
$linhas += "SORTEIO DE RIQUEZA  (semente do sorteio: $Semente)"
$linhas += "Comuns: pobre=$DensidadePobre rica=$DensidadeRica, $GruposPorRecurso grupos | Raros: pobre=$DensidadePobreRaros rica=$DensidadeRaros, $GruposRaros grupos"
$linhas += "Cordilheiras: $nCord (de $NumContinentes continentes), macicos de pico: $nMacicos"
$linhas += "Relevo: $(if ($usaTectonic) { 'Tectonic' } else { 'Terralith (sem Tectonic)' })"
$linhas += "Mapa: $NumContinentes continentes e $nIlhas ilhas ($nPolares polares), terra estimada $([Math]::Round(100 * $terraAtual, 1))%, mapa ${MapaX}x${MapaZ} (semente do mundo = $Semente, versao do sorteador $VersaoSorteio)"
$linhas += "  " + (($lobulos | ForEach-Object { "$($_.dono)($([int]$_.x),$([int]$_.z))" }) -join ' ')
$linhas += ""
$linhas += "RECURSO -> grupos de biomas ricos"
foreach ($rec in $ricos.Keys) { $linhas += ("  {0,-10} {1}" -f $rec, ($ricos[$rec] -join ', ')) }
$linhas += ""
$linhas += "GRUPO (overworld) -> recursos que concentra"
foreach ($g in $todos) {
  $tem = @(); foreach ($rec in $ricos.Keys) { if ($ricos[$rec] -contains $g) { $tem += $rec } }
  $txt = if ($tem.Count) { $tem -join ', ' } else { '(nenhum: depende de comercio)' }
  $linhas += ("  {0,-10} {1}" -f $g, $txt)
}
$linhas += ""
$relatorio = $linhas -join "`r`n"
[System.IO.File]::WriteAllText((Join-Path $PSScriptRoot 'ultimo_sorteio.txt'), $relatorio, $utf8)
[System.IO.File]::WriteAllText((Join-Path $pack 'LEIA-ME_sorteio.txt'), $relatorio, $utf8)
Write-Host $relatorio
Write-Host ""
Write-Host "Datapack escrito em: $pack"
