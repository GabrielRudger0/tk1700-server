"""Gera icones/servidor.ico e icones/modpack.ico (pixel art 32x32: bloco de grama + selo de atualização)."""
import os, random
from PIL import Image

AQUI = os.path.dirname(os.path.abspath(__file__))
N = 32


def bloco():
    im = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    px = im.load()
    rnd = random.Random(1700)
    verde = [(94, 160, 52), (106, 176, 62), (84, 146, 46)]
    terra = [(134, 96, 67), (121, 85, 58), (146, 108, 77), (110, 77, 52)]
    for y in range(2, 30):
        for x in range(2, 30):
            borda = x in (2, 29) or y in (2, 29)
            if y < 9:
                c = rnd.choice(verde)
            elif y < 12 and rnd.random() < 0.55 and x % 3 != 0:
                c = rnd.choice(verde)  # franja de grama
            else:
                c = rnd.choice(terra)
            if borda:
                c = tuple(int(v * 0.6) for v in c)
            px[x, y] = c + (255,)
    return im


def selo(im, cor, escuro, glifo):
    px = im.load()
    cx, cy, r = 22, 22, 9
    for y in range(N):
        for x in range(N):
            d = (x - cx) ** 2 + (y - cy) ** 2
            if d <= r * r:
                px[x, y] = (escuro if d > (r - 1.6) ** 2 else cor) + (255,)
    branco = (255, 255, 255, 255)
    if glifo == "seta":  # seta para cima
        for y in range(16, 29):
            px[22, y] = branco if y > 19 else px[22, y]
        for i in range(5):
            px[22 - i, 16 + i] = branco
            px[22 + i, 16 + i] = branco
            if i < 4:
                px[22 - i, 17 + i] = branco
                px[22 + i, 17 + i] = branco
        for y in range(19, 28):
            px[21, y] = branco
            px[22, y] = branco
            px[23, y] = branco
    return im


def salvar(nome, cor, escuro):
    im = selo(bloco(), cor, escuro, "seta")
    base = im.resize((256, 256), Image.NEAREST)
    base.save(os.path.join(AQUI, nome + ".png"))
    base.save(os.path.join(AQUI, nome + ".ico"), sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])


salvar("servidor", (38, 120, 214), (20, 70, 140))   # azul = servidor
salvar("modpack", (230, 130, 30), (150, 80, 10))    # laranja = modpack
print("ok")
