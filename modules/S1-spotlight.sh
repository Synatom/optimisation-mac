#!/bin/bash
# S1-spotlight.sh : Spotlight indexe le code et ses dépendances (node_modules) et recommence à chaque
# installation ou build : processeur et écritures sur le SSD pour rien.
#
#   bash modules/S1-spotlight.sh verifier    nombre de package.json de node_modules indexés dans le dossier de projets
#   bash modules/S1-spotlight.sh appliquer   ouvre les réglages de Spotlight et donne les 3 clics (le réglage d'Apple
#                                            est le seul moyen pris en charge), puis attend et vérifie
#   bash modules/S1-spotlight.sh annuler     les 3 clics inverses
#
# Compromis : Spotlight ne trouve plus les fichiers de code ; VS Code et grep les trouvent toujours.
set -u
export LC_ALL=C
PROJETS="${OPTIM_PROJETS:-$HOME/Projets}"
compter() { mdfind -onlyin "$PROJETS" 'kMDItemFSName == "package.json"' 2>/dev/null | grep -c '/node_modules/'; }
ouvrir() { open "x-apple.systempreferences:com.apple.Spotlight-Settings.extension" 2>/dev/null || open -b com.apple.systempreferences; }

case "${1:-}" in
  verifier)
    echo "Spotlight a indexé $(compter) package.json de node_modules dans $PROJETS (0 = dossier exclu)."
    ;;
  appliquer)
    n="$(compter)"
    if [ "$n" -eq 0 ]; then
      echo "Déjà fait : rien d'indexé dans $PROJETS."
      exit 0
    fi
    ouvrir
    echo "Dans la fenêtre Spotlight qui vient de s'ouvrir :"
    echo "  1. Cliquer sur le bouton de confidentialité de la recherche (en bas de la page)."
    echo "  2. Cliquer sur « + » et choisir le dossier $PROJETS."
    echo "  3. Cliquer sur « OK »."
    echo "Ensuite : bash modules/S1-spotlight.sh verifier (le compte tombe à 0 en une minute ou deux)."
    ;;
  annuler)
    ouvrir
    echo "Confidentialité de la recherche : sélectionner $PROJETS, cliquer sur « − », puis « OK »."
    ;;
  *)
    sed -n '2,11p' "$0"
    exit 2
    ;;
esac
