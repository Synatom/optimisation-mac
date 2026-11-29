#!/bin/bash
# garde-memoire.sh : pendant un test de charge, prévient À VOIX HAUTE quand la mémoire devient critique.
# Ne ferme rien, ne tue rien : elle prévient, et la personne décide.
#
# Usage : bash garde-memoire.sh [DUREE_MIN=120] [SEUIL_MO=500]
# Alerte si la pression mémoire de macOS est critique (niveau 4), ou si la mémoire libérable sans swapper tombe
# sous SEUIL_MO. Au plus une alerte vocale toutes les 5 minutes ; chaque alerte est aussi écrite sur la sortie.
set -u
export LC_ALL=C
DUREE_MIN="${1:-120}"
SEUIL_MO="${2:-500}"
fin=$(($(date +%s) + DUREE_MIN * 60))
derniere=0
while [ "$(date +%s)" -lt "$fin" ]; do
  page="$(sysctl -n hw.pagesize)"
  liberable="$(vm_stat | awk -F: -v p="$page" '/^Pages (free|speculative|purgeable)|^File-backed pages/{gsub(/[ .]/, "", $2); s += $2} END{printf "%.0f", s * p / 1048576}')"
  pression="$(sysctl -n kern.memorystatus_vm_pressure_level 2>/dev/null || echo 0)"
  maintenant="$(date +%s)"
  if [ "$pression" -ge 4 ] || [ "$liberable" -lt "$SEUIL_MO" ]; then
    echo "$(date +%H:%M:%S) ALERTE : pression $pression, libérable $liberable Mo"
    if [ $((maintenant - derniere)) -ge 300 ]; then
      say -v Thomas "Attention : la mémoire du Mac devient critique." 2>/dev/null || say "Attention : mémoire critique." 2>/dev/null
      derniere="$maintenant"
    fi
  elif [ "$pression" -ge 2 ]; then
    echo "$(date +%H:%M:%S) pression en alerte (niveau 2), libérable $liberable Mo"
  fi
  sleep 20
done
