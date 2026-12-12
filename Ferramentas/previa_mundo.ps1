# previa_mundo.ps1 - arquivo ASCII de proposito.
# Gera um mundo de TESTE numa copia do servidor (pasta temporaria), sem tocar no mundo de verdade,
# e desenha o mapa visto de cima em Ferramentas\previas\mapa_<semente>.png.
#
# USO:
#   powershell -ExecutionPolicy Bypass -File previa_mundo.ps1                 (semente aleatoria)
#   powershell -ExecutionPolicy Bypass -File previa_mundo.ps1 -Semente 12345  (repete um mapa)
#   powershell -ExecutionPolicy Bypass -File previa_mundo.ps1 -SoDesenhar     (so redesenha a ultima previa)
#
# Gostou do mapa? Crie o mundo de verdade com a MESMA semente:
#   powershell -ExecutionPolicy Bypass -File novo_mundo.ps1 -Semente <semente>
# (o sorteador grava a semente tambem como level-seed, entao o mundo sai igual a previa)
#
# Demora: ~2 min para ligar o servidor duas vezes + o tempo do Chunky (varios minutos).
param(
  [string]$Servidor = (Join-Path $PSScriptRoot '..'),
  [int]$Semente = -1,
  [int]$Raio = 0,                     # metade do lado do quadrado gerado, em blocos; 0 = maior meio-mapa + 100 (mapa.json)
  [int]$Escala = 2,                   # blocos por pixel na imagem
  [string]$Pasta = (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'tk1700_previa'),
  [string]$MemoriaMax = '3G',
  [int]$FaixaClima = 0,                # 0 = le de mapa.json
  [string]$OndulacaoClima = '0.25',
  [string]$PosicaoClima = '0.0',
  [switch]$SoDesenhar
)
$ErrorActionPreference = 'Stop'
$cfgMapa = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'mapa.json') -Raw | ConvertFrom-Json
if ($FaixaClima -le 0) { $FaixaClima = [int]$cfgMapa.FaixaClima }
if ($Raio -le 0) { $Raio = [Math]::Max([int]$cfgMapa.MapaX, [int]$cfgMapa.MapaZ) + 100 }
$srv = (Resolve-Path -LiteralPath $Servidor).Path
$saida = Join-Path $PSScriptRoot 'previas'
New-Item -ItemType Directory -Force -Path $saida | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding $false

# ---------------- desenhista (C#) ----------------
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.IO;
using System.IO.Compression;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;

public static class TkRcon {
  static void Pacote(System.Net.Sockets.NetworkStream s, int id, int tipo, string corpo) {
    byte[] b = System.Text.Encoding.UTF8.GetBytes(corpo);
    byte[] p = new byte[14 + b.Length];
    BitConverter.GetBytes(10 + b.Length).CopyTo(p, 0); BitConverter.GetBytes(id).CopyTo(p, 4); BitConverter.GetBytes(tipo).CopyTo(p, 8);
    b.CopyTo(p, 12); s.Write(p, 0, p.Length); s.Flush();
  }
  static int Ler(System.Net.Sockets.NetworkStream s, out string corpo) {
    byte[] t = new byte[4]; int n = 0; while (n < 4) { int r = s.Read(t, n, 4 - n); if (r <= 0) throw new Exception("RCON fechou"); n += r; }
    int len = BitConverter.ToInt32(t, 0); byte[] d = new byte[len]; n = 0;
    while (n < len) { int r = s.Read(d, n, len - n); if (r <= 0) throw new Exception("RCON fechou"); n += r; }
    corpo = System.Text.Encoding.UTF8.GetString(d, 8, Math.Max(0, len - 10));
    return BitConverter.ToInt32(d, 0);
  }
  public static string Enviar(int porta, string senha, string comando) {
    using (var c = new System.Net.Sockets.TcpClient("127.0.0.1", porta)) {
      c.ReceiveTimeout = 180000;
      var s = c.GetStream(); string corpo;
      Pacote(s, 1, 3, senha); int id = Ler(s, out corpo);
      if (id == -1) throw new Exception("senha RCON recusada");
      Pacote(s, 2, 2, comando); Ler(s, out corpo);
      return corpo;
    }
  }
}
public static class TkMapa {
  // ---- NBT minimo: le xPos, zPos e os heightmaps da raiz do chunk; pula o resto ----
  class Leitor {
    public byte[] b; public int p;
    public Leitor(byte[] d) { b = d; p = 0; }
    public byte U8() { return b[p++]; }
    public short I16() { short v = (short)((b[p] << 8) | b[p + 1]); p += 2; return v; }
    public int I32() { int v = (b[p] << 24) | (b[p + 1] << 16) | (b[p + 2] << 8) | b[p + 3]; p += 4; return v; }
    public long I64() { long v = ((long)(uint)I32() << 32) | (uint)I32(); return v; }
    public string Str() { int n = (ushort)I16(); string s = System.Text.Encoding.UTF8.GetString(b, p, n); p += n; return s; }
    public void Pular(int t) {
      switch (t) {
        case 1: p += 1; break; case 2: p += 2; break; case 3: p += 4; break; case 4: p += 8; break;
        case 5: p += 4; break; case 6: p += 8; break;
        case 7: { int n = I32(); p += n; break; }
        case 8: { int n = (ushort)I16(); p += n; break; }
        case 9: { int tt = U8(); int n = I32(); for (int i = 0; i < n; i++) Pular(tt); break; }
        case 10: { while (true) { int tt = U8(); if (tt == 0) break; Str(); Pular(tt); } break; }
        case 11: { int n = I32(); p += n * 4; break; }
        case 12: { int n = I32(); p += n * 8; break; }
        default: throw new Exception("tag NBT desconhecida " + t);
      }
    }
  }

