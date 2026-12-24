#!/system/bin/sh
# Run as Android root: sh provision.sh LAUNCHER INSTALLED_ROOTFS NEW_DIRECTORY
# Exercises provisioning with a tiny tree and a fake installer.
set -u
bin=$1 deb=$2 T=$3
fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
mkdir "$T" && cd "$T" || exit 1
cp "$bin" launch; chmod 755 launch
P=rootfs/provision
fresh() {
    rm -rf rootfs; mkdir -p rootfs/usr/bin rootfs/usr/lib/aarch64-linux-gnu rootfs/dev rootfs/proc rootfs/state $P
    ln -s usr/bin rootfs/bin; ln -s usr/lib rootfs/lib
    cp "$deb/usr/bin/dash" rootfs/usr/bin/sh
    for f in cat sleep touch; do cp "$deb/usr/bin/$f" rootfs/usr/bin/; done
    cp "$deb/usr/lib/aarch64-linux-gnu/libc.so.6" rootfs/usr/lib/aarch64-linux-gnu/
    cp "$deb/usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1" rootfs/usr/lib/
    cat >$P/install <<'I'
#!/bin/sh
set -eu
echo "attempt $(cat /provision/uuid)"
for step in one two three; do
    [ -e /state/$step ] && continue
    echo "step $step"; sleep 1; touch /state/$step
done
touch /provision/complete
I
    chmod 755 $P/install
}
fresh
ok "status: new" './launch --status | grep -qx STATE=new'
ok "installs in one run" './launch /bin/sh -c true >out 2>&1 && grep -q "^Installing" out && [ -f $P/complete ]'
ok "requested command waits for the next run" '[ "$(./launch /bin/sh -c "echo ran")" = ran ] && [ ! -e $P ]'

fresh
./launch >/dev/null 2>&1 & sleep 1.5
ok "second launcher is refused" '! ./launch >out 2>&1 && grep -q "already running" out'
ok "status: installing" './launch --status | grep -qx STATE=installing'
./launch --stop; wait
ok "status: incomplete" './launch --status | grep -qx STATE=incomplete'
ok "stopped between steps" '[ -e rootfs/state/one ] && [ ! -e rootfs/state/three ] && [ ! -e $P/complete ]'
ok "resumes" './launch >out 2>&1 && grep -q "^Resuming" out && [ -f $P/complete ]'
cat $P/install.log
ok "finished steps are not repeated" '[ $(grep -c "step one" $P/install.log) = 1 ]'
ok "UUID is kept" '[ $(grep attempt $P/install.log | sort -u | wc -l) = 1 ] && [ $(grep -c attempt $P/install.log) = 2 ]'

i=0; bad=0; pids=
while [ $i -lt 10 ]; do ./launch /bin/sh -c true 2>>errors & pids="$pids $!"; i=$((i + 1)); done
for p in $pids; do wait $p || bad=$((bad + 1)); done
ok "10 launchers clean up together ($bad failed)" '[ $bad = 0 ] && [ ! -e $P ]'
sort errors | uniq -c

fresh; rm -r $P/*
ok "interrupted cleanup counts as installed" '[ "$(./launch /bin/sh -c "echo ran")" = ran ] && [ ! -e $P ]'
fresh; echo 'exit 9' >$P/install
printf '#!/bin/sh\nexit 9\n' >$P/install
ok "installer failure is reported" './launch >/dev/null 2>&1; [ $? = 9 ] && [ ! -e $P/complete ]'
cd /; rm -rf "$T"
[ $fail = 0 ] && echo provision-verified
exit $fail
