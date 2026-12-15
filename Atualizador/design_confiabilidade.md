# Atualizadores: confiabilidade (A + C) — design curto

**Objetivo:** quem rodar o atualizador (servidor ou modpack) não pode ter nada de errado. Não-objetivos: janela gráfica, assinatura de código, instalar o Forge.

## A. Blindagem do programa
| Risco | Resposta |
|---|---|
| Rodar na pasta errada (Downloads, Desktop, raiz do disco...) | Recusa e diz onde colocar |
| Jogo/servidor aberto (arquivo travado) | Teste de trava ANTES de baixar; nada é alterado |
| Pouco espaço em disco | Confere (download + backup + folga) antes |
| Falha ou Ctrl+C no meio da troca | Restaura sozinho a partir do backup (tudo ou nada) |
| Queda de luz/janela fechada no meio | Marca "pendente"; na próxima execução restaura antes de qualquer coisa |
| Dois atualizadores ao mesmo tempo | Trava de instância |
| Limite de consultas do GitHub | Mensagem com a hora em que libera |
| Caminho longo demais (Windows) | Avisa antes |
| Erro inesperado | Mensagem simples + detalhes em `atualizador.log` |
| Config editada pelo jogador | Marcada na lista ("editado por você"); cópia no backup |
| Update exige algo (ex.: Forge novo) | `aviso.txt` opcional no repositório é mostrado antes de aplicar |
| Quero voltar atrás | `--desfazer` restaura o último backup |

## C. Canal estável = versões numeradas
O programa instala a tag `vX.Y` mais alta, não a `main`. Só chega ao jogador o que o mantenedor lançou (`lancar_versao.ps1`, que também grava `versao.txt` com as notas). Sem tags: branch `estavel`, depois `main` com aviso (`--yes` aborta). `--versao X.Y` instala uma versão específica; `--canal main` força a main. Numeração simples (X.Y), igual nos dois repositórios; o atualizador avisa quando servidor e modpack estão em versões diferentes.

## Decisões minhas (não ditas pelo usuário)
- `aviso.txt` e o ícone "editado por você" são extras baratos que respondem a riscos da lista.
- O desfazer manual restaura arquivos substituídos/removidos e apaga os novos; mundos nunca entram.
