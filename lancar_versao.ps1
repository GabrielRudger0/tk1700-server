<#
Publica uma nova versão (tag vX.Y + versao.txt com as notas). É o que os jogadores passam a receber.
Rode DENTRO de um clone do repositório (tk1700-server ou tk1700-modpack), depois de testar.
Use a MESMA numeração nos dois repositórios: o atualizador avisa quando servidor e modpack divergem.

  .\lancar_versao.ps1 -Versao 1.3 -Notas "Tectonic 3.0.17", "Tradução pt-BR dos mods"   (ou: -Notas "Tectonic 3.0.17; Tradução pt-BR")
#>
param(
    [Parameter(Mandatory)][string]$Versao,
    [Parameter(Mandatory)][string[]]$Notas
)
$ErrorActionPreference = "Stop"
$Versao = $Versao.TrimStart("vV")
# cada nota numa linha: aceita vários valores ou um texto separado por ponto e vírgula
$Notas = @($Notas | ForEach-Object { $_ -split ';' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($Versao -notmatch '^\d+\.\d+$') { throw "Use o formato X.Y, por exemplo 1.3" }

git fetch origin --tags | Out-Null
if ((git status --porcelain)) { throw "Há alterações não commitadas. Commite (ou descarte) antes de lançar." }
if ((git rev-parse --abbrev-ref HEAD).Trim() -ne "main") { throw "Faça checkout da branch main antes de lançar." }
if ([int](git rev-list --count "HEAD..origin/main")) { throw "A main local está atrás do GitHub. Rode 'git pull' primeiro." }
if (git tag -l "v$Versao") { throw "A versão $Versao já existe. Escolha outro número." }

$ultima = git tag -l "v*" | Where-Object { $_ -match '^v\d+\.\d+$' } |
    Sort-Object { [version]($_.Substring(1)) } | Select-Object -Last 1
Write-Host ("Versão anterior : " + ($(if ($ultima) { $ultima } else { "(nenhuma)" })))
if ($ultima -and ([version]$Versao -le [version]$ultima.Substring(1))) {
    Write-Warning "Esta versão é menor ou igual à anterior ($ultima)."
}
Write-Host "Nova versão     : v$Versao"
Write-Host "Notas:"; $Notas | ForEach-Object { Write-Host "   $_" }
Write-Host "`nÚltimos commits que entram:"; git log --oneline -n 8
if ((Read-Host "`nLançar v$Versao? [s/N]") -notmatch '^(s|sim|y)$') { Write-Host "Cancelado."; exit }

$texto = (@($Versao) + $Notas) -join "`n"
[IO.File]::WriteAllText((Join-Path (git rev-parse --show-toplevel) "versao.txt"), $texto + "`n", (New-Object Text.UTF8Encoding($false)))
git add versao.txt
git commit -m "Versão $Versao"
git tag -a "v$Versao" -m ("Versão $Versao`n`n" + ($Notas -join "`n"))
git push origin main
git push origin "v$Versao"
Write-Host "`nPronto: os jogadores passam a receber a versão $Versao."
