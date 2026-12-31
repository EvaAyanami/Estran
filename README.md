<img src="Resources/Brand/AppIcon.svg" width="112" alt="">

# Estran

Des fonds d'écran vivants pour macOS, qui s'arrêtent dès que personne ne les voit.

L'estran est la partie de la plage que la mer découvre à marée basse. Ici, c'est votre bureau : quand les fenêtres se retirent, il s'anime. Quand elles le couvrent, tout s'arrête.

![Les dix fonds intégrés : Marée, Aurore, Caustiques, Encre, Lucioles, Dérive, Houle, Isobathes, Trame et Courants](docs/images/fonds.png)

- Vidéos (MP4, MOV, H.264, HEVC, ProRes), GIF, APNG, WebP, séquences d'images, pages web, scènes Metal et images fixes
- Dix fonds intégrés, dont cinq réagissent au pointeur
- Un fond par écran, ou le même partout
- Trois profils d'énergie, avec passage automatique en Éco sur batterie
- Huit langues : français, anglais, allemand, espagnol, italien, portugais (Brésil), japonais et chinois simplifié
- Hors ligne, sans compte ni télémétrie

Requiert macOS 14 ou plus récent, sur Apple Silicon ou Intel.

## Ce que ça consomme

Mesuré sur un MacBook Pro M1 Pro, macOS 27.2, écran 1920 × 1080, profil Équilibré. Ce sont des relevés sur une machine, pas des garanties.

| Situation | Moteur | Décodeur ou WebKit | Processeur |
|---|---|---|---|
| Aucun fond animé | 12,9 Mo | – | 0,0 % |
| Fond arrêté depuis 30 s (bureau couvert, pause, veille) | 15 à 16 Mo | 0 à 3 Mo | 0,0 % |
| Scène Metal | 29,7 Mo | – | 1,7 à 2,0 % |
| Vidéo 1080p à 30 i/s | 19,8 Mo | 48 Mo | 1,6 % |
| Vidéo 4K à 60 i/s, copie allégée | 19,2 Mo | 86 Mo | 1,8 % |
| Vidéo 4K à 60 i/s, original (profil Performance) | 21,5 Mo | 262 Mo | 2,3 % |
| GIF 960 × 540 | 30,3 Mo | – | 9,1 % |
| Page web (canvas) | 21,5 Mo | 66 Mo | 2,5 % |

Le processeur est exprimé en pourcentage d'un cœur. Les mesures se refont avec `EstranBench`, voir [docs/RELEASE.md](docs/RELEASE.md).

## Installer

Téléchargez le DMG de la [dernière version](https://github.com/EvaAyanami/Estran/releases/latest) et glissez Estran dans Applications.

L'app n'est pas notariée par Apple, donc macOS la bloque à la première ouverture. Allez alors dans Réglages Système › Confidentialité et sécurité, puis cliquez sur « Ouvrir quand même ».

Au premier lancement, trois étapes : la langue, un premier fond, le profil d'énergie. Ensuite, Estran reste dans la barre des menus.

| Raccourci | Action |
|---|---|
| ⌃⌥⌘P | Mettre en pause ou reprendre |
| ⌃⌥⌘N | Fond suivant, parmi les favoris s'il y en a au moins deux |
| ⌃⌥⌘L | Ouvrir Estran |

## Compiler

Les Command Line Tools d'Apple avec Swift 6 suffisent (`xcode-select --install`).

```bash
git clone https://github.com/EvaAyanami/Estran.git && cd Estran
```

```bash
Scripts/build.sh && cp -R build/Estran.app /Applications/
```

L'app obtenue n'est signée que pour ce Mac. Pour la distribuer à d'autres, voir [Signer et notariser](docs/RELEASE.md#signer-et-notariser).

## En savoir plus

- [Architecture et limites connues](docs/ARCHITECTURE.md)
- [Créer un fond d'écran](docs/WALLPAPERS.md)
- [Compiler, signer et distribuer](docs/RELEASE.md)
- [Contribuer](CONTRIBUTING.md)
- [Historique des versions](CHANGELOG.md)

## Licence

© 2026 EvaAyanami. Estran est un logiciel libre, distribué sous la [licence publique générale GNU, version 3](LICENSE), sans aucune garantie. Vous pouvez l'utiliser, le modifier et le redistribuer, à condition que les versions modifiées que vous distribuez restent sous la même licence, avec leur code source.

Les fonds d'écran que vous créez ou importez restent à vous.
