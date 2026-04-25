#!/bin/sh
# Copia in /usr/local/sbin/ (genera box-tty1-autologin-startx.sh sost. KUSER_PLACE).
# -a = autologin (stesso agetty che invoca /bin/login, senza -o che qui faceva uscire agetty con 1)
export TERM="${TERM:-linux}"
exec /sbin/agetty -a admin --noclear - "$TERM"
