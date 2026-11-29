#!/bin/bash
# diagnostic.sh : relevé chiffré d'un Mac, en LECTURE SEULE.
# Aucun réglage n'est touché, aucun sudo, rien ne sort de la machine (sauf les pings et requêtes DNS de mesure).
#
# Usage : bash diagnostic.sh [--rapide] [--reseau-complet]
#   --rapide          saute les mesures longues (latence et DNS)
#   --reseau-complet  ajoute le test de débit d'Apple, networkQuality (environ 20 s, consomme de la bande passante)
#
# Sortie : l'écran, plus releves/<date>.txt (le rapport) et releves/<date>.mesures (CLE=valeur, que
# comparer.sh met côte à côte). releves/ n'est jamais commité : il contient des adresses du réseau local.
set -u
export LC_ALL=C

ICI="$(cd "$(dirname "$0")" && pwd)"
PROJETS="${OPTIM_PROJETS:-$HOME/Projets}"
HORO="$(date +%Y-%m-%d_%H%M%S)"
RAPIDE=0
COMPLET=0
for a in "$@"; do
  case "$a" in
    --rapide) RAPIDE=1 ;;
    --reseau-complet) COMPLET=1 ;;
    -h | --help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "Option inconnue : $a" >&2; exit 2 ;;
  esac
done
[ "$(uname -s)" = "Darwin" ] || { echo "macOS seulement." >&2; exit 2; }

mkdir -p "$ICI/releves"
RAPPORT="$ICI/releves/$HORO.txt"
MESURES="$ICI/releves/$HORO.mesures"
A_TRAITER="$(mktemp -t optim-a-traiter)"
TMPF="$(mktemp -t optim-donnees)"
trap 'rm -f "$A_TRAITER" "$TMPF" "$TMPF.cur"' EXIT
: > "$MESURES"

RAM_GO=0
MEM_LIBRE_PCT=0
LIBERABLE_MO=0
COEURS=1
CPU_FSEVENTS=0
CPU_SPOTLIGHT=0

# ---------- outils ----------
mesure() { printf '%s=%s\n' "$1" "$2" >> "$MESURES"; }
titre() { printf '\n== %s\n' "$1"; }
ligne() { printf '  %s\n' "$*"; }
# verdict NIVEAU ID TEXTE : NIVEAU = ok | moyen | mauvais ; ID renvoie à SOLUTIONS.md
verdict() {
  local icone
  case "$1" in ok) icone="✅" ;; moyen) icone="🟡" ;; *) icone="🔴" ;; esac
  printf '  %s %s\n' "$icone" "$3"
  [ "$1" = ok ] || printf '%s %s  %s\n' "$icone" "$2" "$3" >> "$A_TRAITER"
}
taille_go() { if [ -e "$1" ]; then du -sk "$1" 2>/dev/null | awk '{printf "%.1f", $1/1048576}'; else echo 0; fi; }
plus_grand() { awk -v a="$1" -v b="$2" 'BEGIN{exit !(a+0 > b+0)}'; }

# stats_ping HÔTE NOMBRE INTERVALLE → « min médiane p95 max pics>20ms perte% » ; la série reste dans $TMPF
stats_ping() {
  ping -c "$2" -i "$3" -t $(($2 / 4 + 15)) "$1" 2>/dev/null |
    awk -F'time=' '/time=/{split($2, a, " "); print a[1]}' > "$TMPF"
  sort -n "$TMPF" | awk -v total="$2" '{v[NR]=$1}
    END {
      n = NR
      if (n == 0) { print "0 0 0 0 0 100"; exit }
      i = int(n * 0.95); if (i < n * 0.95) i++; if (i < 1) i = 1
      pics = 0; for (k = 1; k <= n; k++) if (v[k] > 20) pics++
      printf "%.1f %.1f %.1f %.1f %d %.0f\n", v[1], v[int((n + 1) / 2)], v[i], v[n], pics, (total - n) * 100 / total
    }'
}
# la série dans l'ordre : . = normal, ^ = pic > 20 ms (un motif régulier trahit une cause périodique)
motif_ping() {
  awk '{printf "%s", ($1 > 20 ? "^" : "."); if (NR % 50 == 0) printf "\n"} END{print ""}' "$TMPF" | sed '/^$/d; s/^/    /'
}
# temps_dns SERVEUR → médiane en ms sur 8 noms. Un premier tour à blanc remplit le cache du serveur : sans lui,
# le premier serveur interrogé paie seul les échecs de cache (le même 8.8.8.8 mesurait 21 ms puis 8 ms).
NOMS_DNS="github.com apple.com google.com cloudflare.com wikipedia.org npmjs.com anthropic.com microsoft.com"
temps_dns() {
  local nom q
  for nom in $NOMS_DNS; do dig +tries=1 +time=2 @"$1" "$nom" A > /dev/null 2>&1; done
  for nom in $NOMS_DNS; do
    q="$(dig +tries=1 +time=2 @"$1" "$nom" A 2>/dev/null | awk '/Query time:/{print $4}')"
    echo "${q:-2000}"
  done | sort -n | awk '{v[NR]=$1} END{printf "%d", (v[4] + v[5]) / 2}'
}

