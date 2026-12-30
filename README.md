# Nix Config

Repo **public** : `github.com/imTHAI/nix` (adresses et données privées dans `nix-private`)  
Config locale : `~/.config/nix/`  
Approche : **Nix Flakes + nix-darwin + NixOS + Home Manager**

---

## Parc machine

| Nom | Machine | OS | Statut |
|---|---|---|---|
| `kamino` | Mac mini M6 (remplace le M1) | macOS | ⏳ Migration en cours |
| `bespin` | Mac mini M1 (ex-kamino), serveur DEVONthink sans écran, synchronisé avec `kamino` | macOS | ⏳ En service, reste le backup restic et le test de coupure |
| `jakku` | VM NixOS sur Unraid | NixOS 25.11 | ✅ Opérationnel |
| `hoth` | VM NixOS desktop sur Unraid | NixOS unstable | Configuré |
| `naboo` | Portable Fujitsu E556, double démarrage avec Windows, bac à sable | NixOS unstable | ⏳ En service, reste les tests matériels |

---

## Structure des fichiers

```
~/.config/nix/
├── flake.nix               # orchestrateur — inputs + outputs
├── flake.lock              # versions verrouillées — toujours committer
├── vars.nix                # username, email — source de vérité unique
├── .sops.yaml              # clés publiques age par machine
│
├── system/
│   ├── common.nix          # commun à toutes les machines (nix settings, NUR overlay)
│   └── darwin.nix          # commun à tous les Macs (dock, finder, homebrew, GC)
│
├── hosts/
│   ├── kamino/default.nix  # system config macOS — packages, casks, brews (rtk), colima
│   ├── bespin/default.nix  # Mac serveur minimal — SSH, veille désactivée, redémarrage auto
│   ├── jakku/
│   │   ├── default.nix     # system config NixOS — réseau, docker, openssh
│   │   └── hardware.nix    # généré par nixos-generate-config
│   ├── hoth/
│   │   ├── default.nix     # system config NixOS — desktop
│   │   ├── hardware.nix
│   │   ├── rdp.nix         # session GNOME sans écran, ouverte par RDP
│   │   └── theme.nix       # ambiance choisie dans desktop/kawaii
│   └── naboo/
│       ├── default.nix     # portable GNOME — Limine, sans accès à nix-private
│       ├── hardware.nix    # ESP séparée de celle de Windows
│       └── theme/          # ambiance choisie + menu Limine et animation de démarrage
│
├── desktop/
│   └── kawaii/             # thème GNOME de naboo et hoth : ambiances, connexion, dock, extensions
│
├── home/
│   ├── common/             # partagé toutes machines
│   │   ├── packages.nix    # CLI tools (neovim, rsync, gh, sops, age...)
│   │   ├── git.nix
│   │   ├── ssh.nix
│   │   ├── zsh.nix         # historique, plugins, fonctions _nixrebuild
│   │   ├── starship.nix
│   │   ├── starship.toml
│   │   └── direnv.nix
│   ├── kamino/             # macOS uniquement
│   │   ├── default.nix     # identity + imports + activation Library/Logs/SopsNix
│   │   ├── shell.nix       # aliases macOS, fonctions audio/heic2jpg
│   │   ├── apps.nix        # ghostty, mc, nano, gh-dash, packages
│   │   ├── packages.nix    # packages home kamino
│   │   ├── firefox.nix     # profil Firefox + extensions + settings
│   │   ├── private-state.nix # restaure les clés hors Nix depuis l'archive de nix-private
│   │   ├── windows-app.nix # recrée les connexions RDP absentes de Windows App
│   │   ├── claude.nix      # settings.json (hooks rtk + nix), CLAUDE.md, RTK.md, sops inject, claude-bypass, patch hasTrustDialogAccepted
│   │   └── claude/         # assets sourcés (CLAUDE.md, RTK.md, rules/)
│   ├── bespin/default.nix  # Mac serveur : modules communs + alias nixrb
│   ├── jakku/              # NixOS VM
│   │   ├── default.nix
│   │   └── packages.nix
│   ├── hoth/               # NixOS VM desktop
│   │   ├── default.nix
│   │   └── gnome.nix       # clavier, pas de verrouillage, réglages RDP
│   └── naboo/              # portable — `nixpull` seulement, pas de push
│       └── default.nix
│
├── secrets/
│   ├── kamino/             # secrets chiffrés age pour kamino
│   └── jakku/              # secrets chiffrés age pour jakku
│
└── templates/
    └── python/             # nix flake init --template ~/.config/nix#python
        ├── flake.nix       # Python + uv + ruff + pyright
        └── .envrc
```

---

## Séparation des responsabilités

```
system/         → nix settings, nixpkgs, overlays
system/darwin   → macOS (dock, finder, homebrew, GC, Spotlight)
hosts/<machine> → config spécifique à la machine
home/common/    → config utilisateur partagée
home/<machine>/ → config utilisateur spécifique
secrets/        → secrets chiffrés (sops + age)
```

### Règle packages macOS

```
1. nixpkgs      → CLI tools, fonts, outils dev (déclaratif, reproductible)
2. homebrew     → apps GUI macOS (VSCode, Firefox, Discord...) — auto-update natif
3. manuel       → nightly, beta, non packagé
```

