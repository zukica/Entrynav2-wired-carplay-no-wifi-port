#!/bin/sh
# ON the unit: remove entry_carplay completely (service, program, its data). Upload and run: sh uninstall.sh
set -u
systemctl stop entry-hud.service entry-carplay.service 2>/dev/null
systemctl disable entry-hud.service entry-carplay.service 2>/dev/null
grep -q ' /etc/udev/rules.d/99-ipod.rules ' /proc/mounts && umount /etc/udev/rules.d/99-ipod.rules
rm -f /run/udev/rules.d/99-zz-entry-carplay-guard.rules /run/udev/rules.d/10-entry-carplay-hold.rules
udevadm control --reload-rules 2>/dev/null
ro=0
grep -q ' / [^ ]* ro[, ]' /proc/mounts && ro=1
[ $ro = 1 ] && { mount -o remount,rw / || { echo "/ not writable: nothing removed (the services start again with the unit)"; exit 1; }; }
B=/usr/local/etc/RSTM_BlackList.conf
# only our two lines out, not the copy of before put back: other programs may have added theirs since
grep -v '^entry-carplay.service/\|^entry-hud.service/' $B > /tmp/rstm.$$
if [ $? -le 1 ]; then   # 1: no other line in it
    cat /tmp/rstm.$$ > $B && echo "our lines taken out of $B"
else
    echo "$B could not be read or filtered: left as it is"
fi
rm -f /tmp/rstm.$$
bad=0
rm -rf /opt/entry-carplay /opt/hmi/data/ro/Plugins/EntryCarPlay /etc/systemd/system/entry-carplay.service \
    /etc/systemd/system/multi-user.target.wants/entry-carplay.service \
    /etc/systemd/system/entry-hud.service /etc/systemd/system/multi-user.target.wants/entry-hud.service || bad=1
sync
[ $ro = 1 ] && { mount -o remount,ro / || echo "(/ is read-only again after a restart: iDrive still has the plugin open)"; }
rm -rf /var/local/data/EntryCarPlay /tmp/entry-carplay /tmp/entry-cp /tmp/entryevo-guidance-forwarder.log
systemctl daemon-reload
[ $bad = 0 ] || { echo "NOT ALL REMOVED (see the errors above): run it again"; exit 1; }
echo "removed; restart the head unit (the Apple CarPlay row goes then), and replug the iPhone"
