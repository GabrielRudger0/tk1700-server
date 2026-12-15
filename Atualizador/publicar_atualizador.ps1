<#
Recompila os dois atualizadores (.exe) e publica nos repositórios do servidor e do modpack.

Rode de DENTRO do clone do tk1700-server (este arquivo fica em <clone>\Atualizador\):

  .\Atualizador\publicar_atualizador.ps1                       # modpack esperado em ..\tk1700-modpack
  .\Atualizador\publicar_atualizador.ps1 -Modpack D:\git\tk1700-modpack
  .\Atualizador\publicar_atualizador.ps1 -SemPush              # compila e prepara, mas não envia nada

O que faz, nesta ordem (para no primeiro problema, sem publicar nada pela metade):
  1. confere os dois clones (branch main, em dia com o GitHub, sem alterações fora de Atualizador\)
  2. roda os testes (testes_atualizador.py)
  3. gera os ícones e compila AtualizadorTK1700.exe e AtualizadorModpack.exe
  4. testa os .exe compilados
  5. copia cada .exe para a raiz do seu repositório, commita e envia (depois de você confirmar)
  6. gera os dois pacotes .zip para distribuir (Downloads\TK1700_Pacotes)
Precisa de Python 3.10+ no PATH (ou use -Python).
#>
param(
    [string]$Modpack = "",
    [string]$Python = "python",
    [string]$PastaPacotes = (Join-Path $env:USERPROFILE "Downloads\TK1700_Pacotes"),
    [switch]$SemPush
)
# Continue: git/pip/pyinstaller escrevem progresso no stderr, que o PowerShell 5.1 trata como erro com "Stop".
# Cada comando externo é conferido por $LASTEXITCODE; os cmdlets críticos usam -ErrorAction Stop.
$ErrorActionPreference = "Continue"

function Falha($msg) { Write-Host "`nERRO: $msg" -ForegroundColor Red; exit 1 }
function Passo($msg) { Write-Host "`n== $msg" -ForegroundColor Cyan }
function RepoGit($repo, [string[]]$args_) {
    $saida = & git -C $repo @args_ 2>&1
    if ($LASTEXITCODE -ne 0) { Falha "git $($args_ -join ' ') falhou em ${repo}:`n$saida" }
    return $saida
}

$ati = $PSScriptRoot
$servidor = (Resolve-Path (Join-Path $ati "..")).Path
if (-not $Modpack) { $Modpack = Join-Path $servidor "..\tk1700-modpack" }
if (-not (Test-Path (Join-Path $Modpack ".git"))) { Falha "Não achei o clone do modpack em '$Modpack'. Use -Modpack <pasta do clone>." }
$Modpack = (Resolve-Path $Modpack).Path
if (-not (Test-Path (Join-Path $ati "atualizador.py"))) { Falha "Este script precisa ficar em <clone do servidor>\Atualizador\." }

