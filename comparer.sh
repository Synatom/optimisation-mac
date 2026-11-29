#!/bin/bash
# comparer.sh : met deux relevés de diagnostic.sh côte à côte, pour prouver (ou non) le gain d'un réglage.
# Usage : bash comparer.sh                          les deux derniers relevés de releves/
#         bash comparer.sh AVANT.mesures APRES.mesures
# Une étoile marque chaque mesure qui a changé.
set -u
ICI="$(cd "$(dirname "$0")" && pwd)"
if [ $# -eq 2 ]; then
  avant="$1"
  apres="$2"
else
  avant="$(find "$ICI/releves" -name '*.mesures' -print 2>/dev/null | sort | tail -n 2 | head -n 1)"
  apres="$(find "$ICI/releves" -name '*.mesures' -print 2>/dev/null | sort | tail -n 1)"
fi
if [ ! -f "$avant" ] || [ ! -f "$apres" ] || [ "$avant" = "$apres" ]; then
  echo "Il faut deux relevés : lancer diagnostic.sh avant et après le réglage." >&2
  exit 2
fi
printf 'avant : %s\naprès : %s\n\n' "$(basename "$avant" .mesures)" "$(basename "$apres" .mesures)"
awk -F= '
  NR == FNR { a[$1] = $2; ordre[++n] = $1; next }
  { b[$1] = $2; if (!($1 in a)) ordre[++n] = $1 }
  END {
    printf "%-32s %16s %16s\n", "mesure", "avant", "après"
    for (i = 1; i <= n; i++) {
      k = ordre[i]
      va = (k in a) ? a[k] : "-"
      vb = (k in b) ? b[k] : "-"
      printf "%-32s %16s %16s%s\n", k, va, vb, (va != vb ? "  *" : "")
    }
  }' "$avant" "$apres"
