# Relais : améliorations à faire

Liste demandée par l'utilisateur le 2026-12-29. Les pistes sont des points de départ, pas des causes vérifiées.
Quand un point est fini : le cocher ici et le décrire dans `docs/AVANCEMENT.md`.

- [x] **1. Ouverture des portes plus fluide** : fait le 2026-12-29 (`docs/AVANCEMENT.md`, « ouverture des portes »).

- [x] **2. Transition entre les niveaux** : fait le 2026-12-30 (`docs/AVANCEMENT.md`, « transition entre les niveaux »).
  - Pas fait, à décider : afficher les messages du tableau de bord d'origine (« FLOOR NOT SECURED », nom de l'étage).

- [x] **3. Résolution du jeu** : fait le 2026-12-30, vue 3D en 320 × 224 (`docs/AVANCEMENT.md`, « résolution de la vue 3D »).

- [x] **4. Musiques** : fait le 2026-12-30, les 7 morceaux comparés à la Mega Drive (`docs/AVANCEMENT.md`, « musiques »).

- [ ] **5. Niveau sonore des bruitages**
  - D'abord : comparer bruitages, voix et musique avec un enregistrement Mega Drive en combat.
  - Où : `FM_MAX` et `PSG_MAX` dans `tools/dsptab.py`, `DAC_SH` dans `src/dsp.s` (échantillons). `FM_MAX` et `PSG_MAX`
    règlent aussi la musique : pour monter les seuls bruitages FM ou PSG, il faut les reconnaître dans le pilote (`src/snd.s`).
  - Attention à la saturation : la crête mesurée est de 26 059 sur 32 767.