  static int[] Altura(long[] dados) {
    // 1.18+: 9 bits por valor, 7 valores por long, sem atravessar longs
    int[] h = new int[256];
    for (int i = 0; i < 256; i++) {
      long l = dados[i / 7]; int sh = (i % 7) * 9;
      h[i] = (int)((l >> sh) & 0x1FF);
    }
    return h;
  }

  public class Resultado { public int Chunks; public int Terra; public int Agua; public int MaxY; public int Acima120; public int Acima160; public string Arquivo; public string ArquivoBiomas; public string Biomas; public int Vilas; }

  public static Resultado Desenhar(string pastaRegion, string arquivoPng, int raio, int escala, int mapaX, int mapaZ, string titulo) {
    int lado = 2 * raio;
    int w = lado / escala, hgt = lado / escala;
    // superficie (y do bloco de cima) e fundo (y do fundo de agua) por coluna, na escala pedida
    short[] sup = new short[w * hgt], fundo = new short[w * hgt];
    bool[] tem = new bool[w * hgt];
    string[] bio = new string[w * hgt];
    var vilas = new List<int[]>();
    var r = new Resultado();
    r.MaxY = -999;
    foreach (string arq in Directory.GetFiles(pastaRegion, "r.*.mca")) {
      byte[] reg = File.ReadAllBytes(arq);
      if (reg.Length < 8192) continue;
      for (int c = 0; c < 1024; c++) {
        int loc = (reg[c * 4] << 16) | (reg[c * 4 + 1] << 8) | reg[c * 4 + 2];
        if (loc == 0) continue;
        int off = loc * 4096;
        if (off + 5 > reg.Length) continue;
        int len = (reg[off] << 24) | (reg[off + 1] << 16) | (reg[off + 2] << 8) | reg[off + 3];
        int tipo = reg[off + 4];
        if (tipo != 2 || len < 3) continue;
        byte[] nbt;
        using (var ms = new MemoryStream(reg, off + 5 + 2, len - 1 - 2))
        using (var ds = new DeflateStream(ms, CompressionMode.Decompress))
        using (var outm = new MemoryStream()) { ds.CopyTo(outm); nbt = outm.ToArray(); }
        var L = new Leitor(nbt);
        if (L.U8() != 10) continue; L.Str();
        int cx = int.MinValue, cz = int.MinValue; long[] ws = null, of = null; string status = "";
        var secs = new Dictionary<int, KeyValuePair<string[], long[]>>();
        var vilasChunk = new List<string>();
        while (true) {
          int t = L.U8(); if (t == 0) break;
          string nome = L.Str();
          if (t == 3 && nome == "xPos") cx = L.I32();
          else if (t == 3 && nome == "zPos") cz = L.I32();
          else if (t == 8 && nome == "Status") status = L.Str();
          else if (t == 10 && nome == "Heightmaps") {
            while (true) {
              int t2 = L.U8(); if (t2 == 0) break;
              string n2 = L.Str();
              if (t2 == 12 && (n2 == "WORLD_SURFACE" || n2 == "OCEAN_FLOOR")) {
                int n = L.I32(); long[] arr = new long[n]; for (int i = 0; i < n; i++) arr[i] = L.I64();
                if (n2 == "WORLD_SURFACE") ws = arr; else of = arr;
              } else L.Pular(t2);
            }
          } else if (t == 10 && nome == "structures") {
            while (true) {
              int t2 = L.U8(); if (t2 == 0) break;
              string n2 = L.Str();
              if (t2 == 10 && n2 == "starts") {
                while (true) {
                  int t3 = L.U8(); if (t3 == 0) break;
                  string n3 = L.Str();
                  string sid = null;
                  if (t3 == 10) {
                    while (true) {
                      int t4 = L.U8(); if (t4 == 0) break;
                      string n4 = L.Str();
                      if (t4 == 8 && n4 == "id") sid = L.Str(); else L.Pular(t4);
                    }
                  } else L.Pular(t3);
                  if (sid != null && sid != "INVALID" && sid.Contains("village")) vilasChunk.Add(sid);
                }
              } else L.Pular(t2);
            }
          } else if (t == 9 && nome == "sections") {
            int tt = L.U8(); int n = L.I32();
            if (tt != 10) { for (int q = 0; q < n; q++) L.Pular(tt); }
            else for (int q = 0; q < n; q++) {
              int sy = int.MinValue; string[] pal = null; long[] bd = null;
              while (true) {
                int t3 = L.U8(); if (t3 == 0) break;
                string n3 = L.Str();
                if (t3 == 1 && n3 == "Y") sy = (sbyte)L.U8();
                else if (t3 == 10 && n3 == "biomes") {
                  while (true) {
                    int t4 = L.U8(); if (t4 == 0) break;
                    string n4 = L.Str();
                    if (t4 == 9 && n4 == "palette") { int t5 = L.U8(); int m = L.I32(); pal = new string[m]; for (int u = 0; u < m; u++) { if (t5 == 8) pal[u] = L.Str(); else L.Pular(t5); } }
                    else if (t4 == 12 && n4 == "data") { int m = L.I32(); bd = new long[m]; for (int u = 0; u < m; u++) bd[u] = L.I64(); }
                    else L.Pular(t4);
                  }
                } else L.Pular(t3);
              }
              if (sy != int.MinValue && pal != null) secs[sy] = new KeyValuePair<string[], long[]>(pal, bd);
            }
          } else L.Pular(t);
        }
        if (ws == null || of == null || cx == int.MinValue || !status.EndsWith("full")) continue;
        if (ws.Length < 37 || of.Length < 37) continue;
        r.Chunks++;
        foreach (string vid in vilasChunk) vilas.Add(new int[] { cx * 16 + 8, cz * 16 + 8 });
        int[] hs = Altura(ws), hf = Altura(of);
        for (int i = 0; i < 256; i++) {
          int bx = cx * 16 + (i & 15), bz = cz * 16 + (i >> 4);
          int px = (bx + raio) / escala, pz = (bz + raio) / escala;
          if (bx + raio < 0 || bz + raio < 0 || px >= w || pz >= hgt) continue;
          if (((bx + raio) % escala) != 0 || ((bz + raio) % escala) != 0) continue;
          int ys = hs[i] - 64 - 1, yf = hf[i] - 64 - 1;
          int k = pz * w + px;
          sup[k] = (short)ys; fundo[k] = (short)yf; tem[k] = true;
          bio[k] = Bioma(secs, i & 15, i >> 4, Math.Max(ys, 62));
          if (ys <= 64 && ys >= 60 && yf >= ys && bio[k] != null && (bio[k].Contains("ocean") || bio[k].Contains("river"))) { yf = ys - 6; fundo[k] = (short)yf; }
          bool agua = ys > yf + 0 && ys <= 64 && ys >= 60;
          if (Math.Abs(bx) <= mapaX && Math.Abs(bz) <= mapaZ) {
            if (agua) r.Agua++; else { r.Terra++; if (ys > r.MaxY) r.MaxY = ys; if (ys >= 120) r.Acima120++; if (ys >= 160) r.Acima160++; }
          }
        }
      }
    }

    var bmp = new Bitmap(w, hgt, PixelFormat.Format24bppRgb);
    for (int z = 0; z < hgt; z++) for (int x = 0; x < w; x++) {
      int k = z * w + x;
      Color cor;
      if (!tem[k]) cor = Color.FromArgb(40, 40, 40);
      else {
        int ys = sup[k], yf = fundo[k];
        bool agua = ys > yf && ys <= 64 && ys >= 60;
        if (agua) {
          int prof = Math.Max(0, ys - yf);
          double t = Math.Min(1.0, prof / 40.0);
          cor = Mistura(Color.FromArgb(120, 190, 230), Color.FromArgb(15, 45, 110), t);
        } else {
          cor = Hipso(ys);
          // sombra de relevo (luz vindo do noroeste)
          int kx = x > 0 ? k - 1 : k, kz = z > 0 ? k - w : k;
          double dzx = (ys - sup[kx]) + (ys - sup[kz]);
          double f = Math.Max(0.55, Math.Min(1.35, 1.0 + dzx * 0.06 / Math.Max(1, escala)));
          cor = Color.FromArgb(Lim(cor.R * f), Lim(cor.G * f), Lim(cor.B * f));
        }
      }
      bmp.SetPixel(x, z, cor);
    }
    using (var g = Graphics.FromImage(bmp)) {
      g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
      var grade = new Pen(Color.FromArgb(90, 255, 255, 255), 1);
      var fonte = new Font("Arial", 11, FontStyle.Bold);
      for (int v = -2000; v <= 2000; v += 500) {
        int p = (v + raio) / escala;
        if (p > 0 && p < w) { g.DrawLine(grade, p, 0, p, hgt); g.DrawString("X " + v, fonte, Brushes.White, p + 2, 2); }
        if (p > 0 && p < hgt) { g.DrawLine(grade, 0, p, w, p); g.DrawString("Z " + v, fonte, Brushes.White, 2, p + 2); }
      }
      var borda = new Pen(Color.FromArgb(220, 255, 60, 60), 2);
      g.DrawRectangle(borda, (-mapaX + raio) / escala, (-mapaZ + raio) / escala, 2 * mapaX / escala, 2 * mapaZ / escala);
      int o = raio / escala; g.DrawLine(Pens.Red, o - 6, o, o + 6, o); g.DrawLine(Pens.Red, o, o - 6, o, o + 6);
      g.FillRectangle(new SolidBrush(Color.FromArgb(170, 0, 0, 0)), 0, hgt - 22, w, 22);
      g.DrawString(titulo + "   |   norte em cima   |   1 px = " + escala + " blocos   |   vermelho = limite do mapa", fonte, Brushes.White, 6, hgt - 19);
    }
    MarcarVilas(bmp, vilas, raio, escala);
    r.Vilas = vilas.Count;
    bmp.Save(arquivoPng, ImageFormat.Png);
    // ---- segunda imagem: biomas por categoria ----
    var bb = new Bitmap(w, hgt, PixelFormat.Format24bppRgb);
    int nc = Categorias.Length;
    var porFaixa = new int[5, nc + 1];
    var desconhecidos = new Dictionary<string, int>();
    for (int z = 0; z < hgt; z++) for (int x = 0; x < w; x++) {
      int k = z * w + x;
      Color cor = Color.FromArgb(40, 40, 40);
      if (tem[k]) {
        int ci = Categoria(bio[k]);
        if (ci >= 0 && ci < nc) { var p = Categorias[ci][1].Split(','); cor = Color.FromArgb(int.Parse(p[0]), int.Parse(p[1]), int.Parse(p[2])); }
        else if (ci == nc) { cor = Color.Magenta; if (bio[k] != null) { int q; desconhecidos.TryGetValue(bio[k], out q); desconhecidos[bio[k]] = q + 1; } }
        int bz = z * escala - raio;
        if (ci >= 4 && Math.Abs(bz) <= mapaZ) { int fx = Math.Min(4, (int)(Math.Abs(bz) / (mapaZ / 5.0))); porFaixa[fx, ci]++; }
      }
      bb.SetPixel(x, z, cor);
    }
    using (var g = Graphics.FromImage(bb)) {
      var fonte = new Font("Arial", 11, FontStyle.Bold);
      var borda = new Pen(Color.FromArgb(220, 255, 60, 60), 2);
      g.DrawRectangle(borda, (-mapaX + raio) / escala, (-mapaZ + raio) / escala, 2 * mapaX / escala, 2 * mapaZ / escala);
      int ly = 6;
      for (int i = 0; i < nc; i++) {
        var p = Categorias[i][1].Split(',');
        g.FillRectangle(new SolidBrush(Color.FromArgb(int.Parse(p[0]), int.Parse(p[1]), int.Parse(p[2]))), 6, ly, 14, 14);
        g.DrawRectangle(Pens.Black, 6, ly, 14, 14);
        g.DrawString(Categorias[i][0], fonte, Brushes.White, 24, ly - 1); ly += 18;
      }
      g.FillRectangle(new SolidBrush(Color.FromArgb(170, 0, 0, 0)), 0, hgt - 22, w, 22);
      g.DrawString(titulo + "   |   biomas", fonte, Brushes.White, 6, hgt - 19);
    }
    string png2 = arquivoPng.Replace(".png", "_biomas.png");
    MarcarVilas(bb, vilas, raio, escala);
    bb.Save(png2, ImageFormat.Png);
    var sb = new System.Text.StringBuilder();
    string[] rotulos = { "equador", "tropical", "subtropical", "temperado", "polar" };
    string[] nomesFaixa = new string[5];
    for (int k5 = 0; k5 < 5; k5++) nomesFaixa[k5] = rotulos[k5] + " (" + (mapaZ * k5 / 5) + "-" + (mapaZ * (k5 + 1) / 5) + ")";
    for (int fx = 0; fx < 5; fx++) {
      int tot = 0; for (int i = 4; i <= nc; i++) tot += porFaixa[fx, i];
      sb.Append("  " + nomesFaixa[fx] + ": ");
      if (tot == 0) { sb.AppendLine("(sem terra)"); continue; }
      var lista = new List<KeyValuePair<int, int>>();
      for (int i = 4; i <= nc; i++) if (porFaixa[fx, i] > 0) lista.Add(new KeyValuePair<int, int>(i, porFaixa[fx, i]));
      lista.Sort((a, b2) => b2.Value.CompareTo(a.Value));
      for (int q = 0; q < Math.Min(5, lista.Count); q++) sb.Append((lista[q].Key < nc ? Categorias[lista[q].Key][0] : "outros") + " " + (100 * lista[q].Value / tot) + "%  ");
      sb.AppendLine();
    }
    if (desconhecidos.Count > 0) {
      var ds = new List<KeyValuePair<string, int>>(desconhecidos); ds.Sort((a, b2) => b2.Value.CompareTo(a.Value));
      sb.Append("  biomas sem categoria (magenta): ");
      for (int q = 0; q < Math.Min(12, ds.Count); q++) sb.Append(ds[q].Key + " ");
      sb.AppendLine();
    }
    r.Biomas = sb.ToString();
    r.ArquivoBiomas = png2;
    r.Arquivo = arquivoPng;
    return r;
  }

