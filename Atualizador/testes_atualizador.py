"""Testes de segurança do atualizador (sem rede). Rodar: python testes_atualizador.py"""
import json, os, shutil, sys, tempfile, unittest
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import atualizador as a

a.usar_perfil("modpack")


def escrever(raiz, rel, txt):
    p = a.caminho_local(raiz, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, "w", encoding="utf-8").write(txt)


def ler(raiz, rel):
    p = a.caminho_local(raiz, rel)
    return open(p, encoding="utf-8").read() if os.path.isfile(p) else None


class Base(unittest.TestCase):
    def setUp(self):
        self.raiz = tempfile.mkdtemp(prefix="atz_")
        escrever(self.raiz, "mods/a.jar", "A1")
        escrever(self.raiz, "mods/velho.jar", "V")
        escrever(self.raiz, "config/c.toml", "C1")
        self.baixar_orig = a.baixar

        def falso(commit, rel, destino, sha):
            os.makedirs(os.path.dirname(destino), exist_ok=True)
            open(destino, "w", encoding="utf-8").write("NOVO:" + rel)
            return None
        a.baixar = falso
        self.itens = [{"rel": "mods/a.jar", "sha": "x", "tam": 5}, {"rel": "mods/novo.jar", "sha": "x", "tam": 5},
                      {"rel": "config/c.toml", "sha": "x", "tam": 5}]
        self.remover = [{"rel": "mods/velho.jar"}]

    def tearDown(self):
        a.baixar = self.baixar_orig
        shutil.rmtree(self.raiz, ignore_errors=True)


class Troca(Base):
    def test_sucesso_e_desfazer(self):
        erros, rev = a.aplicar(self.raiz, "c1", self.itens, self.remover, {}, {})
        self.assertEqual((erros, rev), ([], False))
        self.assertEqual(ler(self.raiz, "mods/a.jar"), "NOVO:mods/a.jar")
        self.assertIsNone(ler(self.raiz, "mods/velho.jar"))
        self.assertFalse(os.path.exists(os.path.join(self.raiz, a.ARQ_PENDENTE)))
        base = os.path.join(self.raiz, a.PASTA_BACKUP, a.pastas_de_backup(self.raiz)[-1])
        self.assertEqual(a.desfazer_backup(self.raiz, base), [])
        self.assertEqual(ler(self.raiz, "mods/a.jar"), "A1")
        self.assertEqual(ler(self.raiz, "mods/velho.jar"), "V")
        self.assertIsNone(ler(self.raiz, "mods/novo.jar"))

    def test_falha_no_meio_volta_tudo(self):
        real = os.replace
        n = {"i": 0}

        def quebra(o, d):
            n["i"] += 1
            if n["i"] == 2:
                raise OSError("disco falhou")
            return real(o, d)
        os.replace = quebra
        try:
            erros, rev = a.aplicar(self.raiz, "c1", self.itens, self.remover, {}, {})
        finally:
            os.replace = real
        self.assertTrue(rev and erros)
        self.assertEqual(ler(self.raiz, "mods/a.jar"), "A1")
        self.assertEqual(ler(self.raiz, "config/c.toml"), "C1")
        self.assertIsNone(ler(self.raiz, "mods/novo.jar"))
        self.assertEqual(ler(self.raiz, "mods/velho.jar"), "V")
        self.assertFalse(os.path.exists(os.path.join(self.raiz, a.ARQ_PENDENTE)))

    def test_ctrl_c_no_meio_volta_tudo(self):
        real = os.replace
        n = {"i": 0}

        def interrompe(o, d):
            n["i"] += 1
            if n["i"] == 2:
                raise KeyboardInterrupt
            return real(o, d)
        os.replace = interrompe
        try:
            with self.assertRaises(KeyboardInterrupt):
                a.aplicar(self.raiz, "c1", self.itens, self.remover, {}, {})
        finally:
            os.replace = real
        self.assertEqual(ler(self.raiz, "mods/a.jar"), "A1")
        self.assertIsNone(ler(self.raiz, "mods/novo.jar"))

    def test_queda_no_meio_recupera_na_proxima(self):
        # simula: backup feito, journal gravado, troca parcial e o processo morreu
        base, _ = a.fazer_backup(self.raiz, ["mods/a.jar"], ["mods/velho.jar"], ["mods/novo.jar"])
        with open(os.path.join(self.raiz, a.ARQ_PENDENTE), "w") as f:
            json.dump({"carimbo": os.path.basename(base)}, f)
        escrever(self.raiz, "mods/a.jar", "METADE")
        escrever(self.raiz, "mods/novo.jar", "METADE")
        os.remove(a.caminho_local(self.raiz, "mods/velho.jar"))
        a.recuperar_pendente(self.raiz)
        self.assertEqual(ler(self.raiz, "mods/a.jar"), "A1")
        self.assertEqual(ler(self.raiz, "mods/velho.jar"), "V")
        self.assertIsNone(ler(self.raiz, "mods/novo.jar"))
        self.assertFalse(os.path.exists(os.path.join(self.raiz, a.ARQ_PENDENTE)))

    def test_download_falho_nao_mexe_em_nada(self):
        a.baixar = lambda *x: "mods/a.jar: rede caiu"
        with self.assertRaises(SystemExit):
            a.aplicar(self.raiz, "c1", self.itens, self.remover, {}, {})
        self.assertEqual(ler(self.raiz, "mods/a.jar"), "A1")
        self.assertEqual(a.pastas_de_backup(self.raiz), [])


