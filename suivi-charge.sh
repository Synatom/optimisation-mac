#!/bin/bash
# suivi-charge.sh : relève la charge du Mac à intervalle régulier pendant un test (plus de séances en même temps…).
# Lecture seule. Une ligne par relevé, séparée par des tabulations, à garder dans releves/ (jamais commité).
#
# Usage : bash suivi-charge.sh [INTERVALLE_S=60] [NOMBRE=60] [FICHIER]
#   Sans FICHIER : sur la sortie (bash suivi-charge.sh 60 60 > releves/charge-<date>.tsv).
#   Avec FICHIER : ajoute chaque relevé au fichier dès qu'il est pris (l'en-tête seulement si le fichier est vide).
#   Pour reprendre un relevé interrompu, passer le même FICHIER : jamais de tuyau (« | tail -n +2 >> … »), qui garde
#   les lignes en mémoire jusqu'à la fin et les perd si le relevé est coupé (piège du 29-11).
#
# Colonnes : heure ; séances claude ouvertes ; leur mémoire réelle (Mo) ; mémoire des outils qu'elles lancent
# (node, navigateurs sans tête, Python : Mo) ; mémoire libérable sans swapper (Mo) ; swap utilisé (Mo) ;
# pression mémoire (1 normale, 2 alerte, 4 critique) ; charge du processeur sur 1 minute.
set -u
export LC_ALL=C
INTERVALLE="${1:-60}"
NOMBRE="${2:-60}"
FICHIER="${3:-}"

ecrire() {
  if [ -n "$FICHIER" ]; then
    printf '%s\n' "$1" >> "$FICHIER"
  else
    printf '%s\n' "$1"
  fi
}

if [ -z "$FICHIER" ] || [ ! -s "$FICHIER" ]; then
  ecrire "$(printf 'heure\tseances\tclaude_mo\toutils_mo\tliberable_mo\tswap_mo\tpression\tcharge')"
fi
i=0
while [ "$i" -lt "$NOMBRE" ]; do
  page="$(sysctl -n hw.pagesize)"
  liberable="$(vm_stat | awk -F: -v p="$page" '/^Pages (free|speculative|purgeable)|^File-backed pages/{gsub(/[ .]/, "", $2); s += $2} END{printf "%.0f", s * p / 1048576}')"
  swap="$(sysctl -n vm.swapusage | sed -E 's/.*used = ([0-9]+)[.0-9]*M.*/\1/')"
  pression="$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null || echo 0)"
  charge="$(sysctl -n vm.loadavg | awk '{print $2}')"
  outils="$(ps -A -o rss=,comm= | awk '$2 ~ /\/(node|chrome-headless-shell|Google Chrome for Testing|workerd|esbuild|Python|python3[.0-9]*)$/ {s += $1} END{printf "%.0f", s / 1024}')"
  n=0
  mo=0
  for p in $(pgrep -x claude); do
    f="$(footprint -p "$p" 2>/dev/null | awk '/phys_footprint:/{v = $2; u = $3; if (u == "KB") v /= 1024; else if (u == "GB") v *= 1024; printf "%.0f", v; exit}')"
    n=$((n + 1))
    mo=$((mo + ${f:-0}))
  done
  ecrire "$(printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' "$(date +%H:%M:%S)" "$n" "$mo" "$outils" "$liberable" "$swap" "$pression" "$charge")"
  i=$((i + 1))
  if [ "$i" -lt "$NOMBRE" ]; then
    sleep "$INTERVALLE"
  fi
done
