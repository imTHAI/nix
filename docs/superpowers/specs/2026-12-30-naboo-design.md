# naboo : portable NixOS, GNOME kawaii

Date : 2026-12-30. Statut : installé, thème actif, tests matériels en cours.

## Pourquoi

Jouer avec NixOS sur un vrai portable (Fujitsu LIFEBOOK E556) et voir si tout est bien
géré. Les hôtes NixOS actuels (jakku, hoth) sont des VM : elles ne disent rien de la
veille, de la batterie, du Wi-Fi ou des touches Fn.

## Objectifs

- Remplacer Garuda par NixOS, en gardant Windows et son démarrage.
- Savoir, élément par élément, ce qui marche sur ce matériel.
- Un bureau GNOME kawaii, avec un dock. Le dock est tout ce qu'on garde de macOS.

## Hors périmètre

- Secrets sops, accès à `nix-private`, push git depuis naboo.
- Hibernation (pas de partition d'échange) et Secure Boot (Limine le permet plus tard).
- Imiter macOS : ni boutons tricolores, ni menu pomme, ni icônes WhiteSur.

**Ce serait raté si** Windows ne démarrait plus, ou si on ne pouvait pas dire si un
problème vient du matériel ou du thème.

## Approches

| | Principe | Verdict |
|:---|:---|:---|
| **A** | GNOME de hoth (`c65167d`) repris via Stylix, avec une palette kawaii | **Retenue** : déjà écrite en partie, couleurs faciles à changer |
| B | Thème WhiteSur complet | Écartée : fragile aux mises à jour de GNOME, couleurs kawaii difficiles |
| C | GNOME d'origine | Écartée comme résultat final, mais sert d'étape 1 |

## Étape 1 : NixOS et GNOME d'origine

**Disque** (SSD de 238 Go, seul `sda4` est supprimé)

| Partition | Rôle | Action |
|:---|:---|:---|
| `sda1`, 100 Mo | ESP de Windows | Conservée, ni formatée ni montée |
| `sda2`, `sda3` | Windows | Intactes |
| `sda4`, 2 Go | ESP de NixOS en FAT32, montée sur `/boot` | Nouvelle |
| `sda5`, ~96 Go | `/` en ext4, non chiffré | Nouvelle |

**Pas de chiffrement**, retiré à la demande de l'utilisateur après un premier essai : c'est
un portable de test, sans données sensibles. Au passage, le clavier intégré ne répondait pas
à la demande de phrase de passe. Pour y revenir, ajouter `i8042` et `atkbd` à
`boot.initrd.kernelModules` (piste probable, pas testée).

**Chargeur : Limine**, au choix de l'utilisateur. Son module NixOS range les noyaux dans
l'ESP où il est installé, et n'a pas d'équivalent à XBOOTLDR. Les 100 Mo de Windows ne
suffisent pas, donc NixOS a sa propre ESP. Chaque système garde ainsi son chargeur, et
Windows reste accessible par le menu du BIOS si Limine casse.

Limine ne détecte pas Windows : une entrée `efi` pointe vers
`EFI/Microsoft/Boot/bootmgfw.efi` sur `sda1`, désignée par son GUID de partition.

**Système** (`hosts/naboo/`)

- Limine, 10 générations au plus, horloge matérielle en heure locale (Windows).
- NetworkManager en DHCP, clavier belge (`be`), français.
- Matériel : microcode et firmwares Intel, décodage vidéo (`intel-media-driver`),
  `fwupd`, `thermald`, `pcscd` pour le lecteur de carte à puce, zram.
- Puce TPM : le BIOS l'annonce, mais le noyau n'arrive pas à l'initialiser (erreur -16 sous
  Garuda), donc systemd l'attend à chaque démarrage. Paramètre noyau `systemd.tpm2_wait=0`.
- Énergie : `power-profiles-daemon`, fourni par GNOME. Pas de TLP, les deux se gênent.
- SSH par clé uniquement (clé publique de kamino). `sudo` demande le mot de passe.

