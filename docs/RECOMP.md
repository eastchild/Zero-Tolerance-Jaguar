# Recompilateur 68000 → 68000 (relocalisation)

Le code de Zero Tolerance est désassemblé (analysis/zdis.py, guidé par les traces MAME) puis
réémis en source rmac pour la Jaguar. Les instructions restent les mêmes ; seules les adresses
et les accès au matériel changent.

## Placement mémoire (Jaguar)

| Zone MD | Jaguar | Contenu |
|---------|--------|---------|
| ROM $000000-$01FFFF (code + îlots de données) | DRAM, section de code | traduit : code réassemblé, données recopiées telles quelles (`dc.b`) avec leurs étiquettes |
| autres îlots de code ($52C7E, $5711E, $57B5A, $C5B38, $CAA4E, $CB1E4, $10B11A, $10CC5C…) | DRAM | idem, avec les données qu'ils adressent en PC-relatif |
| ROM entière $000000-$1FFFFF | cartouche $A00000-$BFFFFF | image d'origine (pointeurs de données relocalisés), lue en place |
| RAM $FF0000-$FFFFFF | DRAM $1F0000-$1FFFFF | RAM de travail |

## Règles de traduction

1. **RAM** : opérandes absolus `$FFxxxx` (long ou court `$FFFFxxxx.w`) → `$1Fxxxx.l`.
   Les accès `d16(a6)` (a6 = $FF8000) sont inchangés : seul le `lea`/`movea #$FF8000` change.
2. **ROM** : références PC-relatives vers une étiquette traduite → inchangées (étiquette).
   Références absolues vers la ROM → étiquette traduite si la zone est recopiée, sinon
   `$A00000+adresse`.
3. **Immédiats longs** : `#$00FFxxxx` → `#$001Fxxxx` ; `#$000xxxxx` relocalisé seulement s'il est
   reconnu comme adresse de donnée (usage en `movea`/`lea`, liste manuelle).
4. **Pointeurs de code** : jamais relocalisés. Ils restent des adresses MD dans la RAM et dans les
   tables. Tout `jmp`/`jsr` indirect passe par `hal_dispatch` (recherche dichotomique dans la
   table MD → Jaguar des points d'entrée ; adresse inconnue → écran de diagnostic).
   Un `lea code(pc),aN` produit l'adresse MD (`movea.l #$xxxx,aN`) pour rester cohérent.
5. **Tables de sauts** PC-relatives (`jmp tab(pc,dN)` vers des `bra.w`, ou tables d'offsets
   `dc.w cible-tab`) : réémises avec des étiquettes et des tailles forcées.
6. **Matériel** : chaque instruction qui touche le VDP ($C000xx), les ports d'E/S ($A100xx), le
   Z80 ($A0xxxx, $A11100, $A11200) est remplacée par un appel HAL qui reproduit l'effet
   (registres sauvegardés, taille de l'accès respectée).
7. **Pointeurs de données dans les données ROM** (tables de niveaux, de sprites…) : relocalisés
   dans l'image ROM de la cartouche, d'après une liste construite par analyse statique et
   confirmée par traces (lectures longues dont la valeur est utilisée comme adresse).
8. **Rendu 3D d'origine** ($B9A6 et ses sous-routines) : le code qui choisit les murs et les objets visibles est
   traduit et sert toujours (sa boucle de rayons est réécrite dans `src/raywalk.s`). Seul le dessin est remplacé : des
   appels ajoutés (`tools/recomp/config.py`, `r3d_face`…) notent chaque mur, et le GPU dessine la liste (`gpu3d.s`).

## Contrôles

- Test de synchronisation MD ↔ Jaguar (même entrées, même RAM après normalisation des
  pointeurs relocalisés).
- Toute adresse hors des zones connues reçue par `hal_dispatch` est affichée à l'écran.