class Protecoes(Base):
    def test_arquivo_em_uso_bloqueia(self):
        f = open(a.caminho_local(self.raiz, "mods/a.jar"), "rb")  # aberto sem compartilhar exclusão
        try:
            with self.assertRaises(SystemExit):
                a.checar_arquivos(self.raiz, ["mods/a.jar"])
        finally:
            f.close()
        a.checar_arquivos(self.raiz, ["mods/a.jar"])  # liberado: passa
        self.assertEqual(ler(self.raiz, "mods/a.jar"), "A1")  # e o teste não renomeou nada

    def test_espaco_insuficiente(self):
        real = shutil.disk_usage
        shutil.disk_usage = lambda p: shutil._ntuple_diskusage(100, 90, 10)
        try:
            with self.assertRaises(SystemExit):
                a.checar_espaco(self.raiz, self.itens, [])
        finally:
            shutil.disk_usage = real
        a.checar_espaco(self.raiz, self.itens, [])

    def test_pastas_suspeitas(self):
        casa = os.path.expanduser("~")
        for p in (casa, os.path.join(casa, "Downloads"), os.path.join(casa, "Desktop"), "C:\\", "C:\\Windows"):
            self.assertTrue(a.pasta_suspeita(p), p)
        self.assertFalse(a.pasta_suspeita(os.path.join(casa, "Downloads", "tk1700-server-main")))
        self.assertFalse(a.pasta_suspeita(self.raiz))

    def test_caminho_longo(self):
        with self.assertRaises(SystemExit):
            a.checar_arquivos(self.raiz, ["mods/" + "x" * 250 + ".jar"])

    def test_editado_localmente(self):
        escrever(self.raiz, "config/c.toml", "MINHA EDICAO")
        man = {"arquivos": {"config/c.toml": "0" * 40}}
        arv = [{"type": "blob", "path": "config/c.toml", "sha": "1" * 40, "size": 3}]
        _, alt, *_ = a.planejar(self.raiz, arv, man, [])
        self.assertTrue(alt[0]["editado"])

    def test_desfazer_manual(self):
        a.aplicar(self.raiz, "c1", self.itens, self.remover, {}, {})
        self.assertEqual(a.comando_desfazer(self.raiz, True), 0)
        self.assertEqual(ler(self.raiz, "mods/a.jar"), "A1")
        self.assertEqual(a.pastas_de_backup(self.raiz), [])  # o usado vira *_restaurado
        with self.assertRaises(SystemExit):
            a.comando_desfazer(self.raiz, True)