# ---------- sections ----------
section_machine() {
  titre "Machine"
  local modele puce macos boot jours
  modele="$(sysctl -n hw.model)"
  puce="$(sysctl -n machdep.cpu.brand_string)"
  RAM_GO=$(($(sysctl -n hw.memsize) / 1073741824))
  COEURS="$(sysctl -n hw.ncpu)"
  macos="$(sw_vers -productVersion)"
  boot="$(sysctl -n kern.boottime | sed -E 's/^\{ sec = ([0-9]+),.*/\1/')"
  jours="$(awk -v b="$boot" -v n="$(date +%s)" 'BEGIN{printf "%.1f", (n - b) / 86400}')"
  ligne "$modele, $puce, $RAM_GO Go de mémoire, $COEURS cœurs, macOS $macos"
  mesure macos "$macos"
  mesure ram_go "$RAM_GO"
  mesure allume_depuis_jours "$jours"
  if plus_grand "$jours" 7; then
    verdict moyen M1 "Allumé depuis $jours jours : un redémarrage vide le swap et la mémoire compressée."
  else
    verdict ok M1 "Allumé depuis $jours jours."
  fi
}

section_memoire() {
  titre "Mémoire"
  local su st niveau libre page pageouts compr seuil
  su="$(sysctl -n vm.swapusage | sed -E 's/.*used = ([0-9]+)[.0-9]*M.*/\1/')"
  st="$(sysctl -n vm.swapusage | sed -E 's/.*total = ([0-9]+)[.0-9]*M.*/\1/')"
  niveau="$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null || echo 0)"
  libre="$(memory_pressure 2>/dev/null | awk -F': ' '/free percentage/{gsub(/%/, "", $2); print $2}')"
  vm_stat > "$TMPF"
  page="$(awk '/page size of/{for (i = 1; i <= NF; i++) if ($i == "of") print $(i + 1)}' "$TMPF")"
  pageouts="$(awk -F: '/^Pageouts/{gsub(/[ .]/, "", $2); print $2}' "$TMPF")"
  compr="$(awk -F: -v p="${page:-16384}" '/occupied by compressor/{gsub(/[ .]/, "", $2); printf "%.1f", $2 * p / 1073741824}' "$TMPF")"
  # libérable SANS swapper ni compresser : pages libres, spéculatives, purgeables et cache de fichiers
  LIBERABLE_MO="$(awk -F: -v p="${page:-16384}" '/^Pages (free|speculative|purgeable)|^File-backed pages/{gsub(/[ .]/, "", $2); s += $2} END{printf "%.0f", s * p / 1048576}' "$TMPF")"
  ligne "Swap : $su Mo utilisés sur $st Mo ; mémoire compressée : $compr Go ; pages envoyées au disque depuis le démarrage : $pageouts"
  mesure swap_mo "$su"
  mesure compressee_go "$compr"
  mesure pageouts "$pageouts"
  mesure pression_niveau "$niveau"
  mesure memoire_libre_pct "${libre:-?}"
  case "$niveau" in
    4) verdict mauvais M2 "Pression mémoire CRITIQUE en ce moment (niveau 4)." ;;
    2) verdict mauvais M2 "Pression mémoire en alerte en ce moment (niveau 2)." ;;
    *) verdict ok M2 "Pression mémoire normale en ce moment (${libre:-?} % libre selon macOS)." ;;
  esac
  seuil=$((RAM_GO * 1024 / 4))
  if [ "$su" -gt "$seuil" ]; then
    verdict mauvais M2 "Swap à $su Mo, plus du quart de la mémoire : la machine écrit sur le SSD faute de place."
  elif [ "$su" -gt 2048 ]; then
    verdict moyen M2 "Swap à $su Mo : la mémoire a manqué depuis le démarrage."
  else
    verdict ok M2 "Swap à $su Mo."
  fi
  MEM_LIBRE_PCT="${libre:-0}"
  ligne "Qui prend la mémoire (somme par application ; approximatif, la mémoire partagée compte plusieurs fois) :"
  ps -A -o rss=,comm= | awk '{
      rss = $1; $1 = ""; p = substr($0, 2); n = p
      if (match(p, /[^\/]+\.app\//)) n = substr(p, RSTART, RLENGTH - 5); else sub(/.*\//, "", n)
      s[n] += rss; c[n]++
    } END { for (n in s) printf "%d\t%d\t%s\n", s[n] / 1024, c[n], n }' |
    sort -rn | head -n 8 | awk -F'\t' '{printf "    %6d Mo  %3d proc.  %s\n", $1, $2, $3}'
}

