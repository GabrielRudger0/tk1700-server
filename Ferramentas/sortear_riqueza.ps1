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

# ---------- mapa: 3 continentes + ilhas (mod More Density Functions) ----------
# Substitui o "continents" do jogo/Continents: so existe terra nos lobulos sorteados abaixo.
# Cada continente e a uniao de varias elipses (lobulos), para o contorno nao parecer uma elipse;
# as ilhas sao elipses menores. Tudo fica dentro do mapa (limite_mapa.js: X +-1200, Z +-1100),
# com mar entre as terras e em volta de tudo. A mesma semente sempre gera o mesmo mapa.
if (-not (Get-ChildItem -LiteralPath (Join-Path $srv 'mods') -Filter 'moredensityfunctions*.jar')) {
  throw "Mod More Density Functions nao encontrado em $srv\mods"
}
$MapaX = 1200; $MapaZ = 1100   # meio mapa (igual ao limite_mapa.js)
$MargemMar = 160               # mar minimo entre a terra e a borda do mapa
$CanalMin  = 180               # mar minimo entre os continentes
$MarIlhas  = 90                # mar minimo entre uma ilha e qualquer outra terra
$Folga     = 1.2               # o ruido do litoral empurra a costa para fora da elipse
$Passo     = 40                # grade usada so para medir o mar entre as terras
$rngMapa = New-Object System.Random (HashTexto "$Semente|mapa")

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
function Celulas($lobulos) {
  $cel = @{}
  foreach ($lb in $lobulos) {
    $e = Extensao $lb
    $i0 = [Math]::Floor(($lb.x - $e[0]) / $Passo); $i1 = [Math]::Ceiling(($lb.x + $e[0]) / $Passo)
    $j0 = [Math]::Floor(($lb.z - $e[1]) / $Passo); $j1 = [Math]::Ceiling(($lb.z + $e[1]) / $Passo)
    for ($i = $i0; $i -le $i1; $i++) { for ($j = $j0; $j -le $j1; $j++) {
      $k = "$i,$j"
      if (-not $cel.ContainsKey($k) -and (DistLobulo $lb ($i * $Passo) ($j * $Passo)) -lt $Folga) { $cel[$k] = $lb.dono }
    } }
  }
  $cel
}
# verdadeiro se alguma celula de $novas fica a menos de $minimo blocos de terra de outro dono em $base
function Encosta($novas, $base, [double]$minimo) {
  $raio = [int][Math]::Ceiling($minimo / $Passo)
  foreach ($k in $novas.Keys) {
    $p = $k.Split(','); $i = [int]$p[0]; $j = [int]$p[1]; $dono = $novas[$k]
    for ($di = -$raio; $di -le $raio; $di++) { for ($dj = -$raio; $dj -le $raio; $dj++) {
      if ($di * $di + $dj * $dj -gt $raio * $raio) { continue }
      $o = $base["$($i + $di),$($j + $dj)"]
      if ($o -and $o -ne $dono) { return $true }
    } }
  }
  $false
}

