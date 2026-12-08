# exportar.ps1 - gera os pacotes do servidor e dos jogadores. Arquivo ASCII de proposito.
# Saida: ..\..\Exportar\servidor, ..\..\Exportar\jogadores e um .zip de cada.
# Leva o mundo, whitelist e ops (repositorio privado). Nao leva: logs, banco do LuckPerms, resultado do sorteio.
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding $false
$srv = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$saida = Join-Path (Split-Path $srv) 'Exportar'

$soCliente = '^embeddium'                          # nao vai no pacote do servidor
$soServidor = '^(LuckPerms|spark-|SimpleBackups)'  # nao vai no pacote dos jogadores

function Limpar([string]$pasta) {
  New-Item -ItemType Directory -Force -Path $pasta | Out-Null
  # preserva a pasta .git do repositorio
  Get-ChildItem -LiteralPath $pasta -Force | Where-Object { $_.Name -ne '.git' } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -Confirm:$false }
}
function Copiar([string]$rel, [string]$destino) {
  $de = Join-Path $srv $rel
  if (-not (Test-Path -LiteralPath $de)) { return }
  $para = Join-Path $destino $rel
  New-Item -ItemType Directory -Force -Path (Split-Path $para) | Out-Null
  Copy-Item -LiteralPath $de -Destination $para -Recurse -Force
}
function Gravar([string]$arquivo, [string]$texto) { [System.IO.File]::WriteAllText($arquivo, ($texto -replace "`r?`n", "`r`n"), $utf8) }

# ---------- servidor ----------
$pSrv = Join-Path $saida 'servidor'
Limpar $pSrv
New-Item -ItemType Directory -Force -Path (Join-Path $pSrv 'mods') | Out-Null
Get-ChildItem -LiteralPath (Join-Path $srv 'mods') -Filter *.jar | Where-Object { $_.Name -notmatch $soCliente } |
  ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $pSrv 'mods') }