section_seances() {
  titre "Séances Claude Code (le but : en faire tourner plus en même temps)"
  local p n tot moy place
  : > "$TMPF"
  for p in $(pgrep -x claude 2>/dev/null); do
    if command -v footprint > /dev/null 2>&1; then
      footprint -p "$p" 2>/dev/null | awk '/phys_footprint:/{v = $2; u = $3; if (u == "KB") v /= 1024; else if (u == "GB") v *= 1024; printf "%.0f\n", v; exit}'
    else
      ps -o rss= -p "$p" | awk '{printf "%.0f\n", $1 / 1024}'
    fi
  done >> "$TMPF"
  n="$(grep -c . "$TMPF")"
  if [ "$n" -eq 0 ]; then
    ligne "Aucune séance Claude Code ouverte."
    return
  fi
  tot="$(awk '{s += $1} END{printf "%.0f", s}' "$TMPF")"
  moy=$((tot / n))
  place=$(((LIBERABLE_MO - 1024) / (moy > 0 ? moy : 1)))
  [ "$place" -lt 0 ] && place=0
  ligne "$n programmes claude ouverts : $tot Mo au total, $moy Mo en moyenne (empreinte réelle, footprint)."
  ligne "Une séance au repos coûte peu ; ce qui coûte cher, c'est ce qu'elle lance (tests, build, navigateur : 0,5 à 3 Go chacun)."
  ligne "Mémoire libérable sans swapper : $LIBERABLE_MO Mo, soit environ $place séances au repos de plus (marge de 1 Go gardée)."
  ligne "(macOS se dit à ${MEM_LIBRE_PCT} % libre, mais ce chiffre compte de la mémoire qu'il devrait d'abord compresser ou swapper.)"
  mesure memoire_liberable_mo "$LIBERABLE_MO"
  mesure seances_nb "$n"
  mesure seances_total_mo "$tot"
  mesure seance_moyenne_mo "$moy"
  mesure seances_place_prudente "$place"
}

