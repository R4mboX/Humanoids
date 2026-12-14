#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
top=$PWD
node=/opt/humanoids-node/bin/node
service_cli() {
  systemd-run --quiet --collect --wait --pipe \
    --property=User=humanoids-legacy --property=UMask=0077 \
    --property="BindPaths=$top/Data:/var/lib/humanoids-legacy" \
    --property=WorkingDirectory=/opt/humanoids-legacy/current \
    --setenv=DATA_DIR=/var/lib/humanoids-legacy \
    --setenv=PASS_FILE=/var/lib/humanoids-legacy/access-next \
    "$node" dist/server/cli.js "$@"
}
test -f Data/server.sqlite || { echo 'Keine Serverdaten gefunden.' >&2; exit 1; }
case "${1-}" in
  reset) service_cli reset "${2:?Spielername fehlt}" ;;
  backup) service_cli backup ;;
  access)
    if systemctl is-active --quiet humanoids-legacy.service; then
      echo 'Bitte den Spielserver für den Wechsel über das Panel stoppen.' >&2
      exit 1
    fi
    read -rs -p 'Neues Zugangspasswort (8–256 Zeichen) ' entry
    echo
    read -rs -p 'Passwort wiederholen ' repeat
    echo
    [[ "$entry" == "$repeat" ]] || { echo 'Eingaben stimmen nicht überein.' >&2; exit 1; }
    printf '%s' "$entry" | service_cli access
    unset entry repeat
    install -m 600 Data/access-next Safe/humanoids-legacy-access.argon2.next
    mv -T Safe/humanoids-legacy-access.argon2.next Safe/humanoids-legacy-access.argon2
    unlink Data/access-next
    echo 'Zugang geändert. Server über das Panel starten.'
    ;;
  *) echo 'maintenance.sh backup | reset NAME | access' >&2; exit 1 ;;
esac
