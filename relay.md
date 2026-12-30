# Relais : améliorations à faire

Liste demandée par l'utilisateur le 2026-12-29. Les pistes sont des points de départ, pas des causes vérifiées.
Quand un point est fini : le cocher ici et le décrire dans `docs/AVANCEMENT.md`.

- [x] **1. Ouverture des portes plus fluide** : fait le 2026-12-29 (`docs/AVANCEMENT.md`, « ouverture des portes »).

- [x] **2. Transition entre les niveaux** : fait le 2026-12-30 (`docs/AVANCEMENT.md`, « transition entre les niveaux »).
  - Pas fait, à décider : afficher les messages du tableau de bord d'origine (« FLOOR NOT SECURED », nom de l'étage).

- [x] **3. Résolution du jeu** : fait le 2026-12-30, vue 3D en 320 × 224 (`docs/AVANCEMENT.md`, « résolution de la vue 3D »).

- [x] **4. Musiques** : fait le 2026-12-30, les 7 morceaux comparés à la Mega Drive (`docs/AVANCEMENT.md`, « musiques »).

- [x] **5. Niveau sonore des bruitages et des voix** : fait le 2026-12-30 (`docs/AVANCEMENT.md`, « niveau des bruitages »).

- [ ] **6. Image décalée vers le bas, cas restants** (trouvé le 2026-12-30 pendant les contrôles du son, pas encore corrigé)
  - Mesuré en jeu simulé, NTSC : 5 trames sur 4 200 avec les sons du point 5, 1 sur 4 200 juste avant ; `emucheck --game`
    de la version DIAG en signale 2 sur 300, toujours les mêmes.
  - Cause : les interruptions restent masquées trop longtemps dans `$1566` et `$7EC` (17 à 19 lignes au lieu de 14 au plus).
  - Piste : `gm_mask` à la place du masque, comme pour `$7AE`, `$1528` et `$D796` (`docs/AVANCEMENT.md`, « image décalée »).