section_cpu() {
  titre "Processeur"
  local charge ratio
  charge="$(sysctl -n vm.loadavg | awk '{print $2}')"
  ratio="$(awk -v c="$charge" -v n="$COEURS" 'BEGIN{printf "%.2f", c / n}')"
  mesure charge_1min "$charge"
  if plus_grand "$ratio" 1; then
    verdict mauvais C1 "Charge $charge pour $COEURS cœurs : le processeur est saturé."
  elif plus_grand "$ratio" 0.6; then
    verdict moyen C1 "Charge $charge pour $COEURS cœurs : très occupé."
  else
    verdict ok C1 "Charge $charge pour $COEURS cœurs."
  fi
  top -l 2 -s 2 -n 30 -o cpu -stats cpu,command 2>/dev/null | awk '/^%CPU/{n++; next} n == 2 && NF' > "$TMPF"
  ligne "Les plus gourmands, mesurés sur 2 secondes (100 % = un cœur plein) :"
  head -n 8 "$TMPF" | awk '{c = $1; $1 = ""; printf "    %6s %%  %s\n", c, substr($0, 2)}'
  CPU_FSEVENTS="$(awk '$2 == "fseventsd" {s += $1} END{printf "%.0f", s}' "$TMPF")"
  CPU_SPOTLIGHT="$(awk '$2 ~ /^(mds|mds_stores|mdworker|mdworker_shared|corespotlightd)$/ {s += $1} END{printf "%.0f", s}' "$TMPF")"
  mesure cpu_windowserver_pct "$(awk '$2 == "WindowServer" {s += $1} END{printf "%.0f", s}' "$TMPF")"
  mesure cpu_chrome_pct "$(awk '$2 == "Google" {s += $1} END{printf "%.0f", s}' "$TMPF")"
  system_profiler SPDisplaysDataType 2>/dev/null | awk -F'@ ' '/UI Looks like/{print $2}' | grep -q -E '^(1[0-9][0-9]|[2-9][0-9][0-9])' &&
    verdict moyen C3 "Un écran tourne à plus de 100 Hz : macOS redessine l'image plus souvent (WindowServer travaille plus)."
  if pmset -g therm 2>/dev/null | grep -q 'No thermal warning'; then
    verdict ok C2 "Aucune alerte de chaleur enregistrée."
  else
    verdict moyen C2 "macOS a enregistré une alerte de chaleur (pmset -g therm)."
  fi
}

section_disque() {
  titre "Disque (SSD)"
  local vol taille libre pct smart cle libelle chemin t n snaps
  vol=/System/Volumes/Data
  [ -d "$vol" ] || vol=/
  taille="$(df -k "$vol" | awk 'NR == 2 {printf "%.0f", $2 / 1048576}')"
  libre="$(df -k "$vol" | awk 'NR == 2 {printf "%.0f", $4 / 1048576}')"
  pct=$((libre * 100 / taille))
  smart="$(diskutil info / 2>/dev/null | awk -F': *' '/SMART Status/{print $2}')"
  mesure disque_libre_go "$libre"
  mesure disque_libre_pct "$pct"
  mesure smart "${smart:-?}"
  if [ "$pct" -lt 10 ]; then
    verdict mauvais D1 "$libre Go libres sur $taille ($pct %) : trop peu, le swap et les mises à jour manquent de place."
  elif [ "$pct" -lt 20 ]; then
    verdict moyen D1 "$libre Go libres sur $taille ($pct %) : viser au moins 20 %."
  else
    verdict ok D1 "$libre Go libres sur $taille ($pct %)."
  fi
  case "$smart" in
    Verified) verdict ok D3 "Santé du SSD (SMART) : vérifiée." ;;
    "") ligne "Santé SMART : illisible." ;;
    *) verdict mauvais D3 "Santé du SSD (SMART) : $smart. Sauvegarder MAINTENANT." ;;
  esac
  snaps="$(tmutil listlocalsnapshots / 2>/dev/null | grep -c 'com.apple')"
  [ "$snaps" -gt 0 ] && ligne "Instantanés locaux Time Machine : $snaps (macOS les efface seul quand la place manque)."
  ligne "Ce qui se vide ou se rebâtit sans perte de travail (Go) :"
  while IFS='|' read -r cle libelle chemin; do
    t="$(taille_go "$chemin")"
    mesure "place_${cle}_go" "$t"
    plus_grand "$t" 0.2 && printf '    %6s  %s\n' "$t" "$libelle"
  done <<EOF
