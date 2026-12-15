"""Atualizador do TK1700 (servidor e modpack).

Compara os arquivos da pasta com o repositório no GitHub e baixa só o que mudou.
Nunca toca nos mundos (world/, saves/), nos jogadores (ops, whitelist) nem na configuração local
(server.properties, user_jvm_args.txt). Faz backup de tudo que for trocado ou apagado.

Dois perfis, escolhidos pelo nome do programa (ou por --perfil):
    AtualizadorTK1700.exe          -> servidor  (repositório tk1700-server)
    AtualizadorModpack.exe         -> modpack   (repositório tk1700-modpack)

Uso (dentro da pasta do servidor ao lado do run.bat, ou da pasta do jogo/instância):
    AtualizadorTK1700.exe                 mostra o que mudou e pergunta antes de aplicar
    AtualizadorTK1700.exe --simular       só mostra, não altera nada
    AtualizadorTK1700.exe --yes           aplica sem perguntar (as mudanças de geração do mundo ficam de fora)
    AtualizadorTK1700.exe --pasta D:\\servidor

removidos.txt (opcional, na raiz do repositório): lista de arquivos a apagar em todas as máquinas,
um por linha, ex.: mods/exemplo-1.0.jar   (aceita * no nome do arquivo; linhas com # são comentário).
"""
import argparse
import concurrent.futures
import datetime
import fnmatch
import hashlib
import json
import os
import shutil
import glob
import re
import socket
import stat
import subprocess
import time
import sys
import traceback
import urllib.error
import urllib.parse
import urllib.request

VERSAO = "1.3.1"
ARQ_VERSAO = "versao.txt"
ARQ_REMOVIDOS = "removidos.txt"
ARQ_AVISO = "aviso.txt"
ARQ_PENDENTE = ".atualizador_pendente.json"
ARQ_LOG = "atualizador.log"
PORTA_TRAVA = 47315
FOLGA_DISCO = 200 * 1024 * 1024
PASTA_BACKUP = "_backup_atualizador"
PASTA_TEMP = "_atualizador_tmp"
BACKUPS_MANTIDOS = 5

# perfis: o que cada versão do programa mantém em dia
PERFIS = {
    "servidor": {
        "titulo": "Atualizador do servidor TK1700",
        "alvo": "servidor",
        "repo": "GabrielRudger0/tk1700-server",
        "manifesto": ".atualizador_tk1700.json",
        "pastas": ("mods/", "config/", "defaultconfigs/", "kubejs/", "Ferramentas/", "libraries/"),
        "raiz": {"run.bat", "run.sh", "sortear.bat", "exportar.bat", "log4j2_tk.xml", "server-icon.png", "README.md"},
        # arquivos que cada máquina ajusta: nunca sobrescritos (só criados se não existirem)
        "protegidos": {"server.properties", "user_jvm_args.txt", "ops.json", "whitelist.json", "eula.txt"},
        "checar_porta": True,
        "marcas_pasta": ("mods", "run.bat"),
        "outro_repo": "GabrielRudger0/tk1700-modpack",
        "outro_nome": "modpack",
    },
    "modpack": {
        "titulo": "Atualizador do modpack TK1700",
        "alvo": "jogo",
        "repo": "GabrielRudger0/tk1700-modpack",
        "manifesto": ".atualizador_modpack.json",
        "pastas": ("mods/", "config/", "defaultconfigs/", "kubejs/", "resourcepacks/"),
        "raiz": set(),
        "protegidos": set(),
        "checar_porta": False,
        "marcas_pasta": ("mods", "config", "options.txt", "saves", "launcher_profiles.json"),
        "outro_repo": "GabrielRudger0/tk1700-server",
        "outro_nome": "servidor",
        # no modpack os mods de geração têm de ser iguais aos do servidor para conseguir entrar; o relevo é do servidor
        "geracao_padrao": True,
    },
}
REPO = ARQ_MANIFESTO = PASTAS = RAIZ = PROTEGIDOS = PERFIL = None


def usar_perfil(nome):
    global REPO, ARQ_MANIFESTO, PASTAS, RAIZ, PROTEGIDOS, PERFIL
    PERFIL = PERFIS[nome]
    REPO = PERFIL["repo"]
    ARQ_MANIFESTO = PERFIL["manifesto"]
    PASTAS = PERFIL["pastas"]
    RAIZ = PERFIL["raiz"]
    PROTEGIDOS = PERFIL["protegidos"]


def perfil_pelo_nome_do_programa():
    nome = os.path.basename(sys.executable if getattr(sys, "frozen", False) else sys.argv[0]).lower()
    return "modpack" if "modpack" in nome else "servidor"


# mudar isto no meio do jogo cria "degraus" no relevo entre chunks velhos e novos
GERACAO = (
    "config/tectonic*", "config/*continents*", "config/temperaturebands*", "config/*terralith*",
    "kubejs/data/*/worldgen/*", "kubejs/data/*/dimension/*",
    "mods/*terralith*", "mods/*tectonic*", "mods/*continents*", "mods/*moredensityfunctions*",
    "mods/*lithostitched*", "mods/*temperaturebands*", "mods/*mysterious_mountain*",
)


# ------------------------------------------------------------------ utilidades
_log = None


def saida(txt=""):
    print(txt, flush=True)
    if _log:
        try:
            _log.write(txt + "\n")
            _log.flush()
        except OSError:
            pass


def abrir_log(raiz):
    global _log
    caminho = os.path.join(raiz, ARQ_LOG)
    try:
        if os.path.isfile(caminho) and os.path.getsize(caminho) > 1_000_000:
            os.remove(caminho)
        _log = open(caminho, "a", encoding="utf-8")
        _log.write("\n=== " + datetime.datetime.now().isoformat(timespec="seconds") + " ===\n")
    except OSError:
        _log = None


def fatal(msg, codigo=1):
    saida("\nERRO: " + msg)
    pausa()
    sys.exit(codigo)


_sem_pausa = False


def pausa():
    if not _sem_pausa and sys.stdin and sys.stdin.isatty():
        try:
            input("\nPressione Enter para fechar...")
        except EOFError:
            pass