class Revisao(Base):
    """Casos levantados na revisão independente."""

    def test_somente_leitura_nao_trava(self):
        import stat
        os.chmod(a.caminho_local(self.raiz, "mods/a.jar"), stat.S_IREAD)
        os.chmod(a.caminho_local(self.raiz, "mods/velho.jar"), stat.S_IREAD)
        erros, rev = a.aplicar(self.raiz, "c1", self.itens, self.remover, {}, {})
        self.assertEqual(erros, [])
        self.assertEqual(ler(self.raiz, "mods/a.jar"), "NOVO:mods/a.jar")
        self.assertIsNone(ler(self.raiz, "mods/velho.jar"))

    def test_desfazer_com_marca_pendente_nao_prende(self):
        a.aplicar(self.raiz, "c1", self.itens, self.remover, {}, {})
        base = a.pastas_de_backup(self.raiz)[-1]
        with open(os.path.join(self.raiz, a.ARQ_PENDENTE), "w") as f:
            json.dump({"carimbo": base}, f)
        a.comando_desfazer(self.raiz, True)
        self.assertFalse(os.path.exists(os.path.join(self.raiz, a.ARQ_PENDENTE)))
        a.recuperar_pendente(self.raiz)  # não pode quebrar

    def test_marca_ilegivel_ou_backup_sumido_nao_trava(self):
        marca = os.path.join(self.raiz, a.ARQ_PENDENTE)
        open(marca, "w").close()  # 0 bytes (queda de luz)
        a.recuperar_pendente(self.raiz)
        self.assertFalse(os.path.exists(marca))
        with open(marca, "w") as f:
            json.dump({"carimbo": "20000101_000000"}, f)
        a.recuperar_pendente(self.raiz)
        self.assertFalse(os.path.exists(marca))

    def test_restos_do_teste_de_trava_sao_recuperados(self):
        p = a.caminho_local(self.raiz, "mods/a.jar")
        os.rename(p, p + ".atualizador_chk")          # sobrou renomeado: original sumiu
        escrever(self.raiz, "mods/b.jar", "B")
        escrever(self.raiz, "mods/b.jar.atualizador_chk", "B")  # sobrou, mas o original existe
        a.limpar_restos_chk(self.raiz)
        self.assertEqual(ler(self.raiz, "mods/a.jar"), "A1")
        self.assertFalse(os.path.exists(a.caminho_local(self.raiz, "mods/b.jar.atualizador_chk")))

    def test_falha_do_proprio_rollback_mantem_a_marca(self):
        real_replace, real_desf = os.replace, a.desfazer_backup
        n = {"i": 0}

        def quebra(o, d):
            n["i"] += 1
            if n["i"] == 2:
                raise OSError("falhou")
            return real_replace(o, d)
        os.replace = quebra
        a.desfazer_backup = lambda r, b: ["mods/a.jar: sem permissão"]
        try:
            erros, rev = a.aplicar(self.raiz, "c1", self.itens, self.remover, {}, {})
        finally:
            os.replace, a.desfazer_backup = real_replace, real_desf
        self.assertFalse(rev)  # não pode dizer "desfeita" se o rollback falhou
        self.assertTrue(os.path.exists(os.path.join(self.raiz, a.ARQ_PENDENTE)))

    def test_desfazer_nao_apaga_protegidos(self):
        a.usar_perfil("servidor")
        try:
            itens = [{"rel": "server.properties", "sha": "x", "tam": 5}]
            a.aplicar(self.raiz, "c1", itens, [], {}, {})
            escrever(self.raiz, "server.properties", "editado pelo dono")
            a.comando_desfazer(self.raiz, True)
            self.assertEqual(ler(self.raiz, "server.properties"), "editado pelo dono")
        finally:
            a.usar_perfil("modpack")

    def test_arquivo_fora_das_pastas_gerenciadas_nunca_e_removido(self):
        escrever(self.raiz, "saves/mundo/level.dat", "MUNDO")
        man = {"arquivos": {"saves/mundo/level.dat": "0" * 40, "mods/velho.jar": "0" * 40}}
        _, _, rem, *_ = a.planejar(self.raiz, [], man, [])
        self.assertEqual([r["rel"] for r in rem], ["mods/velho.jar"])

    def test_maiusculas_minusculas_nao_apagam_o_que_esta_no_repo(self):
        arv = [{"type": "blob", "path": "mods/Foo.jar", "sha": "1" * 40, "size": 2}]
        escrever(self.raiz, "mods/foo.jar", "x")
        _, _, rem, ext, *_ = a.planejar(self.raiz, arv, {}, ["mods/foo.jar"])
        self.assertNotIn("mods/foo.jar", [r["rel"] for r in rem])
        self.assertNotIn("mods/foo.jar", [e["rel"] for e in ext])

    def test_duplicados_provaveis(self):
        extras = [{"rel": "mods/jei-1.20.1-15.0.jar"}, {"rel": "mods/meu_mod_proprio.jar"}]
        baixar = [{"rel": "mods/jei-1.20.1-15.75.0.244.jar"}]
        self.assertEqual([d["rel"] for d in a.duplicados_provaveis(extras, baixar)], ["mods/jei-1.20.1-15.0.jar"])

    def test_pasta_onedrive_e_suspeita(self):
        casa = os.path.expanduser("~")
        # OneDrive\Desktop só é suspeita se a pasta OneDrive existir; testa a lógica com um "~" falso
        falsa = tempfile.mkdtemp(prefix="home_")
        os.makedirs(os.path.join(falsa, "OneDrive", "Desktop"))
        real = os.path.expanduser
        os.path.expanduser = lambda p: falsa
        try:
            self.assertTrue(a.pasta_suspeita(os.path.join(falsa, "OneDrive", "Desktop")))
            self.assertFalse(a.pasta_suspeita(os.path.join(falsa, "TK1700")))
        finally:
            os.path.expanduser = real
            shutil.rmtree(falsa, ignore_errors=True)


