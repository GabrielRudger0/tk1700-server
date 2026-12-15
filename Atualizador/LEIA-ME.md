# Atualizador do TK1700 (servidor e modpack)

Dois executáveis, mesmo código. O perfil é escolhido pelo nome do arquivo (ou por `--perfil servidor|modpack`):

| Programa | Repositório | Onde colocar |
|---|---|---|
| `AtualizadorTK1700.exe` (ícone azul) | `GabrielRudger0/tk1700-server` | pasta do servidor, ao lado do `run.bat` |
| `AtualizadorModpack.exe` (ícone laranja) | `GabrielRudger0/tk1700-modpack` | pasta do jogo/instância (onde fica `mods/`) |

Ambos comparam com o GitHub (ramo `main`) e baixam **só o que mudou**. O modpack mantém `mods/`, `config/`, `resourcepacks/` (e `kubejs/`, `defaultconfigs/` se existirem); não instala o Forge.

## Como usar
1. Desligue o servidor.
2. Copie o `AtualizadorTK1700.exe` para a pasta do servidor, **ao lado do `run.bat`**.
3. Dê dois cliques. Ele mostra o que mudou e pergunta antes de aplicar.
4. Ligue o servidor.

Opções (pelo terminal): `--simular` (só mostra), `--yes` (não pergunta), `--incluir-geracao`, `--remover-extras`, `--pasta <dir>`, `--sem-pausa`.

## O que ele atualiza
`mods/`, `config/`, `defaultconfigs/`, `kubejs/`, `Ferramentas/`, `libraries/` e os arquivos soltos (`run.bat`, `run.sh`, `sortear.bat`, `exportar.bat`, `log4j2_tk.xml`, `server-icon.png`, `README.md`).

## O que ele NUNCA altera
- **`world/`** (o repositório tem uma cópia do mundo; o atualizador a ignora).
- `server.properties`, `user_jvm_args.txt`, `ops.json`, `whitelist.json`, `eula.txt`: configuração de cada máquina. Só são criados se não existirem; se diferirem do repositório, ele avisa e mantém os seus.
- Logs, backups e mundos antigos.

## Versões (o que os jogadores recebem)
Cada liberação é uma **versão numerada** (`1.0`, `1.1`, `1.2`...), uma tag `vX.Y` no GitHub. O atualizador instala a versão mais nova **publicada**, nunca a `main` solta: um commit com defeito não chega a ninguém.

Para liberar (dentro de um clone do repositório, depois de testar):
```
.\lancar_versao.ps1 -Versao 1.3 -Notas "Tectonic 3.0.17", "Tradução pt-BR dos mods"
```
O script confere que não há nada pendente, grava `versao.txt` (número + notas), cria a tag `v1.3` e envia tudo. Os jogadores veem "Versão instalada: 1.2 -> disponível: 1.3" e as notas.

- **Use a mesma numeração no servidor e no modpack.** O atualizador compara com o outro repositório e avisa na tela se as versões forem diferentes ("o servidor está na 1.4, aqui ficará na 1.3"); é só aviso, não bloqueia.
- `--versao 1.2` instala exatamente aquela versão, inclusive uma mais antiga (avisa que é um retrocesso). Serve para voltar atrás se uma versão nova der problema.
- Enquanto não houver nenhuma tag, o programa tenta a branch `estavel` e depois a `main`, avisando. Com `--yes` ele para nesse caso (use `--canal main` para forçar). `--canal main` instala a `main` sem teste.
- `aviso.txt` (raiz do repositório, opcional): texto mostrado antes de aplicar uma nova versão. Use para avisos como "exige Forge 47.4.29".

## Proteções (o que impede dar errado)
- Recusa rodar em Downloads, Área de Trabalho, Documentos, pasta do usuário ou raiz do disco.
- Antes de baixar, confere espaço em disco e se algum arquivo está em uso (jogo/servidor aberto). Se estiver, nada é alterado.
- A troca é tudo-ou-nada: qualquer falha, Ctrl+C ou erro restaura os arquivos pelo backup. Se a janela for fechada ou faltar luz no meio, a próxima execução restaura sozinha.
- `--desfazer` volta a última atualização (restaura o que foi trocado/apagado e remove o que ela adicionou).
- Configs que o jogador editou aparecem marcadas "editado por você"; a versão dele vai para o backup.
- Uma instância por vez; limite do GitHub vira mensagem com a hora de voltar; erros inesperados vão para `atualizador.log` (mande esse arquivo a quem mantém).
- Testes: `python testes_atualizador.py` (25 testes, sem rede).

## Tirar um mod: removidos.txt
Para remover um mod de todo mundo, apague-o do repositório **e** anote-o no arquivo `removidos.txt` (raiz do repositório), no mesmo commit:

```
# um por linha; só o nome já vale como mods/<nome>
mods/exemplo-1.0.jar
jei-*.jar
```

- Funciona em qualquer máquina, mesmo na primeira execução do atualizador. O arquivo vai para o backup.
- `*` só vale no nome do arquivo (serve para trocar versão: `jei-*.jar`). Um arquivo que está no repositório nunca é apagado por esta lista.
- Só vale dentro das pastas gerenciadas (`mods/`, `config/`...); `world/`, `..` e curingas em pastas são ignorados.
- Mods que o jogador colocou e que não estão na lista continuam intactos (só aparecem como "extras").

## Mudanças que afetam a geração do mundo
Arquivos do Tectonic, clima (`temperaturebands`), Terralith, Continents e `worldgen` mudam o relevo. No meio do jogo isso cria degraus entre áreas velhas e novas. Por padrão ele **deixa de fora** e pergunta; use `--incluir-geracao` para aplicar. Em mundo novo não há problema.

## Segurança
- Só troca arquivos depois de baixar **todos** e conferir a assinatura (SHA-1) de cada um; se algo falhar, não mexe em nada.
- Antes de trocar ou apagar, copia os arquivos para `_backup_atualizador\<data>\` (guarda os 5 últimos).
- Recusa rodar com o servidor ligado.
- Mods que não estão no repositório são só listados; só são apagados se você confirmar (ou `--remover-extras`).
- A versão instalada fica em `.atualizador_tk1700.json`.

## Repositório privado
Se o repositório virar privado, coloque um token do GitHub (permissão de leitura) em `github_token.txt` ao lado do programa, ou na variável `GITHUB_TOKEN`.

## Gerar o .exe de novo
`construir_exe.bat` gera os dois .exe com ícone (precisa de Python 3.10+). Código em `atualizador.py`; ícones em `icones\gerar_icones.py`.

**Publicar uma nova versão do programa (um comando):** dentro do clone do servidor, `.\Atualizador\publicar_atualizador.ps1` (use `-Modpack <pasta>` se o clone do modpack não estiver ao lado). Ele confere os dois clones, roda os testes, compila os dois .exe, testa os executáveis, e, depois que você confirmar, commita e envia o .exe para a raiz de cada repositório e gera os dois .zip em `Downloads\TK1700_Pacotes`. Para qualquer falha ele para antes de publicar. `-SemPush` compila sem enviar nada.
