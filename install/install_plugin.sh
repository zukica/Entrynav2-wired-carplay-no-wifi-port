#!/bin/sh
# ON the unit: install the iDrive plugin "Apple CarPlay" (hmiapp/ of entry-carplay, our build with the reverse-gear
# handler). It keeps iDrive on a blank page under CarPlay (the controller moves nothing there) and tells entry_carplay
# "reverse" / "drive" from CDS driving.gear. Files uploaded to /tmp/ec-inst first (with install.sh's). Reboots at the end:
# iDrive reads its plugins only at start. Undo: uninstall.sh, or touch /var/local/data/EntryCarPlay/app.disable.
set -u
S=/tmp/ec-inst
P=/opt/hmi/data/ro/Plugins/EntryCarPlay
N=/opt/entry-carplay/plugin.new   # complete and checked here first, then moved into place
O=/opt/entry-carplay/plugin.old   # the one before, until the new one is in place
cd $S || exit 1
grep -q '  EntryCarPlay/libEntryCarPlay.so$' MD5SUMS || { echo "MD5SUMS does not list EntryCarPlay/* (see the README): nothing installed"; exit 1; }
md5sum -c MD5SUMS || { echo "upload damaged: nothing installed"; exit 1; }
MISSING=$(LD_TRACE_LOADED_OBJECTS=1 LD_WARN=yes LD_BIND_NOW=yes LD_LIBRARY_PATH=/usr/local/lib:/opt/hmi/lib:/usr/lib:/lib \
    /lib/ld-linux-armhf.so.3 ./EntryCarPlay/libEntryCarPlay.so 2>&1 | grep -E 'not found|undefined symbol' || true)
[ -z "$MISSING" ] || { echo "LIBRARY CHECK FAILED - nothing changed:"; echo "$MISSING"; exit 1; }
ls /opt/hmi/data/ro/Plugins
mount -o remount,rw / || { echo "/ not writable: nothing installed"; exit 1; }
ok=0
rm -rf $N $O
if (cd EntryCarPlay && md5sum *) > /tmp/ec-plugin-md5 && mkdir -p $N && cp EntryCarPlay/* $N/ &&
    chmod 755 $N/libEntryCarPlay.so && (cd $N && md5sum -c /tmp/ec-plugin-md5); then
    if [ -d $P ]; then mv $P $O; fi
    if [ ! -e $P ] && mv $N $P; then ok=1; elif [ -d $O ]; then rm -rf $P; mv $O $P; fi
fi
[ $ok = 1 ] && rm -rf $O
rm -rf $N
sync
mount -o remount,ro / || echo "(/ is read-only again after a restart: iDrive still has the old plugin open)"
[ $ok = 1 ] || { echo "COPY FAILED: the new plugin is not installed, no reboot"; exit 1; }
md5sum $P/*
echo "installed; rebooting the head unit in 5 s"
sleep 5
reboot