# ---------------------------------------------------------------- 1. clones
Passo "Conferindo os repositórios"
foreach ($r in @($servidor, $Modpack)) {
    $nome = Split-Path $r -Leaf
    if ((RepoGit $r @("rev-parse", "--abbrev-ref", "HEAD")).Trim() -ne "main") { Falha "$nome não está na branch main." }
    RepoGit $r @("fetch", "origin") | Out-Null
    if ([int](RepoGit $r @("rev-list", "--count", "HEAD..origin/main"))) { Falha "$nome está atrás do GitHub. Rode 'git pull' nele primeiro." }
    $sujo = RepoGit $r @("status", "--porcelain") | Where-Object { $_ -and ($r -ne $servidor -or $_ -notmatch '^\s*\S+\s+"?Atualizador/') }
    if ($sujo) { Falha "$nome tem alterações não commitadas fora de Atualizador\:`n$($sujo -join "`n")" }
    Write-Host "  ${nome}: ok"
}

# ---------------------------------------------------------------- 2. testes
Passo "Rodando os testes"
Push-Location $ati
try {
    & $Python -W ignore testes_atualizador.py 2>&1 | ForEach-Object { "$_" } | Where-Object { $_.Trim() -and $_ -notmatch "RemoteException" } | Select-Object -Last 3 | ForEach-Object { Write-Host "  $_" }
    if ($LASTEXITCODE -ne 0) { Falha "Os testes falharam. Nada foi compilado nem publicado." }
} finally { Pop-Location }

# ---------------------------------------------------------------- 3. compilar
Passo "Compilando (a primeira vez baixa o PyInstaller, leva um minuto)"
$venv = Join-Path $ati ".venv_build"
if (-not (Test-Path "$venv\Scripts\python.exe")) { & $Python -m venv $venv; if ($LASTEXITCODE) { Falha "Não consegui criar o ambiente Python." } }
$py = "$venv\Scripts\python.exe"
& $py -m pip install -q pyinstaller pillow 2>&1 | Out-Null
& $py (Join-Path $ati "icones\gerar_icones.py") | Out-Null
if ($LASTEXITCODE) { Falha "Falha ao gerar os ícones." }

$saidaExe = Join-Path $ati "dist"; $tmp = Join-Path $ati "build"
Remove-Item $saidaExe, $tmp -Recurse -Force -ErrorAction SilentlyContinue
$alvos = @(
    @{ Nome = "AtualizadorTK1700";  Icone = "servidor"; Repo = $servidor },
    @{ Nome = "AtualizadorModpack"; Icone = "modpack";  Repo = $Modpack }
)
foreach ($a in $alvos) {
    & $py -m PyInstaller --onefile --console --noconfirm --icon (Join-Path $ati "icones\$($a.Icone).ico") `
        --name $a.Nome --distpath $saidaExe --workpath $tmp --specpath $tmp (Join-Path $ati "atualizador.py") 2>&1 |
        Out-Null
    $exe = Join-Path $saidaExe "$($a.Nome).exe"
    if (-not (Test-Path $exe) -or (Get-Item $exe).Length -lt 5MB) { Falha "A compilação de $($a.Nome) não gerou um executável válido." }
    $a.Exe = $exe
}

# ---------------------------------------------------------------- 4. testar os .exe
Passo "Testando os executáveis compilados"
foreach ($a in $alvos) {
    $ajuda = (& $a.Exe --help 2>&1) -join "`n"
    if ($LASTEXITCODE -ne 0 -or $ajuda -notmatch "--perfil" -or $ajuda -notmatch "--desfazer") { Falha "$($a.Nome).exe não respondeu como esperado ao --help." }
    Write-Host ("  {0}: ok ({1:N1} MB)" -f $a.Nome, ((Get-Item $a.Exe).Length / 1MB))
}
$versao = ((Select-String -Path (Join-Path $ati "atualizador.py") -Pattern '^VERSAO = "([^"]+)"').Matches[0].Groups[1].Value)

# ---------------------------------------------------------------- 5. publicar
Passo "Resumo da publicação (versão do programa: $versao)"
foreach ($a in $alvos) {
    $destino = Join-Path $a.Repo "$($a.Nome).exe"
    if (Test-Path $destino) {
        # código igual ao do último .exe publicado? (aviso, para não subir 9 MB à toa)
        $codigoCommit = (RepoGit $servidor @("log", "-1", "--format=%ct", "--", "Atualizador/atualizador.py")).Trim()
        $exeCommit = (RepoGit $a.Repo @("log", "-1", "--format=%ct", "--", "$($a.Nome).exe")).Trim()
        $codigoMudou = (RepoGit $servidor @("status", "--porcelain", "--", "Atualizador/atualizador.py")) -or ([long]$codigoCommit -gt [long]$exeCommit)
        if (-not $codigoMudou) { Write-Host "  Aviso: o código não mudou desde o último $($a.Nome).exe publicado." -ForegroundColor Yellow }
    }
    Write-Host ("  $(Split-Path $a.Repo -Leaf): $($a.Nome).exe" + $(if ($a.Repo -eq $servidor -and (RepoGit $servidor @("status", "--porcelain", "--", "Atualizador"))) { " + alterações em Atualizador\" } else { "" }))
}
if ($SemPush) { Write-Host "`n(-SemPush: nada foi enviado ao GitHub.)"; }
elseif ((Read-Host "`nCommitar e enviar para os dois repositórios? [s/N]") -match '^(s|sim|y)$') {
    foreach ($a in $alvos) {
        Copy-Item $a.Exe (Join-Path $a.Repo "$($a.Nome).exe") -Force -ErrorAction Stop
        RepoGit $a.Repo @("add", "$($a.Nome).exe") | Out-Null
        if ($a.Repo -eq $servidor) { RepoGit $servidor @("add", "Atualizador") | Out-Null }
        $mudou = RepoGit $a.Repo @("status", "--porcelain")
        if (-not $mudou) { Write-Host "  $(Split-Path $a.Repo -Leaf): nada a commitar."; continue }
        RepoGit $a.Repo @("commit", "-q", "-m", "Atualizador $versao`: recompilado") | Out-Null
        RepoGit $a.Repo @("push", "-q", "origin", "main") | Out-Null
        Write-Host "  $(Split-Path $a.Repo -Leaf): enviado." -ForegroundColor Green
    }
} else { Write-Host "Cancelado: nada foi enviado. (Os .exe compilados estão em $saidaExe.)" }

# ---------------------------------------------------------------- 6. pacotes
Passo "Gerando os pacotes para distribuir"
New-Item -ItemType Directory $PastaPacotes -Force | Out-Null
$pacotes = @(
    @{ Zip = "TK1700_Servidor_Atualizador.zip"; Nome = "AtualizadorTK1700";  Repo = $servidor },
    @{ Zip = "TK1700_Modpack_Atualizador.zip";  Nome = "AtualizadorModpack"; Repo = $Modpack }
)
foreach ($p in $pacotes) {
    $stage = Join-Path $tmp ("pacote_" + $p.Nome)
    Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory $stage | Out-Null
    $exeOrigem = Join-Path $saidaExe "$($p.Nome).exe"
    Copy-Item $exeOrigem $stage
    Copy-Item (Join-Path $p.Repo "DESFAZER_ULTIMA_ATUALIZACAO.bat") $stage -ErrorAction Stop
    Copy-Item (Join-Path $p.Repo "LEIA-ME_ATUALIZADOR.txt") (Join-Path $stage "LEIA-ME.txt") -ErrorAction Stop
    $zip = Join-Path $PastaPacotes $p.Zip
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    Compress-Archive -Path (Join-Path $stage "*") -DestinationPath $zip -ErrorAction Stop
    Write-Host ("  {0} ({1:N1} MB)" -f $zip, ((Get-Item $zip).Length / 1MB))
}
Write-Host "`nPronto." -ForegroundColor Green