# 3 continentes em volta do centro (angulo inicial sorteado, cerca de 120 graus entre eles).
# Um e grande e os outros dois medios; a direcao do corpo principal e livre (0 a 180 graus);
# os lobulos extras nascem colados em qualquer lobulo ja existente (formam bracos e penisulas
# em cadeia); e as vezes uma "mordida" de mar abre um golfo ou mar interno.
$NumContinentes = 3
$AlcancePolar = 800   # pelo menos um continente chega a |Z| >= 760 (faixa de neve)
$donosCont = @('A', 'B', 'C')
$lobulos = $null; $golfos = @()
$escalaTent = 1.0
for ($t = 0; $t -lt 3000 -and -not $lobulos; $t++) {
  if ($t -gt 0 -and $t % 600 -eq 0) { $escalaTent *= 0.93 }   # se nao encaixa, encolhe um pouco
  $grande = $rngMapa.Next($NumContinentes)
  $giro = $rngMapa.NextDouble() * 2 * [Math]::PI
  $tent = @(); $golfosTent = @()
  for ($k = 0; $k -lt $NumContinentes; $k++) {
    $dono = $donosCont[$k]
    $tam = $escalaTent * $(if ($k -eq $grande) { 1.1 + 0.165 * $rngMapa.NextDouble() } else { 0.79 + 0.18 * $rngMapa.NextDouble() })
    $ang = $giro + $k * 2 * [Math]::PI / $NumContinentes + ($rngMapa.NextDouble() - 0.5) * 0.6
    $raioC = $rngMapa.Next(480, 640)
    $cx = [int]($raioC * [Math]::Cos($ang)); $cz = [int]($raioC * [Math]::Sin($ang) * $MapaZ / $MapaX * 1.15)
    # metade das vezes o corpo principal fica no sentido norte-sul (atravessa varios climas)
    $angP = if ($rngMapa.NextDouble() -lt 0.5) { $rngMapa.Next(65, 116) } else { $rngMapa.Next(0, 180) }
    $principal = Lobulo $cx $cz ($tam * $rngMapa.Next(400, 541)) ($tam * $rngMapa.Next(210, 311)) $angP $dono
    $meus = @($principal)
    $extras = $rngMapa.Next(4, 7)
    for ($e = 0; $e -lt $extras; $e++) {
      $pai = $meus[$rngMapa.Next($meus.Count)]
      $a = $rngMapa.NextDouble() * 2 * [Math]::PI
      $dd = $pai.comprido * (0.55 + 0.35 * $rngMapa.NextDouble())
      $f2 = 0.5 + 0.3 * $rngMapa.NextDouble()
      $meus += Lobulo ($pai.x + $dd * [Math]::Cos($a)) ($pai.z + $dd * [Math]::Sin($a)) ($pai.comprido * $f2) ($pai.largo * $f2 * (0.7 + 0.4 * $rngMapa.NextDouble())) ($rngMapa.Next(0, 180)) $dono
    }
    $tent += $meus
    if ($rngMapa.NextDouble() -lt 0.5) {
      $a = $rngMapa.NextDouble() * 2 * [Math]::PI; $dd = $principal.comprido * (0.4 + 0.4 * $rngMapa.NextDouble())
      $golfosTent += Lobulo ($cx + $dd * [Math]::Cos($a)) ($cz + $dd * [Math]::Sin($a)) ($tam * $rngMapa.Next(120, 221)) ($tam * $rngMapa.Next(70, 141)) ($rngMapa.Next(0, 180)) "golfo$dono"
    }
  }
  if (@($tent | Where-Object { -not (CabeNoMapa $_) }).Count -gt 0) { continue }
  # alguma terra precisa chegar perto dos polos (neve em terra); depois de 2000 tentativas, desiste disso
  $alcance = ($tent | ForEach-Object { [Math]::Abs($_.z) + (Extensao $_)[1] / $Folga } | Measure-Object -Maximum).Maximum
  if ($t -lt 2000 -and $alcance -lt $AlcancePolar) { continue }
  $cel = Celulas $tent
  if (-not (Encosta $cel $cel $CanalMin)) { $lobulos = $tent; $terra = $cel; $golfos = $golfosTent }
}
if (-not $lobulos) { throw "Nao consegui encaixar os $NumContinentes continentes; diminua CanalMin ou MargemMar." }# ilhas: 7 a 10. As duas primeiras sao polares (uma ao norte, outra ao sul, |Z| 740 a 860);
# as outras misturam medias e pequenas e podem formar arquipelagos (mar minimo menor).
$querIlhas = $rngMapa.Next(7, 11); $nIlhas = 0
$sinalPolar = $rngMapa.Next(2) * 2 - 1
for ($t = 0; $t -lt 12000 -and $nIlhas -lt $querIlhas; $t++) {
  $dono = "I$($nIlhas + 1)"
  $polar = $nIlhas -lt 2 -and $t -lt 6000
  if ($polar) {
    $sinal = if ($nIlhas -eq 0) { $sinalPolar } else { -$sinalPolar }
    $iz = $sinal * $rngMapa.Next(740, 861); $ca = $rngMapa.Next(110, 199); $cb = $rngMapa.Next(72, 133)
  } else {
    $iz = $rngMapa.Next(-$MapaZ, $MapaZ + 1)
    if ($rngMapa.NextDouble() -lt 0.4) { $ca = $rngMapa.Next(132, 221); $cb = $rngMapa.Next(77, 144) }
    else { $ca = $rngMapa.Next(55, 111); $cb = $rngMapa.Next(38, 78) }
  }
  $ilha = Lobulo ($rngMapa.Next(-$MapaX, $MapaX + 1)) $iz $ca $cb ($rngMapa.Next(0, 180)) $dono
  if (-not (CabeNoMapa $ilha)) { continue }
  $celIlha = Celulas @($ilha)
  if (Encosta $celIlha $terra $MarIlhas) { continue }
  $lobulos += $ilha; $nIlhas++
  foreach ($k in $celIlha.Keys) { $terra[$k] = $dono }
}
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
foreach ($g in $golfos) { $dist = Op 'max' $dist (Op 'add' (Num 1.8) (Op 'mul' (Num -0.8) (DistElipse $g))) }
function Ruido([string]$nome, [double]$forca) {
  Op 'mul' (Num $forca) ('{"type":"minecraft:noise","noise":"riqueza:' + $nome + '","xz_scale":1.0,"y_scale":0.0}')
}
# perto da borda do mapa a "distancia" cresce: garante mar em volta de tudo, mesmo com o ruido
$borda = Op 'add' (Op 'add' (Gradiente 'x' ($MapaX - 140) ($MapaX - 20) 0 2) (Gradiente 'x' (-$MapaX + 140) (-$MapaX + 20) 0 2)) `
                  (Op 'add' (Gradiente 'z' ($MapaZ - 140) ($MapaZ - 20) 0 2) (Gradiente 'z' (-$MapaZ + 140) (-$MapaZ + 20) 0 2))
Gravar 'data\riqueza\worldgen\noise\forma.json' '{"firstOctave":-8,"amplitudes":[1.0,0.8]}'
Gravar 'data\riqueza\worldgen\noise\litoral.json' '{"firstOctave":-6,"amplitudes":[1.0,0.8,0.5]}'
Gravar 'data\riqueza\worldgen\density_function\ilhas_distancia.json' (Op 'add' (Op 'add' $dist $borda) (Op 'add' (Ruido 'forma' $FormaGrande) (Ruido 'litoral' $RecorteFino)))
# distancia (0 = centro de um lobulo, 1 = litoral) -> continentalidade do jogo.
# O interior fica em "meio do continente" (0.25) e nao no "interior profundo", onde nascem os picos.
$pontos = @(@(0.0,0.25), @(0.35,0.18), @(0.65,0.06), @(0.85,-0.06), @(0.95,-0.13), @(1.0,-0.19), @(1.12,-0.3), @(1.3,-0.42), @(1.6,-0.62))
$pts = ($pontos | ForEach-Object { '{"location":' + (Num $_[0]) + ',"value":' + (Num $_[1]) + ',"derivative":0.0}' }) -join ','
function Spline([string]$coord, $pontos) {
  $pts = ($pontos | ForEach-Object { '{"location":' + (Num $_[0]) + ',"value":' + (Num $_[1]) + ',"derivative":0.0}' }) -join ','
  '{"type":"minecraft:spline","spline":{"coordinate":"' + $coord + '","points":[' + $pts + ']}}'
}
# Cordilheira: uma faixa estreita (cerca de 90 blocos) ao longo do corpo principal de cada continente
# chega ao "interior profundo" e ganha erosao baixa -> picos de verdade (neve nas latitudes frias).
# O resto do continente continua baixo. So vale dentro da terra (mascara pela distancia do litoral).
$cord = $null
foreach ($dn in $donosCont) {
  $pr = $lobulos | Where-Object { $_.dono -eq $dn } | Select-Object -First 1
  if (-not $pr) { continue }
  $faixa = Lobulo $pr.x $pr.z ($pr.comprido * 0.62) 45 $pr.angulo "cord$dn"
  $d = DistElipse $faixa
  $cord = if ($cord) { Op 'min' $cord $d } else { $d }
}
# Picos (raros): em cerca de metade dos continentes, um macico de uns 180 blocos num ponto da
# cordilheira sobe mais (interior bem profundo + erosao minima) -> picos nevados/de pedra.
$macico = $null; $nMacicos = 0
$rngPico = New-Object System.Random (HashTexto "$Semente|picos")
foreach ($dn in $donosCont) {
  $pr = $lobulos | Where-Object { $_.dono -eq $dn } | Select-Object -First 1
  if (-not $pr -or $rngPico.NextDouble() -ge 0.5) { continue }
  $tt = ($rngPico.NextDouble() - 0.5) * $pr.comprido * 0.8
  $ra = $pr.angulo * [Math]::PI / 180
  $m = Lobulo ($pr.x + $tt * [Math]::Cos($ra)) ($pr.z + $tt * [Math]::Sin($ra)) 90 75 $pr.angulo "pico$dn"
  $d = DistElipse $m
  $macico = if ($macico) { Op 'min' $macico $d } else { $d }
  $nMacicos++
}
if (-not $macico) { $macico = Num 9 }   # nenhum pico neste sorteio
Gravar 'data\riqueza\worldgen\density_function\macico.json' ('{"type":"minecraft:flat_cache","argument":' + (Op 'add' $macico (Ruido 'litoral' 0.2)) + '}')
Write-Host "Picos: $nMacicos macico(s)"
Gravar 'data\riqueza\worldgen\density_function\cordilheira.json' ('{"type":"minecraft:flat_cache","argument":' + (Op 'add' $cord (Ruido 'litoral' 0.25)) + '}')
$baseCont = Spline 'riqueza:ilhas_distancia' $pontos
$cordCont = Spline 'riqueza:cordilheira' @(@(0.0,0.6), @(0.6,0.45), @(1.0,0.2), @(1.3,-1.0))
$mascara  = Spline 'riqueza:ilhas_distancia' @(@(0.0,1.0), @(0.75,1.0), @(0.95,-1.0))
Gravar 'data\minecraft\worldgen\density_function\overworld\continents.json' ('{"type":"minecraft:flat_cache","argument":{"type":"minecraft:cache_2d","argument":' + (Op 'max' (Op 'max' $baseCont (Op 'min' $cordCont $mascara)) (Op 'min' (Spline 'riqueza:macico' @(@(0.0,0.9), @(0.7,0.6), @(1.0,0.3), @(1.3,-1.0))) $mascara)) + '}}')

# ---------- umidade realista ----------
# O jogo sorteia seco/umido com um ruido solto (deserto colado em selva). Aqui a umidade segue
# a Terra: (1) latitude - chuvoso no equador (centro do mapa), faixa seca nos subtropicos,
# umido nas latitudes medias e seco nos polos (bordas norte/sul); (2) continentalidade - o
# interior dos continentes e mais seco que o litoral (ilhas sao umidas). Um pouco do ruido
# original continua, para os biomas nao virarem faixas retas.
# Combina com o clima do Temperature Bands com posShift 0 (quente em Z=0, frio em Z=+-1100),
# que o novo_mundo.ps1 e o previa_mundo.ps1 ajustam.
$UmidadeRuido = 0.35
Gravar 'data\riqueza\worldgen\density_function\latitude.json' ('{"type":"minecraft:flat_cache","argument":{"type":"minecraft:abs","argument":' + (Op 'mul' (Gradiente 'z' -4000 4000 -4000 4000) (Num (1.0 / $MapaZ))) + '}}')
Gravar 'data\riqueza\worldgen\density_function\continente_distancia.json' ('{"type":"minecraft:flat_cache","argument":' + (Op 'add' $distCont (Ruido 'forma' $FormaGrande)) + '}')
#                 equador      tropical      subtropico seco             latitude media              frio          polo
$porLatitude = @(@(0.0,0.55), @(0.09,0.45), @(0.14,0.0), @(0.18,-0.5), @(0.26,-0.6), @(0.31,-0.15), @(0.37,0.2), @(0.47,0.25), @(0.56,0.1), @(0.7,-0.2), @(1.0,-0.2))
#                 interior      ->                         litoral      mar/ilhas
$porInterior = @(@(0.0,-0.25), @(0.4,-0.15), @(0.7,-0.03), @(0.9,0.08), @(1.1,0.1), @(3.0,0.1))
$umidade = Op 'add' (Op 'mul' (Num $UmidadeRuido) '{"type":"minecraft:shifted_noise","noise":"minecraft:vegetation","shift_x":"minecraft:shift_x","shift_y":0.0,"shift_z":"minecraft:shift_z","xz_scale":0.5,"y_scale":0.0}') `
                    (Op 'add' (Spline 'riqueza:latitude' $porLatitude) (Spline 'riqueza:continente_distancia' $porInterior))
