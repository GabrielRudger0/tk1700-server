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
  [switch]$Forcar                     # permite rodar mesmo com mundo ja gerado (nao afeta chunks existentes)
)

$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding $false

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
  $ricos[$m] = Escolher $m $todos $k $cargaGeral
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
  $escalado = $false
  foreach ($p in $j.placement) {
    if ($p.type -eq 'minecraft:count' -and ($p.count -is [int] -or $p.count -is [long])) {
      $p.count = [int][Math]::Max(1, [Math]::Round($p.count * $fator))
      $escalado = $true
    } elseif ($p.type -eq 'minecraft:rarity_filter') {
      $p.chance = [int][Math]::Max(1, [Math]::Round($p.chance / $fator))
      $escalado = $true
    }
    $novo += $p
  }
  if (-not $escalado -and $fator -lt 1.0) {
    $r = New-Object psobject -Property @{ type = 'minecraft:rarity_filter'; chance = [int][Math]::Max(1, [Math]::Round(1.0 / $fator)) }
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
foreach ($c in $culturas.Keys) {
  $d = $culturas[$c]
  Gravar ("data\farmersdelight\forge\biome_modifier\" + $d.arq + '.json') ("{`n  `"type`": `"farmersdelight:add_features_by_filter`",`n  `"allowed_biomes`": `"#riqueza:rico/$c`",`n  `"features`": `"farmersdelight:" + $d.feat + "`",`n  `"step`": `"vegetal_decoration`"`n}`n")
}

# ---------- 3 ilhas fixas (mod More Density Functions) ----------
# Substitui o "continents" do jogo/Continents: so existe terra nas ilhas abaixo.
# x,z = centro; rx,rz = raio leste-oeste e norte-sul, em blocos. A semente muda so o contorno.
if (-not (Get-ChildItem -LiteralPath (Join-Path $srv 'mods') -Filter 'moredensityfunctions*.jar')) {
  throw "Mod More Density Functions nao encontrado em $srv\mods"
}
# formato sorteado (mesma semente do sorteio): ilhas alongadas e giradas, dentro do mapa de 1200 x 2200
$DistanciaMinima = 720   # distancia minima entre os centros (sobra mar entre elas)
$limiteX = 230; $limiteZ = 700
$rngIlhas = New-Object System.Random (HashTexto "$Semente|ilhas")
$ilhas = @()
for ($tentativa = 0; $tentativa -lt 40000 -and $ilhas.Count -lt 3; $tentativa++) {
  if ($tentativa % 200 -eq 0) { $ilhas = @() }   # recomeca se travou numa posicao ruim
  $cx = $rngIlhas.Next(-$limiteX, $limiteX + 1)
  $cz = $rngIlhas.Next(-$limiteZ, $limiteZ + 1)
  $perto = @($ilhas | Where-Object { [Math]::Sqrt([Math]::Pow($_.x - $cx, 2) + [Math]::Pow($_.z - $cz, 2)) -lt $DistanciaMinima })
  if ($perto.Count -eq 0) {
    $ilhas += @{ x = $cx; z = $cz
      comprido = $rngIlhas.Next(310, 391)   # meio comprimento, em blocos
      largo    = $rngIlhas.Next(230, 301)   # meia largura
      angulo   = $rngIlhas.Next(50, 131) }  # graus; 90 = comprido no sentido norte-sul
  }
}
if ($ilhas.Count -lt 3) { throw "Nao consegui posicionar as 3 ilhas; diminua DistanciaMinima." }
$FormaGrande = 0.45   # baias, cabos e peninsulas
$RecorteFino = 0.18   # detalhe do litoral
function Num([double]$v) { $v.ToString('0.########', [Globalization.CultureInfo]::InvariantCulture) }
function Op([string]$tipo, $a, $b) { '{"type":"minecraft:' + $tipo + '","argument1":' + $a + ',"argument2":' + $b + '}' }
function Relativo([string]$e, [int]$centro) {
  $pos = '{"type":"moredfs:' + $e + '_clamped_gradient","from_' + $e + '":-4000,"to_' + $e + '":4000,"from_value":-4000,"to_value":4000}'
  Op 'add' $pos (Num (-$centro))
}
function Quadrado([string]$a) { '{"type":"minecraft:square","argument":' + $a + '}' }
$dist = $null
foreach ($i in $ilhas) {
  $cos = [Math]::Cos($i.angulo * [Math]::PI / 180); $sen = [Math]::Sin($i.angulo * [Math]::PI / 180)
  $dx = Relativo 'x' $i.x; $dz = Relativo 'z' $i.z
  $eixoA = Op 'add' (Op 'mul' $dx (Num ($cos / $i.comprido))) (Op 'mul' $dz (Num ($sen / $i.comprido)))
  $eixoB = Op 'add' (Op 'mul' $dx (Num (-$sen / $i.largo))) (Op 'mul' $dz (Num ($cos / $i.largo)))
  $d = '{"type":"moredfs:sqrt","argument":' + (Op 'add' (Quadrado $eixoA) (Quadrado $eixoB)) + '}'
  $dist = if ($dist) { Op 'min' $dist $d } else { $d }
}
function Ruido([string]$nome, [double]$forca) {
  Op 'mul' (Num $forca) ('{"type":"minecraft:noise","noise":"riqueza:' + $nome + '","xz_scale":1.0,"y_scale":0.0}')
}
Gravar 'data\riqueza\worldgen\noise\forma.json' '{"firstOctave":-8,"amplitudes":[1.0,0.8]}'
Gravar 'data\riqueza\worldgen\noise\litoral.json' '{"firstOctave":-6,"amplitudes":[1.0,0.8,0.5]}'
Gravar 'data\riqueza\worldgen\density_function\ilhas_distancia.json' (Op 'add' $dist (Op 'add' (Ruido 'forma' $FormaGrande) (Ruido 'litoral' $RecorteFino)))
# distancia (1 = litoral) -> continentalidade do jogo; mar aberto volta a ser profundo
$pontos = @(@(0.0,0.4), @(0.45,0.2), @(0.75,0.03), @(0.92,-0.11), @(1.0,-0.19), @(1.15,-0.33), @(1.35,-0.42), @(1.7,-0.62))
$pts = ($pontos | ForEach-Object { '{"location":' + (Num $_[0]) + ',"value":' + (Num $_[1]) + ',"derivative":0.0}' }) -join ','
Gravar 'data\minecraft\worldgen\density_function\overworld\continents.json' ('{"type":"minecraft:flat_cache","argument":{"type":"minecraft:cache_2d","argument":{"type":"minecraft:spline","spline":{"coordinate":"riqueza:ilhas_distancia","points":[' + $pts + ']}}}}')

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
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$jarT = Get-ChildItem -LiteralPath (Join-Path $srv 'mods') -Filter 'Terralith*.jar' | Select-Object -First 1
if (-not $jarT) { throw "Jar do Terralith nao encontrado em $srv\mods" }
$zip = [System.IO.Compression.ZipFile]::OpenRead($jarT.FullName)
try {
  $leitor = New-Object System.IO.StreamReader($zip.GetEntry('data/minecraft/dimension/overworld.json').Open())
  $dimensao = $leitor.ReadToEnd(); $leitor.Close()
} finally { $zip.Dispose() }
foreach ($b in $trocas.Keys) { $dimensao = $dimensao.Replace('"terralith:' + $b + '"', '"' + $trocas[$b] + '"') }
Gravar 'data\minecraft\dimension\overworld.json' $dimensao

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
  $jarX = Get-ChildItem -LiteralPath (Join-Path $srv 'mods') -Filter '*.jar' | Where-Object { $_.Name -match ('^' + $modid.Replace('_','[_-]?') + '[-_]') } | Select-Object -First 1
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
$linhas += "Mapa: 3 ilhas em (X, Z): " + (($ilhas | ForEach-Object { "($($_.x), $($_.z))" }) -join '  ')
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
