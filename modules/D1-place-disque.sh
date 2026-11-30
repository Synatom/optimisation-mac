#!/bin/bash
# D1-place-disque.sh : rendre de la place sur le SSD sans rien perdre. Le swap vit sur le disque : sous 10 à 15 %
# d'espace libre, macOS manque de place pour swapper et les séances ralentissent ou plantent.
#
#   bash modules/D1-place-disque.sh verifier    place libre et ce qui peut partir
#   bash modules/D1-place-disque.sh appliquer   efface les mises à jour de VS Code déjà installées
#   bash modules/D1-place-disque.sh liste       les dossiers de séances que « appliquer » effacerait (aucun par défaut)
#   bash modules/D1-place-disque.sh annuler     rien à annuler : ce sont des fichiers temporaires
#
# Les brouillons des séances Claude Code (/private/tmp/claude-<uid>/<projet>/<identifiant>) ne sont JAMAIS touchés
# par défaut : une tour ou un relais relit souvent ceux d'une séance fermée (captures, vidéos, scripts d'une reprise).
# Les effacer se demande en toutes lettres, en donnant un âge en heures (ex. 168 = une semaine) :
#   OPTIM_BROUILLONS_AGE_H=168 bash modules/D1-place-disque.sh liste      puis la même chose avec « appliquer »
# Ne partent alors que ceux dont aucun processus vivant ne porte l'identifiant (registre ~/.claude/sessions et
# lignes de commande) ET pas touchés depuis cet âge. Sans registre lisible, rien n'est effacé (en cas de doute, on garde).
set -u
export LC_ALL=C
AGE_H="${OPTIM_BROUILLONS_AGE_H:-0}"
case "$AGE_H" in '' | *[!0-9]*) echo "OPTIM_BROUILLONS_AGE_H doit être un nombre d'heures." >&2; exit 2 ;; esac
BROUILLONS="/private/tmp/claude-$(id -u)"
SHIPIT="$HOME/Library/Caches/com.microsoft.VSCode.ShipIt"
UUID='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'

libre_go() { df -k /System/Volumes/Data 2>/dev/null | awk 'NR == 2 {printf "%.1f", $4 / 1048576}'; }
taille_mo() { du -sk "$@" 2>/dev/null | awk '{s += $1} END{printf "%.0f", s / 1024}'; }

vivantes() {
  local f pid
  for f in "$HOME"/.claude/sessions/*.json; do
    [ -f "$f" ] || continue
    pid="$(basename "$f" .json)"
    ps -p "$pid" > /dev/null 2>&1 || continue
    # grep -o termine chaque sortie par un saut de ligne, même si la fiche n'en a pas (sed les collerait)
    grep -o -E '"sessionId" *: *"[0-9a-f-]{36}"' "$f" | grep -o -E "$UUID"
  done
  # shellcheck disable=SC2009  # voulu : on extrait des identifiants de TOUTES les lignes de commande, pgrep ne le fait pas
  ps -axo command= | grep -o -E "$UUID"
}

fermes() {
  local v d n
  if [ "$AGE_H" -eq 0 ]; then
    echo "Brouillons des séances Claude Code : jamais touchés par défaut. Pour les effacer, le demander :" >&2
    echo "  OPTIM_BROUILLONS_AGE_H=<heures> bash modules/D1-place-disque.sh liste   (voir l'aide)" >&2
    return
  fi
  if [ ! -d "$HOME/.claude/sessions" ]; then
    echo "Pas de registre ~/.claude/sessions : impossible de savoir quelles séances vivent, rien n'est proposé." >&2
    return
  fi
  v="$(vivantes | sort -u)"
  find "$BROUILLONS" -mindepth 2 -maxdepth 2 -type d -mmin +$((AGE_H * 60)) 2>/dev/null | while read -r d; do
    n="$(basename "$d")"
    printf '%s\n' "$n" | grep -q -x -E "$UUID" || continue
    printf '%s\n' "$v" | grep -q -x "$n" && continue
    echo "$d"
  done
}

case "${1:-}" in
  verifier)
    echo "Libre : $(libre_go) Go."
    if [ "$AGE_H" -eq 0 ]; then
      echo "Brouillons des séances Claude Code : gardés (jamais touchés par défaut ; l'aide dit comment les effacer)."
    else
      liste="$(fermes)"
      n="$(printf '%s' "$liste" | grep -c .)"
      mo=0
      [ "$n" -gt 0 ] && mo="$(printf '%s\n' "$liste" | tr '\n' '\0' | xargs -0 du -sk 2>/dev/null | awk '{s += $1} END{printf "%.0f", s / 1024}')"
      echo "Brouillons de séances Claude Code fermées, pas touchés depuis $AGE_H h : $n dossiers, $mo Mo."
    fi
    echo "Mises à jour de VS Code déjà installées : $(taille_mo "$SHIPIT") Mo$(pgrep -f 'ShipIt' > /dev/null && echo ' (une mise à jour est en cours : on n'"'"'y touche pas)')."
    echo "À vider à la main, sans perte : le cache du lecteur de musique (réglage « Stockage » de l'appli), le cache npm"
    echo "(npm cache clean --force), les node_modules des projets dormants (npm ci les rebâtit)."
    ;;
  appliquer)
    avant="$(df -k /System/Volumes/Data | awk 'NR == 2 {print $4}')"
    fermes | while read -r d; do rm -rf -- "$d"; done
    if [ -d "$SHIPIT" ] && ! pgrep -f 'ShipIt' > /dev/null; then
      find "$SHIPIT" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
    fi
    apres="$(df -k /System/Volumes/Data | awk 'NR == 2 {print $4}')"
    echo "Rendu : $(((apres - avant) / 1024)) Mo. Libre : $(libre_go) Go."
    ;;
  liste)
    fermes | while read -r d; do du -sh "$d" 2>/dev/null; done
    ;;
  annuler)
    echo "Rien à annuler : les outils recréent ces fichiers temporaires au besoin."
    ;;
  *)
    sed -n '2,15p' "$0"
    exit 2
    ;;
esac
