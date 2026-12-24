# Setup nouveau Mac

Temps estimé : 30-45 min (hors téléchargements)

---

## Chronologie : remplacer kamino par un nouveau Mac

Le nouveau reprend le nom `kamino`, l'ancien devient `bespin`. Les étapes numérotées 1 à 17 sont
détaillées plus bas ; cette liste donne l'ordre dans lequel les faire.

### A. Sur l'ancien Mac, avant de commencer

1. Vérifier que Bitwarden contient la clé SSH, sa passphrase, la clé age et la clé OpenRouter.
2. `sync_bin`
3. DEVONthink : vider la boîte globale dans les bases, puis menu Scripts → Backup database pour
   chaque base.
4. Exporter les certificats de signature en `.p12` (étape 17).
5. Lancer une dernière sauvegarde Time Machine.

### B. La bascule, une fois le nouveau Mac branché

Entre B et la fin de C, OpenBot n'a plus accès à DEVONthink et `torrentwatcher` ne tourne plus.

1. Nouveau Mac : créer le compte **`pbear`** (chemins en dur dans la config), **sans** l'Assistant
   migration, puis installer les mises à jour de macOS.
2. Ancien Mac : le renommer et arrêter les agents qui feraient doublon. **Ne pas le rebuilder en
   `#bespin`** : ça retirerait ses apps Nix et ses secrets, alors qu'il sert encore de source.
   ```bash
   for k in ComputerName LocalHostName HostName; do sudo scutil --set $k bespin; done
   for a in org.nix-community.home.{listcrush-backup,torrentwatcher,devonthink-mcp-relay,macos-rc-watch} org.nixos.ocrScans; do
     launchctl disable gui/$(id -u)/$a; launchctl bootout gui/$(id -u)/$a
   done
   ```
3. Ancien Mac : activer **Réglages → Général → Partage → Session à distance** (pour la copie en C).
4. UDM : passer la réservation DHCP de kamino de la MAC de l'ancien à celle du nouveau
   (`networksetup -getmacaddress en0`). Cette IP est en dur dans `home/kamino/devonthink.nix` et
   dans la règle « Allow unraid OpenBot to DT ».
5. Redémarrer l'ancien, puis le nouveau, pour que chacun prenne sa nouvelle IP.

### C. Sur le nouveau Mac

