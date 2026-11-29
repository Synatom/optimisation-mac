#!/bin/bash
# W2-awdl.sh : AWDL, le canal radio d'AirDrop, Handoff, Universal Control et Sidecar, détourne la radio
# Wi-Fi plusieurs fois par seconde, ce qui cause des pics de latence réguliers vers la borne.
#
#   bash modules/W2-awdl.sh verifier    état d'AWDL et latence vers la borne (100 pings en 10 s)
#   bash modules/W2-awdl.sh appliquer   coupe AWDL, remesure, et le RALLUME tout seul si le gain n'est pas net
#   bash modules/W2-awdl.sh annuler     rallume AWDL
#
# L'effet dure jusqu'au redémarrage. Quand on se sert d'AirDrop, de Handoff ou de Sidecar, macOS rallume AWDL :
# on ne perd rien. Demande le mot de passe administrateur (sudo dans un terminal, sinon une fenêtre de macOS).
set -u
export LC_ALL=C

racine() {
  if [ -t 0 ]; then
    sudo "$@"
  else
    osascript -e "do shell script \"$*\" with administrator privileges with prompt \"optimisation-mac : $*\""
  fi
}
etat() { ifconfig awdl0 2>/dev/null | awk '/status:/{print $2}'; }
# mesurer → « p95 pics » : 95e centile en ms et nombre de pings > 20 ms sur 100, vers la borne
mesurer() {
  local gw
  gw="$(route -n get default 2>/dev/null | awk '/gateway:/{print $2}')"
  if [ -z "$gw" ]; then
    echo "0 0"
    return
  fi
  ping -c 100 -i 0.1 -t 40 "$gw" 2>/dev/null | awk -F'time=' '/time=/{split($2, a, " "); print a[1]}' | sort -n |
    awk '{v[NR] = $1; if ($1 > 20) p++} END{i = int(NR * 0.95); if (i < 1) i = 1; printf "%.1f %d\n", v[i], p + 0}'
}

case "${1:-}" in
  verifier)
    read -r p95 pics <<< "$(mesurer)"
    echo "AWDL : $(etat) ; vers la borne : 95e centile $p95 ms, $pics pics > 20 ms sur 100 pings."
    ;;
  appliquer)
    if [ "$(etat)" != active ]; then
      echo "AWDL est déjà coupé : rien à faire."
      exit 0
    fi
    read -r p95a picsa <<< "$(mesurer)"
    echo "Avant : 95e centile $p95a ms, $picsa pics > 20 ms sur 100 pings."
    racine /sbin/ifconfig awdl0 down || {
      echo "Mot de passe refusé ou annulé : rien n'a changé."
      exit 1
    }
    # Juste après la coupure, la radio se reconfigure : pendant environ 20 s, la latence est PIRE (mesuré sur le
    # premier Mac : 61 pics sur 100). Mesurer trop tôt ferait rallumer AWDL à tort. On attend 30 s.
    echo "Attente de 30 s : la radio se reconfigure..."
    sleep 30
    read -r p95b picsb <<< "$(mesurer)"
    echo "Après : 95e centile $p95b ms, $picsb pics > 20 ms."
    if [ "$picsb" -le $((picsa / 2)) ] && awk -v a="$p95a" -v b="$p95b" 'BEGIN{exit !(b <= a / 2)}'; then
      echo "GAIN PROUVÉ : AWDL reste coupé jusqu'au prochain redémarrage."
    else
      racine /sbin/ifconfig awdl0 up
      echo "Pas de gain net : AWDL a été rallumé, la cause des pics est ailleurs (voir W1, W4, W5)."
    fi
    ;;
  annuler)
    racine /sbin/ifconfig awdl0 up && echo "AWDL rallumé : $(etat)."
    ;;
  *)
    sed -n '2,12p' "$0"
    exit 2
    ;;
esac
