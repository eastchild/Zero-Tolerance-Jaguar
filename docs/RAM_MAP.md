# Zero Tolerance (Mega Drive) : carte de la RAM et du code

Tout est relatif à `a6 = $FF8000` (le jeu adresse sa RAM ainsi) : `-$7214(a6)` = `$FF0DEC`.
Adresses de code = ROM Mega Drive. Statut : **v** vérifié (dump/trace), **h** hypothèse.

## Code

| Adresse | Rôle | |
|---------|------|---|
| $000200 | reset (TMSS, init VDP/Z80 standard), puis contrôle de région $0002FA | v |
| $000690 | init : pile $FFF000, `a6 = $FF8000`, puis `jmp $976` | v |
| $000976 | init matériel (Z80 arrêté/reset, ports manette), effacement VRAM/CRAM, boucle des modes | v |
| $000AA2 | VBlank (niv. 6) : compteurs, DMA de la vue 3D (moitié haute/basse une image sur deux) | v |
| $01C254 | HBlank (niv. 4) | h |
| $000744 | ajoute une commande DMA (5 registres + adresse) à la file `-$7FCA(a6)` | v |
| $000A3C | graine aléatoire : somme de 10 000 lectures du compteur HV ($C00008) | v |
| $000A5C | générateur aléatoire (`-$7FFA(a6)`) | v |
| $001442 | **boucle de jeu** (une itération ≈ 5,5 VBlank sur MD, ~11 Hz) | v |
| $0016CE | appel du rendu 3D `jsr $B9A6` | v |
| $00B9A6 | **rendu de la vue** (83 % du temps CPU en jeu) | v |
| $00B9D2 | raycaster : 65 rayons (pas de 2), décalages d'angle `dat_009124` | v |
| $00BC90 | lancer d'un rayon, aiguillage par octant de l'angle | v |
| $00C748/$C70E | face de mur ordinaire (types 1) | h |
| $00C8A8/$C910/$C97C/$C842 | murs diagonaux (types 2,5 / 3,4) | h |
| $009226 | case spéciale (types ≥ 6 : portes…) | h |
| $00481A-$0048A6 | tracé de colonne déroulé (entrée calculée, écrit 1 octet tous les 4) | v |
| $00AD8C / $AF5E, $00AE2E / $B000 | porte fermée, porte qui bouge (plan x / plan y au milieu de la case) | v |
| $00B25E, $00B35C | ouvre une porte (le joueur entre dans sa case) ; fait avancer les portes ouvertes | v |
| $00D5CE / $9D72 | ouverture (entrée d'un ascenseur ou d'un escalier) : peint seulement au-dessus et au-dessous | v |
| $00B7EC / $B862, $00B8FC | trajet entre deux étages (hauteur ± 4 par pas) ; changement d'étage à ± 64 | v |
| $01F610 / $1F62C / $1F66C | effacent CRAM, VRAM ; envoient des tuiles (écrans 2D) | v |
| $00E816 | bornage position joueur ($0500-$1B00) puis traitement de la case courante | h |

## RAM

| Adresse | Taille | Rôle | |
|---------|--------|------|---|
| $FF0000 `-$8000(a6)` | w | compteur de VBlank (la boucle de jeu l'attend) | v |
| $FF0002 `-$7FFE(a6)` | w | DMA de la vue en attente (2, 1, 0) | v |
| `-$7FFA(a6)` | l | état du générateur aléatoire | v |
| `-$7FCA(a6)` | l | pointeur d'écriture de la file DMA | v |
| `-$7214(a6)` / `-$7212(a6)` | w | **X / Y du joueur**, 8.8 (case = octet haut) | v |
| `-$71FC(a6)` | w | **angle du joueur**, 0-$1FF (512 pas) | v |
| `-$7200(a6)` / `-$71FE(a6)` | w | vecteur direction (cos/sin) | h |
| `-$71E6(a6)` | w | **hauteur du regard** : 0 debout, > 0 saut, < 0 accroupi (-16) ; `-$71E0` : vitesse verticale | v |
| `-$717E` / `-$717A(a6)` | w | vitesse en avant / de côté (au plus 40 environ) | v |
| `-$71DA(a6)` | w | phase du balancement en marchant (+ vitesse à chaque tour) ; décalages `-$71D8` (x) et `-$71D6` (y), table `$ECA0` | v |
| `-$6FCA(a6)` | 5×2 w | cases de l'inventaire : objet, munitions ; `-$6FB0` : arme montrée, `-$6FAF` : arme à prendre, `-$6FA8` : arme descendue (0 à $20) | v |
| `-$6E92(a6)` | w | hauteur dans un escalier (-64 à 64), retirée de `-$71E6` pendant le tracé de la vue | v |
| `-$6E90(a6)` | w | trajet entre deux étages : ± 1 en route, ± 2 arrivé, 0 sinon | v |
| `-$6FD8(a6)` | w | étage | v |
| `-$6E66(a6)` | w | fond de la pièce ; 0 : couleur 1 autour d'une ouverture | v |
| `-$58DE(a6)` | w | 1 : fin de zone | v |
| `-$6E8E(a6)` | 2 o | hauteur ajoutée à chaque bout du mur tracé (signés ; escaliers) | v |
| `-$6FB6(a6)` | 5 o | ordre des cases de l'inventaire ; la première est en service (C les fait tourner) | v |
| `-$6FDC(a6)` | l | **pointeur de la carte** 32×32 octets (ligne = 32 octets) | v |
| `-$43A(a6)` | 256 o | type de chaque code de case : 0 vide, 1 mur, 2-5 diagonales, ≥6 spécial | v |
| `-$C3A(a6)` | 256×8 o | 4 mots par code de case : texture de chaque face | v |
| `-$713A(a6)` | 14 o × n | portes en mouvement : case (l), ouverture `$4` (0 à $80, pas de $20), code de case, x, y ; fin : `-$713E` | v |
| `-$5B18(a6)` / `-$5B16(a6)` | w / l | nombre / liste chaînée d'objets (x `$20`, y `$22`) | h |
| $FF3926 | 2×5120 o | tampon de la vue 3D en tuiles 4 bpp (256×80), DMA en VRAM $4020 | v |
| $FF2916 `-$56EA(a6)` | w | minuterie en VBlank | v |

## Cadence

La logique avance d'un pas fixe par itération de la boucle de jeu, sans tenir compte du
temps écoulé. Sur MD : ~11 itérations/s en baie d'amarrage. Sur Jaguar : logique à cadence fixe
proche de l'original, rendu GPU à 30 images/s avec interpolation de la caméra et des objets.