caches_apps|Caches des applications (~/Library/Caches)|$HOME/Library/Caches
npm|Cache npm (~/.npm)|$HOME/.npm
cache_divers|Autres caches (~/.cache)|$HOME/.cache
xcode|Xcode DerivedData|$HOME/Library/Developer/Xcode/DerivedData
simulateurs|Simulateurs iOS|$HOME/Library/Developer/CoreSimulator
docker|Docker|$HOME/Library/Containers/com.docker.docker
brouillons_claude|Brouillons des séances Claude Code (/private/tmp)|/private/tmp/claude-$(id -u)
EOF
  if [ -d "$PROJETS" ]; then
    find "$PROJETS" -maxdepth 4 -type d -name node_modules -prune -print 2>/dev/null > "$TMPF"
    n="$(wc -l < "$TMPF" | tr -d ' ')"
    t=0
    [ "$n" -gt 0 ] && t="$(tr '\n' '\0' < "$TMPF" | xargs -0 du -sk 2>/dev/null | awk '{s += $1} END{printf "%.1f", s / 1048576}')"
    mesure place_node_modules_go "$t"
    printf '    %6s  Dépendances node_modules de %s projets (npm ci les rebâtit)\n' "$t" "$n"
  fi
  ligne "Le détail de ~/Library/Caches :"
  du -sk "$HOME"/Library/Caches/* 2>/dev/null | sort -rn | head -n 5 |
    awk '{k = $1; $1 = ""; n = substr($0, 2); sub(/.*\//, "", n); printf "    %6.1f  %s\n", k / 1048576, n}'
}

section_spotlight() {
  titre "Spotlight et journal des fichiers"
  local etat nm
  etat="$(mdutil -s /System/Volumes/Data 2>/dev/null | awk 'NR == 2 {$1 = $1; print}')"
  ligne "Indexation : ${etat:-inconnue}"
  ligne "Processeur pris pendant la mesure : Spotlight ${CPU_SPOTLIGHT} %, fseventsd ${CPU_FSEVENTS} %"
  mesure cpu_spotlight_pct "$CPU_SPOTLIGHT"
  mesure cpu_fseventsd_pct "$CPU_FSEVENTS"
  if [ -d "$PROJETS" ]; then
    nm="$(mdfind -onlyin "$PROJETS" 'kMDItemFSName == "package.json"' 2>/dev/null | grep -c '/node_modules/')"
    mesure spotlight_node_modules "$nm"
    if [ "$nm" -gt 100 ]; then
      verdict moyen S1 "Spotlight indexe le code et ses dépendances ($nm package.json dans des node_modules) : il refait ce travail à chaque installation."
    else
      verdict ok S1 "Spotlight n'indexe pas les dépendances du dossier de projets."
    fi
  fi
}

radio_wifi() {
  local phy canal secu debit signal bande largeur rssi sixg
  system_profiler SPAirPortDataType 2>/dev/null > "$TMPF"
  sixg="$(grep -c '(6GHz)' "$TMPF")"
  awk '/Current Network Information:/{f = 1; next} /Other Local Wi-Fi Networks:/{f = 0} f' "$TMPF" > "$TMPF.cur"
  phy="$(awk -F': ' '/PHY Mode:/{print $2; exit}' "$TMPF.cur")"
  canal="$(awk -F': ' '/Channel:/{print $2; exit}' "$TMPF.cur")"
  secu="$(awk -F': ' '/Security:/{print $2; exit}' "$TMPF.cur")"
  debit="$(awk -F': ' '/Transmit Rate:/{print $2 + 0; exit}' "$TMPF.cur")"
  signal="$(awk -F': ' '/Signal \/ Noise:/{print $2; exit}' "$TMPF.cur")"
  bande="$(printf '%s' "$canal" | grep -o -E '[0-9]GHz' | head -n 1)"
  largeur="$(printf '%s' "$canal" | grep -o -E '[0-9]+MHz' | head -n 1 | tr -d 'MHz')"
  rssi="$(printf '%s' "$signal" | awk '{print $1 + 0}')"
  ligne "Wi-Fi : ${phy:-?}, canal ${canal:-?}, ${secu:-?}, débit négocié avec la borne ${debit:-?} Mb/s"
  mesure wifi_norme "${phy:-?}"
  mesure wifi_bande "${bande:-?}"
  mesure wifi_largeur_mhz "${largeur:-?}"
  mesure wifi_debit_mbps "${debit:-0}"
  mesure wifi_signal_dbm "${rssi:-0}"
  if [ "$bande" = 2GHz ]; then
    verdict mauvais W4 "Connecté en 2,4 GHz : bande lente et encombrée ; viser le 5 ou le 6 GHz."
  elif [ "${largeur:-0}" -lt 40 ] 2>/dev/null; then
    verdict moyen W4 "Canal étroit ($largeur MHz) : la borne peut offrir 80 MHz."
  else
    verdict ok W4 "Bande ${bande:-?}, canal de ${largeur:-?} MHz."
  fi
  if [ "${debit:-0}" -lt 300 ] 2>/dev/null; then
    verdict moyen W4 "Débit négocié avec la borne : $debit Mb/s seulement."
  fi
  if [ "${rssi:-0}" -eq 0 ] 2>/dev/null; then
    ligne "Force du signal : macOS la cache aux outils ; Option + clic sur l'icône Wi-Fi la montre (RSSI)."
  elif [ "$rssi" -ge -60 ]; then
    verdict ok W5 "Signal $rssi dBm."
  elif [ "$rssi" -ge -70 ]; then
    verdict moyen W5 "Signal $rssi dBm : moyen ; rapprocher la borne ou le Mac."
  else
    verdict mauvais W5 "Signal $rssi dBm : faible."
  fi
  if [ "$sixg" -gt 0 ] && [ "$bande" != 6GHz ]; then
    ligne "Ce Mac sait faire le 6 GHz (Wi-Fi 6E) ; la borne ne l'offre pas, ou pas en WPA3."
  fi
}

section_reseau() {
  titre "Réseau"
  local iface gw wifi eth dev etat stats pmin pmed p95 pmax pics perte p95_borne="" awdl airdrop awdl_mo
  local dns s t t_actuel meilleur meilleur_t desc mont rpm
  iface="$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')"
  gw="$(route -n get default 2>/dev/null | awk '/gateway:/{print $2}')"
  wifi="$(networksetup -listallhardwareports | awk '/^Hardware Port: Wi-Fi$/{getline; print $2}')"
  eth="$(networksetup -listallhardwareports | awk '/^Hardware Port: / && /(Ethernet|LAN)/ && !/Ethernet Adapter \(/ {getline; print $2}')"
  for dev in $eth; do
    etat="$(ifconfig "$dev" 2>/dev/null | awk '/status:/{print $2}')"
    ligne "Port Ethernet $dev : ${etat:-sans état}"
  done
  if [ -z "$iface" ]; then
    verdict mauvais W1 "Aucune route vers Internet."
    return
  fi
  if [ "$iface" = "$wifi" ]; then
    mesure lien wifi
    [ -n "$eth" ] && verdict moyen W1 "Internet passe par le Wi-Fi alors que ce Mac a un port Ethernet : un câble donne une latence stable."
    radio_wifi
  else
    mesure lien "$iface"
    ligne "Internet passe par $iface (pas le Wi-Fi)."
  fi
  if [ "$RAPIDE" = 1 ]; then
    ligne "(--rapide : latence et DNS non mesurés)"
    return
  fi

  if [ -n "$gw" ]; then
    stats="$(stats_ping "$gw" 100 0.1)"
    read -r pmin pmed p95 pmax pics perte <<< "$stats"
    p95_borne="$p95"
    ligne "Latence vers la borne (100 pings en 10 s) : min $pmin, médiane $pmed, 95e centile $p95, max $pmax ms ; $pics pics > 20 ms ; perte $perte %"
    ligne "Un signe par ping, dans l'ordre (. normal, ^ pic) :"
    motif_ping
    mesure borne_min_ms "$pmin"
    mesure borne_mediane_ms "$pmed"
    mesure borne_p95_ms "$p95"
    mesure borne_max_ms "$pmax"
    mesure borne_pics_20ms "$pics"
    mesure borne_perte_pct "$perte"
    if [ "$iface" = "$wifi" ]; then
      if plus_grand "$p95" 30 || [ "$perte" -gt 1 ]; then
        verdict mauvais W2 "Le Wi-Fi local a des pics (95e centile $p95 ms) : vers une borne à quelques mètres, on attend moins de 10 ms."
      elif plus_grand "$p95" 10; then
        verdict moyen W2 "Le Wi-Fi local a des pics (95e centile $p95 ms) ; moins de 10 ms attendu."
      else
        verdict ok W2 "Wi-Fi local stable (95e centile $p95 ms)."
      fi
    elif plus_grand "$p95" 5; then
      verdict moyen W2 "Lien filaire avec pics (95e centile $p95 ms)."
    else
      verdict ok W2 "Lien filaire stable (95e centile $p95 ms)."
    fi
  fi

  stats="$(stats_ping 1.1.1.1 40 0.2)"
  read -r pmin pmed p95 pmax pics perte <<< "$stats"
  ligne "Latence vers Internet (1.1.1.1, 40 pings) : médiane $pmed, 95e centile $p95, max $pmax ms ; perte $perte %"
  mesure internet_mediane_ms "$pmed"
  mesure internet_p95_ms "$p95"
  mesure internet_perte_pct "$perte"

  awdl="$(ifconfig awdl0 2>/dev/null | awk '/status:/{print $2}')"
  airdrop="$(defaults read com.apple.sharingd DiscoverableMode 2>/dev/null)"
  awdl_mo="$(netstat -I awdl0 -b 2>/dev/null | awk '$1 == "awdl0" && $3 ~ /Link/ {printf "%.0f", ($7 + $10) / 1048576; exit}')"
  mesure awdl "${awdl:-absent}"
  ligne "AWDL (le canal d'AirDrop, Handoff, Universal Control, Sidecar) : ${awdl:-absent} ; AirDrop visible par : ${airdrop:-réglage par défaut} ; trafic depuis le démarrage : ${awdl_mo:-0} Mo"
  if [ "$awdl" = active ] && [ "$iface" = "$wifi" ] && [ -n "$p95_borne" ] && plus_grand "$p95_borne" 10; then
    verdict moyen W2 "AWDL est actif et le Wi-Fi local a des pics : cause probable, à prouver par le test W2 de SOLUTIONS.md."
  fi

  dns="$(scutil --dns 2>/dev/null | awk '/^resolver #1/{f = 1} f && /nameserver\[0\]/{print $3; exit}')"
  if [ -z "$dns" ]; then
    ligne "DNS : aucun serveur lu."
  else
    t_actuel="$(temps_dns "$dns")"
    mesure dns_actuel "$dns"
    mesure dns_actuel_ms "$t_actuel"
    ligne "DNS, médiane sur 8 noms : serveur actuel $dns = $t_actuel ms"
    meilleur="$dns"
    meilleur_t="$t_actuel"
    for s in 1.1.1.1 8.8.8.8 9.9.9.9; do
      t="$(temps_dns "$s")"
      mesure "dns_${s//./_}_ms" "$t"
      ligne "    $s = $t ms"
      if [ "$t" -lt "$meilleur_t" ]; then
        meilleur="$s"
        meilleur_t="$t"
      fi
    done
    if [ $((t_actuel - meilleur_t)) -gt 10 ]; then
      verdict moyen W3 "DNS : $meilleur répond en $meilleur_t ms, le serveur actuel en $t_actuel ms."
    else
      verdict ok W3 "DNS actuel rapide ($t_actuel ms)."
    fi
  fi

  if [ "$COMPLET" = 1 ] && command -v networkQuality > /dev/null 2>&1; then
    ligne "Test de débit d'Apple (networkQuality, environ 20 s)..."
    networkQuality 2>/dev/null > "$TMPF"
    desc="$(awk -F': *' '/Downlink capacity/{printf "%.0f", $2 + 0; exit}' "$TMPF")"
    mont="$(awk -F': *' '/Uplink capacity/{printf "%.0f", $2 + 0; exit}' "$TMPF")"
    rpm="$(awk '/Responsiveness/{ if (match($0, /[0-9.]+ RPM/)) print substr($0, RSTART, RLENGTH - 4) + 0; exit }' "$TMPF")"
    ligne "Débit : ${desc:-?} Mb/s en réception, ${mont:-?} Mb/s en envoi ; réactivité sous charge : ${rpm:-?} RPM (plus haut = mieux)"
    mesure nq_reception_mbps "${desc:-0}"
    mesure nq_envoi_mbps "${mont:-0}"
    mesure nq_rpm "${rpm:-0}"
  fi
}

section_bilan() {
  titre "À traiter (remèdes et compromis : SOLUTIONS.md)"
  if [ -s "$A_TRAITER" ]; then
    sed 's/^/  /' "$A_TRAITER"
  else
    ligne "Rien : tout est vert."
  fi
  printf '\nRapport : %s\nMesures : %s (avant/après un réglage : bash comparer.sh)\n' "$RAPPORT" "$MESURES"
}

principal() {
  printf "Diagnostic du %s (lecture seule : rien n'est modifié)\n" "$(date '+%Y-%m-%d %H:%M')"
  section_machine
  section_memoire
  section_seances
  section_cpu
  section_disque
  section_spotlight
  section_reseau
  section_bilan
}

principal 2>&1 | tee "$RAPPORT"
