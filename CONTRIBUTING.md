# Contribuer

Les signalements de problèmes, les traductions, les fonds d'écran et le code sont les bienvenus. Pour un changement important, ouvrez d'abord une issue afin d'en discuter.

## Mettre en place

Il faut macOS 14 ou plus récent et les Command Line Tools d'Apple avec Swift 6. Xcode est facultatif.

```bash
Scripts/test.sh
```

```bash
Scripts/build.sh && open build/Estran.app
```

Quittez d'abord la copie d'Estran installée : les deux partagent les mêmes réglages. Pour essayer sans toucher à votre bibliothèque, donnez un autre dossier à l'app :

```bash
ESTRAN_HOME="$(mktemp -d)" build/Estran.app/Contents/MacOS/Estran
```

## Où intervenir

| Vous voulez | Regardez |
|---|---|
| Ajouter un fond d'écran | [docs/WALLPAPERS.md](docs/WALLPAPERS.md), puis `Resources/Wallpapers` |
| Corriger une traduction | `Resources/<langue>.lproj/Localizable.strings` |
| Changer quand un fond s'arrête | `ResourcePolicy.swift`, avec un test par règle |
| Prendre en charge un nouveau format | le protocole `WallpaperRenderer` dans `EstranRender` |

Les choix de conception et leurs raisons sont dans [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Avant d'envoyer

- `Scripts/test.sh` passe. Il vérifie aussi que chaque texte de l'interface est traduit dans toutes les langues.
- Un changement du rendu s'accompagne de mesures `EstranBench` avant et après : ne rien consommer quand personne ne regarde est la raison d'être du projet.
- Le moteur (`Estran`) reste sans SwiftUI, pour les raisons de mémoire expliquées dans l'architecture.

En contribuant, vous acceptez que votre travail soit distribué sous la [licence du projet](LICENSE).
