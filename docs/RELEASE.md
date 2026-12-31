# Compiler et distribuer

## Compiler

Les Command Line Tools d'Apple suffisent, Xcode n'est pas nécessaire.

```bash
Scripts/build.sh
```

Ajoutez `--universal` pour Apple Silicon et Intel. Avec un SDK 27 sans Xcode, les macros SwiftUI manquent : `Scripts/env.sh` choisit alors le SDK 26.

Avec Xcode, ouvrez `Xcode/Estran.xcodeproj` et lancez la cible `Estran`.

## Tester et mesurer

```bash
Scripts/test.sh
```

```bash
swift run -c release EstranBench build/Estran.app
```

Les mesures tournent sur une bibliothèque temporaire et affichent brièvement des fonds animés sur le bureau.

## Signer et notariser

Sans certificat, l'app n'est signée que localement et Gatekeeper la bloque sur les autres Mac. Pour la distribuer, il faut l'[Apple Developer Program](https://developer.apple.com/support/compare-memberships/), 99 $ par an. Xcode n'est pas nécessaire.

Une seule fois :

1. Dans Trousseaux d'accès, créer une demande de certificat, puis l'envoyer sur developer.apple.com (Certificates, « Developer ID Application »). Ouvrir le certificat reçu pour l'installer.
2. Créer un mot de passe d'app sur account.apple.com, puis l'enregistrer. La commande le demande sans l'afficher :

```bash
xcrun notarytool store-credentials estran --apple-id VOTRE_APPLE_ID --team-id VOTRE_EQUIPE
```

À chaque version :

```bash
Scripts/release.sh 1.0.0
```

Le script lance les tests, change le numéro de version, signe, fait notariser l'app puis le DMG, et vérifie que Gatekeeper les accepte.

## Avant de publier

- essayer le DMG sur un autre Mac, téléchargé depuis la page des versions
- passer en revue les points non testés : image fixe, deux écrans, veille, verrouillage, ouverture au démarrage
- ajouter la version dans `CHANGELOG.md`
- joindre le DMG à la version sur GitHub, avec l'empreinte SHA-256 affichée par `release.sh`

## Traduire

Les langues sont dans `Resources/<langue>.lproj/Localizable.strings`. `Scripts/strings.py` signale les textes manquants, inutilisés, ou dont les paramètres diffèrent. Une nouvelle langue s'ajoute aussi dans `AppLanguage.all` et dans les deux `Info.plist`.
