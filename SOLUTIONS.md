# Solutions

Le but : faire tourner plus de travail en même temps (plus de séances Claude Code, plus de terminaux)
sans que le Mac ralentisse ni plante. Sur un Mac Apple Silicon, la mémoire ne s'ajoute pas : chaque
gain vient de ce qu'on arrête de gaspiller.

Une solution se prouve : `bash diagnostic.sh` avant, le réglage, `bash diagnostic.sh` après, puis
`bash comparer.sh`. Si le gain ne se voit pas dans les chiffres, on annule le réglage.

## Ce qui limite vraiment, dans l'ordre

1. **La mémoire (M).** Une séance Claude Code au repos coûte environ 250 Mo. Ce qui coûte cher,
   c'est ce qu'elle lance : une suite de tests, un build ou un navigateur de test prennent de 0,5 à 3 Go chacun.
2. **Le disque (D).** Le swap vit sur le SSD. Sous 10 à 15 % d'espace libre, macOS n'a plus la place de
   swapper et affiche « plus de mémoire d'application ».
3. **Le travail de fond (S).** Spotlight et le journal des fichiers (fseventsd) refont leur travail à chaque
   `npm install` et à chaque build.
4. **Le réseau (W).** Chaque séance échange en continu avec l'API. Des pics de 70 à 90 ms vers la borne
   ralentissent chaque échange.

Le processeur (10 cœurs sur un M4) est rarement la limite : les séances passent l'essentiel de leur temps à attendre l'API.

## M : mémoire et séances

| ID | Constat du diagnostic | Remède | Compromis |
|---|---|---|---|
| M1 | Allumé depuis plus de 7 jours | Redémarrer une fois par semaine : le swap et la mémoire compressée repartent de zéro. | Les séances se ferment ; `claude --resume` les reprend. |
| M2a | Swap élevé, séances figées | Fermer les séances qui n'ont rien écrit depuis des heures. Chacune rend 150 à 350 Mo. | Aucune : `claude --resume` reprend la conversation. |
| M2b | Chrome en tête de la mémoire | Chrome > Réglages > Performances > Économiseur de mémoire, sur « Maximal ». Les onglets inactifs rendent leur mémoire. | Un onglet endormi se recharge quand on y revient. |
| M2c | Plusieurs fenêtres VS Code | Chaque fenêtre VS Code coûte environ 500 Mo (mesuré : 1,7 Go pour 3 fenêtres). Garder une fenêtre et ouvrir les séances de plus dans le Terminal (`claude`). | Moins de confort visuel. |
| M2d | Pression mémoire en alerte pendant les tests | Passer les tâches lourdes (suite de tests, build, navigateur de test) une à la fois, dans une file d'attente. C'est ce qui fait tomber la machine, pas le nombre de séances. | Une tâche lourde attend son tour. |
| M2e | Applications de fond | Quitter ce qui tourne sans servir (lecteur de musique, applis de bureau oubliées). | Aucun. |
| M3 | Limite fixe du nombre de séances | Compter les séances mesure mal la charge : 10 séances au repos coûtent moins qu'une suite de tests. Mieux vaut une porte qui regarde la pression mémoire et le swap, plus la file d'attente de M2d. | À régler une fois, avec des seuils mesurés. |
| M4 | La mémoire reste trop juste | Déporter : les séances sur des dépôts GitHub peuvent tourner dans le nuage (Claude Code sur le web) et ne coûtent alors rien en mémoire locale. On peut aussi répartir les séances entre les Mac. | Pas d'accès aux fichiers locaux ni au navigateur de ce Mac. |

### Chrome : le moins de mémoire et d'énergie possible

Le diagnostic mesure Chrome deux fois : sa mémoire (section « Qui prend la mémoire ») et son processeur (`cpu_chrome_pct`).