  static string Bioma(Dictionary<int, KeyValuePair<string[], long[]>> secs, int lx, int lz, int y) {
    int sy = (int)Math.Floor(y / 16.0);
    KeyValuePair<string[], long[]> s;
    if (!secs.TryGetValue(sy, out s)) return null;
    string[] pal = s.Key; long[] d = s.Value;
    if (pal.Length == 1 || d == null) return pal[0];
    int bits = 0; while ((1 << bits) < pal.Length) bits++;
    int porLong = 64 / bits;
    int cy = ((y % 16) + 16) % 16 / 4;
    int idx = (cy * 4 + (lz / 4)) * 4 + (lx / 4);
    long l = d[idx / porLong]; int v = (int)((l >> ((idx % porLong) * bits)) & ((1L << bits) - 1));
    return v < pal.Length ? pal[v] : null;
  }
  public static readonly string[][] Categorias = {
    new[] { "gelo marinho", "200,225,245", "frozen_ocean|deep_frozen" },
    new[] { "oceano fundo", "20,40,110", "deep" },
    new[] { "oceano", "40,80,170", "ocean" },
    new[] { "rio", "90,150,230", "river" },
    new[] { "praia", "230,215,150", "beach|shore|coast" },
    new[] { "gelo/neve", "245,250,255", "frozen|ice|snow|glacier|polar" },
    new[] { "tundra", "190,200,185", "tundra|cold_shrubland|wintry" },
    new[] { "deserto", "235,200,90", "desert|dune|sand" },
    new[] { "badlands", "205,110,60", "badlands|mesa|canyon|bryce|painted" },
    new[] { "estepe/arbustos", "160,150,110", "shrubland|steppe|scrub|brushland" },
    new[] { "savana", "185,175,80", "savanna|arid" },
    new[] { "selva", "30,130,30", "jungle|rainforest|tropical|bamboo" },
    new[] { "pantano", "70,110,80", "swamp|marsh|bayou|mangrove|wetland|bog|fen" },
    new[] { "taiga", "45,95,75", "taiga|boreal|pine|spruce|siberian" },
    new[] { "montanha", "140,140,140", "windswept|peak|mountain|slope|alpine|highland|cliff|crag|haze|volcanic|rocky|stony|summit" },
    new[] { "floresta", "60,150,60", "forest|wood|grove|birch|oak|cherry|sakura|lavender|orchard|temperate" },
    new[] { "campo", "140,200,90", "plain|meadow|prairie|grass|field|valley|pasture|lush|sunflower|blooming" },
  };
  public static int Categoria(string b) {
    if (b == null) return -1;
    string n = b.Contains(":") ? b.Substring(b.IndexOf(':') + 1) : b;
    for (int i = 0; i < Categorias.Length; i++)
      foreach (string p in Categorias[i][2].Split('|')) if (n.Contains(p)) return i;
    return Categorias.Length;
  }
  static void MarcarVilas(Bitmap img, List<int[]> vilas, int raio, int escala) {
    using (var g = Graphics.FromImage(img)) {
      g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
      var cheio = new SolidBrush(Color.FromArgb(230, 220, 20, 20));
      var borda = new Pen(Color.White, 1.5f);
      foreach (var v in vilas) {
        float x = (v[0] + raio) / (float)escala, z = (v[1] + raio) / (float)escala;
        g.FillEllipse(cheio, x - 6, z - 6, 12, 12);
        g.DrawEllipse(borda, x - 6, z - 6, 12, 12);
      }
    }
  }  static int Lim(double v) { return (int)Math.Max(0, Math.Min(255, v)); }
  static Color Mistura(Color a, Color b, double t) {
    return Color.FromArgb(Lim(a.R + (b.R - a.R) * t), Lim(a.G + (b.G - a.G) * t), Lim(a.B + (b.B - a.B) * t));
  }
  static Color Hipso(int y) {
    int[] ys = { 60, 64, 72, 90, 110, 130, 160, 200 };
    Color[] cs = { Color.FromArgb(214, 200, 150), Color.FromArgb(214, 200, 150), Color.FromArgb(110, 170, 80),
                   Color.FromArgb(70, 135, 55), Color.FromArgb(140, 140, 70), Color.FromArgb(140, 105, 70),
                   Color.FromArgb(150, 145, 140), Color.FromArgb(250, 250, 250) };
    if (y <= ys[0]) return cs[0];
    for (int i = 1; i < ys.Length; i++) if (y <= ys[i]) return Mistura(cs[i - 1], cs[i], (y - ys[i - 1]) / (double)(ys[i] - ys[i - 1]));
    return cs[cs.Length - 1];
  }
}
'@