Les apps GUI sensibles (navigateurs, Discord, Bitwarden) restent dans brew pour
recevoir les mises à jour de sécurité immédiatement sans attendre nixpkgs.

#### Apps GUI nixpkgs sur macOS

Certaines apps GUI sont disponibles dans nixpkgs avec `meta.platforms` incluant
`aarch64-darwin` (ex: `ghostty-bin`, `obsidian`, `iina`). Dans ce cas, privilégier
nixpkgs pour garder la cohérence déclarative.

**Règle de placement critique :**
- `environment.systemPackages` (hosts/kamino/default.nix) → `.app` visible Alfred/Spotlight
  via `mac-app-util` qui crée les symlinks dans `/Applications`
- `home.packages` (home/kamino/packages.nix) → `.app` dans `~/Applications/Home Manager Apps/`
  **non indexé par Alfred**

Pour vérifier si un package nixpkgs supporte aarch64-darwin :
```bash
nix eval nixpkgs#<package>.meta.platforms
```

---

## Workflow quotidien

```bash
nixrb   # git add -A + prompt commit + rebuild + git push
nixup   # nix flake update + rebuild + git push
nixpull # git pull + rebuild (sync depuis GitHub)
```

### Ajouter un nouveau Mac

Voir [`SETUP_NEW_MAC.md`](https://github.com/imTHAI/nix-private/blob/master/SETUP_NEW_MAC.md)
(repo privé) pour la procédure complète
(install Nix, clone, restore age key, rebuild, login Claude…).

```bash
git clone git@github.com:imTHAI/nix.git ~/.config/nix
sudo nix run nix-darwin/master#darwin-rebuild -- switch --flake ~/.config/nix#<nom>
```

### Réinstall jakku (NixOS VM Unraid)

```bash
# 1. Installer NixOS dans la VM, créer user pbear, activer flakes
# 2. Sur kamino, copier la config sur jakku :
ssh pbear@jakku 'sudo nix-shell -p git --run "git clone https://github.com/imTHAI/nix.git /etc/nixos-flake"'

# 3. Restaurer ~/.config/sops/age/keys.txt depuis Bitwarden
ssh pbear@jakku 'mkdir -p ~/.config/sops/age'
scp ~/.config/sops/age/keys.txt pbear@jakku:~/.config/sops/age/keys.txt  # ou paste manuel

# 4. Premier rebuild
ssh pbear@jakku 'sudo nixos-rebuild switch --flake /etc/nixos-flake#jakku'

# 5. Clé SSH dédiée si besoin (pour git push depuis jakku)
ssh pbear@jakku 'ssh-keygen -t ed25519 -C "pbear@jakku"'
```

### Nouveau projet Python

```bash
mkdir ~/Projects/mon-projet && cd ~/Projects/mon-projet
mkpy   # nix flake init --template ~/.config/nix#python + direnv allow
```

---

## Secrets (sops + age)

La clé privée age de chaque machine vit dans `~/.config/sops/age/keys.txt`
(hors repo, jamais commitée). Les clés publiques sont dans `.sops.yaml`.

```bash
sops secrets/kamino/secrets.yaml   # créer/éditer un secret
sops -d secrets/kamino/secrets.yaml # déchiffrer
```

**Important** : sauvegarder `~/.config/sops/age/keys.txt` dans Bitwarden —
sans elle les secrets deviennent irrécupérables après un reformatage.

---

## Données privées (nix-private)

Ce repo (`imTHAI/nix`) est **public**. Tout ce qui n'est pas un secret au sens
sops (pas de mot de passe/clé à déchiffrer) mais qui révèle quand même des
détails d'infra — IPs internes, noms de host, URL de services self-hosted
(ex. vault) — ne doit **jamais** être commité ici en clair. Ça part dans le
repo privé [`nix-private`](https://github.com/imTHAI/nix-private), consommé
comme flake input (`inputs.nix-private`).

Repère rapide : si la donnée doit être *chiffrée* → sops (`secrets/`).
Si elle doit juste être *hors du repo public* → `nix-private`.

Exception : l'archive de `home/kamino/private-state.nix` (clés qu'aucun login ne
recrée) est chiffrée **et** dans `nix-private`. `private-state save` la met à jour.

Un ancien historique pré-scission (`nix-attic`) a existé le temps de vérifier
la migration, puis a été supprimé une fois `nix-private` confirmé complet.

---

## Inputs flake

| Input | Rôle |
|---|---|
| `nixpkgs` | packages nixpkgs-unstable |
| `nix-darwin` | modules macOS |
| `mac-app-util` | symlinks ~/Applications pour Spotlight/Alfred |
| `nix-homebrew` | homebrew déclaratif |
| `home-manager` | config utilisateur |
| `sops-nix` | déchiffrement secrets au boot |
| `nixos-wsl` | support NixOS sur WSL2 |
| `nur` | extensions Firefox (Bitwarden, SponsorBlock) |
| `nix-private` | données réseau privées (IPs, vault URL) — repo privé séparé |
| `nix-packages` | paquets Nix perso (hors nixpkgs ou trop lents à jour) |
