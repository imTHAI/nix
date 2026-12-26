# Setup nouveau Mac

Temps estimé : 30-45 min (hors téléchargements)

**Lire les encadrés :** « Seulement si… » se saute tant que l'erreur citée n'apparaît pas, « Pourquoi… »
est une explication, rien à faire. « Ne jamais… » est à respecter dans tous les cas.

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

Entre B et la fin de C, `torrentwatcher` ne tourne plus.

1. Nouveau Mac : créer le compte **`pbear`** (chemins en dur dans la config), **sans** l'Assistant
   migration, puis installer les mises à jour de macOS.
2. Ancien Mac : le renommer et arrêter les agents qui feraient doublon. **Ne pas le rebuilder en
   `#bespin`** : ça retirerait ses apps Nix et ses secrets, alors qu'il sert encore de source.
   ```bash
   for k in ComputerName LocalHostName HostName; do sudo scutil --set $k bespin; done
   for a in org.nix-community.home.{listcrush-backup,torrentwatcher,macos-rc-watch} org.nixos.ocrScans; do
     launchctl disable gui/$(id -u)/$a; launchctl bootout gui/$(id -u)/$a
   done
   ```
3. Ancien Mac : activer **Réglages → Général → Partage → Session à distance** (pour la copie en C).
4. UDM : passer la réservation DHCP de kamino de la MAC de l'ancien à celle du nouveau
   (`networksetup -getmacaddress en0`).
5. Redémarrer l'ancien, puis le nouveau, pour que chacun prenne sa nouvelle IP.

### C. Sur le nouveau Mac

