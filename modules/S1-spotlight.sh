#!/bin/bash
# S1-spotlight.sh : Spotlight indexe le code et ses dépendances (node_modules), ainsi que les conversations de
# Claude Code (~/.claude, réécrites en continu par chaque séance) : processeur et écritures sur le SSD pour rien.
#
#   bash modules/S1-spotlight.sh verifier    fichiers indexés pour rien : package.json de node_modules, conversations Claude
#   bash modules/S1-spotlight.sh appliquer   ouvre les réglages de Spotlight et donne les 3 clics (le réglage d'Apple
#                                            est le seul moyen pris en charge), puis attend et vérifie
#   bash modules/S1-spotlight.sh annuler     les 3 clics inverses
#
# Compromis : Spotlight ne trouve plus les fichiers de code ; VS Code et grep les trouvent toujours.
set -u
export LC_ALL=C
PROJETS="${OPTIM_PROJETS:-$HOME/Projets}"
compter() { mdfind -onlyin "$PROJETS" 'kMDItemFSName == "package.json"' 2>/dev/null | grep -c '/node_modules/'; }
compter_claude() { mdfind -onlyin "$HOME/.claude" 'kMDItemFSName == "*.jsonl"' 2>/dev/null | wc -l | tr -d ' '; }
ouvrir() { open "x-apple.systempreferences:com.apple.Spotlight-Settings.extension" 2>/dev/null || open -b com.apple.systempreferences; }

case "${1:-}" in
  verifier)
    echo "Spotlight a indexé $(compter) package.json de node_modules dans $PROJETS (0 = dossier exclu)."
    echo "Spotlight a indexé $(compter_claude) conversations de Claude Code dans ~/.claude (0 = dossier exclu)."
    ;;
  appliquer)
    if [ "$(compter)" -eq 0 ] && [ "$(compter_claude)" -eq 0 ]; then
      echo "Déjà fait : rien d'indexé pour rien."
      exit 0
    fi
    ouvrir
    echo "Dans la fenêtre Spotlight qui vient de s'ouvrir :"
    echo "  1. Cliquer sur le bouton de confidentialité de la recherche (en bas de la page), puis sur « + »."
    echo "  2. Taper Cmd + Maj + G, écrire $PROJETS, Entrée, puis « Choisir »."
    echo "     (Ne pas chercher « Projets » par nom : des dizaines de bibliothèques de code ont un dossier « projects ».)"
    echo "  3. Encore « + », Cmd + Maj + G, écrire ~/.claude, Entrée, « Choisir », puis « OK »."
    echo "Ensuite : bash modules/S1-spotlight.sh verifier (le compte tombe à 0 en une minute ou deux)."
    ;;
  annuler)
    ouvrir
    echo "Confidentialité de la recherche : sélectionner $PROJETS et ~/.claude, cliquer sur « − », puis « OK »."
    ;;
  *)
    sed -n '2,11p' "$0"
    exit 2
    ;;
esac
