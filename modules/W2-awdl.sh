#!/bin/bash
# W2-awdl.sh : AWDL, le canal radio d'AirDrop, Handoff, Universal Control et Sidecar, détourne la radio
# Wi-Fi plusieurs fois par seconde, ce qui cause des pics de latence réguliers vers la borne.
#
#   bash modules/W2-awdl.sh verifier    état d'AWDL et de la surveillance, latence vers la borne (100 pings en 10 s)
#   bash modules/W2-awdl.sh appliquer   TEST : coupe AWDL, attend 30 s, remesure, le rallume s'il n'y a pas de gain net
#   bash modules/W2-awdl.sh permanent   pose la surveillance : toutes les 30 s, même après un redémarrage, recoupe
#                                       AWDL s'il s'est rallumé (macOS le rallume seul : vu 20 min après une coupure)
#   bash modules/W2-awdl.sh pause       laisse AWDL tranquille 15 minutes, le temps d'un AirDrop
#   bash modules/W2-awdl.sh annuler     retire la surveillance et rallume AWDL
#
# Compromis de la surveillance : AirDrop, Handoff, Universal Control, Sidecar et AirPlay vers ce Mac ne marchent
# plus, sauf pendant une pause. Demande le mot de passe administrateur (sudo dans un terminal, sinon une fenêtre).
set -u
export LC_ALL=C
LABEL="optimisation-mac.awdl"
PLIST="/Library/LaunchDaemons/$LABEL.plist"
PAUSE="/var/tmp/optimisation-mac-awdl-pause"

# racine_sh COMMANDE : exécute en administrateur. La commande ne contient ni guillemet double ni barre oblique inverse.
racine_sh() {
  if [ -t 0 ]; then
    sudo /bin/sh -c "$1"
  else
    osascript -e "do shell script \"$1\" with administrator privileges with prompt \"optimisation-mac (W2) : couper AWDL, le canal d'AirDrop et de Handoff\""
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
# Le démon : commande fixe, écrite dans un fichier qui appartient à root. Il ne fait que LIRE la date du fichier de
# pause, sans jamais l'exécuter : aucun utilisateur ne peut lui faire lancer autre chose.
ecrire_plist() {
  cat > "$1" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>optimisation-mac.awdl</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/sh</string>
    <string>-c</string>
    <string>[ -n "$(/usr/bin/find /var/tmp/optimisation-mac-awdl-pause -mmin -15 2&gt;/dev/null)" ] &amp;&amp; exit 0; /sbin/ifconfig awdl0 | /usr/bin/grep -q 'status: active' &amp;&amp; /sbin/ifconfig awdl0 down; exit 0</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>StartInterval</key>
  <integer>30</integer>
</dict>
</plist>
XML
}

case "${1:-}" in
  verifier)
    read -r p95 pics <<< "$(mesurer)"
    echo "AWDL : $(etat) ; surveillance : $([ -f "$PLIST" ] && echo posée || echo absente) ; vers la borne : 95e centile $p95 ms, $pics pics > 20 ms sur 100 pings."
    ;;
  appliquer)
    if [ "$(etat)" != active ]; then
      echo "AWDL est déjà coupé : rien à faire."
      exit 0
    fi
    read -r p95a picsa <<< "$(mesurer)"
    echo "Avant : 95e centile $p95a ms, $picsa pics > 20 ms sur 100 pings."
    racine_sh "/sbin/ifconfig awdl0 down" || {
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
      echo "GAIN PROUVÉ. Pour qu'il tienne (macOS rallume AWDL tout seul) : bash modules/W2-awdl.sh permanent"
    else
      racine_sh "/sbin/ifconfig awdl0 up"
      echo "Pas de gain net : AWDL a été rallumé, la cause des pics est ailleurs (voir W1, W4, W5)."
    fi
    ;;
  permanent)
    tmp="$(mktemp -t optim-awdl)"
    ecrire_plist "$tmp"
    plutil -lint "$tmp" > /dev/null || {
      echo "Fichier de surveillance invalide : rien n'est posé."
      rm -f "$tmp"
      exit 1
    }
    # Pose, charge (RunAtLoad coupe AWDL aussitôt), puis TÉMOIN : on rallume AWDL comme le ferait macOS, et la
    # surveillance doit le recouper dans les 30 s.
    racine_sh "/bin/cp $tmp $PLIST && /usr/sbin/chown root:wheel $PLIST && /bin/chmod 644 $PLIST && (/bin/launchctl bootout system/$LABEL 2>/dev/null; true) && /bin/launchctl bootstrap system $PLIST && /bin/sleep 5 && /sbin/ifconfig awdl0 up" || {
      echo "Mot de passe refusé ou annulé : rien n'est posé."
      rm -f "$tmp"
      exit 1
    }
    rm -f "$tmp"
    echo "Surveillance posée. Témoin : AWDL vient d'être rallumé exprès ($(etat)) ; elle doit le recouper dans les 30 s..."
    for _ in 1 2 3 4 5 6 7 8 9; do
      sleep 5
      if [ "$(etat)" != active ]; then
        echo "TÉMOIN TENU : AWDL recoupé par la surveillance ($(etat))."
        exit 0
      fi
    done
    echo "TÉMOIN PAS TENU : AWDL toujours $(etat) après 45 s. Voir : launchctl print system/$LABEL"
    exit 1
    ;;
  pause)
    touch "$PAUSE" && echo "AWDL laissé tranquille 15 minutes : AirDrop et Handoff remarchent. La surveillance reprend ensuite."
    ;;
  annuler)
    racine_sh "(/bin/launchctl bootout system/$LABEL 2>/dev/null; true) && /bin/rm -f $PLIST && /sbin/ifconfig awdl0 up" &&
      echo "Surveillance retirée, AWDL rallumé : $(etat)."
    ;;
  *)
    sed -n '2,13p' "$0"
    exit 2
    ;;
esac
