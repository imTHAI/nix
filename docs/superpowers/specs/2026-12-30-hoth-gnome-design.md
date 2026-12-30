# hoth : GNOME et thème kawaii

Date : 2026-12-30. Validé en discussion.

## But

hoth quitte Plasma pour GNOME, avec le look de naboo. Pas de problème particulier avec
Plasma : l'essai des deux bureaux est terminé et GNOME est préféré. La VM ne se voit qu'à
distance, depuis Windows App sur kamino : le RDP doit marcher au moins aussi bien qu'avec krdp.

## Objectifs

- Même thème que naboo, à partir des mêmes fichiers, dans une autre ambiance : Yoru (sombre, chat
  endormi) sur hoth, Purin sur naboo. Purin des deux côtés au départ, changé après essai en VM.
- Un seul mot de passe, celui enregistré dans Windows App. Le bureau s'ouvre directement.
- Le bureau suit la taille de la fenêtre.
- La session et le serveur RDP démarrent seuls après un redémarrage.

## Hors périmètre

- Menu de démarrage et animation kawaii sur hoth : invisibles à distance. systemd-boot reste.
- Mascottes pour Matcha, Ramune et Sakura.
- Garder Plasma à côté de GNOME.

## Contraintes

- naboo ne doit pas changer : même dérivation système avant et après.
- naboo ne lit rien dans `nix-private`, les fichiers partagés non plus.
- Réseau de hoth : configuration statique, donc NetworkManager reste désactivé alors que
  GNOME l'active par défaut.
- FreeRDP de gnome-remote-desktop épinglé en 3.31.1, comme en octobre et comme krdp
  aujourd'hui : correction du blocage de Windows App non confirmée dans les versions suivantes.

## Approches RDP

| Approche | Bilan |
|:---|:---|
| **Session sans écran, un seul utilisateur** (retenue) | `gnome-headless-session@` et `gnome-remote-desktop-headless`. Un mot de passe, bureau direct. Identifiants en clair dans un fichier (600), pas dans le trousseau. Testé en VM depuis Windows App |
| Remote Login (octobre) | Mot de passe système, puis celui du compte sur l'écran GDM, à chaque connexion. Écarté |
| Partage de la session ouverte | Dépend du trousseau, que l'ouverture automatique ne déverrouille pas, et se coupe au verrouillage. Écarté |

## Conception

- Le thème de session (ambiances, fond d'écran, feuille de style du shell, Stylix, écran de
  connexion) et la configuration GNOME du home passent dans un dossier commun. Le menu Limine
  et Plymouth restent propres à naboo.
- hoth importe le commun, garde le clavier US Mac, et désactive verrouillage et veille.
- Plasma, SDDM, krdp et plasma-manager sont retirés.
- L'extension Just Perfection, sur hoth seulement, masque la pastille de partage d'écran : elle
  reste allumée pendant toute la connexion et un clic dessus la coupe.
- Le certificat TLS est généré au premier démarrage du service. Les identifiants RDP sont
  posés une fois à la main avec `grdctl --headless rdp set-credentials`, hors du dépôt public.

## Vérification

- naboo : dérivation identique.
- hoth : compilation complète, puis connexion réelle depuis Windows App après installation
  (mot de passe unique, redimensionnement, reconnexion, redémarrage).
- Retour arrière : SSH, puis génération précédente.
