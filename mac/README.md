# OmniView

Regarde ta PS5 sur ton Mac, dans une fenêtre simple, en **1080p à 60 images par seconde**, avec le son.
Fonctionne à partir de **macOS 12 Monterey**, sur Mac Intel et Apple silicon.

L'image arrive par une **carte de capture HDMI** : tu joues avec la manette connectée à la PS5, comme sur une télé.

## Ce qu'il faut

- Une carte de capture USB compatible Mac **sans pilote** (norme UVC), qui annonce le **1080p60**.
  Beaucoup de clés HDMI bon marché en USB 2 s'arrêtent à 1080p30 : cherche « USB 3 » et « 1080p60 ».
- Un câble HDMI entre la PS5 et l'entrée (IN) de la carte.
- **HDCP désactivé sur la PS5**, sinon l'image reste noire. À faire une fois, PS5 branchée sur une télé :
  *Paramètres › Système › HDMI*, puis désactive HDCP.

## Installer

### Construire l'app sur ton Mac (conseillé)

```bash
xcode-select --install      # une seule fois : outils Apple gratuits, sans Xcode
cd mac
./build.sh
open build/OmniView.app
```

Glisse ensuite `build/OmniView.app` dans le dossier Applications.

### Télécharger l'app déjà construite

Sur GitHub, onglet **Actions › OmniView (macOS)**, ouvre la dernière exécution et télécharge `OmniView`.
L'app n'est pas signée par un compte développeur Apple : au premier lancement, fais **clic droit › Ouvrir**
(à partir de macOS 15 : *Réglages Système › Confidentialité et sécurité › Ouvrir quand même*).

Au premier lancement, macOS demande l'accès à la **caméra** et au **micro** : c'est ainsi qu'il voit l'image et le son
d'une carte de capture. OmniView n'enregistre rien et n'envoie rien.

## Utiliser

Branche la carte : OmniView la trouve, choisit le 1080p60 et affiche l'image. Les commandes disparaissent
quand la souris ne bouge plus.

| Action | Raccourci |
| :--- | :--- |
| Plein écran | `F` ou double-clic |
| Quitter le plein écran | `F` ou `Échap` |
| Couper le son | `M` |
| Volume | `⌘ ↑` / `⌘ ↓` |
| Taille réelle, 1 pixel pour 1 pixel | `⌘ 1` |
| Relancer la capture | `⌘ R` |

La pastille indique ce qui arrive **vraiment** : verte pour du 1080p à 60 fps mesurés, orange sinon.
La roue dentée permet de changer de source, de qualité ou d'entrée son.

## En cas de souci

- **Écran noir** : HDCP est encore actif sur la PS5 (voir plus haut).
- **Pastille orange, 30 fps** : branche la carte sur un port USB 3, sans hub, avec le câble fourni.
  Si « 1080p · 60 fps » n'est pas dans la liste Qualité, la carte ne sait pas le faire.
- **Délai entre la manette et l'image** : OmniView affiche chaque image dès qu'elle arrive, mais la carte ajoute
  son propre délai. Pour le réduire : port USB 3 sans hub, qualité « 1080p · 60 fps », plein écran.
  Pour un jeu rapide, branche une télé ou un moniteur sur la sortie HDMI (OUT) de la carte, si elle en a une,
  et joue sur cet écran : il n'a pas ce délai.
- **Pas de son** : choisis l'entrée de la carte dans la roue dentée. Si un casque est branché sur la manette,
  la PS5 lui envoie le son et la carte ne reçoit rien.
- **Couleurs délavées** : désactive le HDR sur la PS5, *Paramètres › Écran et vidéo*.
- **Carte absente** : les cartes qui exigent leur propre logiciel ne sont pas visibles par macOS.

## Développer

`Sources/OmniViewCore` contient la logique sans interface (choix du mode, association du son, mesure des fps),
testée par `swift test`, y compris sous Linux. `Sources/OmniView` contient l'app (AVFoundation, SwiftUI, AppKit).
Pour voir les écrans sans carte, en version debug : `OMNIVIEW_PREVIEW=live swift run OmniView`
(ou `settings`, `nosignal`, `nosource`).