function Desenhar-Previa([string]$worldDir, [string]$semente) {
  $png = Join-Path $saida "mapa_$semente.png"
  $r = [TkMapa]::Desenhar((Join-Path $worldDir 'region'), $png, $Raio, $Escala, [int]$cfgMapa.MapaX, [int]$cfgMapa.MapaZ, "Totalen Krieg 1700 - semente $semente")
  $total = $r.Terra + $r.Agua
  $pct = if ($total) { [Math]::Round(100.0 * $r.Terra / $total, 1) } else { 0 }
  Write-Host ""
  Write-Host "Mapa desenhado: $($r.Arquivo)" -ForegroundColor Green
  Write-Host "Biomas: $($r.ArquivoBiomas)" -ForegroundColor Green
  Write-Host ("  chunks lidos: {0} | terra: {1}% do mapa | ponto mais alto: y={2} | terra acima de y=120: {3}% | acima de y=160: {4}%" -f `
    $r.Chunks, $pct, $r.MaxY, [Math]::Round(100.0 * $r.Acima120 / [Math]::Max(1, $r.Terra), 1), [Math]::Round(100.0 * $r.Acima160 / [Math]::Max(1, $r.Terra), 1))
  Write-Host "Vilas (bolas vermelhas): $($r.Vilas)"
  Write-Host "Biomas por latitude (terra):"
  Write-Host $r.Biomas
}

$copia = $Pasta
if ($SoDesenhar) {
  $sem = (Get-Content -LiteralPath (Join-Path $copia 'semente.txt') -ErrorAction Stop | Select-Object -First 1)
  Desenhar-Previa (Join-Path $copia 'world') $sem
  exit 0
}

# ---------------- copia do servidor ----------------
if ($Semente -lt 0) { $Semente = Get-Random -Minimum 1 -Maximum 2147483647 }
Write-Host "Previa com semente $Semente em $copia"
$copiaFull = [IO.Path]::GetFullPath($copia).TrimEnd('\')
$srvFull = [IO.Path]::GetFullPath($srv).TrimEnd('\')
if ($copiaFull -eq $srvFull -or $srvFull.StartsWith($copiaFull + '\') -or $copiaFull -notmatch 'previa') { throw "Pasta da previa recusada ($copia): precisa conter 'previa' e nao pode ser o servidor nem uma pasta acima dele" }
if ([System.IO.Directory]::Exists($copia)) { [System.IO.Directory]::Delete($copia, $true) }
New-Item -ItemType Directory -Force -Path $copia | Out-Null
$null = & robocopy $srv $copia /E /NFL /NDL /NJH /NJS /NP /XD "$srv\world" "$srv\mundos_antigos" "$srv\logs" "$srv\crash-reports" "$srv\Ferramentas\previas" "$srv\.git" /XF session.lock
if ($LASTEXITCODE -ge 8) { throw "Falha ao copiar o servidor (robocopy $LASTEXITCODE)" }
[System.IO.File]::WriteAllText((Join-Path $copia 'semente.txt'), "$Semente", $utf8)

$senhaRcon = 'previa' + (Get-Random -Minimum 100000 -Maximum 999999)
$props = Join-Path $copia 'server.properties'
$t = [System.IO.File]::ReadAllText($props)
foreach ($par in @(@('server-port', '25599'), @('max-tick-time', '-1'), @('white-list', 'false'), @('enforce-whitelist', 'false'), @('motd', 'previa'), @('enable-query', 'false'), @('enable-rcon', 'true'), @('rcon.port', '25598'), @('rcon.password', $senhaRcon), @('broadcast-rcon-to-ops', 'false'))) {
  $t = [regex]::Replace($t, "(?m)^$($par[0])=.*$", "$($par[0])=$($par[1])")
}
[System.IO.File]::WriteAllText($props, $t, $utf8)
$jvm = Join-Path $copia 'user_jvm_args.txt'
$t = [System.IO.File]::ReadAllText($jvm) -replace '(?m)^-Xmx\S+', "-Xmx$MemoriaMax"
[System.IO.File]::WriteAllText($jvm, $t, $utf8)
# chat de voz fora (nao precisa de porta UDP na previa)
$vc = Join-Path $copia 'config\voicechat\voicechat-server.properties'
if (Test-Path -LiteralPath $vc) { $t = [System.IO.File]::ReadAllText($vc) -replace '(?m)^port=.*$', 'port=-1'; [System.IO.File]::WriteAllText($vc, $t, $utf8) }

# ---------------- sorteio (na copia) ----------------
& (Join-Path $copia 'Ferramentas\sortear_riqueza.ps1') -Servidor $copia -Semente $Semente | Out-Null
Copy-Item -LiteralPath (Join-Path $copia 'Ferramentas\ultimo_sorteio.txt') -Destination (Join-Path $saida "sorteio_$Semente.txt") -Force

# ---------------- servidor de teste ----------------
$java = 'C:\Program Files\Eclipse Adoptium\jdk-17.0.21.10002-hotspot\bin\java.exe'
if (-not (Test-Path -LiteralPath $java)) { $java = 'java' }
$args1 = Get-ChildItem -LiteralPath (Join-Path $copia 'libraries\net\minecraftforge\forge') -Recurse -Filter 'win_args.txt' | Select-Object -First 1
if (-not $args1) { throw "win_args.txt do Forge nao encontrado na copia" }
$log = Join-Path $copia 'logs\latest.log'

function Ligar() {
  if (Test-Path -LiteralPath $log) { Remove-Item -LiteralPath $log -Force }
  $si = New-Object System.Diagnostics.ProcessStartInfo
  $si.FileName = 'cmd.exe'
  $rel = $args1.FullName.Substring($copia.Length + 1)
  $si.Arguments = "/c `"`"$java`" @user_jvm_args.txt @$rel nogui <nul 1>nul 2>nul`""
  $si.WorkingDirectory = $copia
  $si.UseShellExecute = $false; $si.CreateNoWindow = $true
  $p = [System.Diagnostics.Process]::Start($si)
  $p
}
function Esperar([System.Diagnostics.Process]$p, [string]$padrao, [int]$segundos, [string]$oque) {
  $ini = Get-Date
  while ($true) {
    if ($p.HasExited) { throw "O servidor de teste fechou sozinho ($oque). Veja $log" }
    if (Test-Path -LiteralPath $log) {
      $hit = Select-String -LiteralPath $log -Pattern $padrao -ErrorAction SilentlyContinue | Select-Object -Last 1
      if ($hit) { return $hit.Line }
    }
    if (((Get-Date) - $ini).TotalSeconds -gt $segundos) { throw "Demorou demais esperando: $oque" }
    Start-Sleep -Seconds 5
  }
}
function Comando([System.Diagnostics.Process]$p, [string]$c) {
  # o servidor fica ocupado logo apos ligar (estruturas, scripts): tenta de novo se o RCON nao responder
  for ($i = 1; $i -le 6; $i++) {
    try { [void][TkRcon]::Enviar(25598, $senhaRcon, $c); return } catch { if ($i -eq 6) { throw }; Start-Sleep -Seconds 20 }
  }
}
function Desligar([System.Diagnostics.Process]$p) {
  try { [void][TkRcon]::Enviar(25598, $senhaRcon, 'stop') } catch { }   # o servidor fecha a conexao RCON ao parar: o erro de leitura e normal
  if (-not $p.WaitForExit(180000)) { & taskkill /PID $p.Id /T /F | Out-Null; throw "O servidor de teste nao desligou" }
  Start-Sleep -Seconds 3
  Get-CimInstance Win32_Process -Filter "Name='java.exe'" | Where-Object { $_.CommandLine -match [regex]::Escape($copia) } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
}

Write-Host "1/3 ligando para criar o mundo..."
$p = Ligar
$null = Esperar $p 'RCON running on' 900 'primeira inicializacao'
Desligar $p

# clima (igual a 2a etapa do novo_mundo.ps1)
$world = Join-Path $copia 'world'
$prop = Join-Path $world 'temperaturebands.prop'
if (Test-Path -LiteralPath $prop) {
  $t = [System.IO.File]::ReadAllText($prop)
  $t = $t -replace 'configBandSize=\d+', "configBandSize=$FaixaClima"
  $t = $t -replace 'configNoiseFactor=[\d.]+', "configNoiseFactor=$OndulacaoClima"
  if ($t -match 'configPosShift=') { $t = $t -replace 'configPosShift=-?[\d.]+', "configPosShift=$PosicaoClima" } else { $t += "
configPosShift=$PosicaoClima" }
  [System.IO.File]::WriteAllText($prop, $t, $utf8)
}
$global:LASTEXITCODE = 0
& (Join-Path $copia 'Ferramentas\ordem_pacotes.ps1') -Mundo $world   # nosso datapack por ultimo (o Tectonic o sobrescrevia)
if ($LASTEXITCODE -ne 0) { throw 'ordem_pacotes falhou: o datapack riqueza nao esta ativo' }
foreach ($pasta in 'region', 'entities', 'poi') { $q = Join-Path $world $pasta; if (Test-Path -LiteralPath $q) { Remove-Item -LiteralPath $q -Recurse -Force } }

Write-Host "2/3 ligando de novo e gerando o mapa com o Chunky (raio $Raio)..."
$p = Ligar
$null = Esperar $p 'RCON running on' 900 'segunda inicializacao'
Comando $p 'chunky world minecraft:overworld'
Comando $p 'chunky shape square'
Comando $p 'chunky center 0 0'
Comando $p "chunky radius $Raio"
Comando $p 'chunky start'
Start-Sleep -Seconds 10
Comando $p 'chunky confirm'
$ini = Get-Date; $ultimo = ''
while ($true) {
  if ($p.HasExited) { throw "O servidor de teste fechou durante a geracao. Veja $log" }
  $fim = Select-String -LiteralPath $log -Pattern 'Task finished for' -ErrorAction SilentlyContinue | Select-Object -Last 1
  if ($fim) { break }
  $prog = Select-String -LiteralPath $log -Pattern 'Task running for .*Processed: \d+ chunks \(([\d.,]+)%\)' -ErrorAction SilentlyContinue | Select-Object -Last 1
  if ($prog -and $prog.Matches[0].Groups[1].Value -ne $ultimo) { $ultimo = $prog.Matches[0].Groups[1].Value; Write-Host "   $ultimo%" }
  if (((Get-Date) - $ini).TotalMinutes -gt 120) { throw "Geracao passou de 2 horas" }
  Start-Sleep -Seconds 15
}
Desligar $p

Write-Host "3/3 desenhando o mapa..."
Desenhar-Previa $world "$Semente"
Write-Host ""
Write-Host "Gostou? Crie o mundo de verdade com:  novo_mundo.ps1 -Semente $Semente" -ForegroundColor Yellow
