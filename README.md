# PommeAudio

PommeAudio est une application de bureau **pour Mac** qui prépare et transfère les morceaux locaux de ta bibliothèque Musique vers un appareil Android, un iPod sous Rockbox, une clé USB ou une carte SD.

L’application lit les playlists de Musique et conserve une copie locale de la bibliothèque pour les prochains lancements. Tu peux choisir les playlists à transférer, trier les morceaux par nombre d’écoutes ou date de dernière lecture, fixer un minimum d’écoutes et exclure certains titres. PommeAudio tient compte de l’espace libre, réutilise les fichiers audio identiques et affiche la progression du transfert.

## Configuration requise

- **macOS 13 Ventura ou ultérieur** et une version de Xcode ou des outils en ligne de commande qui fournit un compilateur Swift compatible avec le projet.
- Des fichiers audio locaux compatibles, par exemple des morceaux achetés sans DRM ou importés. Les téléchargements protégés de l’abonnement Apple Music restent réservés à l’application Musique.
- Pour **Android USB**, Android Debug Bridge (`adb`) et un appareil sur lequel le débogage USB est activé et autorisé pour ce Mac. L’application reconnaît aussi le binaire ADB fourni par AndroidFileSync. [Documentation ADB](https://developer.android.com/tools/adb)
- Pour **iPod Rockbox**, un iPod avec Rockbox déjà installé et dont le volume est monté sur le Mac. Pour une **clé USB ou carte SD**, un volume monté et inscriptible.

## Compiler et lancer

Depuis la racine du dépôt, dans le Terminal sur Mac.

```sh
./build.sh
open PommeAudio.app
```

Le script crée `PommeAudio.app` à la racine du projet et la signe localement.

## Transférer de la musique

1. Clique sur **Lire depuis Musique** et accorde l’autorisation macOS si elle est demandée. Tu peux aussi ouvrir un export XML depuis le menu de la bibliothèque. Après la première lecture réussie, PommeAudio recharge automatiquement son cache au lancement.
2. Sélectionne la destination. Pour **Android USB**, choisis le stockage détecté. Pour **Clé USB / SD** ou **iPod Rockbox**, choisis le volume si plusieurs sont disponibles.
3. Coche les playlists, règle le tri et, si besoin, renseigne **Minimum d’écoutes**. La valeur `0` désactive ce filtre.
4. Clique sur **Synchroniser**. Les listes sont écrites au format M3U pour Android et les supports amovibles, et au format M3U8 pour Rockbox. Le lecteur de destination doit savoir lire ce format.

Le bouton **Exporter XML…** permet également de réimporter une sélection dans Musique.

## Développement

L’interface est écrite en SwiftUI. Le code source de l’icône est fourni sous [licence MIT](icon/LICENSE).

Les messages de commit suivent le format Conventional Commits utilisé par Commitizen, par exemple `feat: add a transfer destination` ou `fix: reuse identical audio files`.