**Utilisateur** (`home/naboo/`) : zsh, starship, direnv et les outils de `home/common`.
`home/common/ssh.nix` n'est pas importé, car il lit `nix-private`.

**Mises à jour** : le dépôt public est cloné en HTTPS. `nixpull` fait `git pull` puis le
rebuild, sans `nix flake archive`, qui téléchargerait `nix-private`. Les modifications se
font depuis kamino.

### Tests avant de passer au thème

| Test | Réussi si |
|:---|:---|
| Démarrage | NixOS et Windows démarrent tous les deux depuis le menu |
| Veille | Capot fermé puis rouvert : écran, Wi-Fi et son reviennent |
| Réseau | Wi-Fi, Ethernet, Bluetooth |
| Touches Fn | Luminosité, volume, muet |
| Pavé tactile | Défilement, gestes à 3 doigts, TrackPoint |
| Audio et vidéo | Haut-parleurs, casque, micro, webcam |
| Vidéo accélérée | `vainfo` liste H.264, et le processeur reste calme pendant une vidéo |
| Écran externe | Branché et débranché à chaud |
| Batterie | Niveau et autonomie affichés (batterie usée, ~62 % de sa capacité) |
| Journal | Pas d'erreur nouvelle ou répétée dans `journalctl -b -p err` |

## Étape 2 : le thème

Commun à toutes les ambiances :

- Dock flottant en bas, très arrondi (Dash to Dock). Pas de zoom au survol pour l'instant :
  dash2dock-lite n'est pas encore compatible avec GNOME 51.
- Barre du haut en bulles, disposition GNOME normale (horloge au centre).
- Un seul bouton de fenêtre, rond, pour fermer. Coins très arrondis.
- Fenêtres « gélatine » quand on les déplace.
- RunCat : un chat dans la barre, qui court selon la charge du processeur.
- Police Nunito (ronde), JetBrainsMono Nerd Font dans le terminal.
- Icônes Papirus, dossiers assortis à la palette.
- Menu Limine aux mêmes couleurs, avec sa variante du fond d'écran.
- Démarrage sans texte : la mascotte gigote sur un écran Plymouth.

**Ambiance retenue : Purin** (crème, caramel, miel ; flan japonais, shiba, café cosy).

Les autres restent prêtes à l'essai. Chaque ambiance est un fichier (palette base16, fond
d'écran, curseur, couleur des dossiers), et une seule ligne choisit l'active :

| Ambiance | Couleurs | Univers |
|:---|:---|:---|
| **Purin** | Crème, caramel, miel | Flan, shiba, café |
| Matcha | Vert tendre, crème | Forêt, grenouille |
| Ramune | Bleu ciel, turquoise, blanc | Soda, nuages, mer |
| Yoru | Bleu nuit, lavande, jaune étoile | Lune, chat endormi (sombre) |
| Sakura | Rose pâle (palette de nixpkgs) | Cerisiers |

L'écran de connexion suit aussi le thème. La méthode de Stylix obligerait à compiler
gnome-shell sur le portable ; `login.nix` remplace la feuille de style intégrée au lancement,
avec `G_RESOURCE_OVERLAYS`.

Le thème tient dans `hosts/naboo/theme/` et `home/naboo/gnome.nix`. Les retirer des imports
ramène à l'étape 1.

## À vérifier pendant la réalisation

Vérifié :

- L'évaluation de naboo ne télécharge pas `nix-private`.
- Le BIOS Fujitsu accepte deux ESP sur le même disque et démarre Limine en premier.
- Les cinq extensions sont actives avec GNOME 51.
- `vainfo` liste H.264 avec le pilote iHD.

Reste à vérifier :

- Windows démarre depuis Limine.
- L'accent caramel reste lisible sur fond crème (liens, texte des boutons).
- Les tests matériels du tableau plus haut.

## Laissé au réalisateur

Taille du dock, liste des applications épinglées, choix exact du fond d'écran.
