# ordem_pacotes.ps1 - arquivo ASCII de proposito. Roda com o servidor DESLIGADO.
# O Tectonic liga os pacotes dele DEPOIS do datapack "riqueza" (em level.dat, DataPacks.Enabled,
# quem vem depois vence). Resultado: o nosso mapa de continentes, a erosao e a umidade eram
# sobrescritos pelos arquivos do Tectonic e o mundo saia com o relevo natural dele.
# Aqui o "file/riqueza" vai para o FIM da lista, entao os nossos arquivos passam a valer.
# Chamado pelo novo_mundo.ps1 (2a etapa) e pelo previa_mundo.ps1, logo depois do 1o boot.
param(
  [Parameter(Mandatory=$true)][string]$Mundo,   # obrigatorio de proposito: nunca reordenar o mundo real por engano
  [string]$Pacote = 'file/riqueza'
)
$ErrorActionPreference = 'Stop'
$lv = Join-Path $Mundo 'level.dat'
if (-not (Test-Path -LiteralPath $lv)) { throw "level.dat nao encontrado em $Mundo" }
$latin = [System.Text.Encoding]::GetEncoding(28591)

# le e descompacta
$fs = [System.IO.File]::Open($lv, 'Open', 'Read', 'ReadWrite')
try {
  $gz = New-Object System.IO.Compression.GZipStream($fs, [System.IO.Compression.CompressionMode]::Decompress)
  $ms = New-Object System.IO.MemoryStream
  $gz.CopyTo($ms)
} finally { $fs.Close() }
$b = $ms.ToArray()
$txt = $latin.GetString($b)

# procura a lista "Enabled" depois de "DataPacks": tag 9 (lista), nome de 7 letras, tipo dos itens 8 (texto)
$ini = $txt.IndexOf('DataPacks', [StringComparison]::Ordinal)
if ($ini -lt 0) { throw "DataPacks nao encontrado no level.dat" }
$marca = [string][char]9 + [char]0 + [char]7 + 'Enabled' + [char]8
$pos = $txt.IndexOf($marca, $ini, [StringComparison]::Ordinal)
if ($pos -lt 0) { throw "Lista Enabled nao encontrada no level.dat" }
$p = $pos + $marca.Length
$n = ($b[$p] * 16777216) + ($b[$p + 1] * 65536) + ($b[$p + 2] * 256) + $b[$p + 3]
$p += 4
$itens = New-Object System.Collections.ArrayList
$ini2 = $p
for ($i = 0; $i -lt $n; $i++) {
  $len = ($b[$p] * 256) + $b[$p + 1]
  $nome = $latin.GetString($b, $p + 2, $len)
  [void]$itens.Add($nome)
  $p += 2 + $len
}
$fim2 = $p
$idx = $itens.IndexOf($Pacote)
if ($idx -lt 0) { Write-Host "ordem_pacotes: '$Pacote' nao esta ativo no mundo."; exit 2 }
if ($idx -eq $n - 1) { Write-Host "ordem_pacotes: '$Pacote' ja e o ultimo pacote (ok)."; exit 0 }
$itens.RemoveAt($idx); [void]$itens.Add($Pacote)

# remonta so os itens (mesmo tamanho total) e grava
$sai = New-Object System.IO.MemoryStream
$sai.Write($b, 0, $ini2)
foreach ($nome in $itens) {
  $bn = $latin.GetBytes($nome)
  $sai.WriteByte([byte]($bn.Length -shr 8)); $sai.WriteByte([byte]($bn.Length -band 255))
  $sai.Write($bn, 0, $bn.Length)
}
$sai.Write($b, $fim2, $b.Length - $fim2)
if ($sai.Length -ne $b.Length) { throw "Tamanho do NBT mudou; abortando sem gravar." }
$bak = $lv + '.bak_ordem'
if (-not (Test-Path -LiteralPath $bak)) { Copy-Item -LiteralPath $lv -Destination $bak }
$tmp = $lv + '.novo'
$fo = [System.IO.File]::Create($tmp)
try {
  $gzo = New-Object System.IO.Compression.GZipStream($fo, [System.IO.Compression.CompressionMode]::Compress)
  $dados = $sai.ToArray()
  $gzo.Write($dados, 0, $dados.Length)
  $gzo.Close()
} finally { $fo.Close() }
[System.IO.File]::Copy($tmp, $lv, $true)
[System.IO.File]::Delete($tmp)
Write-Host "ordem_pacotes: '$Pacote' movido para o fim da lista (era a posicao $($idx + 1) de $n)." -ForegroundColor Green
