#!/bin/sh
# Pin the Mac's host name to its LAN address for Wine and CEF.
#
# Wine resolves the host name to every address the Mac has, including virtual bridge
# addresses (for example 192.168.2.1) that have no route. CEF then waits for a timeout
# while the Rockstar launcher starts. Upstream Bridgeplay traces a 60 s CEF timeout to
# this lookup.
#
#   ./tools/pin-hostname.sh --check     # show what the name resolves to
#   sudo ./tools/pin-hostname.sh        # add the /etc/hosts line
#   sudo ./tools/pin-hostname.sh --remove
set -e

name=$(scutil --get LocalHostName 2>/dev/null || hostname | sed 's/\.local$//')
fqdn="$name.local"

if [ "$1" = --remove ]; then
    [ "$(id -u)" -eq 0 ] || { echo "run with sudo: sudo $0 --remove" >&2; exit 1; }
    if ! awk -v h="$fqdn" '$2 == h { found = 1 } END { exit !found }' /etc/hosts; then
        echo "$fqdn is not in /etc/hosts"
        exit 0
    fi
    tmp=$(mktemp)
    awk -v h="$fqdn" '$2 != h' /etc/hosts > "$tmp"
    cat "$tmp" > /etc/hosts
    rm -f "$tmp"
    echo "removed $fqdn from /etc/hosts"
    exit 0
fi

if [ "$1" = --check ]; then
    echo "host name:   $fqdn"
    echo "addresses:"
    dscacheutil -q host -a name "$fqdn" | sed -n 's/^ip_address: /  /p'
    if grep -q "[[:space:]]$fqdn" /etc/hosts; then
        echo "hosts:       pinned"
        grep "$fqdn" /etc/hosts
    else
        echo "hosts:       not pinned (the launcher can wait on the bridge address)"
    fi
    exit 0
fi

if [ "$(id -u)" -ne 0 ]; then
    echo "run with sudo: sudo $0" >&2
    exit 1
fi

addr=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}' | while read -r i; do
    ifconfig "$i" 2>/dev/null | awk '/inet /{print $2; exit}'
done)
[ -n "$addr" ] || { echo "no LAN address on the default route" >&2; exit 1; }

if grep -q "[[:space:]]$fqdn" /etc/hosts; then
    echo "$fqdn is already in /etc/hosts"
    exit 0
fi

printf '\n# Wine and CEF: keep the host name off the bridge addresses\n%s\t%s %s\n' \
    "$addr" "$fqdn" "$name" >> /etc/hosts
echo "added $addr $fqdn $name to /etc/hosts"