def perguntar(texto, padrao_sim=False):
    sufixo = " [S/n] " if padrao_sim else " [s/N] "
    try:
        r = input(texto + sufixo).strip().lower()
    except EOFError:
        return padrao_sim
    if not r:
        return padrao_sim
    return r in ("s", "sim", "y", "yes")


def tamanho_legivel(n):
    for un in ("B", "KB", "MB", "GB"):
        if n < 1024 or un == "GB":
            return f"{n:.0f} {un}" if un == "B" else f"{n:.1f} {un}"
        n /= 1024


def caminho_local(raiz, rel):
    return os.path.join(raiz, *rel.split("/"))


def sha_blob(dados):
    h = hashlib.sha1()
    h.update(b"blob %d\0" % len(dados))
    h.update(dados)
    return h.hexdigest()


def sha_arquivo(caminho):
    """SHA-1 no formato de objeto do git (o mesmo que o GitHub informa)."""
    tam = os.path.getsize(caminho)
    h = hashlib.sha1()
    h.update(b"blob %d\0" % tam)
    with open(caminho, "rb") as f:
        while True:
            bloco = f.read(1 << 20)
            if not bloco:
                break
            h.update(bloco)
    return h.hexdigest()


def sha_igual(caminho, sha_remoto, tamanho_remoto):
    """Compara com o GitHub, tolerando diferença só de quebra de linha (CRLF x LF) em arquivos pequenos."""
    try:
        if sha_arquivo(caminho) == sha_remoto:
            return True
        if os.path.getsize(caminho) < 4_000_000:
            with open(caminho, "rb") as f:
                dados = f.read()
            if b"\0" not in dados[:8000]:  # parece texto
                return sha_blob(dados.replace(b"\r\n", b"\n")) == sha_remoto
    except OSError:
        pass
    return False


def combina(rel, padroes):
    r = rel.lower()
    return any(fnmatch.fnmatch(r, p) for p in padroes)


# ------------------------------------------------------------------ GitHub
def cabecalhos():
    h = {"User-Agent": "AtualizadorTK1700/" + VERSAO, "Accept": "application/vnd.github+json"}
    token = os.environ.get("GITHUB_TOKEN", "").strip()
    if not token:
        for base in (os.path.dirname(os.path.abspath(sys.argv[0])), os.getcwd()):
            p = os.path.join(base, "github_token.txt")
            if os.path.isfile(p):
                with open(p, encoding="utf-8-sig") as f:
                    token = f.read().strip()
                break
    if token:
        h["Authorization"] = "Bearer " + token
    return h


def api(caminho, tolerar_404=False, quieto=False):
    """quieto=True: consulta opcional; qualquer erro devolve None sem mensagem nem pausa."""
    req = urllib.request.Request("https://api.github.com" + caminho, headers=cabecalhos())
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.load(r)
    except (urllib.error.URLError, TimeoutError, OSError, ValueError) as e0:
        if quieto:
            return None
        e = e0
        if not isinstance(e, urllib.error.HTTPError):
            fatal(f"Sem conexão com o GitHub: {e}")
        if e.code == 403 and e.headers.get("X-RateLimit-Remaining") == "0":
            quando = ""
            try:
                quando = " (volta às " + datetime.datetime.fromtimestamp(
                    int(e.headers["X-RateLimit-Reset"])).strftime("%H:%M") + ")"
            except (KeyError, ValueError, TypeError):
                pass
            fatal("O GitHub limitou as consultas desta internet por uma hora" + quando +
                  ". Tente de novo depois. Nada foi alterado nos seus arquivos.")
        if e.code == 403:
            fatal("O GitHub recusou o acesso (limite de consultas por hora ou repositório privado). "
                  "Tente de novo mais tarde, ou coloque um token em github_token.txt ao lado do programa.")
        if e.code in (404, 422) and tolerar_404:
            return None
        if e.code == 404:
            fatal("Repositório não encontrado. Se ele for privado, coloque um token em github_token.txt.")
        fatal(f"Falha ao falar com o GitHub (HTTP {e.code}).")
    except (urllib.error.URLError, TimeoutError, OSError) as e:
        fatal(f"Sem conexão com o GitHub: {e}")


def url_raw(commit, rel):
    return f"https://raw.githubusercontent.com/{REPO}/{commit}/" + "/".join(
        urllib.parse.quote(p) for p in rel.split("/"))


def baixar(commit, rel, destino, sha_esperado):
    os.makedirs(os.path.dirname(destino), exist_ok=True)
    req = urllib.request.Request(url_raw(commit, rel), headers=cabecalhos())
    ultimo = None
    for tentativa in range(3):
        try:
            with urllib.request.urlopen(req, timeout=120) as r, open(destino, "wb") as f:
                shutil.copyfileobj(r, f, 1 << 20)
            if sha_arquivo(destino) != sha_esperado:
                raise IOError("o arquivo baixado não confere com o do GitHub")
            return None
        except Exception as e:  # noqa: BLE001 - qualquer falha de rede/disco entra na nova tentativa
            ultimo = e
            time.sleep(1.5 * (tentativa + 1))
    return f"{rel}: {ultimo}"


# ------------------------------------------------------------------ servidor em uso
def esta_travado(p):
    """True se o arquivo existe e não pode ser renomeado (alguém o está usando)."""
    if not os.path.isfile(p):
        return False
    tmp = p + ".atualizador_chk"
    try:
        os.rename(p, tmp)
    except OSError:
        return True
    for i in range(6):
        try:
            os.rename(tmp, p)
            return False
        except OSError:
            time.sleep(0.3 * (i + 1))
    fatal(f"Não consegui devolver {tmp} ao nome original. Renomeie-o à mão para tirar '.atualizador_chk'.")


def limpar_restos_chk(raiz):
    """Se uma execução anterior morreu no meio do teste de arquivo em uso, devolve o nome original."""
    for pasta in list(PERFIL["pastas"]):
        for tmp in glob.glob(os.path.join(raiz, *pasta.strip("/").split("/"), "**", "*.atualizador_chk"), recursive=True):
            orig = tmp[:-len(".atualizador_chk")]
            try:
                if os.path.exists(orig):
                    os.remove(tmp)
                else:
                    os.rename(tmp, orig)
            except OSError:
                pass


