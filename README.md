# Zero-Tolerance-Jaguar

[![AI-assisted: Claude Code](https://img.shields.io/badge/AI--assisted-Claude%20Code-D97757?logo=claude&logoColor=white)](https://claude.com/claude-code)
[![License: Unlicense](https://img.shields.io/badge/license-Unlicense-blue.svg)](LICENSE)
[![Platform: Atari Jaguar](https://img.shields.io/badge/platform-Atari%20Jaguar-red.svg)](#)

**English** · [Français](#français)

A port of the Mega Drive / Genesis first-person shooter **Zero Tolerance** (Technopop / Accolade,
1994) to the **Atari Jaguar**, made with **[Claude Code](https://claude.com/claude-code)**,
Anthropic's AI coding assistant. The code in this repository (recompiler, runtime, GPU renderers,
DSP sound, test tools) was written by Claude Code, directed and play-tested by a human.

The whole game runs from the original Mega Drive ROM.

### How it works

- **Static recompiler** (`tools/recomp/`): translates the game's 68000 code into 68000 code for the
  Jaguar ahead of time: addresses are moved, and every access to the Mega Drive hardware becomes a
  call to the runtime. It is guided by execution traces of the original game (`analysis/coverage`:
  code addresses only, no game data).
- **Runtime** (`src/hal.s`, `src/vdp.s`): the Mega Drive hardware the game relies on: video chip
  registers, memory and transfers, joypad, access to the sound processor.
- **3D view** (`src/raywalk.s`, `src/r3d.s`, `src/gpu3d.s`): the game's own rules still decide which
  walls are visible, with a faster search; the GPU and the blitter draw them full screen, 320×224 in
  16-bit colour, instead of the original small window. The camera moves smoothly between two game
  steps, textures and sprites are smoothed (Scale2x), and the sky is a separate Object Processor
  object.
- **HUD** (`src/hud.s`): the original dashboard is gone; the weapon, inventory, counters and portrait
  are shown over the view.
- **2D screens** (`src/gpu.s`, `src/gpu2d*.s`): logos, title, menus and briefings are drawn by the GPU
  and the blitter from the emulated video memory. Checkerboards of two colours (dithering) are replaced by
  the colour in between; everything else is identical to the original.
- **Sound** (`src/snd.s`, `src/dsp.s`): the game's Z80 sound driver is translated to 68000 code
  (`tools/z80recomp.py`), and the DSP synthesizes the music and sound effects and plays the voices.
  The DSP models the sound chip's FM channels (4 operators, 8 algorithms, feedback, envelopes)
  and its output converter, with a slightly softer output.
- **Save** (`src/save.s`): the password of the last completed level is kept in the cartridge EEPROM.

### Status

The game is playable from the logos to the levels. All 44 levels were started and played
automatically for a short time without any error, and their 3D pictures match a reference renderer.
With the console's timing (jagrun, NTSC), four levels measured run at 17 to 23 frames per second and
10 to 12 game steps per second (about 11 on the Mega Drive). The slowest long corridors and large open
areas measured run at 8 to 11 game steps per second.

Testing is done in jagrun (jaguar-tools), MAME, Virtual Jaguar and JagMCP; earlier builds were also
played in BigPEmu. **The port has not been tried on a real console yet**: tests are welcome, see the
[test sheet](docs/FICHE_TEST.md).

### Controls

D-pad = move and turn, **B** = fire, **A** and **C** = the Mega Drive's A and C actions, **Pause** or
**Option** = Start (map, skip screens), **1** = show or hide the small map during play.
**\* + # + Option** on the title screen erases the save.

### Building

Requirements:
- Windows and Python 3 with `z80dis` (`pip install z80dis`),
- [JagStudio](https://jagstudio.reboot-games.com/), for `rmac`, `rln`, `include/JAGUAR.INC` and
  `include/Univ.bin`: set `JAGSTUDIO` to its `buildfiles` directory (default
  `D:\source_codes\jagstudio\buildfiles`),
- the original ROM, *Zero Tolerance (USA, Europe).md* (SHA-1
  `d6d9733a619ba6be0dd76591d8dec621e4fdc17e`), in this directory or its parent (or `ZT_MDROM`).

```
python build.py              # recompile the game and build build/zt.j64 (4 MB cartridge image)
python build.py --norecomp   # faster: keep the game code already translated
python build.py --release    # also copy the ROM to ../output (replaces the previous one; not with --norecomp)
```

With the environment variable `ZT_DIAG=1`, the build is the diagnostic ROM for console testers: start-up
steps shown by the border colour, speed measurements, and an error code if the game crashes.

### Tools and tests

- `tools/emucheck.py`: the ROM in jagrun ([jaguar-tools](https://github.com/budfolk/jaguar-tools)), NTSC
  and PAL, from random RAM, and in Virtual Jaguar (`--game`: up to the 3D view,
  and the save in the EEPROM).
- `tools/r3dcheck.py`: plays the 44 levels and compares the 3D pictures with a reference renderer
  written in Python; also a door, a lift and the end of a zone (about ten minutes).
- `tools/viewcheck.py`: the walls and objects found by `src/raywalk.s` compared with those of the
  original code, on random views of 16 levels (three minutes, then under one; needs `unicorn`).
- `tools/weapcheck.py`: every weapon has its own picture and reaches the bottom of the view, also when
  walking; the small map (key 1) and the portrait are right; the tower in the sky of zone 2 stays behind;
  while firing, the weapon and the inventory are pixel by pixel what the game draws (two minutes).
- `tools/check2d.py`: the still screens and the scrolling title, pixel by pixel, against a Mega Drive VDP in
  Python, in jagrun.
- `tools/fbcmp.py`: the 2D renderer compared with its reference, line by line, in MAME.
- `tools/hwcheck.py`: rules the real console enforces but emulators do not.
- `tools/sndeq.py`: two builds of the sound driver give the same writes to the sound chips.
- `tools/songcheck.py`: the game's 7 songs, each played alone, compared with the Mega Drive in MAME (about
  a minute; the recordings stay in `work/songs`). `--sounds`: the level of its 155 effects and voices.
- `tools/perf.py`: speed of the 3D view with the console's timing.

They also need `numpy`, `pillow` and `capstone`. The emulators' paths are set with `JAGRUN`, `VJAG`, `MAME`
and `JAGROMS`. The development log and the design notes are in `docs/` (in French).

### Legal

**No ROM is included.** You need your own copy of *Zero Tolerance* for the Mega Drive / Genesis. The ROM
built from it contains the game's data: do not distribute it. Zero Tolerance belongs to its respective
owners. This project is not affiliated with them. The code in this repository is public domain (see
[LICENSE](LICENSE)).

---

## Français

**[English](#zero-tolerance-jaguar)** · Français

Un portage du jeu de tir à la première personne Mega Drive **Zero Tolerance** (Technopop / Accolade,
1994) sur **Atari Jaguar**, réalisé avec **[Claude Code](https://claude.com/claude-code)**, l'assistant
de programmation IA d'Anthropic. Le code de ce dépôt (recompilateur, runtime, rendus GPU, son DSP,
outils de test) a été écrit par Claude Code, dirigé et testé manette en main par un humain.

Le jeu complet tourne à partir de la ROM Mega Drive d'origine.

### Fonctionnement

- **Recompilateur statique** (`tools/recomp/`) : traduit à l'avance le code 68000 du jeu en code 68000
  pour la Jaguar : les adresses sont déplacées, et chaque accès au matériel de la Mega Drive devient un
  appel au runtime. Il est guidé par des traces d'exécution du jeu d'origine (`analysis/coverage` :
  uniquement des adresses de code, aucune donnée du jeu).
- **Runtime** (`src/hal.s`, `src/vdp.s`) : le matériel Mega Drive dont le jeu a besoin : registres,
  mémoire et transferts du processeur vidéo, manette, accès au processeur sonore.
- **Vue 3D** (`src/raywalk.s`, `src/r3d.s`, `src/gpu3d.s`) : les règles du jeu décident toujours quels murs
  sont visibles, avec une recherche plus rapide ; le GPU et le blitter les dessinent en plein écran, en
  320×224 et 16 bits, au lieu de la petite fenêtre d'origine. La caméra glisse entre deux pas du jeu, les
  textures et les sprites sont lissés (Scale2x), et le ciel est un objet à part de l'Object Processor.
- **HUD** (`src/hud.s`) : le tableau de bord d'origine disparaît ; l'arme, l'inventaire, les compteurs et
  le portrait sont affichés par-dessus la vue.
- **Écrans 2D** (`src/gpu.s`, `src/gpu2d*.s`) : logos, titre, menus et briefings sont dessinés par le GPU et
  le blitter à partir de la mémoire vidéo émulée. Les damiers de deux couleurs (tramage) sont remplacés par
  la couleur intermédiaire ; le reste est identique à l'original.
- **Son** (`src/snd.s`, `src/dsp.s`) : le pilote son Z80 du jeu est traduit en code 68000
  (`tools/z80recomp.py`), et le DSP synthétise la musique et les bruitages et joue les voix. Le DSP
  reproduit les voix FM de la puce sonore (4 opérateurs, 8 algorithmes, réinjection, enveloppes)
  et son convertisseur de sortie, avec un son un peu adouci.
- **Sauvegarde** (`src/save.s`) : le mot de passe du dernier niveau terminé est gardé dans l'EEPROM de la
  cartouche.

### État

Le jeu est jouable des logos aux niveaux. Les 44 niveaux ont été lancés et joués automatiquement un court
moment sans aucune erreur, et leurs images 3D correspondent à un rendu de référence. Avec la cadence de la
console (jagrun, NTSC), quatre niveaux mesurés donnent 17 à 23 images par seconde et 10 à 12 pas de jeu
par seconde (environ 11 sur Mega Drive). Les longs couloirs et les grands espaces les plus lents mesurés
donnent 8 à 11 pas de jeu par seconde.

Les tests se font avec jagrun (jaguar-tools), MAME, Virtual Jaguar et JagMCP ; des versions précédentes ont
aussi été jouées dans BigPEmu. **Le portage n'a pas encore été essayé sur une vraie console** : les essais
sont les bienvenus, voir la [fiche de test](docs/FICHE_TEST.md#français).

### Commandes

Croix = avancer, reculer, tourner, **B** = tir, **A** et **C** = actions A et C de la Mega Drive, **Pause** ou
**Option** = Start (carte, passer les écrans), **1** = afficher ou masquer la petite carte en jeu.
**\* + # + Option** sur l'écran titre efface la sauvegarde.

### Compilation

Prérequis :
- Windows et Python 3 avec `z80dis` (`pip install z80dis`),
- [JagStudio](https://jagstudio.reboot-games.com/), pour `rmac`, `rln`, `include/JAGUAR.INC` et
  `include/Univ.bin` : la variable `JAGSTUDIO` donne son dossier `buildfiles` (par défaut
  `D:\source_codes\jagstudio\buildfiles`),
- la ROM d'origine, *Zero Tolerance (USA, Europe).md* (SHA-1
  `d6d9733a619ba6be0dd76591d8dec621e4fdc17e`), dans ce dossier ou le dossier parent (ou `ZT_MDROM`).

```
python build.py              # recompile le jeu et produit build/zt.j64 (image de cartouche de 4 Mo)
python build.py --norecomp   # plus rapide : garde le code du jeu déjà traduit
python build.py --release    # copie aussi la ROM dans ../output (remplace la précédente ; pas avec --norecomp)
```

Avec la variable d'environnement `ZT_DIAG=1`, on obtient la ROM de diagnostic pour les testeurs sur console :
étapes du démarrage indiquées par la couleur de la bordure, mesures de vitesse, et code d'erreur si le jeu
plante.

### Outils et tests

- `tools/emucheck.py` : la ROM dans jagrun ([jaguar-tools](https://github.com/budfolk/jaguar-tools)), en NTSC
  et en PAL, avec une RAM aléatoire, et dans Virtual Jaguar (`--game` : jusqu'à la vue 3D,
  et la sauvegarde dans l'EEPROM).
- `tools/r3dcheck.py` : joue les 44 niveaux et compare les images 3D à un rendu de référence écrit en Python
  ; aussi une porte, un ascenseur et une fin de zone (environ dix minutes).
- `tools/viewcheck.py` : les murs et objets trouvés par `src/raywalk.s` comparés à ceux du code d'origine,
  sur des vues au hasard de 16 niveaux (trois minutes, puis moins d'une ; demande `unicorn`).
- `tools/weapcheck.py` : chaque arme a sa propre image et touche le bas de la vue, aussi en marchant ; la
  petite carte (touche 1) et le portrait sont justes ; la tour dans le ciel de la zone 2 reste derrière ;
  pendant les tirs, l'arme et l'inventaire sont au pixel près ce que le jeu dessine (deux minutes).
- `tools/check2d.py` : les écrans fixes et le titre qui défile, pixel par pixel, comparés à un VDP Mega Drive
  écrit en Python, sous jagrun.
- `tools/fbcmp.py` : le rendu 2D comparé à sa référence, ligne par ligne, dans MAME.
- `tools/hwcheck.py` : les règles que la vraie console impose et que les émulateurs ignorent.
- `tools/sndeq.py` : deux versions du pilote son donnent les mêmes écritures vers les puces sonores.
- `tools/songcheck.py` : les 7 morceaux du jeu, joués seuls, comparés à la Mega Drive sous MAME (environ une
  minute ; les enregistrements restent dans `work/songs`). `--sounds` : le niveau de ses 155 bruitages et voix.
- `tools/perf.py` : vitesse de la vue 3D avec la cadence de la console.

Ils demandent aussi `numpy`, `pillow` et `capstone`. Les chemins des émulateurs se règlent avec `JAGRUN`,
`VJAG`, `MAME` et `JAGROMS`. Le journal de développement et les notes de conception sont dans `docs/`.

### Mentions légales

**Aucune ROM n'est incluse.** Il faut votre propre copie de *Zero Tolerance* pour Mega Drive. La ROM produite
contient les données du jeu : ne la distribuez pas. Zero Tolerance appartient à ses ayants droit respectifs.
Ce projet n'est pas affilié à ceux-ci. Le code de ce dépôt est dans le domaine public (voir
[LICENSE](LICENSE)).