1. Étapes **1 à 4** : outils Xcode, clés SSH et age, Nix, clone de la config.
2. Étape **5** : accès complet au disque pour le terminal, puis premier build. Rouvrir le terminal.
3. Étape **7** : `~/Applications/bin`.
4. Copier les données de l'ancien. Y quitter d'abord DEVONthink et éjecter `/Volumes/Personnel`,
   puis lancer **depuis le nouveau** (mot de passe du compte de l'ancien) :
   ```bash
   # bsdtar on both ends: it keeps the extended attributes, where Finder tags live.
   ssh pbear@bespin.local '/usr/bin/tar -C ~ -cf - Databases Projects .claude/projects .appstoreconnect .config/openrouter-key .config/govee' \
     | /usr/bin/tar -C ~ -xpf -
   ```
   `~/Projects` part en entier : ça couvre les projets sans git et le travail non poussé.
   `~/.claude/projects` contient les discussions Claude Code : sans lui, elles sont perdues à
   l'effacement de l'ancien. Les reprendre avec `claude --resume` depuis le dossier du projet.
   Les onglets Herdr, eux, ne sont pas copiés : ils restent dans le Herdr Core de l'ancien Mac.
5. Éjecter le disque externe de l'ancien (`TB_500Go` et Time Machine sont sur le même) et le
   brancher sur le nouveau, puis étape **8**.
6. Étapes **11** et **15** : DEVONthink, ses réglages MCP, la clé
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

> **Seulement si la réponse est `Host key verification failed`** : relancer la ligne `ssh-keyscan`
> ci-dessus. `known_hosts` doit contenir `ssh.github.com`, le serveur réellement contacté, et pas
> seulement `github.com`.

> **À sauter si ce Mac remplace kamino.** Pour un Mac *en plus* de kamino, ne pas restaurer sa clé SSH
> mais en générer une, puis ajouter la clé publique sur **github.com → Settings → SSH Keys** :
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

> **Seulement si ce clone échoue** : le clone HTTPS marche sans clé, mais pas le build, qui a besoin de
> `nix-private`. Il faudra donc réparer la clé SSH avant l'étape 5.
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

### Avant : accès complet au disque pour Terminal

Herdr n'est pas encore là, c'est ce build qui l'installe : utiliser l'app **Terminal** de macOS.

1. **Réglages Système → Confidentialité et sécurité → Accès complet au disque** : activer
   **Terminal** (bouton « + » s'il n'est pas dans la liste, il est dans Applications → Utilitaires).
2. macOS 27 demande de choisir entre « Choisir des dossiers » et « Contourner les protections
   système » : prendre **« Contourner les protections système »**, c'est l'accès complet au disque.
3. Quitter Terminal (Cmd+Q) et le rouvrir.

Sans cet accès, le build échoue en partie, parfois sans le dire (`mkdir: Operation not permitted`
sur `~/Library/Application Support/*`, casks Homebrew impossibles à supprimer).

### Lancer le build

```bash
# Récupère les inputs (dont nix-private) avec la clé SSH de l'utilisateur, pas celle de root
nix flake archive ~/.config/nix

# Pour kamino :
sudo nix run nix-darwin/master#darwin-rebuild -- switch --flake ~/.config/nix#kamino

# Pour un nouveau Mac (nouveau nom à créer dans hosts/) :
sudo nix run nix-darwin/master#darwin-rebuild -- switch --flake ~/.config/nix#<nom>
```

> La première fois prend plus longtemps — tout est téléchargé depuis cache.nixos.org.

Le rebuild remet automatiquement en place :
- Système : packages CLI, dock, Finder, GC, homebrew (casks + brews dont `rtk`)
- User : zsh + plugins, git, ssh, starship, direnv, gh-dash
- Firefox : profil + extensions (Bitwarden, SponsorBlock) via NUR
- Claude Code : `~/.claude/settings.json` (hooks rtk + nix, plugin context7 à connecter une fois via `/mcp`),
  `CLAUDE.md`, `RTK.md`, `rules/`, plus `~/.claude.json` patché (`hasTrustDialogAccepted: true` pour `$HOME`)
- `~/.local/bin/claude-bypass` (cible de l'alias `claude`) qui ajoute `--dangerously-skip-permissions`
- sops : décryptage automatique au boot via LaunchAgent (logs dans `~/Library/Logs/SopsNix/`)

### Après : vérifier

```bash
ls ~/.zshrc ~/.ssh/smb_credentials
```

`smb_credentials` est écrit par la toute dernière étape du build, avec un secret déchiffré par sops :
si les deux existent, tout est en place. Sinon, voir « Dépannage du build » plus bas.

Lancer ensuite Herdr une première fois, puis dans **Réglages Système → Confidentialité et sécurité** :

- **Accès complet au disque** : ajouter `/Applications/Herdr.app` **et**
  `~/.local/share/herdr-core/active/Herdr Core.app` (Cmd+Shift+G pour coller le chemin). Les terminaux
  tournent sous Herdr Core : l'accès donné à `Herdr.app` seul ne leur sert à rien. Retirer Terminal si voulu.
- **Enregistrement de l'écran et audio système** : ajouter
  `~/.local/share/herdr-core/active/Herdr Core.app` (Cmd+Shift+G pour coller le chemin). Les
  sessions Claude Code tournent sous cette app : sans ça, `screencapture` échoue avec
  `could not create image from display`. À réaccorder si l'autorisation saute après une mise à jour.

Ces accès ne valent qu'après redémarrage de Herdr Core, qui continue de tourner quand on quitte Herdr.
Quitter Herdr (Cmd+Q), puis depuis l'app **Terminal** (la commande ferme tous les terminaux Herdr) :

```bash
~/.local/bin/herdr-core server stop
pkill -x herdr-core
pgrep -fl herdr-core   # ne doit plus rien afficher
```

`server restart` ne suffit pas : il garde les programmes en cours, donc l'ancien processus sans l'accès.

Rouvrir Herdr et vérifier dans un de ses terminaux : `/bin/ls ~/Library/Safari` doit lister des fichiers,
pas répondre `Operation not permitted`.

Relancer ensuite un build (`nixrb`) : Herdr crée `keys.json` et `settings.json` dans `~/.config/herdr-app/`
à son premier lancement, donc le premier build n'a pas pu y ajouter le raccourci `cmd-shift-r` (fenêtre
Revive) ni `option_as_alt: "off"` (accents avec Option, ex. option-e puis e).

### Dépannage du build

**Rien à faire ici si le build s'est terminé et que la vérification ci-dessus est bonne.** Sinon,
chercher le message affiché :

#### `Unexpected files in /etc, aborting activation`

Fréquent au premier build. L'installeur de Nix (étape 3) a créé `/etc/nix/nix.custom.conf`, et
nix-darwin refuse d'écraser un fichier qu'il ne gère pas. Le renommer, puis relancer le build :

```bash
sudo mv /etc/nix/nix.custom.conf /etc/nix/nix.custom.conf.before-nix-darwin
```

#### `git@github.com: Permission denied (publickey)` pendant `darwin-rebuild`

Vérifier d'abord que `nix flake archive ~/.config/nix` a bien été lancé avant, sans `sudo`. Si l'erreur
reste, c'est que `root` (utilisé par `sudo`) n'a pas la clé SSH : la lui donner, puis relancer le build.

```bash
sudo mkdir -p /var/root/.ssh
sudo ln -s /Users/pbear/.ssh/id_ed25519 /var/root/.ssh/id_ed25519
sudo ln -s /Users/pbear/.ssh/known_hosts /var/root/.ssh/known_hosts
```

Sans risque : `root` peut déjà tout lire dans `/Users/pbear`.

#### `Bootstrap failed: 5: Input/output error`, ou `~/.zshrc` absent après le build

La partie utilisateur (zsh, git, Claude Code…) n'a pas été installée en entier. Récupérer la dernière
version de la config, puis relancer le build :

```bash
git -C ~/.config/nix pull
```

La cause connue (sops-nix démarrait son service avant que son fichier soit installé) est corrigée dans
`home/kamino/default.nix`. Si l'erreur revient, elle vient d'un autre service : lire le nom de l'étape
`Activating …` affichée juste avant.

#### `sops-nix: secrets not decrypted`

Le build continue, mais sans les secrets (partages réseau, clés API). Vérifier la clé age avec la
commande de l'étape 4, puis relancer le build.

#### `EACCES: permission denied, mkdir '/nix/store/.../lib'` avec `npm install -g`

N'arrive que si Claude Code est installé à la main : normalement le build s'en charge. Régler d'abord
l'erreur qui bloque le build. Pour l'installer quand même à la main :

```bash
export NPM_CONFIG_PREFIX="$HOME/.npm-global"
export PATH="$HOME/.npm-global/bin:$PATH"
npm install -g @anthropic-ai/claude-code
```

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

> **Seulement si un script ou un agent affiche `could not read Username`** : il ne peut pas saisir le
> token lui-même. Faire une fois le `git push` ci-dessus à la main, le Trousseau le retient ensuite.

---

## 7. Restaurer `~/Applications/bin`

Scripts perso non trackés dans ce repo (ex: `torrent_watcher.py`, `mount_smb.py`,
`ynab_conversion.py`...), sauvegardés sur coruscant par l'alias `sync_bin` :

```bash
ssh coruscant echo OK   # répondre « yes » : sans ça, la sauvegarde DEVONthink (restic) échoue aussi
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
- OpenBot (repo GitHub `nightly-labs/openbot`), à reconnecter au serveur `coruscant` ; `docker exec openbot
  openbot status` sur coruscant donne l'email du compte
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
3. **Réglages → AI → MCP**, sur bespin seulement (Claude Code sur kamino lance sa propre instance) :
   Launch at login, Accept Connections = *From the local network*, créer un bearer token et le coller
   dans OpenBot, en-tête `Authorization`, valeur `Bearer <token>`. Si DEVONthink affiche « Port 8420 is
   already in use » après un changement de réglage, il a redémarré le serveur trop vite. Le relancer :
   `open -g "/Applications/DEVONthink.app/Contents/Library/LoginItems/DEVONthink MCP.app"`
4. **Réglages → Files → Markdown** : pointer Style Sheet et JavaScript vers
   `~/.config/devonthink/markdown.css` et `markdown.js`.
5. **Boîte globale, règles, métadonnées, préférences (polices…) et scripts** : ils ne sont pas dans les
   bases. Quitter DEVONthink **sur les deux Macs**, puis, depuis le nouveau (remplace la boîte globale
   d'ici, qui doit être vide) :
   ```bash
   A="Library/Application Support/DEVONthink"
   trash ~/"$A/Inbox.dtBase2"
   ssh pbear@bespin.local "defaults export com.devon-technologies.think - > /tmp/dt-prefs.plist
     /usr/bin/tar -C ~ -cf - '$A'/{Inbox.dtBase2,Inbox,BatchProcessing.plist,CustomMetaData.plist,SmartGroups.plist,SmartRules.plist} \
       'Library/Application Scripts/com.devon-technologies.think' -C /tmp dt-prefs.plist" \
     | /usr/bin/tar -C ~ -xpf -
   defaults import com.devon-technologies.think ~/dt-prefs.plist && trash ~/dt-prefs.plist
   ```
   Si l'ancien Mac n'est plus disponible, règles, métadonnées et script perso sont dans la copie iCloud
   (ni la boîte globale ni les préférences) :
   ```bash
   B=~/Library/"Mobile Documents"/com~apple~CloudDocs/Backups/Devonthink
   cp "$B"/Reglages/*.plist ~/Library/"Application Support"/DEVONthink/
   cp "$B"/Scripts/convert_pdf_to_img.scpt ~/Library/"Application Scripts"/com.devon-technologies.think/Menu/
   ```

6. **Synchro iCloud (DEVONthink To Go)** : elle ne suit pas la copie des bases. Réglages → Sync, cocher
   *iCloud (CloudKit)* (pas *Legacy*), saisir la même clé de chiffrement que sur l'iPhone, puis cocher
   les bases dans la section **Local** (fusion), sans les importer depuis *Remote*.

> **Sur bespin, ne pas choisir « From this Mac only »** : ce mode refuse OpenBot, et sert localhost
> sans authentification.

Une fois DEVONthink installé, relancer un build (`nixrb`) : il ajoute « Backup database » au menu
Scripts, étape sautée tant que l'app est absente.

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

Lancer ensuite le backup une première fois **devant l'écran**, sinon il échoue chaque nuit sans prévenir :

```bash
launchctl kickstart gui/$(id -u)/org.nix-community.home.listcrush-backup
```

- Trousseau : **Toujours autoriser** (et pas « Autoriser »).
- Little Snitch : autoriser `supabase`, sans limite de durée. Si l'alerte reste sans réponse, le journal
  (`~/Library/Logs/listcrush-backup.log`) n'affiche qu'un `i/o timeout` vers `api.supabase.com`.
- Contrôle : trois fichiers `.sql.gz` du jour dans `~/homedir-pbear/backups/listcrush`.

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

> **Seulement si `gh` est introuvable juste après le premier build** : le terminal a été ouvert avant la
> fin de l'installation. Lancer `exec zsh` ou ouvrir un nouvel onglet, il n'y a pas à se reconnecter.

> **Pourquoi pas dans sops** : même logique que Supabase/Cloudflare — token à portée compte
> entier. Refaire ce login à chaque reinstall est le compromis assumé.

---

## 17. État hors Nix à recopier depuis l'ancien Mac

Rien de tout ça n'est dans le repo ni recréé par un login :

- **App Store Connect** : copier `~/.appstoreconnect` en entier. Apple ne laisse télécharger une
  clé `.p8` qu'une seule fois, une clé perdue doit être révoquée et recréée.
- **Certificats de signature Apple** : dans Trousseaux d'accès, sélectionner ensemble *Apple
  Development*, *Apple Distribution* **et leurs deux clés privées** (sinon `.p12` est grisé), puis
  les exporter en `.p12`. Sur le nouveau Mac, importer en ligne de commande (le double-clic peut échouer
  avec `OSStatus -26276`), avec le certificat intermédiaire d'Apple, absent tant que Xcode n'est pas là :
  ```bash
  K=~/Library/Keychains/login.keychain-db
  security import ~/Downloads/Certificats.p12 -k $K -T /usr/bin/codesign
  curl -fsSo /tmp/wwdr-g3.cer https://www.apple.com/certificateauthority/AppleWWDRCAG3.cer
  security import /tmp/wwdr-g3.cer -k $K
  security find-identity -v -p codesigning   # doit lister 2 identités valides
  ```
  Supprimer ensuite le `.p12` des deux Macs : il contient les clés de signature.
- **Clés API en fichier** : `~/.config/openrouter-key`, `~/.config/govee/`.
- **Bureau, Documents, Téléchargements et Alfred** (sans son historique du presse-papiers, qui pèse
  plusieurs Go), Alfred étant quitté des deux côtés :
  ```bash
  ssh pbear@bespin.local "/usr/bin/tar -C ~ -cf - --exclude 'clipboard.alfdb*' Desktop Documents Downloads 'Library/Application Support/Alfred'" \
    | /usr/bin/tar -C ~ -xkpf -
  ```
- **Certificat Home Assistant de l'iPhone** (mTLS Cloudflare) : dans Bitwarden, rien à copier.
- **Licence VueScan** : remise par Nix (`home/kamino/vuescan.nix`), il suffit d'installer l'app.
- **Inventaire, avant d'effacer l'ancien** : cette liste peut être incomplète. Comparer les deux Macs
  (dossier personnel, `~/.config`, `~/Library/Application Support`, `/Applications`) :
  ```bash
  L='cd ~; ls -A . .config Library/LaunchAgents Library/"Application Support" /Applications'
  diff <(ssh pbear@bespin.local "$L") <(zsh -c "$L") | grep '^<'
  ```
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

`bespin` (ex-kamino, Mac mini M1, reformaté) fait tourner DEVONthink en permanence, sans écran ni
clavier : serveur MCP pour OpenBot, serveur web et serveur de synchro. `kamino` garde sa propre copie
des bases, synchronisée avec celle de bespin, et Claude Code continue d'utiliser le DEVONthink local.
Le serveur MCP n'accepte que les clients de son propre sous-réseau, d'où la place de bespin dans le
VLAN Servers (adresses dans `hosts.nix` du repo privé `nix-private`) :

```
OpenBot (coruscant) ──────────────────> bespin:8420   MCP
DEVONthink (kamino) <── synchro ──────> bespin:8422   Bonjour, bespin est le serveur
DEVONthink To Go    <── iCloud ───────> kamino        CloudKit, bespin n'a pas de compte iCloud
navigateur ─> HTTPS ─> Caddy (coruscant) ─> bespin    serveur web
```

À faire **avec un écran branché**, avant la mise en baie :

1. Vérifier que le nouveau kamino fonctionne et qu'il a tout récupéré (étapes 11 et 17) : l'ancien
   Mac va être effacé. D'ici la fin de cette procédure, les bases tournent sur le nouveau kamino.
2. Sur l'UDM, réserver l'IP de bespin pour la MAC Ethernet de bespin, et passer son port de switch sur
   le VLAN Servers.
3. Effacer le Mac, recréer l'utilisateur `pbear`, **sans FileVault** ni compte iCloud, puis dérouler les
   étapes 1 à 5 avec `#bespin`, sauf l'étape 2 : bespin n'utilise aucun secret, donc pas de clé age (et
   pas de `smb_credentials` après le build), et sa clé SSH ne doit lire que `nix-private` :
   ```bash
   ssh-keygen -t ed25519 -C bespin -N "" -f ~/.ssh/id_ed25519   # sur bespin
   gh repo deploy-key add <fichier .pub> -R imTHAI/nix-private -t bespin   # depuis kamino
   ```
   Cloner la config en HTTPS (`https://github.com/imTHAI/nix.git`). Pour faire le build en SSH, activer
   avant Partage → Session à distance → ⓘ → accès complet au disque pour les utilisateurs distants.
4. Activer **l'ouverture de session automatique** (Utilisateurs et groupes) : DEVONthink est une app
   graphique, sans session ouverte rien ne repart après une coupure de courant.
5. **Partage d'écran : activer** (Général → Partage, et pas « Gestion à distance »), seul moyen de voir l'interface ensuite.
6. DEVONthink (installé par le cask de `hosts/bespin`) : seules les vraies copies d'une base se
   synchronisent, donc copier les bases, ne jamais en recréer une du même nom.
   - Quitter DEVONthink sur les deux Mac, éjecter `/Volumes/Personnel`, puis depuis kamino :
     `/usr/bin/tar -C ~ -cf - Databases | ssh bespin '/usr/bin/tar -C ~ -xpf -'`
   - Sur bespin, faire les points 2 à 4 de la section DEVONthink de l'étape 11, **pas le point 5** :
     les règles intelligentes agiraient deux fois sur les mêmes documents, et les préférences
     contiennent l'identifiant de synchro de kamino.
   - Ajouter aux ouvertures de session DEVONthink, DEVONthink MCP et `Personnel.sparseimage` (mot de
     passe enregistré dans le Trousseau, sinon la base ne s'ouvre pas seule). Activer le serveur web.
7. Synchro : autoriser DEVONthink dans Confidentialité et sécurité → Réseau local, sur les deux Mac.
   - bespin : Réglages → Sync → Bonjour Options → *Enable incoming connections*, port `8422`, mot de
     passe (à garder dans Bitwarden). Ne pas activer cette option sur kamino : un seul serveur.
   - kamino : Réglages → Sync, cocher bespin, saisir le mot de passe, puis cocher `RAG` et `Personnel`
     dans la section **Local** (fusion). *Synchronize* sur *Automatic*, *Conflicts* sur
     *Duplicate documents*.
   - Vérifier dans les deux sens avec une note de test. DEVONthink ne prévoit Bonjour que sur un même
     réseau local : ici, c'est le relais mDNS de l'UDM qui rend bespin visible. Si la synchro ne passe
     pas, utiliser un *Local Sync Store* chiffré sur un partage SMB de coruscant.
8. Basculer OpenBot sur le port 8420 de bespin, avec le bearer token de bespin. Claude Code ne change
   pas. Serveur web : un site Caddy `dt-web`, limité aux IP des réseaux locaux et jamais publié dans le
   tunnel Cloudflare.
9. Déplacer `devonthink-backup.nix` sur bespin (il lui faut sa clé age et son secret restic). La synchro
   n'est pas une sauvegarde : une suppression se propage aux deux copies.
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
