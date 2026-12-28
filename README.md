# Zero Tolerance pour Atari Jaguar

**Français** | [English](README.en.md)

Portage non officiel sur Atari Jaguar de *Zero Tolerance*, le FPS sorti sur Mega Drive en 1994.

La logique du jeu d'origine est conservée : son code 68000 est traduit automatiquement pour la Jaguar.
L'affichage, le son et les accès au matériel sont réécrits :

- vue 3D plein écran en 320×200, 16 bits, dessinée par le GPU et le blitter, textures et sprites lissés ;
- écrans 2D (titre, menus, briefings) identiques à l'original ;
- musique, bruitages et voix joués par le DSP, avec un timbre plus simple que sur Mega Drive ;
- progression sauvegardée dans l'EEPROM de la cartouche ;
- NTSC et PAL.

**Aucune ROM ni donnée graphique ou sonore du jeu n'est fournie ici.** Il faut votre propre copie de la
version Mega Drive.

## État

Le jeu est jouable sous émulateur, et les 44 niveaux ont été contrôlés. **Il n'a pas encore été essayé sur
une vraie console.** Dans un émulateur réglé sur la vitesse de la console (NTSC), trois niveaux mesurés
donnent 18 à 22 images par seconde. Les longs couloirs sont plus lents.

## Construire la ROM

Il faut Windows et :

- Python 3.12 et le paquet `z80dis` (`pip install z80dis`) ;
- [JagStudio](https://jagstudio.reboot-games.com/), pour l'assembleur `rmac` et l'éditeur de liens `rln` ;
- la ROM `Zero Tolerance (USA, Europe).md` (2 Mo, SHA-1 `d6d9733a619ba6be0dd76591d8dec621e4fdc17e`),
  dans ce dossier ou dans le dossier parent.

Dans PowerShell :

```powershell
$env:JAGSTUDIO = "C:\chemin\vers\jagstudio\buildfiles"
python build.py
```

La cartouche (4 Mo) est `build\zt.j64`. Si la ROM Mega Drive est rangée ailleurs, indiquez son chemin dans
la variable `ZT_MDROM`.

| Commande | Effet |
|---|---|
| `python build.py --norecomp` | plus rapide : ne retraduit pas le code du jeu |
| `python build.py --release` | copie aussi la ROM, datée, dans `..\output` |
| `$env:ZT_DIAG = "1"` avant `build.py` | ROM de diagnostic : vitesse et codes d'erreur à l'écran |

## Commandes du jeu

| Jaguar | Action |
|---|---|
| Croix | avancer, reculer, tourner |
| B | tirer |
| A, C | actions A et C de la Mega Drive |
| Pause ou Option | Start (carte, passer les écrans) |
| * + # + Option, sur l'écran titre | effacer la sauvegarde |

## Tester sur une console

Les essais sur une vraie Jaguar sont les bienvenus. La [fiche de test](docs/FICHE_TEST.md) explique quoi
regarder et quoi noter.

## Contenu du dépôt

| Dossier | Contenu |
|---|---|
| `src/` | code Jaguar : 68000, GPU et DSP |
| `tools/recomp/` | traducteur du code 68000 du jeu |
| `tools/z80recomp.py` | traducteur du pilote son Z80 |
| `tools/assets/` | conversion des textures |
| `tools/` | essais et mesures sous émulateur |
| `analysis/` | désassembleur et traces d'exécution lues par le traducteur |
| `docs/` | [plan](docs/PLAN.md), [journal](docs/AVANCEMENT.md), [traduction du code](docs/RECOMP.md), [mémoire](docs/RAM_MAP.md), [rendu 2D](docs/PLAN_2D_CALQUES.md) |

Les contrôles demandent en plus `numpy`, `pillow`, `capstone` et des émulateurs (MAME, jagrun, Virtual
Jaguar). Leurs chemins par défaut sont ceux du PC de développement ; ils se changent avec les variables
`MAME`, `JAGROMS`, `JAGRUN` et `VJAG`. Chaque outil décrit son usage au début de son fichier.

## Licence

Le code de ce dépôt est dans le domaine public ([Unlicense](LICENSE)). Cela ne couvre pas le jeu : *Zero
Tolerance* et ses données restent la propriété de leurs ayants droit. Ce projet n'est lié ni à eux ni à Atari.
