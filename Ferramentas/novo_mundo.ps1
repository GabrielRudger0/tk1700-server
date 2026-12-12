# novo_mundo.ps1 (chamado pelo sortear.bat) - arquivo ASCII de proposito. NAO liga o servidor.
# 1a vez: guarda o mundo atual e sorteia ilhas e recursos.
# 2a vez (depois de ligar e dar stop pelo run.bat): ajusta o clima.
param(
  [string]$Servidor = (Join-Path $PSScriptRoot '..'),
  [int]$FaixaClima = 0,           # 0 = le de mapa.json
  [string]$OndulacaoClima = '0.25',
  [string]$PosicaoClima = '0.0',   # 0 = faixa quente em Z=0 (equador no centro), frio nas bordas norte/sul
  [int]$Semente = -1            # -1 = aleatoria; use a semente de uma previa (previa_mundo.ps1) para repetir o mapa
)
$ErrorActionPreference = 'Stop'
$srv = (Resolve-Path -LiteralPath $Servidor).Path
if ($FaixaClima -le 0) { $FaixaClima = [int](Get-Content -LiteralPath (Join-Path $PSScriptRoot 'mapa.json') -Raw | ConvertFrom-Json).FaixaClima }
$world = Join-Path $srv 'world'
$marca = Join-Path $world 'clima_pendente.txt'
$guarda = Join-Path $srv 'mundos_antigos'

$aberto = @(Get-CimInstance Win32_Process -Filter "Name='java.exe'" | Where-Object { $_.CommandLine -match 'win_args' })
if ($aberto.Count -gt 0) { throw "O servidor esta ligado. Digite stop, feche a janela e tente de novo." }

if (Test-Path -LiteralPath $marca) {
  # ---------- 2a etapa: clima ----------
  $prop = Join-Path $world 'temperaturebands.prop'
  if (-not (Test-Path -LiteralPath (Join-Path $world 'level.dat')) -or -not (Test-Path -LiteralPath $prop)) {
    Write-Host "O sorteio ja foi feito. Falta ligar pelo run.bat, esperar o Done, digitar stop e rodar este arquivo de novo." -ForegroundColor Yellow
    Write-Host "(Para sortear outro mapa, apague a pasta world e rode este arquivo.)"
    exit 0
  }
  $texto = [System.IO.File]::ReadAllText($prop)
  if ($texto -notmatch 'configBandSize=' -or $texto -notmatch 'configNoiseFactor=') { throw "Chaves de clima nao encontradas em $prop" }
  $texto = $texto -replace 'configBandSize=\d+', "configBandSize=$FaixaClima"
  $texto = $texto -replace 'configNoiseFactor=[\d.]+', "configNoiseFactor=$OndulacaoClima"
  if ($texto -match 'configPosShift=') { $texto = $texto -replace 'configPosShift=-?[\d.]+', "configPosShift=$PosicaoClima" } else { $texto += "
configPosShift=$PosicaoClima" }
  [System.IO.File]::WriteAllText($prop, $texto, (New-Object System.Text.UTF8Encoding $false))
  # o Tectonic liga os pacotes dele depois do nosso datapack e sobrescreve o mapa/umidade: poe o nosso por ultimo
  $global:LASTEXITCODE = 0
  & (Join-Path $PSScriptRoot 'ordem_pacotes.ps1') -Mundo $world
  if ($LASTEXITCODE -ne 0) { throw 'ordem_pacotes falhou: o datapack riqueza nao esta ativo no mundo novo' }
  $terreno = Join-Path $guarda ('terreno_sem_clima_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
  New-Item -ItemType Directory -Force -Path $terreno | Out-Null
  foreach ($pasta in 'region', 'entities', 'poi') {
    $p = Join-Path $world $pasta
    if (Test-Path -LiteralPath $p) { Move-Item -LiteralPath $p -Destination $terreno }
  }
  Remove-Item -LiteralPath $marca -Confirm:$false
  Write-Host "Clima ajustado ($FaixaClima). Mundo pronto: ligue pelo run.bat e pode jogar." -ForegroundColor Green
  exit 0
}

# ---------- 1a etapa: mundo novo e sorteio ----------
Write-Host "Isto GUARDA o mundo atual em ForgeServer\mundos_antigos e prepara um mundo NOVO."
if ((Read-Host "Continuar? (S/N)") -ne 'S') { Write-Host "Nada foi alterado."; exit 0 }
$movido = $false
if (Test-Path -LiteralPath $world) {
  New-Item -ItemType Directory -Force -Path $guarda | Out-Null
  $destino = Join-Path $guarda ('world_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
  try { Move-Item -LiteralPath $world -Destination $destino -ErrorAction Stop }
  catch { throw "Nao consegui mover a pasta world. Feche janelas do Explorador abertas nela e tente de novo." }
  $movido = $true
  Write-Host "Mundo anterior guardado em: $destino" -ForegroundColor Yellow
}
# Se o sorteio falhar, o mundo antigo volta para o lugar (senao o run.bat geraria um mundo comum, sem o sorteio).
try {
  & (Join-Path $PSScriptRoot 'sortear_riqueza.ps1') -Servidor $srv -Semente $Semente
  if (-not (Test-Path -LiteralPath (Join-Path $world 'datapacks\riqueza\pack.mcmeta'))) { throw "O sorteio terminou sem escrever o datapack." }
} catch {
  Write-Host "O sorteio falhou: $($_.Exception.Message)" -ForegroundColor Red
  if ((Test-Path -LiteralPath $world) -and -not (Test-Path -LiteralPath (Join-Path $world 'level.dat'))) { Remove-Item -LiteralPath $world -Recurse -Force -Confirm:$false }
  if ($movido -and -not (Test-Path -LiteralPath $world)) { Move-Item -LiteralPath $destino -Destination $world; Write-Host "Mundo anterior devolvido a pasta world." -ForegroundColor Yellow }
  exit 1
}
[System.IO.File]::WriteAllText($marca, "Falta ajustar o clima: ligue pelo run.bat, digite stop e rode o sortear.bat de novo.")
Write-Host ""
Write-Host "Sorteio pronto. Agora:" -ForegroundColor Green
Write-Host "  1. Ligue pelo run.bat e espere o Done"
Write-Host "  2. NAO entre no jogo; digite stop e feche a janela"
Write-Host "  3. Rode o sortear.bat de novo para ajustar o clima"