1. `chrome://settings/performance` : **Économiseur de mémoire** activé, sur « Maximal ». Ajouter dans
   « Toujours garder ces sites actifs » seulement les pages qui doivent rester vivantes (une file d'attente, un tableau de bord).
2. Même page : **Économiseur d'énergie**, s'il apparaît (il n'existe que sur un Mac à batterie).
3. Même page : **Précharger les pages**, sur « Préchargement standard » ou désactivé. Chrome charge moins de pages
   que vous n'ouvrirez peut-être jamais ; la navigation est un peu moins instantanée.
4. `chrome://settings/system` : décocher « Continuer d'exécuter les applications en arrière-plan après la fermeture
   de Google Chrome ». Garder **« Utiliser l'accélération graphique »** coché : sans elle, le processeur fait le travail de la puce graphique.
5. `chrome://extensions` : retirer chaque extension qui ne sert pas. Une extension tourne dans chaque onglet.
6. Pour trouver l'onglet qui consomme : menu Fenêtre > Gestionnaire de tâches de Chrome, trier par « Empreinte mémoire » ou « Processeur ».

## C : processeur et affichage

| ID | Constat | Remède | Compromis |
|---|---|---|---|
| C1 | Charge au-dessus du nombre de cœurs | Nommer le processus (liste du diagnostic) avant d'agir. | — |
| C2 | Alerte de chaleur | Dégager les aérations, sortir le Mac d'un meuble fermé. | — |
| C3 | Écran à plus de 100 Hz, WindowServer en tête du processeur | Réglages Système > Écrans > Fréquence de rafraîchissement : 60 Hz. Réglages Système > Accessibilité > Affichage > Réduire la transparence. Preuve : `cpu_windowserver_pct` avant et après. | Défilement un peu moins fluide ; menus opaques. |

## D : disque

| ID | Constat | Remède | Compromis |
|---|---|---|---|
| D1 | Moins de 20 % libre | Vider ce qui se rebâtit seul, dans cet ordre : cache du lecteur de musique (réglage « Stockage » de l'appli) ; vieilles mises à jour de VS Code (`~/Library/Caches/com.microsoft.VSCode.ShipIt`) ; cache npm (`npm cache clean --force`) ; `node_modules` des projets dormants (`npm ci` les rebâtit) ; vieilles versions des navigateurs Playwright ; Xcode DerivedData ; simulateurs (`xcrun simctl delete unavailable`). Les brouillons des séances fermées de Claude Code, seulement si la personne le demande en toutes lettres (`OPTIM_BROUILLONS_AGE_H=<heures>`, voir le module) : une tour ou un relais relit ceux des séances fermées. | Le premier lancement suivant est plus lent. Ne jamais vider `~/Library` en entier, ni Documents, ni le courrier. Ne jamais toucher par défaut aux dossiers des séances. |
| D3 | SMART autre que « Verified » | Sauvegarder tout de suite, puis faire voir le Mac. | — |

L'usure du SSD vient surtout du swap : tout gain de mémoire (M) ménage aussi le disque.

## S : Spotlight et journal des fichiers

| ID | Constat | Remède | Compromis |
|---|---|---|---|
| S1 | Spotlight indexe des `node_modules` | Exclure le dossier de projets de Spotlight : Réglages Système > Spotlight > confidentialité de la recherche > « + » > le dossier `~/Projets`. Preuve : la mesure `spotlight_node_modules` du diagnostic tombe à 0. | Spotlight ne trouve plus les fichiers de code ; VS Code et `grep` les trouvent toujours. |

## W : réseau

| ID | Constat | Remède | Compromis |
|---|---|---|---|
| W1 | Wi-Fi alors qu'un port Ethernet existe | Brancher un câble Ethernet. Si « Ethernet » est en tête de `networksetup -listnetworkserviceorder`, le Mac le prend dès qu'il est branché. On attend alors environ 1 ms de latence, stable. | Un câble jusqu'à la borne ou un commutateur. |
| W2 | Pics de latence vers la borne qui reviennent à intervalle régulier (motif `^` du diagnostic) | Cause probable : AWDL, le canal radio d'AirDrop, Handoff, Universal Control et Sidecar, qui détourne la radio plusieurs fois par seconde. **Test** (réversible, s'arrête au redémarrage) : `sudo ifconfig awdl0 down`, puis `bash diagnostic.sh` et `bash comparer.sh`. Pour annuler : `sudo ifconfig awdl0 up`. Si les pics disparaissent : mettre AirDrop sur « Contacts » ou « Personne », couper Handoff et le récepteur AirPlay ; sinon, un module garde AWDL éteint. | AWDL éteint = plus d'AirDrop, de Universal Control, de Sidecar ni d'AirPlay vers ce Mac. macOS le rallume dès qu'une de ces fonctions le demande. |
| W3 | Un autre DNS répond plus de 10 ms plus vite | `networksetup -setdnsservers Wi-Fi <serveur> <secours>` (mot de passe administrateur). Pour annuler : `networksetup -setdnsservers Wi-Fi empty`. | Ne change que le temps de la première visite d'un nom, pas le débit. |
| W4 | 2,4 GHz, canal étroit ou débit négocié faible | Côté borne : 5 ou 6 GHz, canal de 80 MHz, WPA3 pour ouvrir le 6 GHz, micrologiciel à jour. La 2,4 GHz reste pour les objets connectés. | Se règle sur la borne, pas sur le Mac. |
| W5 | Signal sous -60 dBm | Rapprocher la borne ou le Mac, ou ajouter un point d'accès. | — |

## Mythes : à ne pas faire

- **`sudo purge` ou une appli qui « libère la RAM »** : macOS recharge aussitôt ce qui a été vidé, et
  le Mac devient plus lent.
- **Les applis de nettoyage** : elles ne font rien de plus que D1, et peuvent effacer des caches utiles.
- **Les réglages TCP par `sysctl`** (`net.inet.tcp.*`, `delayed_ack`) : ce sont des conseils d'avant 2015,
  sans gain mesuré sur un macOS récent, et ils peuvent nuire.
- **`trimforce`** : ne sert qu'aux SSD d'autres marques. Le SSD d'Apple fait déjà le TRIM tout seul.
- **Couper SIP, le swap ou Spotlight en entier** : ça casse la sécurité, provoque des plantages ou rend la recherche
  inutilisable dans Mail et les Réglages. Exclure un dossier (S1) suffit.
- **Changer d'adresse Wi-Fi privée ou l'ordre des réseaux préférés** : aucun effet sur le débit.

## Modules

Un remède prouvé sur un premier Mac devient `modules/<ID>.sh`, avec trois commandes : `verifier`,
`appliquer`, `annuler`. Chaque module est idempotent et réversible. Ce qui demande `sudo` demande le
mot de passe de la personne devant le Mac. L'ordre d'application est dans le README.

| Module | Ce qu'il fait | Gain mesuré sur le premier Mac (M4, 16 Go) |
|---|---|---|
| `D1-place-disque.sh` | Efface les vieilles mises à jour de VS Code. Les brouillons des séances Claude Code fermées : jamais par défaut, seulement si on le demande en toutes lettres (`OPTIM_BROUILLONS_AGE_H=<heures>`). | 3,1 Go rendus, brouillons des séances compris (mesure faite avant que le défaut passe à 0). |
| `W2-awdl.sh` | `appliquer` : test (coupe, attend 30 s, remesure, rallume sans gain net). `permanent` : surveillance qui recoupe AWDL toutes les 30 s, même après redémarrage, car macOS le rallume seul (vu 20 min après une coupure). `pause` : 15 min pour un AirDrop. | Vers la borne : 95e centile de 52 à 4,6 ms, pics > 20 ms de 10 à 0 sur 100 (trois mesures de suite). Vers Internet : écart-type de 19 à 1 ms. |
| `S1-spotlight.sh` | Guide l'exclusion du dossier de projets de Spotlight et la vérifie. | 4 440 fichiers de dépendances indexés pour rien. |