Gravar 'data\minecraft\worldgen\density_function\overworld\vegetation.json' ('{"type":"minecraft:flat_cache","argument":{"type":"minecraft:clamp","input":' + $umidade + ',"min":-1.0,"max":1.0}}')
# ---------- relevo mais suave ----------
# A erosao decide se o terreno e plano (erosao alta) ou montanhoso (erosao baixa). O Terralith
# deriva o relevo e os biomas da "base_erosion"; aqui ela e comprimida e puxada para cima:
# montanhas altas ficam raras, colinas e planicies comuns. Ajuste nos dois numeros abaixo.
$ErosaoFator = 0.65   # 1 = jogo normal; menor = menos variacao
$ErosaoBase  = 0.2    # 0 = jogo normal; maior = mais plano
$ruidoErosao = Op 'mul' (Num $ErosaoFator) '{"type":"minecraft:shifted_noise","noise":"minecraft:erosion","shift_x":"minecraft:shift_x","shift_y":0.0,"shift_z":"minecraft:shift_z","xz_scale":0.4,"y_scale":0.0}'
$eroCord   = Spline 'riqueza:cordilheira' @(@(0.0,-1.0), @(0.7,-0.7), @(1.0,0.0), @(1.4,0.0))
$eroLitoral = Spline 'riqueza:ilhas_distancia' @(@(0.0,0.0), @(0.72,0.0), @(0.88,0.35), @(1.0,0.35), @(1.12,0.0))
Gravar 'data\minecraft\worldgen\density_function\overworld\base_erosion.json' ('{"type":"minecraft:flat_cache","argument":{"type":"minecraft:clamp","input":' + (Op 'add' (Op 'add' (Num $ErosaoBase) $ruidoErosao) (Op 'add' (Op 'add' (Op 'min' $eroCord $mascara) $eroLitoral) (Spline 'riqueza:macico' @(@(0.0,-0.8), @(0.8,-0.4), @(1.1,0.0), @(2.0,0.0))))) + ',"min":-1.0,"max":1.0}}')

# a semente do mundo tambem decide o litoral e o relevo: fica igual a semente do sorteio,
# para o mapa sair igual a previa (previa_mundo.ps1) com a mesma semente
$props = Join-Path $srv 'server.properties'
if (Test-Path -LiteralPath $props) {
  $txt = [System.IO.File]::ReadAllText($props)
  $txt = [regex]::Replace($txt, '(?m)^level-seed=.*$', "level-seed=$Semente")
  [System.IO.File]::WriteAllText($props, $txt, $utf8)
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
} finally { $zip.Dispose() }
foreach ($b in $trocas.Keys) {
  $id = if ($b.Contains(':')) { $b } else { 'terralith:' + $b }
  $dimensao = $dimensao.Replace('"' + $id + '"', '"' + $trocas[$b] + '"')
}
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
Write-Host "Clima: $($contClima.selva) pontos viraram selva, $($contClima.meio) savana/selva rala, $($contClima.deserto) deserto subtropical"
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
$linhas += "Mapa: $NumContinentes continentes e $nIlhas ilhas (semente do mundo = $Semente)"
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