class Perfis(unittest.TestCase):
    def test_modpack_inclui_geracao_sem_perguntar_e_servidor_nao(self):
        self.assertTrue(a.PERFIS["modpack"].get("geracao_padrao"))
        self.assertFalse(a.PERFIS["servidor"].get("geracao_padrao"))
        self.assertTrue(a.combina("mods/terralith_1.jar", a.GERACAO))  # continua marcado, só não pergunta


class Versoes(unittest.TestCase):
    def test_ordem_numerica_e_filtro_de_tags(self):
        real = a.api
        a.api = lambda caminho, **k: [{"name": "v1.9", "commit": {"sha": "a"}}, {"name": "v1.10", "commit": {"sha": "b"}},
                                       {"name": "v1.2", "commit": {"sha": "c"}}, {"name": "estavel", "commit": {"sha": "d"}},
                                       {"name": "v2", "commit": {"sha": "e"}}, {"name": "v1.2.3", "commit": {"sha": "f"}}]
        try:
            self.assertEqual(a.versoes_publicadas("x/y"), [("1.10", "b"), ("1.9", "a"), ("1.2", "c")])
        finally:
            a.api = real

    def test_sem_tags_ou_erro_de_rede(self):
        real = a.api
        a.api = lambda caminho, **k: None
        try:
            self.assertEqual(a.versoes_publicadas("x/y"), [])
        finally:
            a.api = real

    def test_versao_txt(self):
        self.assertEqual(a.ler_versao_txt("1.3\nTectonic\n\nTradução\n"), ("1.3", ["Tectonic", "Tradução"]))
        self.assertEqual(a.ler_versao_txt("v2.0\n"), ("2.0", []))
        self.assertEqual(a.ler_versao_txt("\ufeff1.0\nx"), ("1.0", ["x"]))
        self.assertEqual(a.ler_versao_txt("lixo\nx"), (None, ["lixo", "x"]))
        self.assertEqual(a.ler_versao_txt(None), (None, []))

    def _compat(self, outra, minha, perfil):
        saidas = []
        real_s, real_p = a.saida, a.versoes_publicadas
        a.saida = saidas.append
        a.versoes_publicadas = lambda repo=None: [(outra, "x")] if outra else []
        a.usar_perfil(perfil)
        try:
            a.avisar_compatibilidade(minha)
        finally:
            a.saida, a.versoes_publicadas = real_s, real_p
            a.usar_perfil("modpack")
        return " ".join(saidas)

    def test_aviso_de_compatibilidade(self):
        self.assertIn("Compatível", self._compat("1.3", "1.3", "modpack"))
        txt = self._compat("1.3", "1.4", "modpack")
        self.assertIn("ATENÇÃO", txt); self.assertIn("servidor está na versão 1.3", txt)
        txt = self._compat("1.4", "1.3", "servidor")
        self.assertIn("modpack está na versão 1.4", txt)
        self.assertEqual(self._compat(None, "1.3", "modpack"), "")   # outro repo sem tags: não opina
        self.assertEqual(self._compat("1.3", None, "modpack"), "")   # sem versão definida (main): não opina


if __name__ == "__main__":
    unittest.main(verbosity=1)
