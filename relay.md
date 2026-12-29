# Relais : améliorations à faire

Liste demandée par l'utilisateur le 2026-12-29. Les pistes sont des points de départ, pas des causes vérifiées.
Quand un point est fini : le cocher ici et le décrire dans `docs/AVANCEMENT.md`.

- [ ] **1. Ouverture des portes plus fluide**
  - Piste : la caméra glisse déjà entre deux pas du jeu (10 à 12 par seconde) ; voir si la position de la porte avance
    seulement à chaque pas, et la faire glisser de la même façon.
  - Où : `src/r3d.s`, `src/raywalk.s` (`.probe`, portes déjà vues), `$009226` dans `docs/RAM_MAP.md` (cases spéciales).
  - Contrôles : `tools/r3dcheck.py` (le niveau 9 a une porte coulissante), `tools/viewcheck.py`.

- [ ] **2. Transition entre les niveaux** (il manque sans doute une animation)
  - D'abord : enregistrer la même transition sur Mega Drive (MAME) et sur Jaguar, et comparer image par image.
  - Où : `src/r3d.s` (`r3d_hold`), `tools/recomp/config.py` (fondus autour de la boucle de jeu, `$1A44` = fin de zone).
  - À tester : changement de niveau, fin de zone, mort d'un commando.

- [ ] **3. Résolution du jeu**, surtout les parties 3D
  - État actuel : vue 3D en 320 × 200, 16 bits (`src/mem.inc`) ; écrans 2D en 320 × 224, 8 bits (`src/main.s`).
  - À vérifier : proportions de l'image, bords de l'écran en NTSC et en PAL, netteté des textures et des sprites.
  - Attention : plus de pixels coûte de la vitesse. Mesurer avec `tools/perf.py` avant et après.

- [ ] **4. Musiques : encore améliorer le rendu**
  - État actuel : FM à 4 opérateurs dans `src/dsp.s` ; écart de timbre de 5,2 dB avec la Mega Drive sur le titre.
  - Pas encore fait : comparer les musiques des niveaux (seul le titre l'a été).
  - Outil : `tools/wavcmp.py` (compare deux enregistrements). Charge du DSP : 59 % avec les 24 opérateurs.

- [ ] **5. Niveau sonore des bruitages**
  - D'abord : comparer bruitages, voix et musique avec un enregistrement Mega Drive en combat.
  - Où : `FM_MAX` et `PSG_MAX` dans `tools/dsptab.py`, `DAC_SH` dans `src/dsp.s` (échantillons). `FM_MAX` et `PSG_MAX`
    règlent aussi la musique : pour monter les seuls bruitages FM ou PSG, il faut les reconnaître dans le pilote (`src/snd.s`).
  - Attention à la saturation : la crête mesurée est de 26 059 sur 32 767.