1. Étapes **1 à 4** : outils Xcode, clés SSH et age, Nix, clone de la config.
2. Étape **5** : accès complet au disque pour le terminal, puis premier build. Rouvrir le terminal.
3. Étape **7** : `~/Applications/bin`.
4. Copier les données de l'ancien. Y quitter d'abord DEVONthink et éjecter `/Volumes/Personnel`,
   puis lancer **depuis le nouveau** (mot de passe du compte de l'ancien) :
   ```bash
   # bsdtar on both ends: it keeps the extended attributes, where Finder tags live.
   ssh pbear@bespin.local '/usr/bin/tar -C ~ -cf - Databases Projects .appstoreconnect .config/openrouter-key .config/govee' \
     | /usr/bin/tar -C ~ -xpf -
   ```
   `~/Projects` part en entier : ça couvre les projets sans git et le travail non poussé.
5. Éjecter le disque externe de l'ancien (`TB_500Go` et Time Machine sont sur le même) et le
   brancher sur le nouveau, puis étape **8**.
6. Étapes **11** et **15** : DEVONthink, ses réglages MCP, le nouveau token dans OpenBot, la clé
   OpenRouter. Ne plus rouvrir les bases sur l'ancien, les deux copies divergeraient.
7. Étapes **6, 12, 13, 14, 16** : logins git.leet.la, Claude Code, Supabase, Wrangler, gh.
8. Étapes **10, 11, 17** : apps restantes, certificats `.p12`, Little Snitch. Étape **9** si besoin.
9. Réactiver Time Machine.

### D. Vérifier, avant d'effacer l'ancien

```bash
launchctl list | grep -E 'nix-community|org.nixos'   # 2e colonne à 0 partout
ssh coruscant echo OK
dt-restic snapshots
security find-identity -v -p codesigning
```

Puis : OpenBot lit bien DEVONthink, et un dump listcrush apparaît le lendemain matin.

### E. L'ancien devient bespin

Section « Mettre bespin en baie », en bas de page. Elle commence par effacer le Mac.

---

## 1. Pré-requis Apple

```bash
# Accepter les outils Xcode (requis pour git, etc.)
xcode-select --install
```

---

## 2. Restaurer les clés SSH et age

À faire **avant** le premier build : la flake récupère `nix-private` en `git+ssh`, et sops-nix
déchiffre les secrets pendant l'activation. Sans ces deux clés, le build ou l'activation échoue.

Récupérer depuis Bitwarden la clé privée SSH et `keys.txt` (clé age) :

```bash
mkdir -p ~/.ssh ~/.config/sops/age && chmod 700 ~/.ssh
nano ~/.ssh/id_ed25519                 # coller la clé privée SSH
nano ~/.config/sops/age/keys.txt       # coller la clé age
chmod 600 ~/.ssh/id_ed25519 ~/.config/sops/age/keys.txt

# Régénérer la clé publique (ne crée pas une nouvelle identité)
ssh-keygen -y -f ~/.ssh/id_ed25519 > ~/.ssh/id_ed25519.pub

# Passphrase dans le Keychain : l'agent launchd ssh-add-keychain la relit à chaque login.
# /usr/bin/ssh-add obligatoire, l'option est un patch Apple absent d'openssh nixpkgs.
/usr/bin/ssh-add --apple-use-keychain ~/.ssh/id_ed25519
```

GitHub passe par `ssh.github.com:443` (le port 22 sortant est instable sur ce réseau).
Home-manager pose cette config, mais seulement après le premier build : en mettre une
provisoire, qu'il renommera en `config.before-hm`.

```bash
printf 'Host github.com\n  Hostname ssh.github.com\n  Port 443\n  User git\n' > ~/.ssh/config
ssh-keyscan -p 443 ssh.github.com >> ~/.ssh/known_hosts
ssh -T git@github.com
# → "Hi <user>! You've successfully authenticated..."
```

> **Gotcha `Host key verification failed` malgré une bonne clé GitHub** : `known_hosts` doit
> avoir une entrée pour l'hostname réellement utilisé (`ssh.github.com`), pas seulement pour
> `github.com`. C'est le rôle du `ssh-keyscan` ci-dessus.

> **Machine supplémentaire (pas un remplacement)** : générer une identité propre au lieu de
> restaurer celle de kamino, puis ajouter la clé publique sur **github.com → Settings → SSH Keys** :
> ```bash
> ssh-keygen -t ed25519 -C "pbear@<nom-machine>"
> ```
> Pour la clé age, voir « Ajouter un nouveau Mac à la config » en bas de page.

---

## 3. Installer Nix

```bash
curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix | sh -s -- install
```

Ferme et rouvre le terminal après l'install.

---

## 4. Cloner la config

```bash
mkdir -p ~/.config
git clone git@github.com:imTHAI/nix.git ~/.config/nix
```

> En dépannage, le clone HTTPS marche sans clé (mais pas le build, à cause de `nix-private`) :
> ```bash
> git clone https://github.com/imTHAI/nix.git ~/.config/nix
> ```

Vérifier que la clé age déchiffre bien les secrets (rien n'est affiché à part `OK`) :

```bash
SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt nix shell nixpkgs#sops -c \
  sops -d ~/.config/nix/secrets/kamino/claude.yaml >/dev/null && echo OK
```

---

## 5. Premier build

> **Gotcha Full Disk Access** : à faire *avant* le premier build. macOS bloque plusieurs
> opérations sinon (`mkdir: Operation not permitted` sur `~/Library/Application Support/*`,
> échec de suppression de casks Homebrew) — le process "responsable" (celui qui tient le
> terminal, ex. Herdr, Terminal, iTerm) n'a pas accès complet au disque. Si tu passes par Herdr,
> ces erreurs cassent silencieusement une partie de l'activation home-manager (voir gotcha
> sops-nix ci-dessous) sans que `darwin-rebuild switch` s'arrête forcément avec un code de
> sortie évident. Fix :
> **Réglages Système → Confidentialité et sécurité → Accès complet au disque** → ajouter et
> activer l'appli qui tient ton terminal (ex. `Herdr.app` dans `/Applications/`).
> Redémarrer l'appli après.

> **Gotcha Enregistrement de l'écran (Herdr)** : les sessions Claude Code tournent sous
> `Herdr Core.app`, pas sous `Herdr.app`. Pour que `screencapture` marche depuis Claude
> (sinon `could not create image from display`), ajouter dans **Réglages Système →
> Confidentialité et sécurité → Enregistrement de l'écran et audio système** l'app
> `~/.local/share/herdr-core/active/Herdr Core.app` (Cmd+Shift+G pour coller le chemin),
> puis relancer Herdr. Ce chemin n'existe qu'après le premier lancement de Herdr.app.
> L'autorisation est liée à la version déployée : la réaccorder si elle saute après une
> mise à jour de Herdr.

> **Gotcha SSH** : `sudo darwin-rebuild` s'exécute en `root`, dont le `$HOME` retombe sur
> `/var/root` (pas `/Users/pbear`, qui ne lui appartient pas). Si la flake fetch un repo privé
> en SSH (ex. `nix-private`), root n'a pas accès à tes clés → `git@github.com: Permission
> denied (publickey)`. Le `nix flake archive` ci-dessous l'évite en récupérant les inputs avec
> ton compte. Si l'erreur apparaît quand même :
> ```bash
> sudo mkdir -p /var/root/.ssh
> sudo ln -s /Users/pbear/.ssh/id_ed25519 /var/root/.ssh/id_ed25519
> sudo ln -s /Users/pbear/.ssh/known_hosts /var/root/.ssh/known_hosts
> ```
> (Sans risque : root a de toute façon accès total à `/Users/pbear` via sudo.)

```bash
# Récupère les inputs (dont nix-private) avec la clé SSH de l'utilisateur, pas celle de root
nix flake archive ~/.config/nix

# Pour kamino :
sudo nix run nix-darwin/master#darwin-rebuild -- switch --flake ~/.config/nix#kamino

# Pour un nouveau Mac (nouveau nom à créer dans hosts/) :
sudo nix run nix-darwin/master#darwin-rebuild -- switch --flake ~/.config/nix#<nom>
```

> **Gotcha `/etc/nix/nix.custom.conf`** : le Determinate Systems installer (étape 3) crée ce
> fichier, et nix-darwin refuse d'écraser un fichier `/etc/nix/*` qu'il ne gère pas encore →
> `error: Unexpected files in /etc, aborting activation`. Fix (vérifier le contenu avant si tu
> veux être sûr de rien perdre, mais c'est un fichier généré par l'installer, rien de custom) :
> ```bash
> sudo mv /etc/nix/nix.custom.conf /etc/nix/nix.custom.conf.before-nix-darwin
> ```
> Puis relancer la commande `darwin-rebuild switch` ci-dessus.

> **Gotcha sops-nix / activation qui s'arrête en silence** : le module home-manager de
> sops-nix fait `launchctl bootout ... && true` puis `launchctl bootstrap ...` sans aucune
> tolérance d'erreur. `bootstrap` échoue très souvent juste après un `bootout` (race connue de
> `launchd`, macOS n'a pas eu le temps de désenregistrer le job) → `Bootstrap failed: 5:
> Input/output error`. Comme le script d'activation tourne avec `set -e`, **toute l'activation
> home-manager s'arrête net à cette étape** — et donc tout ce qui vient après dans l'ordre du
> script (`claudeSettings`, `installClaudeCode`, et surtout `linkGeneration` qui
> pose réellement `.zshrc`/`.gitconfig`/starship/direnv) n'est jamais exécuté. Résultat :
> `darwin-rebuild switch` peut planter à cette étape en laissant croire que seul un cask
> Homebrew a un souci, alors qu'en fait **rien du user-space n'a été appliqué**. Diagnostic :
> vérifier `ls ~/.local/state/nix/profiles/home-manager` (vide = l'activation n'a jamais été
> "commitée") et `ls ~/.zshrc`. Fix ponctuel (en attendant un vrai correctif upstream ou un
> override dans la flake) :
> ```bash
> # Repérer le script d'activation home-manager fraîchement construit
> find /nix/store -maxdepth 1 -iname '*home-manager-generation' | tail -1
>
> # En faire une copie modifiable, et rendre les lignes launchctl tolérantes à l'échec
> # (bootout ... || true  +  sleep 1  +  bootstrap ... || true), idem pour tout autre
> # `_iNote "Activating %s" "X"` qui planterait avec `set -e`.
>
> # Puis relancer l'activation directement, sans passer par sudo (pas besoin de root ici) :
> HOME_MANAGER_BACKUP_EXT=before-hm /chemin/vers/la/copie/patchée/activate
> ```
> Une fois l'activation user-space terminée, relancer un `sudo darwin-rebuild switch` propre
> (sans patch) pour confirmer que tout tient — il devrait maintenant passer plus loin puisque
> le LaunchAgent sops-nix est déjà bootstrappé.

> **Gotcha `npm install -g @anthropic-ai/claude-code` en EACCES** : la flake installe déjà
> `claude` via npm pendant l'activation (étape `installClaudeCode` dans le home-manager
> generation), avec `NPM_CONFIG_PREFIX="$HOME/.npm-global"` pour éviter d'écrire dans le store
> Nix (read-only). Si tu lances cette commande toi-même à la main *sans* ce réglage — par
> exemple pour dépanner pendant que l'activation est cassée par un des gotchas ci-dessus — npm
> retombe sur le préfixe par défaut du binaire `node` fourni par Nix, qui pointe dans
> `/nix/store/...` → `EACCES: permission denied, mkdir '/nix/store/.../lib'`. Ce n'est *pas* un
> problème de brew vs npm, juste un préfixe npm mal configuré. Si besoin de dépanner à la main :
> ```bash
> export NPM_CONFIG_PREFIX="$HOME/.npm-global"
> export PATH="$HOME/.npm-global/bin:$PATH"
> npm install -g @anthropic-ai/claude-code
> ```
> Mieux : régler d'abord les gotchas qui bloquent l'activation (Full Disk Access, sops-nix) et laisser la flake s'en charger normalement.

> La première fois prend plus longtemps — tout est téléchargé depuis cache.nixos.org.

Le rebuild remet automatiquement en place :
- Système : packages CLI, dock, Finder, GC, homebrew (casks + brews dont `rtk`)
- User : zsh + plugins, git, ssh, starship, direnv, gh-dash
- Firefox : profil + extensions (Bitwarden, SponsorBlock) via NUR
- Claude Code : `~/.claude/settings.json` (hooks rtk + nix, plugin context7 à connecter une fois via `/mcp`),
  `CLAUDE.md`, `RTK.md`, `rules/`, plus `~/.claude.json` patché (`hasTrustDialogAccepted: true` pour `$HOME`)
- `~/.local/bin/claude-bypass` (cible de l'alias `claude`) qui ajoute `--dangerously-skip-permissions`
- sops : décryptage automatique au boot via LaunchAgent (logs dans `~/Library/Logs/SopsNix/`)

---

## 6. Credentials git HTTPS (git.leet.la et autres remotes HTTPS)

Les repos self-hosted (`pea-rebalancer-dca`, `instascrap`, `listcrush`, etc.) pointent sur
`https://git.leet.la/...`, pas en SSH — la clé SSH de l'étape 2 ne les couvre pas.

`credential.helper = osxkeychain` est nix-géré (`home/common/git.nix`), donc rien à configurer :
il suffit de pousser une fois pour que macOS demande username + token, et le Keychain retient
la suite indéfiniment.

```bash
cd ~/Projects/<un-repo-git.leet.la>
git push
# Username: ton user git.leet.la
# Password: un token, pas ton mot de passe — Gitea/Forgejo : Settings → Applications →
# Generate New Token
```

> **Gotcha session non-interactive (agent, script, outil sans TTY)** : sans ce helper, git
> tente de demander interactivement et échoue immédiatement avec `could not read Username` —
> aucun moyen de saisir le mot de passe à la main puisqu'il n'y a pas de terminal attaché.
> Une fois le token mis en Keychain via le push manuel ci-dessus, ces sessions marchent aussi
> silencieusement, sans re-prompt.

---

## 7. Restaurer `~/Applications/bin`

Scripts perso non trackés dans ce repo (ex: `torrent_watcher.py`, `mount_smb.py`,
`ynab_conversion.py`...), sauvegardés sur coruscant par l'alias `sync_bin` :

```bash
mkdir -p ~/Applications/bin
rsync -avh coruscant:/mnt/user/backups/bin/ ~/Applications/bin/
```

Le LaunchAgent `torrentwatcher` est géré par Nix (`home/kamino/torrent-watcher.nix`) et se
recrée tout seul au rebuild — il pointe vers `~/Applications/bin/torrent_watcher.py`, donc
il tourne en échec jusqu'au retour du script, sans conséquence : `KeepAlive` le relance. Même
chose pour `mount-smb`, relancé toutes les 30 min.

---

## 8. Repointer les bibliothèques externes

Rien à restaurer (les données sont sur `/Volumes/TB_500Go`, externe), juste à indiquer le
chemin au premier lancement de chaque app :

- **Calibre** → `/Volumes/TB_500Go/Librairie Calibre`
- **Photos** → `/Volumes/TB_500Go/Images/Photos.photoslibrary`

---

## 9. Restaurer Firefox (optionnel)

Safari est le navigateur principal désormais — Firefox n'est utile que si tu en as encore
besoin ponctuellement.

0. Installer Firefox à la main : le cask est désactivé pour l'instant (voir le commentaire dans
   `hosts/kamino/default.nix`)
1. Lancer Firefox une première fois (crée le profil)
2. Se connecter à **Firefox Sync** → bookmarks, historique, onglets épinglés reviennent
3. Les extensions (Bitwarden, SponsorBlock) sont déjà installées via Nix

Pour **Bitwarden** en général (pas lié à Firefox) : app desktop (liste ci-dessous) ou
extension Safari → pointer vers le vault self-hosted (URL dans `hosts.nix` du repo privé
[`nix-private`](https://github.com/imTHAI/nix-private)).

---

## 10. Apps App Store

Les masApps sont commentées dans la config (problème Touch ID).  
Les installer manuellement depuis l'App Store :

- Mp3tag
- MediaInfo
- Hover for Safari
- WhatsApp Messenger
- News Explorer
- Search Engines for Safari
- DeArrow
- SponsorBlock

## 11. Apps hors App Store, ni Nix ni Homebrew

Téléchargements directs à refaire à la main :

- Xcode (developer.apple.com ou App Store selon la taille)
- DEVONthink
- TeamViewer
- NordVPN
- Day One
- Alacritty
- iTerm
- PowerPhotos
- VueScan
- Windows App

### DEVONthink

1. **Bases** : classer ce qui reste dans la boîte globale (stockée hors de `~/Databases`, donc non
   copiée ici), quitter DEVONthink sur l'ancien Mac, éjecter `/Volumes/Personnel`, puis copier
   `~/Databases` en entier vers le même chemin. Copier les bases plutôt que restaurer un export
   restic : l'export rend les fichiers, pas la base ni son UUID, que `CLAUDE.md` référence.
2. Monter `Personnel.sparseimage`, puis ouvrir les bases. `RAG` (mémoire documentaire des projets)
   est invisible au MCP tant qu'elle n'est pas ouverte dans l'app.
3. **Réglages → AI → MCP** : Launch at login, Accept Connections = *From the local network*,
   créer un bearer token et le recoller dans OpenBot sur coruscant.
4. **Réglages → Files → Markdown** : pointer Style Sheet et JavaScript vers
   `~/.config/devonthink/markdown.css` et `markdown.js`.
5. **Règles, métadonnées et script perso** : ils ne sont pas dans les bases. Quitter DEVONthink, puis
   les reprendre de la copie iCloud :
   ```bash
   B=~/Library/"Mobile Documents"/com~apple~CloudDocs/Backups/Devonthink
   cp "$B"/Reglages/*.plist ~/Library/"Application Support"/DEVONthink/
   cp "$B"/Scripts/convert_pdf_to_img.scpt ~/Library/"Application Scripts"/com.devon-technologies.think/Menu/
   ```

> **Ne jamais choisir « From this Mac only »** : ce mode sert localhost sans authentification, et
> le relais `devonthink-mcp-relay` exposerait alors les bases sans token.

Restauration de secours, si l'ancien Mac n'est plus disponible :
`dt-restic restore latest --tag RAG --target <dossier>` (idem `--tag Personnel`).

---

## 12. Login Claude Code

Le token OAuth est stocké dans `~/.claude.json` (pas géré par Nix). Au premier
lancement de `claude` :

```bash
claude
# → ouvre le navigateur pour login Anthropic
```

Une fois loggé, le token persiste dans `~/.claude.json`.

---

## 13. Login Supabase CLI

```bash
npx supabase login
```

Ouvre le navigateur, stocke le token dans le Keychain (`security find-generic-password -s
'Supabase CLI'`). Nécessaire pour le backup nocturne (`home/kamino/listcrush-backup.nix`, qui
lit ce même token au moment de tourner) et pour toute commande `supabase` manuelle.

> **Pourquoi pas dans sops** : le token donne accès à tout le compte Supabase (tous les
> projets, pas juste `listcrush`) — moins il a de copies, mieux c'est. Voir le commentaire dans
> `listcrush-backup.nix`. Refaire ce login à chaque reinstall est le compromis assumé.

---

## 14. Login Cloudflare Wrangler CLI

```bash
npx wrangler pages deployment list --project-name listcrush
# (n'importe quelle commande wrangler suffit à déclencher le login si pas déjà authentifié)
```

Ouvre le navigateur pour l'auth OAuth Cloudflare, stocke le token dans
`~/Library/Preferences/.wrangler/config/default.toml`. Nécessaire pour déployer/inspecter les
Cloudflare Pages de `listcrush` (et tout autre projet Pages/Workers) en CLI.

> **Pourquoi pas dans sops** : même logique que Supabase juste au-dessus — token à portée
> compte entier, pas seulement le projet. Refaire ce login à chaque reinstall est le compromis
> assumé.

---

## 15. Clé API OpenRouter (DEVONthink AI)

Récupère la clé depuis Bitwarden ("OpenRouter API Key (DEVONthink)") et colle-la dans
**DEVONthink → Réglages → AI → OpenRouter**.

> **Pourquoi pas nix/sops** : DEVONthink stocke `OpenRouterKey` chiffré dans son plist
> (`com.devon-technologies.think`) avec une clé liée au Keychain de la machine — le blob ne
> survit pas à un reinstall même copié tel quel (vécu le 18/09/26 : blob présent mais
> illisible après restauration). Seule la clé en clair, gardée dans Bitwarden, est portable.
> Nix gère quand même le choix de moteur (`ChatEngine`/`ChatSummaryEngine` = OpenRouter) via
> `home/kamino/devonthink.nix` — reste juste à coller la clé.

---

## 16. Login GitHub CLI (gh)

```bash
gh auth login
```

Choisir `GitHub.com` → `HTTPS` (ou `SSH` si la clé de l'étape 2 est déjà en place) →
authentification via navigateur. Le token est stocké dans le Keychain macOS (pas dans
`~/.config/gh/`, qui est un symlink Nix vers le store, donc en lecture seule et non adapté
à un token qui doit persister).

> **Gotcha vécu le 19/09/26** : après un clean install, `gh` semblait "manquant" dans un
> shell interactif alors que les credentials Keychain étaient intacts et que `gh` marchait
> très bien depuis les tool calls de Claude Code. Cause : le shell interactif avait été
> ouvert avant la fin du chargement des profils home-manager, donc son `$PATH` était figé
> avant que `gh` (et le reste du profil Nix) n'y soit ajouté — pas une perte d'auth. Fix :
> `exec zsh` (ou nouvel onglet terminal) après le premier build pour recharger le `$PATH`.

> **Pourquoi pas dans sops** : même logique que Supabase/Cloudflare — token à portée compte
> entier. Refaire ce login à chaque reinstall est le compromis assumé.

---

## 17. État hors Nix à recopier depuis l'ancien Mac

Rien de tout ça n'est dans le repo ni recréé par un login :

- **App Store Connect** : copier `~/.appstoreconnect` en entier. Apple ne laisse télécharger une
  clé `.p8` qu'une seule fois, une clé perdue doit être révoquée et recréée.
- **Certificats de signature Apple** : dans Trousseaux d'accès, exporter les identités *Apple
  Development* et *Apple Distribution* (avec leur clé privée) en `.p12`, puis importer sur le
  nouveau Mac. Vérifier avec `security find-identity -v -p codesigning`.
- **Clés API en fichier** : `~/.config/openrouter-key`, `~/.config/govee/`.
- **Little Snitch** : activer **Réglages → Security → Allow access via Terminal**, sinon le remap
  des règles à chaque rebuild est ignoré (voir `hosts/kamino/littlesnitch.nix`).
- **Projets** : copiés en entier en C.4. Pour repérer ceux qui n'existent nulle part ailleurs (sans
  remote ou avec du travail local) :
  ```bash
  for d in ~/Projects/*/; do
    [ -e "$d/.git" ] || { echo "SANS GIT     $d"; continue; }
    [ -n "$(git -C "$d" remote)" ] || echo "SANS REMOTE  $d"
    [ -z "$(git -C "$d" status --porcelain)" ] || echo "MODIFIÉ      $d"
    [ -z "$(git -C "$d" log --branches --not --remotes --oneline)" ] || echo "NON POUSSÉ   $d"
  done
  ```

---

## Mettre bespin en baie

`bespin` (ex-kamino, Mac mini M1, reformaté) héberge DEVONthink, son serveur MCP et son serveur web,
sans écran ni clavier. DEVONthink n'accepte que les clients de son propre sous-réseau, d'où sa place
dans le VLAN Servers (adresses dans `hosts.nix` du repo privé `nix-private`) :

```
OpenBot (coruscant) ────────────────> bespin:8420
kamino ─> HTTPS ─> Caddy (coruscant) ─> bespin:8420
```

À faire **avec un écran branché**, avant la mise en baie :

1. Vérifier que le nouveau kamino fonctionne et qu'il a tout récupéré (étapes 11 et 17) : l'ancien
   Mac va être effacé. D'ici la fin de cette procédure, les bases tournent sur le nouveau kamino.
2. Sur l'UDM, réserver l'IP de bespin pour la MAC Ethernet de bespin, et passer son port de switch sur
   le VLAN Servers.
3. Effacer le Mac, recréer l'utilisateur `pbear`, **sans FileVault**, puis dérouler les étapes 1 à 5
   avec `#bespin` et une clé SSH propre à la machine.
4. Activer **l'ouverture de session automatique** (Utilisateurs et groupes) : DEVONthink est une app
   graphique, sans session ouverte rien ne repart après une coupure de courant.
5. **Partage d'écran : activer** (Général → Partage), seul moyen de voir l'interface ensuite.
6. DEVONthink : le quitter sur kamino, copier `~/Databases`, puis suivre l'étape 11 sur bespin.
   Ajouter aux ouvertures de session DEVONthink, DEVONthink MCP et `Personnel.sparseimage` (mot de
   passe enregistré dans le Trousseau, sinon la base ne s'ouvre pas seule). Activer le serveur web.
7. Caddy : un site `dt` vers `bespin:8420` et un site `dt-web` vers le serveur web. Limiter les
   deux aux IP des réseaux locaux, et ne jamais les publier dans le tunnel Cloudflare.
8. Basculer les clients MCP : Claude Code sur le site `dt` de Caddy, OpenBot
   directement sur le port 8420 de bespin, chacun avec le bearer token de bespin.
9. Une fois les deux vérifiés : fermer les bases sur kamino (deux copies ouvertes divergeraient),
   retirer le relais `devonthink-mcp-relay` et la règle UDM « Allow unraid OpenBot to DT », et
   déplacer `devonthink-backup.nix` sur bespin (il lui faut sa clé age et son secret restic).
10. Débrancher l'écran, couper le courant et le remettre : SSH, partage d'écran, MCP et serveur web
    doivent revenir seuls.

> **Si FileVault reste activé** : depuis macOS 26, le disque se déverrouille à distance en SSH avec le
> mot de passe du compte (`man apple_ssh_and_filevault`). Il faut ensuite ouvrir la session par
> partage d'écran, donc rien ne redémarre sans intervention.

---

## Ajouter un nouveau Mac à la config

Si c'est une nouvelle machine (pas kamino) :

> **Ne copier kamino que pour un second poste de travail.** Ses agents launchd tourneraient sur
> les deux machines (backup listcrush, torrentwatcher, relais DEVONthink...). Pour un serveur,
> partir d'un `hosts/<nom>` minimal et n'importer que les modules utiles.

```bash
# 1. Créer hosts/<nom>/default.nix en copiant kamino comme base
cp -r ~/.config/nix/hosts/kamino ~/.config/nix/hosts/<nom>

# 2. Ajuster nixpkgs.hostPlatform selon l'architecture :
#    aarch64-darwin  → Apple Silicon (M1, M2, M3, M4...)
#    x86_64-darwin   → Intel

# 3. Changer networking.hostName

# 4. Créer home/<nom>/ en copiant kamino comme base
cp -r ~/.config/nix/home/kamino ~/.config/nix/home/<nom>

# 5. Ajouter dans flake.nix :
#    darwinConfigurations."<nom>" = nix-darwin.lib.darwinSystem { ... }

# 6. Générer une clé age et mettre à jour .sops.yaml
age-keygen -o ~/.config/sops/age/keys.txt
# → ajouter la clé publique dans .sops.yaml, avec une règle pour secrets/<nom>/
# secrets/kamino/ n'est chiffré que pour kamino : recréer dans secrets/<nom>/ les secrets utiles

# 7. Commiter et pusher
nixrb
```
