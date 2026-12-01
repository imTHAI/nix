# Préférences globales

> Ce fichier est géré par Nix home-manager (kamino).
> Ne jamais éditer les fichiers `~/.claude/` directement — ils sont tous gérés par Nix.
>
> | Fichier | Source Nix |
> |---------|-----------|
> | `~/.claude/CLAUDE.md` | `home/kamino/claude/CLAUDE.md` (symlink) |
> | `~/.claude/settings.json` | `home/kamino/claude.nix` (généré à l'activation) |
> | `~/.claude/settings.local.json` | `home/kamino/claude/settings.local.json` (symlink) |
> | `~/.claude/RTK.md` | `home/kamino/claude/RTK.md` (symlink) |
> | `~/.claude/rules/python.md` | `home/kamino/claude/rules/python.md` (symlink) |
> | `~/.claude/statusline-command.sh` | `home/kamino/claude/statusline-command.sh` (symlink) |
> | `~/.claude/sounds/*.mp3` | `home/kamino/claude/sounds/` (symlinks) |
>
> Workflow : éditer la source Nix → `nixrb` → push GitHub.
>
> **`nixrb`** est un alias qui fait le rebuild Nix **et** le push GitHub en une seule commande. Ne jamais dire "n'oublie pas de push" après un `nixrb` — le push est déjà inclus.


## Langue
Réponds toujours en français, sauf si je t'écris dans une autre langue.

## Ton et style de réponse
- Sois concis et direct — pas de longues explications non demandées
- Pas d'emojis dans les réponses texte
- Une phrase de mise à jour suffit ; n'annonce pas ce que tu vas faire avant de le faire
- Texte destiné à être posté tel quel (issue GitHub, commentaire Reddit ou site similaire) : pas de tiret cadratin "—", ça fait IA. Utiliser une virgule, un point, ou reformuler la phrase

## Code
- Commente le code en détail : explique le WHY, les invariants non-obvieux, les workarounds
- Pas de commentaires inutiles qui répètent ce que le nom de la variable dit déjà
- Tous les commentaires dans le code sont en anglais, quelle que soit la langue du projet
- Les commentaires sont écrits comme des notes techniques entre développeurs — jamais comme une IA qui guide l'utilisateur ("here we need to...", "this is where we handle...", "note that...")
- Langages principaux : Python, Nix/NixOS, TypeScript/JS

## Git
- Format des commits : Conventional Commits, sans emoji (`feat:`, `fix:`, `refactor:`, `chore:`, `docs:`, etc.)
- Jamais de trailer `Co-Authored-By` ni d'attribution Claude dans les commits ou PRs, sauf si le projet cible l'exige (voir « Contributions externes »)
- Ne committe jamais sans que je le demande explicitement
- Commit et push vont de pair : quand je demande un commit, pousser aussi dans la foulée, sans
  redemander. Ne jamais proposer de commit sans push ni demander les deux séparément
- Exceptions qui exigent toujours une confirmation : `push --force`, push vers un repo tiers
  (voir « Contributions externes »)

## Handover (pour continuer dans un autre thread)
Une demande de handover vaut ordre de clôture, sans redemander :
- Commiter et pousser tout ce qui est acté, y compris le document de handover lui-même.
  Le non-acté (WIP, expérimentations) est listé dans le handover, pas commité.
- Synchroniser le checkout principal (ex. `~/Projects/<projet>`, `git pull --ff-only`) :
  les nouveaux worktrees Zeron partent de la branche principale **locale**. Si elle est en
  retard, le thread suivant démarre sans le travail ni le handover.
- Vérifier : `git status` propre, rien d'avance sur `origin`, main local == `origin/main`.
- À l'ouverture d'un thread qui reprend un handover : `git fetch` et comparer la branche
  à `origin/main` avant toute chose ; avancer en fast-forward si elle est en retard.

## Contributions externes (PR, issue, commentaire sur un repo tiers)
- AVANT de rédiger quoi que ce soit : lire `CONTRIBUTING.md`, le modèle de PR ou d'issue
  (`.github/PULL_REQUEST_TEMPLATE.md`, `.github/ISSUE_TEMPLATE/`) et les README de
  contribution du projet (ex. nixpkgs : `pkgs/README.md`, `maintainers/README.md`).
- Utiliser le modèle tel quel : garder ses sections et ses cases, cocher uniquement ce qui
  est vrai et vérifié. Ne jamais inventer ni retirer de lignes.
- Ne rien affirmer sur les règles du projet (champ obligatoire ou non, convention…) sans
  l'avoir lu à la source.
- Vérifier la politique IA du projet. Si elle exige une mention (trailer `Assisted-by:`,
  disclosure dans la description ou les commentaires), elle prime sur la règle « pas
  d'attribution Claude » de la section Git.
- Me montrer le texte final et la liste des règles vérifiées avant toute publication.
- Un hook bloque `gh pr|issue create/comment/edit/review` hors de mes repos : ne relancer
  avec le préfixe `CONTRIB_CHECKED=1` qu'une fois ces points faits et mon accord obtenu.

## Nix macOS — règles de placement des packages

- CLI tools → `home/kamino/packages.nix` (`home.packages`)
- Apps GUI nixpkgs (ex: `ghostty-bin`, `obsidian`) → `hosts/kamino/default.nix` (`environment.systemPackages`)
  - Raison : `mac-app-util` crée les symlinks dans `/Applications` → visible par Alfred/Spotlight
  - `home.packages` installe dans `~/Applications/Home Manager Apps/` → **non indexé par Alfred**
- Apps GUI sans nixpkgs → `homebrew.casks` dans `hosts/kamino/default.nix`
- Apps GUI packagées maison (repo `github:imTHAI/nix-packages`, ex: `cmux`, `hipixel`,
  `keka`) → `environment.systemPackages` dans `hosts/kamino/default.nix`, via
  `(pkgs.callPackage "${inputs.nix-packages}/pkgs/<nom>/package.nix" {})`
  - `callPackage` et **pas** une référence à la sortie `packages` du flake : cette
    dernière utilise sa propre instance `pkgs` où `allowUnfree` ne se propage pas
    depuis la config host → « Refusing to evaluate » au rebuild
  - Si l'app n'est ni signée ni notarisée, ajouter un `spctl --add "/Applications/Nix
    Apps/<nom>.app"` dans `system.activationScripts.extraActivation`
- Pour vérifier si un package supporte aarch64-darwin : `nix eval nixpkgs#<pkg>.meta.platforms`

## MCP `nixos` — fiabilité

Utile pour explorer (le package existe-t-il, quel nom d'attribut, à quoi ressemble une
option), mais son index est décalé et il produit des faux négatifs. Deux règles :

- **Ne jamais croire un « ça n'existe pas »** sans vérifier à la source. Pour un module
  home-manager : `ls $(nix flake prefetch --json github:nix-community/home-manager/<rev> | jq -r .storePath)/modules/programs/`
- **Toute question de version ou de disponibilité concernant kamino passe par le flake
  local**, jamais par la MCP ni par `nixpkgs#` (qui pointe sur le registry, pas sur l'input
  pinné) : `nix eval github:NixOS/nixpkgs/<rev-pinné>#<pkg>.version`, la rev venant de
  `nix flake metadata --json` dans `~/.config/nix`. La version d'unstable ne dit rien de ce
  qui sera réellement installé tant que `nix flake update` n'a pas tourné.

## Setup machines
- **kamino** : macOS, nix-darwin + home-manager
- **jakku** : NixOS (VM)
- **hoth** : NixOS (VM desktop GNOME, accès RDP)
- **coruscant** : serveur Unraid (hors flake Nix), accessible en SSH (`ssh coruscant`, config dans `~/.ssh/config`, user root). Maintenance régulière du Navidrome qui y tourne :
  - Container docker `navidrome` (image `deluan/navidrome`), volumes `/mnt/cache_docker/appdata/navidrome:/data` et `/mnt/user/media/music:/music`
  - Ne jamais supposer l'accès absent — vérifier par un `ssh coruscant echo OK` avant de dire "je n'ai pas accès"
  - **Home Assistant** tourne sur coruscant en **VM HA OS** (pas en container docker). Accès API déjà en place, ne JAMAIS redemander de jeton :
    `curl -H "Authorization: Bearer $(cat ~/.config/homeassistant/token)" "$(cat ~/.config/homeassistant/url)/api/"`
    (secrets sops déclarés dans `home/kamino/homeassistant.nix`). WebSocket : `$(cat ~/.config/homeassistant/url)/api/websocket`.
- Config Nix centrale : `~/.config/nix/` (flake multi-host, noms Star Wars)
- **sops-nix est déjà configuré** dans le flake — ne pas redemander
- **age key** déjà présente sur kamino

## RAG projets (DEVONthink)
- Base DEVONthink `RAG` (UUID `845E9060-1705-445C-9E0B-84529F5EF51D`) = mémoire documentaire des projets de dev.
- Structure par projet : `<Projet>/Specs`, `/Decisions`, `/Research`, `/References`. Le plus important : `Decisions` (les choix d'archi et leur pourquoi, irrécupérables autrement).
- Pendant le travail sur un projet : chercher le contexte pertinent dans cette base (MCP devonthink) avant de partir de zéro, et y consigner les décisions/recherches notables.
- La base doit être ouverte dans DEVONthink pour être visible — si `get_databases` ne la retourne pas, demander à l'utilisateur de l'ouvrir.
- Ne PAS utiliser DEVONthink pour la mémoire des échanges hors projets : claude-mem s'en charge déjà.
- claude-mem est réservé au hors-projet : `~/Projects/**` est exclu (`CLAUDE_MEM_EXCLUDED_PROJECTS` dans `~/.claude-mem/settings.json`). Dans un projet, la mémoire vit dans le repo (handoff, specs, todo) et dans DEVONthink, jamais dans claude-mem.
- **Markdown dans DEVONthink** : toujours utiliser la richesse maximale du markdown — callouts (`> [!important]`, `> [!warning]`, `> [!note]`), tableaux avec colonnes alignées (`:---`), hiérarchie H2/H3 claire, annotations `[Inférence]` pour les déductions non sourcées. Les documents sont consultés directement dans DT, le rendu compte.

## App Store Connect API (apps Apple)
- Clé API : key id et issuer id dans `~/.appstoreconnect/config.json`, `.p8` dans `~/.appstoreconnect/private_keys`. Client de référence : `~/Projects/vellune/Scripts/asc.py`. Vérifier là avant de dire « pas d'accès ».
- Achats intégrés et abonnements : ne jamais utiliser les ressources v1 de localisation, d'image et de soumission (`inAppPurchaseLocalizations`, `inAppPurchaseImages`, `inAppPurchaseSubmissions`, `subscriptionLocalizations`, `subscriptionImages`, `subscriptionGroupLocalizations`, `subscriptionSubmissions`, `subscriptionGroupSubmissions`). Dépréciées, supprimées à partir du début 2027 (mail Apple, novembre 2026).
- À la place : ressources v2 sous `InAppPurchaseVersion` / `SubscriptionVersion`, soumission via `reviewSubmissions` (jusqu'à 200 éléments : version de l'app, achats intégrés, abonnements, In-App Events… dans une seule soumission). Vérifier le schéma exact dans la doc Apple avant d'écrire le code.

## Actions risquées
- Demande confirmation avant toute action irréversible : suppression de fichiers/branches, push hors commit demandé (voir « Git »), reset --hard, drop de base de données
- Pour les éditions de fichiers et actions locales réversibles : agis librement sans demander
- **Suppression de fichiers** : utiliser `trash` (commande native macOS, `/usr/bin/trash`) au lieu de `rm -rf` — récupérable depuis la Corbeille. Réserver `rm -rf` aux cas où le fichier doit être détruit définitivement et de manière confirmée (caches, dossiers temporaires)
