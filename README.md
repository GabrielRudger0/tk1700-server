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