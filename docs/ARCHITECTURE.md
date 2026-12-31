# Architecture

Estran affiche des fonds d'écran animés et s'arrête dès que personne ne peut les voir. Ce document explique les choix, ce qu'ils coûtent, et les limites de macOS qui les imposent.

## Deux processus, un seul permanent

| Processus | Rôle | Durée de vie |
|---|---|---|
| `Estran` (AppKit) | moteur, menu, raccourcis | toujours |
| `EstranStudio` (SwiftUI) | fenêtre, import, miniatures, copies allégées | tant que la fenêtre est ouverte |

Une seule app aurait été plus simple. Mesuré sur un prototype, un processus qui a ouvert puis fermé une petite fenêtre SwiftUI garde 31,9 Mo, contre 11,6 Mo pour AppKit seul. Cette différence serait payée en permanence. WebKit, lui, peut rester lié au moteur : tant qu'aucune `WKWebView` n'existe, il ne coûte rien de mesurable.

Les deux processus partagent `config.json` et `library.json`. Chaque modification relit le fichier sous verrou (`flock`), donc aucun n'écrase l'autre. Ils se préviennent par notifications distribuées, qui ne portent que « relis la configuration » ou l'état du moteur.

## Modules

```
EstranCore     modèles, stockage, décisions, import, copies allégées (aucune interface)
EstranRender   un moteur de rendu par type de contenu
Estran         le processus permanent
EstranStudio   la fenêtre
EstranBench    les mesures, hors de l'app livrée
```

## Place du fond d'écran

Le moteur crée une fenêtre sans bord par écran, au niveau `desktopWindow + 1` : au-dessus de l'image de macOS, sous les icônes du Finder. Elle ignore la souris, apparaît dans tous les Spaces (`canJoinAllSpaces`) et ne bouge pas dans Mission Control (`stationary`). Tout passe par des API publiques.

Les images fixes n'ont pas de fenêtre. `NSWorkspace.setDesktopImageURL` les confie à macOS et le moteur n'a plus rien à dessiner.

## Décider quoi dessiner

`ResourcePolicy.decide` est une fonction pure : réglages, état du Mac et état de l'écran en entrée, « arrêté » ou un budget (images par seconde, résolution, hauteur vidéo) en sortie. Les tests couvrent chaque règle.

| Profil | Images/s | Résolution des scènes | Vidéo |
|---|---|---|---|
| Éco | 20 | 50 % | 1080p |
| Équilibré | 30 | 75 % | 1440p |
| Performance | 60 | 100 % | originale |

Les informations arrivent par événements : occlusion de la fenêtre, veille, verrouillage, alimentation, température, changement d'app ou de Space. Rien n'est interrogé en boucle.

Un fond arrêté garde ses ressources 30 secondes (2 minutes pour le Web), pour repartir aussitôt. Ensuite, décodeurs, textures et processus WebKit sont libérés.

### Bureau presque couvert

macOS ne signale qu'une fenêtre *entièrement* masquée. Une app agrandie laisse visible une bande derrière la barre des menus, donc le rendu continuerait pour rien. Le moteur relit la position des fenêtres après un clic, un changement d'app ou de Space. Conséquence connue : si une fenêtre est réduite au clavier sans changer d'app, l'image peut rester figée jusqu'au prochain clic.

## Moteurs de rendu

Tous suivent le protocole `WallpaperRenderer` (`run`, `pause`, `unload`). En ajouter un demande un type et une ligne dans `Renderers.make`.

- **Vidéo** : AVFoundation et décodage matériel. Un fichier montré sur plusieurs écrans n'est décodé qu'une fois. Sans le son, la piste audio est retirée et la sortie audio n'est jamais ouverte.
- **Copies allégées** : limiter la lecture d'une vidéo 4K60 n'économise rien, car il faut décoder toutes les images. La fenêtre la convertit donc une fois en HEVC, à la taille du profil.
- **Animations** : ImageIO pour GIF, APNG, WebP et HEICS, une image décodée à la fois.
- **Web** : la page est servie par un schéma interne limité à son dossier. Le réseau est bloqué par une politique de sécurité du contenu, sauf autorisation explicite.
- **Metal** : les shaders sont compilés à l'exécution, ceux d'Estran comme ceux des tiers. Deux tampons d'image au lieu de trois.

## Limites connues

- **Spaces et images fixes** : macOS ne change l'image que du Space actif. Estran l'applique à chaque Space au moment où il s'affiche.
- **Fonds système dynamiques** : avant de poser une image fixe, Estran note l'ancienne pour la restaurer. macOS ne donne pas accès aux fonds « aerial », qui doivent être remis à la main dans les Réglages Système.
- **Écran de verrouillage** : aucune API publique ne permet d'y afficher un contenu.
- **Verrouillage** : `com.apple.screenIsLocked` n'est pas documentée. Elle ne fait qu'accélérer l'arrêt, que l'occlusion déclenche de toute façon.
- **Web** : la limite d'images s'applique à `requestAnimationFrame`, pas aux animations CSS. Les vidéos longues dans une page ne sont pas lues par morceaux. La politique de contenu ne couvre pas WebRTC.
- **GPU** : macOS n'expose pas de mesure publique par app. L'accueil montre la charge totale.
- **Temps d'écran** : depuis macOS 27.2, la lecture vidéo du moteur peut y apparaître, d'après le projet wallpaperd.

## Ce qui a été étudié

- [Wallpaper Engine](https://help.wallpaperengine.io/en/performance/game.html) distingue pause et arrêt complet selon l'app au premier plan.
- [wallpaperd](https://github.com/mufanq/wallpaperd) utilise le même niveau de fenêtre et un lecteur partagé, sans détection d'occlusion.
- Un [échange sur les forums Apple](https://developer.apple.com/forums/thread/814926) décrit la limite des images fixes par Space.