foreach ($item in 'config', 'defaultconfigs', 'kubejs', 'Ferramentas', 'run.bat', 'run.sh', 'sortear.bat', 'exportar.bat', 'user_jvm_args.txt', 'server.properties', 'server-icon.png', 'Auxiliares', 'eula.txt', 'libraries', 'whitelist.json', 'ops.json', 'world') { Copiar $item $pSrv }
foreach ($lixo in 'config\luckperms\libs', 'config\luckperms\luckperms-h2-v2.mv.db', 'config\luckperms\contexts.json', 'Ferramentas\ultimo_sorteio.txt', 'kubejs\README.txt', 'world\session.lock', 'Auxiliares\OpenJDK25U-jdk_x64_windows_hotspot_25.0.5.1_2.msi') {
  $p = Join-Path $pSrv $lixo
  if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -Confirm:$false }
}
# run.bat portatil: usa o caminho deste PC se existir; senao, o Java do sistema
$linhaJava = Get-Content -LiteralPath (Join-Path $srv 'run.bat') | Where-Object { $_ -match 'win_args' } | Select-Object -First 1
$caminhoJava = [regex]::Match($linhaJava, '^\s*"([^"]+)"').Groups[1].Value
$forgeArgs = [regex]::Match($linhaJava, '@libraries\S+win_args\.txt').Value
Gravar (Join-Path $pSrv 'run.bat') ("@echo off`ncd /d `"%~dp0`"`nset `"JAVA_TK=$caminhoJava`"`nif not exist `"%JAVA_TK%`" set `"JAVA_TK=java`"`n`"%JAVA_TK%`" @user_jvm_args.txt $forgeArgs %*`npause`n")
Gravar (Join-Path $pSrv '.gitignore') @'
mundos_antigos/
logs/
crash-reports/
banned-*.json
usercache.json
usernamecache.json
config/luckperms/libs/
config/luckperms/*.db
Ferramentas/ultimo_sorteio.txt
# acima de 100 MB: o GitHub recusa (vao so no zip)
Auxiliares/*.msi
*.bak_*
'@
Gravar (Join-Path $pSrv '.gitattributes') "* -text`n*.jar binary`n"
Gravar (Join-Path $pSrv 'README.md') @'
# Totalen Krieg 1700 - servidor

Minecraft 1.20.1, Forge 47.4.29, Java 17.

## Instalar em outro computador
1. Instale o Java 17 (Temurin 17). O instalador vem no zip, em `Auxiliares`; no GitHub ele nao esta, baixe em [https://adoptium.net](https://adoptium.net/pt-BR/download?link=https%3A%2F%2Fgithub.com%2Fadoptium%2Ftemurin17-binaries%2Freleases%2Fdownload%2Fjdk-17.0.21.1%252B2%2FOpenJDK17U-jdk_x64_windows_hotspot_17.0.21.1_2.msi&vendor=Adoptium&checksum=28ef9ba7e252c9b16534694a070e0810fdcc7cdb26b72e7b1663c42f6453d45d)
2. A pasta `libraries` ja vem junto: nao precisa rodar o instalador do Forge.
3. O `run.bat` usa o Java instalado; se nao abrir, confira o caminho do Java nele.
4. O `eula.txt` ja vem aceito. Ao rodar o servidor voce concorda com o EULA da Mojang: https://aka.ms/MinecraftEULA
5. O mundo atual vem junto. Para um mapa novo: `sortear.bat`, ligar pelo `run.bat`, Done, `stop`, `sortear.bat` de novo.
6. `whitelist.json` e `ops.json` vem junto. Para novos jogadores: `whitelist add <nick>`.

Memoria em `user_jvm_args.txt`.

Repositorio privado: os arquivos .jar pertencem aos autores dos mods.
'@

# ---------- jogadores ----------
$pCli = Join-Path $saida 'jogadores'
Limpar $pCli
New-Item -ItemType Directory -Force -Path (Join-Path $pCli 'mods'), (Join-Path $pCli 'config') | Out-Null
Get-ChildItem -LiteralPath (Join-Path $srv 'mods') -Filter *.jar | Where-Object { $_.Name -notmatch $soServidor } |
  ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $pCli 'mods') }
Copy-Item -LiteralPath (Join-Path $srv 'config\inventory_lock-common.toml') -Destination (Join-Path $pCli 'config')
# instaladores (o .msi do Java passa de 100 MB: vai so no zip)
New-Item -ItemType Directory -Force -Path (Join-Path $pCli 'Auxiliares') | Out-Null
Get-ChildItem -LiteralPath (Join-Path $srv 'Auxiliares') -File | Where-Object { $_.Name -notmatch 'OpenJDK25' } |
  ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $pCli 'Auxiliares') }
Gravar (Join-Path $pCli '.gitignore') "Auxiliares/*.msi`n"
Gravar (Join-Path $pCli '.gitattributes') "* -text`n*.jar binary`n"
Gravar (Join-Path $pCli 'README.md') @'
# Totalen Krieg 1700 - como entrar

1. No launcher oficial, abra o Minecraft 1.20.1 uma vez e feche.
2. Instale o Forge: abra `Auxiliares\forge-1.20.1-47.4.29-installer.jar`, marque "Install client" e confirme. Se o arquivo nao abrir, instale antes o Java 17 (no zip esta em `Auxiliares`; pelo GitHub, baixe o Temurin 17 em [https://adoptium.net).](https://adoptium.net/pt-BR/download?link=https%3A%2F%2Fgithub.com%2Fadoptium%2Ftemurin17-binaries%2Freleases%2Fdownload%2Fjdk-17.0.21.1%252B2%2FOpenJDK17U-jdk_x64_windows_hotspot_17.0.21.1_2.msi&vendor=Adoptium&checksum=28ef9ba7e252c9b16534694a070e0810fdcc7cdb26b72e7b1663c42f6453d45d)
3. Aperte Windows+R, digite `%appdata%\.minecraft` e abra.
4. Copie para dentro de `.minecraft` as pastas `mods` e `config` deste pacote.
5. No launcher: Instalacoes > perfil do Forge > Mais opcoes. Em "Argumentos da JVM", use -Xmx4G (3G se o PC tiver 8 GB).
6. Envie seu nick para entrar na lista de acesso e peca o endereco do servidor.
7. Na primeira entrada, esteja com a mao vazia.
'@

# ---------- zips ----------
foreach ($nome in 'servidor', 'jogadores') {
  $zip = Join-Path $saida "TotalenKrieg1700_$nome.zip"
  if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force -Confirm:$false }
  $itens = Get-ChildItem -LiteralPath (Join-Path $saida $nome) -Force | Where-Object { $_.Name -ne '.git' } | ForEach-Object { $_.FullName }
  Compress-Archive -LiteralPath $itens -DestinationPath $zip
  Write-Host ("{0}: {1:N0} MB, {2} mods" -f $zip, ((Get-Item -LiteralPath $zip).Length / 1MB), @(Get-ChildItem -LiteralPath (Join-Path $saida "$nome\mods") -Filter *.jar).Count)
}
Write-Host "Pronto."