def servidor_rodando(raiz):
    if PERFIL["checar_porta"]:
        for rel in ("logs/latest.log", "world/session.lock"):
            if esta_travado(caminho_local(raiz, rel)):
                return True
        porta = 25565
        try:
            for linha in open(os.path.join(raiz, "server.properties"), encoding="utf-8", errors="ignore"):
                if linha.startswith("server-port="):
                    porta = int(linha.split("=", 1)[1].strip())
        except (OSError, ValueError):
            pass
        try:
            with socket.create_connection(("127.0.0.1", porta), timeout=0.8):
                return True
        except OSError:
            pass
    try:
        norm = (os.path.normcase(os.path.abspath(raiz)).rstrip("\\/") + "\\").replace("'", "''")
        cmd = ("Get-CimInstance Win32_Process | Where-Object { $_.Name -match '^javaw?\\.exe$' -and "
               "$_.CommandLine -and $_.CommandLine.ToLower().Contains('" + norm.lower() + "') } | "
               "Select-Object -First 1 -ExpandProperty ProcessId")
        r = subprocess.run(["powershell", "-NoProfile", "-Command", cmd], capture_output=True, text=True, timeout=20)
        return bool(r.stdout.strip())
    except (OSError, subprocess.SubprocessError):
        return False


# ------------------------------------------------------------------ manifesto
def ler_manifesto(raiz):
    try:
        with open(os.path.join(raiz, ARQ_MANIFESTO), encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


CANAL_ATUAL = "estavel"
VERSAO_ATUAL = None  # rótulo da versão que está sendo instalada (ex.: "1.3")


def gravar_manifesto(raiz, commit, arquivos, parcial=False):
    dados = {"commit": commit, "canal": CANAL_ATUAL, "versao": VERSAO_ATUAL, "parcial": parcial,
             "data": datetime.datetime.now().isoformat(timespec="seconds"), "arquivos": arquivos}
    alvo = os.path.join(raiz, ARQ_MANIFESTO)
    with open(alvo + ".tmp", "w", encoding="utf-8") as f:
        json.dump(dados, f, indent=1, ensure_ascii=False)
    os.replace(alvo + ".tmp", alvo)


# ------------------------------------------------------------------ versões (tags v1.0, v1.1, ...)
def chave_versao(numero):
    a, b = numero.split(".")
    return int(a), int(b)


def versoes_publicadas(repo=None):
    """[(numero, commit)] das tags vX.Y do repositório, da mais nova para a mais antiga."""
    dados = api(f"/repos/{repo or REPO}/tags?per_page=100", quieto=True) or []
    achadas = []
    for t in dados:
        m = re.fullmatch(r"v(\d+\.\d+)", str(t.get("name", "")))
        if m:
            achadas.append((m.group(1), t["commit"]["sha"]))
    return sorted(achadas, key=lambda x: chave_versao(x[0]), reverse=True)


def ler_versao_txt(texto):
    """versao.txt: primeira linha = número da versão; o resto = notas para os jogadores."""
    if not texto or not texto.strip():
        return None, []
    linhas = texto.strip().splitlines()
    numero = linhas[0].strip().lstrip("vV\ufeff")
    if not re.fullmatch(r"\d+\.\d+", numero):
        return None, [l for l in linhas if l.strip()]
    return numero, [l.rstrip() for l in linhas[1:] if l.strip()]


def avisar_compatibilidade(minha_versao):
    """Servidor e modpack precisam estar na mesma versão para jogar juntos."""
    if not minha_versao:
        return
    pub = versoes_publicadas(PERFIL["outro_repo"])
    if not pub:
        return
    outra = pub[0][0]
    nome = PERFIL["outro_nome"]
    if outra == minha_versao:
        saida(f"Compatível: o {nome} também está na versão {outra}.")
    else:
        saida(f"\nATENÇÃO: o {nome} está na versão {outra}, mas aqui ficará na {minha_versao}. "
              "As duas precisam ser iguais para jogar juntos. "
              + ("Se o modpack mudou, aguarde a versão do servidor (ou avise o administrador)."
                 if PERFIL["alvo"] == "jogo" else "Atualize também o modpack dos jogadores."))


# ------------------------------------------------------------------ planejamento
def classificar(rel):
    """'gerenciado', 'protegido' ou None (ignorar)."""
    if rel in PROTEGIDOS:
        return "protegido"
    if rel in RAIZ or rel.startswith(PASTAS):
        return "gerenciado"
    return None


def interpretar_removidos(texto):
    """Lê o removidos.txt: um caminho por linha ('mods/x.jar'); só nome vira 'mods/nome'; # comenta."""
    padroes = []
    for linha in texto.splitlines():
        linha = linha.strip().lstrip("\ufeff")
        if not linha or linha.startswith("#"):
            continue
        linha = linha.replace("\\", "/").lstrip("/")
        if "/" not in linha:
            linha = "mods/" + linha
        partes = linha.split("/")
        # só dentro das pastas gerenciadas, sem sair delas e sem curinga no caminho das pastas
        if ".." in partes or not linha.startswith(PASTAS) or any("*" in p or "?" in p for p in partes[:-1]):
            continue
        padroes.append(linha)
    return padroes


def expandir_removidos(raiz, padroes):
    achados = []
    for pad in padroes:
        pasta_rel, _, nome = pad.rpartition("/")
        pasta = caminho_local(raiz, pasta_rel)
        if not os.path.isdir(pasta):
            continue
        try:
            nomes = os.listdir(pasta)
        except OSError:
            continue
        for n in nomes:
            if fnmatch.fnmatch(n.lower(), nome.lower()) and os.path.isfile(os.path.join(pasta, n)):
                achados.append(pasta_rel + "/" + n)
    return achados


def texto_do_repo(commit, arvore, nome):
    """Conteúdo de um arquivo pequeno da raiz do repositório, ou None se não existir."""
    for e in arvore:
        if e["type"] == "blob" and e["path"] == nome:
            try:
                req = urllib.request.Request(url_raw(commit, nome), headers=cabecalhos())
                with urllib.request.urlopen(req, timeout=60) as r:
                    return r.read().decode("utf-8", errors="replace")
            except (urllib.error.URLError, TimeoutError, OSError):
                saida(f"Aviso: não consegui ler o {nome}; ele será ignorado desta vez.")
    return None


def ler_lista_removidos(commit, arvore):
    txt = texto_do_repo(commit, arvore, ARQ_REMOVIDOS)
    return interpretar_removidos(txt) if txt else []


def planejar(raiz, arvore, manifesto, lista_removidos=()):
    novos, alterados, protegidos_dif, iguais = [], [], [], 0
    remoto_gerenciado = {}
    for e in arvore:
        if e["type"] != "blob":
            continue
        rel = e["path"]
        tipo = classificar(rel)
        if tipo is None:
            continue
        item = {"rel": rel, "sha": e["sha"], "tam": e.get("size", 0), "geracao": combina(rel, GERACAO)}
        local = caminho_local(raiz, rel)
        existe = os.path.isfile(local)
        if tipo == "protegido":
            if not existe:
                novos.append(item)
            elif not sha_igual(local, e["sha"], item["tam"]):
                protegidos_dif.append(rel)
            continue
        remoto_gerenciado[rel] = item
        if not existe:
            novos.append(item)
        elif sha_igual(local, e["sha"], item["tam"]):
            iguais += 1
        else:
            antigo = manifesto.get("arquivos", {}).get(rel)
            item["editado"] = bool(antigo) and not sha_igual(local, antigo, item["tam"])
            alterados.append(item)

    # (comparações por minúsculas: o Windows não diferencia maiúsculas de minúsculas)
    remoto_baixo = {r.lower() for r in remoto_gerenciado}
    # removidos do repositório desde a última atualização (só os que o atualizador instalou)
    removidos = []
    for rel in manifesto.get("arquivos", {}):
        if (classificar(rel) == "gerenciado" and rel.lower() not in remoto_baixo
                and os.path.isfile(caminho_local(raiz, rel))):
            removidos.append({"rel": rel, "geracao": combina(rel, GERACAO)})

    # arquivos que a lista removidos.txt manda apagar (vale em qualquer máquina, com ou sem manifesto)
    ja = {r["rel"] for r in removidos}
    for rel in expandir_removidos(raiz, lista_removidos):
        if rel.lower() not in remoto_baixo and rel not in ja:
            removidos.append({"rel": rel, "geracao": combina(rel, GERACAO), "lista": True})
            ja.add(rel)

    # jars em mods/ que não estão no repositório nem foram instalados por nós
    extras = []
    pasta_mods = os.path.join(raiz, "mods")
    if os.path.isdir(pasta_mods):
        conhecidos = {r.lower() for r in remoto_gerenciado} | {r.lower() for r in manifesto.get("arquivos", {})}
        for nome in sorted(os.listdir(pasta_mods)):
            rel = "mods/" + nome
            if nome.lower().endswith(".jar") and rel.lower() not in conhecidos and rel not in ja:
                extras.append({"rel": rel, "geracao": combina(rel, GERACAO)})
    return novos, alterados, removidos, extras, protegidos_dif, iguais, remoto_gerenciado


def mostrar(titulo, itens, limite=30, tamanho=True):
    if not itens:
        return
    saida(f"\n{titulo} ({len(itens)})")
    for it in itens[:limite]:
        marca = "  [geração do mundo]" if it.get("geracao") else ""
        if it.get("editado"):
            marca += "  [editado por você: sua versão vai para o backup]"
        extra = f"  ({tamanho_legivel(it['tam'])})" if tamanho and it.get("tam") else ""
        saida(f"   - {it['rel']}{extra}{marca}")
    if len(itens) > limite:
        saida(f"   ... e mais {len(itens) - limite}")


def novidades(manifesto, commit_novo):
    try:
        antigo = manifesto.get("commit")
        if antigo and antigo != commit_novo:
            d = api(f"/repos/{REPO}/compare/{antigo}...{commit_novo}", quieto=True)
            msgs = [c["commit"]["message"].splitlines()[0] for c in (d or {}).get("commits", [])]
        elif not antigo:
            d = api(f"/repos/{REPO}/commits?sha={commit_novo}&per_page=5", quieto=True)
            msgs = [c["commit"]["message"].splitlines()[0] for c in (d or [])]
        else:
            msgs = []
        return list(reversed(msgs)) if antigo else msgs
    except (SystemExit, KeyError, TypeError, AttributeError):
        return []


def duplicados_provaveis(extras, a_baixar):
    """Extras (versão antiga do jogador) com o mesmo nome-base de um mod que vai ser instalado."""
    def base(nome):
        return re.split(r"[-_ +]v?\d", nome.rsplit("/", 1)[-1].lower(), maxsplit=1)[0]
    novos = {base(i["rel"]) for i in a_baixar if i["rel"].startswith("mods/") and i["rel"].lower().endswith(".jar")}
    return [e for e in extras if len(base(e["rel"])) >= 3 and base(e["rel"]) in novos]


# ------------------------------------------------------------------ proteções
_trava = None


def travar_instancia():
    global _trava
    s = socket.socket()
    try:
        s.bind(("127.0.0.1", PORTA_TRAVA))
    except OSError as e:
        if getattr(e, "winerror", None) == 10048 or e.errno in (98, 48):  # porta já em uso
            fatal("Já existe outro atualizador rodando. Feche-o e tente de novo.")
        return  # outro problema com a porta (ex.: reservada pelo Windows): segue sem a trava
    _trava = s


def pasta_suspeita(raiz):
    """Pastas onde o programa não deve atualizar nada (provavelmente foi aberto no lugar errado)."""
    r = os.path.normcase(os.path.abspath(raiz)).rstrip("\\/")
    if not r or os.path.dirname(r) == r:  # raiz de disco
        return True
    casa = os.path.normcase(os.path.expanduser("~"))
    ruins = {casa}
    bases = [casa] + [os.path.normcase(d) for d in glob.glob(os.path.join(casa, "OneDrive*")) if os.path.isdir(d)]
    for b in bases:
        ruins.add(b)
        for n in ("Downloads", "Desktop", "Documents", "Área de Trabalho", "Documentos", "Imagens", "Pictures"):
            ruins.add(os.path.normcase(os.path.join(b, n)))
    for v in ("WINDIR", "SystemRoot", "ProgramFiles", "ProgramFiles(x86)", "ProgramData"):
        if os.environ.get(v):
            ruins.add(os.path.normcase(os.path.abspath(os.environ[v])).rstrip("\\/"))
    return r in ruins


def checar_espaco(raiz, a_baixar, a_remover):
    precisa = sum(i["tam"] for i in a_baixar) + FOLGA_DISCO
    for rel in [i["rel"] for i in a_baixar] + [r["rel"] for r in a_remover]:
        p = caminho_local(raiz, rel)
        if os.path.isfile(p):
            precisa += os.path.getsize(p)  # cópia no backup
    livre = shutil.disk_usage(raiz).free
    if livre < precisa:
        fatal(f"Pouco espaço no disco: preciso de uns {tamanho_legivel(precisa)} livres "
              f"(download + backup) e há {tamanho_legivel(livre)}. Libere espaço e tente de novo. Nada foi alterado.")


def checar_arquivos(raiz, rels):
    """Antes de baixar: acha arquivos travados (jogo/servidor aberto) e caminhos longos demais."""
    em_uso, longos = [], []
    for rel in rels:
        p = caminho_local(raiz, rel)
        # o backup (_backup_atualizador\\AAAAMMDD_HHMMSS\\) acrescenta ~36 caracteres ao caminho
        if len(p) + 40 > 255:
            longos.append(rel)
        elif esta_travado(p):
            em_uso.append(rel)
    if longos:
        fatal("Alguns caminhos ficariam longos demais para o Windows. "
              "Coloque a pasta mais perto da raiz do disco (ex.: C:\\TK1700). Exemplo: " + longos[0])
    if em_uso:
        saida("\nEstes arquivos estão em uso (o jogo ou o servidor está aberto?):")
        for r in em_uso[:10]:
            saida("   - " + r)
        fatal("Feche o jogo/servidor e rode de novo. Nada foi alterado.")


# ------------------------------------------------------------------ backup, volta e recuperação
def liberar(p):
    """Tira o 'somente leitura' (senão o Windows recusa trocar/apagar o arquivo)."""
    try:
        if os.path.exists(p):
            os.chmod(p, stat.S_IWRITE | stat.S_IREAD)
    except OSError:
        pass


def pastas_de_backup(raiz):
    pasta = os.path.join(raiz, PASTA_BACKUP)
    try:
        return sorted(d for d in os.listdir(pasta)
                      if os.path.isfile(os.path.join(pasta, d, "_info.json")) and not d.endswith("_restaurado"))
    except OSError:
        return []


def fazer_backup(raiz, substituir, remover, novos):
    """Copia o que vai ser trocado/apagado e anota em _info.json o que é preciso para voltar atrás."""
    carimbo = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
    base = os.path.join(raiz, PASTA_BACKUP, carimbo)
    os.makedirs(base, exist_ok=True)
    copiados = 0
    for rel in substituir + remover:
        origem = caminho_local(raiz, rel)
        destino = os.path.join(base, *rel.split("/"))
        os.makedirs(os.path.dirname(destino), exist_ok=True)
        shutil.copy2(origem, destino)
        copiados += 1
    man = os.path.join(raiz, ARQ_MANIFESTO)
    tinha = os.path.isfile(man)
    if tinha:
        shutil.copy2(man, os.path.join(base, "_manifesto.json"))
    with open(os.path.join(base, "_info.json"), "w", encoding="utf-8") as f:
        json.dump({"substituidos": substituir, "removidos": remover, "novos": novos, "tinha_manifesto": tinha}, f)
    pasta = os.path.join(raiz, PASTA_BACKUP)
    try:
        antigos = sorted(d for d in os.listdir(pasta) if os.path.isdir(os.path.join(pasta, d)))
        for d in antigos[:-BACKUPS_MANTIDOS]:
            shutil.rmtree(os.path.join(pasta, d), ignore_errors=True)
    except OSError:
        pass
    return base, copiados


def desfazer_backup(raiz, base):
    """Volta ao estado anterior à atualização que gerou este backup. Devolve a lista de erros."""
    with open(os.path.join(base, "_info.json"), encoding="utf-8") as f:
        info = json.load(f)
    erros = []
    for rel in info["substituidos"] + info["removidos"]:
        try:
            destino = caminho_local(raiz, rel)
            os.makedirs(os.path.dirname(destino), exist_ok=True)
            liberar(destino)
            shutil.copy2(os.path.join(base, *rel.split("/")), destino)
        except OSError as e:
            erros.append(f"{rel}: {e}")
    for rel in info["novos"]:
        if rel in PROTEGIDOS:  # server.properties, ops.json...: o dono já pode ter editado; nunca apagar
            continue
        p = caminho_local(raiz, rel)
        try:
            liberar(p)
            if os.path.isfile(p):
                os.remove(p)
        except OSError as e:
            erros.append(f"{rel}: {e}")
    man = os.path.join(raiz, ARQ_MANIFESTO)
    try:
        if info.get("tinha_manifesto"):
            shutil.copy2(os.path.join(base, "_manifesto.json"), man)
        elif os.path.isfile(man):
            os.remove(man)
    except OSError as e:
        erros.append(f"{ARQ_MANIFESTO}: {e}")
    return erros


def recuperar_pendente(raiz):
    """Se a última atualização foi interrompida no meio da troca, volta ao estado anterior."""
    marca = os.path.join(raiz, ARQ_PENDENTE)
    if not os.path.isfile(marca):
        return
    saida("\nA atualização anterior foi interrompida no meio. Restaurando o estado anterior...")
    try:
        with open(marca, encoding="utf-8") as f:
            base = os.path.join(raiz, PASTA_BACKUP, json.load(f)["carimbo"])
        if not os.path.isfile(os.path.join(base, "_info.json")):
            raise FileNotFoundError("backup não encontrado")
    except (OSError, ValueError, KeyError, TypeError):
        # marca ilegível ou backup sumido: não há como restaurar; apagar a marca para não travar o jogador para sempre
        saida("Aviso: não encontrei o backup dessa tentativa; sigo sem restaurar. Se o jogo falhar ao abrir, "
              "rode de novo o programa com --canal main --incluir-geracao para reinstalar tudo.")
        os.remove(marca)
        shutil.rmtree(os.path.join(raiz, PASTA_TEMP), ignore_errors=True)
        return
    erros = desfazer_backup(raiz, base)
    if erros:
        for e in erros[:10]:
            saida("   - " + e)
        fatal("Alguns arquivos não puderam ser restaurados (estão em uso?). Feche o jogo/servidor e rode de novo.")
    os.remove(marca)
    shutil.rmtree(os.path.join(raiz, PASTA_TEMP), ignore_errors=True)
    saida("Tudo restaurado. Vou continuar normalmente.")


def comando_desfazer(raiz, sem_perguntar):
    recuperar_pendente(raiz)  # uma troca interrompida é desfeita antes de qualquer outra coisa
    feitos = pastas_de_backup(raiz)
    if not feitos:
        fatal("Não há nenhum backup para restaurar.")
    nome = feitos[-1]
    base = os.path.join(raiz, PASTA_BACKUP, nome)
    quando = datetime.datetime.strptime(nome[:15], "%Y%m%d_%H%M%S").strftime("%d/%m/%Y %H:%M")
    if not sem_perguntar and not perguntar(f"Desfazer a atualização feita em {quando}? (volta os arquivos trocados/apagados "
                                           "e remove os que ela adicionou)"):
        saida("Cancelado. Nada foi alterado.")
        return 0
    with open(os.path.join(base, "_info.json"), encoding="utf-8") as f:
        info = json.load(f)
    checar_arquivos(raiz, info["substituidos"] + info["removidos"] + [r for r in info["novos"] if r not in PROTEGIDOS])
    erros = desfazer_backup(raiz, base)
    if erros:
        for e in erros[:10]:
            saida("   - " + e)
        fatal("Alguns arquivos não puderam ser restaurados (estão em uso?). Feche o jogo/servidor e tente de novo.")
    os.rename(base, base + "_restaurado")
    saida(f"Pronto! A atualização de {quando} foi desfeita.")
    return 0


# ------------------------------------------------------------------ aplicação
def aplicar(raiz, commit, a_baixar, a_remover, manifesto, remoto, parcial=False):
    """Tudo ou nada: baixa e confere tudo, faz backup e só então troca; qualquer falha restaura o backup."""
    temp = os.path.join(raiz, PASTA_TEMP)
    shutil.rmtree(temp, ignore_errors=True)
    total = sum(i["tam"] for i in a_baixar)
    saida(f"\nBaixando {len(a_baixar)} arquivo(s), {tamanho_legivel(total)}...")
    falhas, feitos = [], 0
    pool = concurrent.futures.ThreadPoolExecutor(max_workers=4)
    try:
        futuros = {pool.submit(baixar, commit, i["rel"], caminho_local(temp, i["rel"]), i["sha"]): i for i in a_baixar}
        for fut in concurrent.futures.as_completed(futuros):
            erro = fut.result()
            feitos += 1
            if erro:
                falhas.append(erro)
            if feitos % 10 == 0 or feitos == len(a_baixar):
                saida(f"   {feitos}/{len(a_baixar)}")
    except BaseException:  # Ctrl+C no download: cancela a fila e limpa
        pool.shutdown(wait=False, cancel_futures=True)
        shutil.rmtree(temp, ignore_errors=True)
        raise
    pool.shutdown()
    if falhas:
        shutil.rmtree(temp, ignore_errors=True)
        saida("\nNada foi alterado: alguns arquivos não puderam ser baixados:")
        for f in falhas[:10]:
            saida("   - " + f)
        fatal("Tente de novo. Nenhum arquivo foi mexido.")

    existe = lambda rel: os.path.isfile(caminho_local(raiz, rel))  # noqa: E731
    substituir = [i["rel"] for i in a_baixar if existe(i["rel"])]
    novos = [i["rel"] for i in a_baixar if not existe(i["rel"])]
    remover = [r["rel"] for r in a_remover if existe(r["rel"])]
    base, n = fazer_backup(raiz, substituir, remover, novos)
    saida(f"\nBackup de {n} arquivo(s) em: {base}")

    marca = os.path.join(raiz, ARQ_PENDENTE)
    with open(marca, "w", encoding="utf-8") as f:
        json.dump({"carimbo": os.path.basename(base)}, f)
        f.flush()
        os.fsync(f.fileno())
    erros = []
    try:
        for i in a_baixar:
            try:
                destino = caminho_local(raiz, i["rel"])
                os.makedirs(os.path.dirname(destino), exist_ok=True)
                liberar(destino)
                os.replace(caminho_local(temp, i["rel"]), destino)
            except OSError as e:
                erros.append(f"{i['rel']}: {e}")
                break
        if not erros:
            for rel in remover:
                try:
                    liberar(caminho_local(raiz, rel))
                    os.remove(caminho_local(raiz, rel))
                except OSError as e:
                    erros.append(f"{rel}: {e}")
                    break
    except BaseException:  # Ctrl+C ou qualquer imprevisto no meio da troca
        erros_volta = desfazer_backup(raiz, base)
        if erros_volta:
            saida("\nNão consegui restaurar tudo. Rode o programa de novo: ele tenta restaurar sozinho.")
            for e in erros_volta[:10]:
                saida("   - " + e)
        else:
            os.remove(marca)
            saida("\nInterrompido: os arquivos foram restaurados ao que eram.")
        shutil.rmtree(temp, ignore_errors=True)
        raise
    shutil.rmtree(temp, ignore_errors=True)
    if erros:
        erros_volta = desfazer_backup(raiz, base)
        if erros_volta:
            return erros + erros_volta, False  # marca fica: a próxima execução tenta de novo
        os.remove(marca)
        return erros, True

    # manifesto: estado final dos arquivos gerenciados que estão iguais ao GitHub
    novo = {}
    for rel, it in remoto.items():
        p = caminho_local(raiz, rel)
        if os.path.isfile(p) and sha_igual(p, it["sha"], it["tam"]):
            novo[rel] = it["sha"]
    apagados = set(remover)
    for rel, sha in manifesto.get("arquivos", {}).items():  # remoções adiadas continuam sendo oferecidas
        if rel not in novo and rel not in apagados and rel not in remoto and os.path.isfile(caminho_local(raiz, rel)):
            novo[rel] = sha
    gravar_manifesto(raiz, commit, novo, parcial)
    os.remove(marca)
    return [], False


# ------------------------------------------------------------------ principal
def principal():
    global _sem_pausa, CANAL_ATUAL, VERSAO_ATUAL
    ap = argparse.ArgumentParser(description="Atualizador do TK1700 (servidor e modpack)")
    ap.add_argument("--perfil", choices=sorted(PERFIS), default=None,
                    help="servidor ou modpack (padrão: pelo nome do programa)")
    ap.add_argument("--pasta", default=None, help="pasta a atualizar (padrão: onde está o programa)")
    ap.add_argument("--canal", choices=("estavel", "main"), default="estavel",
                    help="estavel = só o que o mantenedor liberou (padrão); main = o mais novo, sem teste")
    ap.add_argument("--versao", default=None, metavar="X.Y",
                    help="instala exatamente esta versão (ex.: 1.2), inclusive uma mais antiga")
    ap.add_argument("--simular", action="store_true", help="só mostra o que mudaria")
    ap.add_argument("--desfazer", action="store_true", help="restaura o backup da última atualização")
    ap.add_argument("--yes", "-y", action="store_true", help="não perguntar (deixa a geração do mundo de fora)")
    ap.add_argument("--incluir-geracao", action="store_true", help="aplica também mudanças que afetam a geração do mundo")
    ap.add_argument("--remover-extras", action="store_true", help="apaga mods que não estão no repositório")
    ap.add_argument("--sem-pausa", action="store_true", help="não esperar Enter no final")
    args = ap.parse_args()
    _sem_pausa = args.sem_pausa
    usar_perfil(args.perfil or perfil_pelo_nome_do_programa())
    alvo = PERFIL["alvo"]

    if os.name == "nt":
        os.system("chcp 65001 >nul")
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass

    if args.pasta:
        raiz = os.path.abspath(args.pasta)
    elif getattr(sys, "frozen", False):
        raiz = os.path.dirname(sys.executable)
    else:
        raiz = os.path.dirname(os.path.abspath(__file__))

    saida(f"=== {PERFIL['titulo']} v{VERSAO} ===")
    saida(f"Pasta: {raiz}")
    if pasta_suspeita(raiz):
        fatal("Este programa está numa pasta que não pode ser atualizada (Downloads, Área de Trabalho, "
              f"Documentos ou raiz do disco). Mova-o para a pasta do {alvo} (onde fica a pasta 'mods') e abra de novo.")
    if not any(os.path.exists(os.path.join(raiz, m)) for m in PERFIL["marcas_pasta"]):
        fatal("Esta não parece ser a pasta certa (não achei " + " nem ".join(f"'{m}'" for m in PERFIL["marcas_pasta"][:2])
              + "). Coloque o programa na pasta do " + alvo + " (onde fica a pasta 'mods'), ou use --pasta.")
    abrir_log(raiz)
    travar_instancia()
    limpar_restos_chk(raiz)

    if not args.simular and servidor_rodando(raiz):
        fatal(f"O {alvo} parece estar ligado. Feche-o antes de atualizar "
              "(ou use --simular só para ver o que mudou).")

    if args.desfazer:
        return comando_desfazer(raiz, args.yes)
    if not args.simular:
        recuperar_pendente(raiz)

    saida("\nConsultando o GitHub...")
    CANAL_ATUAL = args.canal
    numero = None  # número da versão (ex.: "1.2"), quando vem de uma tag
    if args.versao:
        numero = args.versao.strip().lstrip("vV")
        if not re.fullmatch(r"\d+\.\d+", numero):
            fatal("Use a versão no formato X.Y, por exemplo --versao 1.2.")
        ref = api(f"/repos/{REPO}/commits/v{numero}", tolerar_404=True)
        if ref is None:
            disp = ", ".join(n for n, _ in versoes_publicadas()[:10]) or "nenhuma ainda"
            fatal(f"A versão {numero} não existe. Versões publicadas: {disp}.")
        CANAL_ATUAL = "v" + numero
    elif args.canal == "main":
        ref = api(f"/repos/{REPO}/commits/main")
    else:
        pub = versoes_publicadas()
        if pub:
            numero, sha = pub[0]
            ref = {"sha": sha}
        else:
            ref = api(f"/repos/{REPO}/commits/estavel", tolerar_404=True)  # canal antigo (branch)
            if ref is None:
                if args.yes:
                    fatal("Ainda não há nenhuma versão publicada (tag vX.Y) neste repositório. Para não instalar algo "
                          "sem teste, o modo automático (--yes) para aqui. Use --canal main se for isso mesmo que você quer.")
                saida("Aviso: ainda não há versão publicada neste repositório; usando 'main' (sem teste).")
                CANAL_ATUAL = "main"
                ref = api(f"/repos/{REPO}/commits/main")
    commit = ref["sha"]
    arvore_d = api(f"/repos/{REPO}/git/trees/{commit}?recursive=1")
    if arvore_d.get("truncated"):
        fatal("A lista de arquivos do repositório veio incompleta. Avise quem mantém o modpack.")
    num_txt, notas = ler_versao_txt(texto_do_repo(commit, arvore_d["tree"], ARQ_VERSAO))
    if numero:
        rotulo = numero
    elif num_txt:
        rotulo = f"{num_txt} (main, sem teste)"
    else:
        rotulo = commit[:7]
    VERSAO_ATUAL = rotulo

    manifesto = ler_manifesto(raiz)
    inst = manifesto.get("versao") or (manifesto["commit"][:7] if manifesto.get("commit") else None)
    if manifesto.get("commit") == commit:
        saida(f"Versão instalada: {inst} (a mais recente).")
    elif inst:
        saida(f"Versão instalada: {inst}  ->  disponível: {rotulo}")
        try:
            if numero and re.fullmatch(r"\d+\.\d+", inst) and chave_versao(numero) < chave_versao(inst):
                saida("Atenção: isto volta para uma versão ANTERIOR à instalada.")
        except ValueError:
            pass
    else:
        saida(f"Primeira execução nesta pasta. Versão disponível: {rotulo}")
    avisar_compatibilidade(numero)

    saida("Comparando arquivos (pode levar alguns segundos)...")
    lista = ler_lista_removidos(commit, arvore_d["tree"])
    novos, alterados, removidos, extras, prot_dif, iguais, remoto = planejar(raiz, arvore_d["tree"], manifesto, lista)

    if notas and manifesto.get("commit") != commit:
        saida(f"\nNovidades da versão {rotulo}:")
        for m in notas[:20]:
            saida("   " + m)
    else:
        msgs = novidades(manifesto, commit)
        if msgs:
            saida("\nO que mudou:")
            for m in msgs[:15]:
                saida("   * " + m)
    aviso = texto_do_repo(commit, arvore_d["tree"], ARQ_AVISO)
    if aviso and aviso.strip() and (manifesto.get("commit") != commit or manifesto.get("parcial")):
        saida("\nAVISO DO MANTENEDOR:")
        for linha in aviso.strip().splitlines():
            saida("   " + linha)

    mostrar("Novos", novos)
    mostrar("Alterados", alterados)
    mostrar("Removidos do repositório", removidos, tamanho=False)
    mostrar("Mods extras (não estão no repositório)", extras, tamanho=False)
    if prot_dif:
        saida(f"\nMantidos como estão (configuração da sua máquina, diferem do repositório) ({len(prot_dif)}):")
        for p in prot_dif:
            saida("   - " + p)
    saida(f"\nJá atualizados: {iguais} arquivo(s).  Mundos (world/, saves/): nunca são alterados.")

    a_baixar = novos + alterados
    a_remover = list(removidos)
    geracao = [i for i in a_baixar + a_remover if i.get("geracao")]
    pulou = False
    if not a_baixar and not a_remover and not (extras and args.remover_extras):
        saida("\nTudo em dia. Nada a fazer.")
        if not args.simular and not manifesto.get("commit") == commit:
            gravar_manifesto(raiz, commit, {r: i["sha"] for r, i in remoto.items()
                                            if os.path.isfile(caminho_local(raiz, r))})
        pausa()
        return 0

    if args.simular:
        saida("\n(Simulação: nada foi alterado.)")
        pausa()
        return 0

    if geracao and not PERFIL.get("geracao_padrao"):
        saida("\nATENÇÃO: há mudanças que afetam a GERAÇÃO DO MUNDO "
              f"({len(geracao)} arquivo(s)). Aplicadas no meio do jogo, criam degraus no relevo\n"
              "entre as áreas já exploradas e as novas. Em mundo novo, sem problema.")
        incluir = args.incluir_geracao or (not args.yes and perguntar("Aplicar também essas mudanças?"))
        if not incluir:
            ign = {g["rel"] for g in geracao}
            a_baixar = [i for i in a_baixar if i["rel"] not in ign]
            a_remover = [r for r in a_remover if r["rel"] not in ign]
            pulou = True
            saida("   -> mudanças de geração ficam de fora (rode de novo com --incluir-geracao para aplicá-las).")

    dups = duplicados_provaveis(extras, a_baixar)
    if dups:
        saida("\nATENÇÃO: estes mods seus parecem versões antigas de mods que estão sendo instalados "
              "(o jogo costuma falhar com 'mod duplicado'):")
        for d in dups:
            saida("   - " + d["rel"])
        if not args.yes and perguntar("Remover essas versões antigas? (vão para o backup)", padrao_sim=True):
            a_remover += [d for d in dups if d not in a_remover]
            extras = [e for e in extras if e not in dups]

    if extras:
        if args.remover_extras or (not args.yes and perguntar(
                f"\nApagar os {len(extras)} mod(s) extra(s) listados acima? (vão para o backup)")):
            a_remover += extras

    if not a_baixar and not a_remover:
        saida("\nNada a aplicar.")
        pausa()
        return 0

    base_manifesto = len(manifesto.get("arquivos", {}))
    if len(a_remover) > 20 and len(a_remover) > 0.2 * max(base_manifesto, 1):
        saida(f"\nCUIDADO: esta atualização apagaria {len(a_remover)} arquivos"
              + (f" (de {base_manifesto} instalados)" if base_manifesto else "") + ". Isso é muito.")
        if args.yes or not perguntar("Tem certeza que é isso mesmo? (se não, avise quem mantém o modpack)"):
            fatal("Cancelado por segurança. Nada foi alterado.")
    checar_espaco(raiz, a_baixar, a_remover)
    checar_arquivos(raiz, [i["rel"] for i in a_baixar] + [r["rel"] for r in a_remover])

    if not args.yes and not perguntar(
            f"\nAplicar a atualização ({len(a_baixar)} para baixar, {len(a_remover)} para remover)?", padrao_sim=True):
        saida("Cancelado. Nada foi alterado.")
        pausa()
        return 0

    erros, revertido = aplicar(raiz, commit, a_baixar, a_remover, manifesto, remoto, parcial=pulou)
    if erros:
        saida("\nA troca dos arquivos falhou e foi DESFEITA (seus arquivos voltaram ao que eram):" if revertido
              else "\nA troca falhou e não consegui restaurar tudo sozinho:")
        for e in erros[:10]:
            saida("   - " + e)
        saida("Feche o servidor/jogo e rode de novo." if revertido
              else f"Rode o programa de novo: ele tenta restaurar. Backup em {PASTA_BACKUP}.")
        pausa()
        return 2
    saida(f"\nPronto! Atualizado para a versão {rotulo}.")
    saida(("Pode ligar o servidor." if alvo == "servidor" else "Pode abrir o jogo.")
          + " Para voltar atrás: rode o programa com --desfazer (backup em " + PASTA_BACKUP + ").")
    pausa()
    return 0


if __name__ == "__main__":
    try:
        sys.exit(principal())
    except KeyboardInterrupt:
        saida("\nInterrompido. Se estava trocando arquivos, eles foram restaurados; se estava baixando, nada foi mexido.")
        sys.exit(130)
    except SystemExit:
        raise
    except Exception:  # noqa: BLE001 - última rede de proteção: mensagem simples + detalhes no log
        detalhe = traceback.format_exc()
        if _log:
            _log.write(detalhe + "\n")
            _log.flush()
        saida("\nERRO inesperado. Seus arquivos não foram deixados pela metade: se a troca já tinha começado, "
              "rode o programa de novo que ele restaura sozinho.")
        saida("Detalhes técnicos em " + ARQ_LOG + " (mande esse arquivo para quem mantém o modpack).")
        pausa()
        sys.exit(1)
