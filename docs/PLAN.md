# Zero Tolerance → Atari Jaguar : plan de portage

Date : 2026-10-11
Source : `Zero Tolerance (USA, Europe).md` (Mega Drive, Technopop/Accolade 1994, 2 Mo,
SHA-1 `d6d9733a619ba6be0dd76591d8dec621e4fdc17e`)
Cible visuelle : `Wolfenstein 3D (World).j64` (Jaguar, id/Atari 1994)
Référence technique : `D:\source_codes\atari-jaguar-game-dev\SKILL.md`

---

## 0. Décisions (2026-10-11)

1. **Logique d'origine conservée seulement si elle ne dégrade pas les performances.** La phase 1
   mesure le temps 68000 de la logique (hors rendu 3D) par image ; si le 68000 Jaguar (ralenti
   par le partage du bus avec le GPU et par les lectures en ROM) ne tient pas la cadence, les
   parties trop lentes sont réécrites (en 68000 optimisé ou sur le GPU/DSP).
2. **HUD minimisé** pour laisser le maximum de place à la vue en raycast. **Intro, titre, menus,
   briefings, fiches** : identiques à l'original, seule la résolution change (résolution native
   Jaguar, plein écran).
3. **Pas de console sur place** : tests sous émulateurs, puis builds envoyés à des testeurs qui ont
   une Jaguar. Chaque build livré aux testeurs est accompagné d'une ROM de diagnostic (couleur de
   fond par étape de démarrage, cf. skill) et d'une fiche de test courte.

---

## 1. Constats de départ

### Le jeu source

- CPU principal **68000** (7,67 MHz), son sur **Z80 + YM2612 + PSG**.
- Vecteurs : reset $000200, VBlank (niveau 6) $000AA2, HBlank (niveau 4) $01C254.
- RAM de travail $FF0000-$FFFFFF, adressée surtout en absolu long (~2 000 références `$00FFxxxx`).
- ~360 références directes au VDP ($C00000/$C00004), ~90 au Z80 / bus Z80 / ports manette.
- 248 Ko de ROM libres ; 3 zones (station orbitale, immeuble, sous-sols), 40 niveaux, 5 commandos.
- Rendu 3D : vue étroite (~256×80) au centre d'un tableau de bord très chargé, murs texturés sur
  grille, sol en dégradé, ciel étoilé dans la baie d'amarrage, arme du joueur en bas.
- Écrans hors jeu : logos, titre, briefing défilant, fiches des commandos, carte (Start), mot de
  passe, options/sound test.

### La cible visuelle (Wolf3D Jaguar, capturé sous MAME)

- Vue 3D **plein écran**, couleurs 16 bits, textures haute résolution lissées.
- Plafond et sol unis, pas d'éclairage par distance.
- Arme tenue au centre-bas en grand sprite 16 bits.
- Pas de barre d'état : santé et munitions en gros chiffres en surimpression sur la vue.

### Outils déjà présents sur la machine (rien à télécharger pour l'instant)

| Outil | Emplacement |
|-------|-------------|
| rmac, rln, JAGUAR.INC, Univ.bin, jcp | `D:\source_codes\jagstudio\buildfiles\` |
| MAME 0.289 (genesis + jaguar, Lua) | `..\Wacky Races\tools\mame\mame.exe` |
| BIOS Jaguar pour MAME | `..\Wacky Races\tools\jagroms\jaguar\` |
| jagemu / jagrun (jaguar-tools 20261227 : cadencement mesuré sur console, RAM aléatoire, audit) | `D:\source_codes\jaguar-tools-20261227\bin\` |
| JagMCP 0.1.7 (cœur MiSTer, cycle par cycle, démarrage par le BIOS ; lent) | `D:\source_codes\JagMCP-v0.1.7-windows-x64\` |
| Virtual Jaguar 3.13.1 (sans fenêtre : `--headless`) | `D:\source_codes\VirtualJaguar\` |
| BigPEmu | `jagstudio\buildfiles\bin\` |
| Python 3.12 + capstone, numpy, Pillow | installé |

À créer : désassembleur/recompilateur 68000 → source rmac, outils d'extraction d'assets ZT,
scripts de test MAME (synchro Mega Drive ↔ Jaguar). Le `jagwave.rom` de MAME a une somme de
contrôle incorrecte (sans effet tant qu'on n'utilise pas la table d'ondes du DSP).

---

## 2. Architecture retenue (recommandée)

**Le code du jeu d'origine tourne sur le 68000 de la Jaguar ; seul l'affichage est réécrit.**

Le 68000 de la Jaguar exécute le même jeu d'instructions que celui de la Mega Drive, à 13,3 MHz.
Toute la logique (déplacements, IA, armes, objets, ascenseurs, mots de passe, menus) est reprise
telle quelle, ce qui garantit un gameplay identique. C'est le principe qui a fonctionné pour
Wacky Races, en plus simple : pas de traduction de jeu d'instructions, seulement une
**relocalisation** et le remplacement des accès au matériel Mega Drive.

```
             ROM Mega Drive (inchangée, dans la cartouche Jaguar à $A00000)
                              │  données lues en place
68000 Jaguar ── code ZT relocalisé (source rmac générée) ── appels HAL
     │                                          │
     │  état du jeu (RAM ZT à $1F0000)          ├─ VDP émulé (VRAM/CRAM/VSRAM en RAM) ─┐
     ▼                                          ├─ manette Jaguar → manette MD         │
GPU (Tom) ─ raycaster plein écran style Wolf3D ◄┘ (en jeu)                            │
     │      murs, sprites, arme, HUD superposé                                         │
     │    ─ moteur de rendu VDP (hors jeu : titre, briefings, carte, menus) ◄─────────┘
     ▼
OP : framebuffer 16 bits, triple buffer      DSP (Jerry) : son (FM + PSG + échantillons)
```

### 2.1 Recompilation statique 68000 → 68000 (outil `tools/recomp/`)

- Désassemblage guidé par des **traces d'exécution MAME** (débogueur `trace` sur la version
  Mega Drive, parcours de tous les écrans et de plusieurs niveaux) + table des points d'entrée.
- Génération d'un source rmac où :
  - les adresses ROM `$000000-$1FFFFF` deviennent `$A00000+` (ROM ZT placée à $A00000 dans une
    cartouche de 4 Mo ; le code Jaguar et les assets convertis occupent $802000-$9FFFFF) ;
  - la RAM `$FF0000-$FFFFFF` devient `$1F0000-$1FFFFF` en DRAM (adressage court
    `$FFFFxxxx.w` réécrit en absolu long) ;
  - chaque accès VDP / Z80 / ports d'E/S devient un appel à la couche HAL ;
  - les tables de pointeurs (sauts indirects, listes de données) sont relocalisées, repérées par
    analyse + traces ; un contrôle à l'exécution signale tout pointeur non relocalisé.
- Le code s'exécute depuis la DRAM (copié au démarrage, règle 8 du skill), les données restent en ROM.

### 2.2 Couche d'abstraction matérielle (HAL, 68000 + GPU)

- **Démarrage** conforme au skill : OP sur un stop object à soi d'abord, OLP écrit par le GPU,
  vidéo NTSC/PAL lue dans CONFIG, accès longs uniquement aux RISC.
- **Interruptions** : la VBlank Jaguar appelle le gestionnaire VBlank de ZT ; le HBlank MD est
  émulé seulement si l'analyse montre qu'il sert (effets raster des écrans fixes).
- **VDP émulé** : écritures registres/VRAM/CRAM/VSRAM, DMA (copie, remplissage) ; le GPU
  dessine plans A/B, fenêtre et sprites dans un framebuffer 16 bits, agrandi par l'OP pour
  remplir l'écran. Sert aux écrans hors jeu, avec un rendu identique à l'original.
- **Manette** : B = tir (B MD), A et C = A et C MD, Pause = Start, Option = carte.
  Normes Atari : Pause affiche « PAUSED », * + # = retour au titre.
- **Z80** : bus simulé (requêtes acceptées) ; les commandes son envoyées par le 68000 sont
  interceptées et transmises au DSP.

### 2.3 Rendu 3D « style Wolfenstein 3D » (GPU)

- La routine de rendu 3D de ZT est identifiée puis remplacée : le jeu continue de calculer
  (position, angle, carte, ennemis, objets), le GPU dessine à partir de cet état.
  Toute partie du moteur d'origine qui a un effet sur le jeu (visée, visibilité des ennemis,
  collisions) est conservée.
- **Vue plein écran** 320×~200 en 16 bits, triple buffer, ~20-30 images/s (comme Wolf3D).
- **Murs** : textures ZT extraites, converties en 16 bits, agrandies ×2/×4 avec un filtre de
  lissage (outil Python hors ligne) pour obtenir l'aspect net et lisse de Wolf3D.
- **Sol / plafond** unis comme Wolf3D ; décors spécifiques de ZT gardés là où ils comptent
  (espace étoilé visible depuis la baie d'amarrage).
- **Sprites** (ennemis, objets, portes) : colonnes mises à l'échelle avec un z-buffer par colonne.
- **Arme** en grand sprite centré en bas, animée au tir.
- **HUD minimal** : barre de bord ZT supprimée ; santé, munitions et arme en surimpression façon
  Wolf3D ; portrait du commando et état du gilet en petits éléments ; carte sur Option.
- Transitions : fondus d'entrée/sortie de niveau.

### 2.4 Son (DSP)

- Analyse du pilote son Z80 (format des séquences en ROM 68000).
- Cible : séquenceur réimplémenté + synthèse FM 4 opérateurs (6 voies) et PSG sur le DSP,
  sortie I2S. Bruitages : échantillons.
- Repli si la FM coûte trop : musiques enregistrées sous MAME, compressées (ADPCM 4 bits) et
  lues en continu depuis la ROM (cartouche de 6 Mo si nécessaire).

### 2.5 Alternative écartée (à reconsidérer si la relocalisation échoue)

Réécrire tout le jeu en moteur neuf (logique recodée, niveaux et graphismes extraits de la
ROM). Plus de liberté, mais il faudrait réimplémenter à la main l'IA, les armes, les objets et
les 40 niveaux, avec un risque élevé d'écarts de gameplay.

---

## 3. Phases et livrables

| Phase | Contenu | Jalon vérifiable |
|-------|---------|------------------|
| **0. Mise en place** | Arborescence, scripts MAME, inventaire outils | ✅ fait (captures de référence ZT et Wolf3D) |
| **1. Rétro-ingénierie** | Traces de couverture, désassembleur, carte RAM (joueur, angle, ennemis, objets), format des niveaux, décompresseur(s), routine de rendu 3D, pilote son, usage du HBlank | `analysis/` : désassemblage commenté + `RAM_MAP.md` + extraction d'un niveau en image |
| **2. Recompilateur** | Générateur de source rmac relocalisé, appels HAL, build de la cartouche | La ROM Jaguar assemble et le 68000 exécute le code ZT |
| **3. HAL Jaguar** | Démarrage, VBlank, VDP émulé sur GPU, manette, Z80 simulé | Logos, titre, briefing, fiches et carte identiques à la Mega Drive |
| **4. Assets** | Extraction textures/sprites/armes/polices, conversion 16 bits, lissage | Planche de textures et de sprites en PNG |
| **5. Raycaster** | Murs, sol/plafond, sprites, arme, HUD superposé | Niveau 1 jouable avec le look Wolf3D |
| **6. Son** | DSP : FM + PSG + échantillons, ou repli ADPCM | Musiques et bruitages comparés aux enregistrements MAME (FFT) |
| **7. Finition** | Pause, sauvegarde EEPROM de la progression, PAL/NTSC, normes Atari | Les 40 niveaux parcourus |
| **8. Validation** | Contrôle automatique des règles matérielles et des résultats en retard (`tools/hwcheck.py`), jagrun NTSC et PAL + Virtual Jaguar (`tools/emucheck.py`), JagMCP (`tools/jmcp.py`), MAME, BigPEmu, console réelle | ROM finale dans `output/` |

### Méthode de test principale : synchronisation Mega Drive ↔ Jaguar

Comme la logique est identique, la même séquence de touches doit donner le **même contenu de
RAM ZT** sous MAME genesis et sous MAME jaguar, image par image. Un script Lua compare les deux
et indique la première divergence : c'est la détection la plus rapide des erreurs de
relocalisation. Les écrans hors jeu se comparent aussi image par image.

---

## 4. Risques principaux

| Risque | Parade |
|--------|--------|
| Pointeurs ROM/RAM non repérés dans les données | Traces + test de synchro ; contrôle à l'exécution des adresses hors zones |
| Code dépendant du timing VDP (DMA, HBlank, attente de VBlank) | Émulation des bits d'état VDP utilisés ; analyse des boucles d'attente |
| Moteur 3D ZT mêlé à la logique (tir, visibilité) | Garder les calculs utiles, ne supprimer que l'écriture des tuiles |
| Performances du raycaster plein écran | Code GPU en RAM locale, Blitter pour les remplissages, cadence découplée de la logique (60 Hz) |
| Synthèse FM trop lourde pour le DSP | Repli musiques ADPCM en flux |
| Écarts émulateur / console | Règles du skill, vérification capstone, test sur console (SkunkBoard) |

---

## 5. Arborescence du projet

```
Zero-Tolerance-Jaguar/
├── build.py                 # analyse + recompilation + assemblage → build/zt.j64
├── docs/PLAN.md, RAM_MAP.md, AVANCEMENT.md
├── analysis/                # désassembleur, traces, points d'entrée (adresses uniquement)
├── tools/recomp/            # recompilateur 68000 → rmac
├── tools/assets/            # extraction et conversion des graphismes ZT
├── tools/mame/              # scripts Lua (captures, synchro, couverture)
├── hal/                     # boot, VBlank, VDP émulé, manette, Z80 simulé (68000)
├── gpu/                     # raycaster, rendu VDP (GPU)
├── dsp/                     # son
└── output/                  # ROM livrées, nom daté (build.py --release)
```

Aucune donnée du jeu n'est versionnée : le build relit la ROM d'origine.
