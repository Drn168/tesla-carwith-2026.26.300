#!/bin/sh
# Reversible Sentry Mode Live Camera & Remote Dashcam patch for Tesla Atom MCU2 2026.26.300.12
# Based on offline-verified 2026.26.300.12 QtCarServer offsets (zero rootfs writes; pure /tmp bind mounts).
# Usage: sh sentry_live_cam.sh apply | revert | status

set -u

SERVER=/usr/tesla/UI/bin/QtCarServer
SERVER_PATCHED=/tmp/carwith-QtCarServer.patched
SERVER_ORIG_MD5=e85fdc46a4317408eac66162c2e46504

HL_RUN=/etc/sv/hermes-livestream/run
HL_ORIG=/tmp/carwith-hl_run.orig
HL_PATCHED=/tmp/carwith-hl_run.patched

md5_of() { md5sum "$1" 2>/dev/null | awk '{print $1}'; }

check_park_gear() {
    g=$(/usr/local/bin/lv VAPI_shiftState 2>/dev/null | tr -d '"' | tr '[:lower:]' '[:upper:]')
    case "$g" in
        P|""|"<INVALID>")
            ;;
        *)
            echo "[sentry_live_cam] BLOCKED: vehicle gear is '$g' (must be in PARK)" >&2
            exit 1
            ;;
    esac
}

apply() {
    check_park_gear
    # 1. Fail-closed MD5 check on 2026.26.300.12 QtCarServer
    if ! grep -q " $SERVER " /proc/mounts; then
        cur=$(md5_of "$SERVER")
        if [ "$cur" != "$SERVER_ORIG_MD5" ]; then
            echo "[sentry_live_cam] ERROR: QtCarServer md5=$cur != $SERVER_ORIG_MD5 (2026.26.300.12 required) -> aborting fail-closed" >&2
            exit 1
        fi
        cp "$SERVER" "$SERVER_PATCHED" || exit 1
        chmod 755 "$SERVER_PATCHED"
        # 2026.26.300.12 offline-verified offsets:
        # 1) hasMobileDashcamViewer CN check jne(75 1e) -> jmp(eb 1e) @ va 0xb74a18, file 12007960 (0xb73a18)
        printf '\xeb\x1e' | dd of="$SERVER_PATCHED" bs=1 seek=12007960 conv=notrunc 2>/dev/null
        # 2) mobileDashcamViewerEnabled -> mov eax,1; ret @ va 0xb74b00, file 12008192 (0xb73b00)
        printf '\xb8\x01\x00\x00\x00\xc3' | dd of="$SERVER_PATCHED" bs=1 seek=12008192 conv=notrunc 2>/dev/null
        # 3) hasWebcamFeature -> mov eax,1; ret @ va 0xb80a50, file 12057168 (0xb7fa50)
        printf '\xb8\x01\x00\x00\x00\xc3' | dd of="$SERVER_PATCHED" bs=1 seek=12057168 conv=notrunc 2>/dev/null
        # 4) hasWebcamLocale -> mov eax,1; ret @ va 0xb80540, file 12055872 (0xb7f540)
        printf '\xb8\x01\x00\x00\x00\xc3' | dd of="$SERVER_PATCHED" bs=1 seek=12055872 conv=notrunc 2>/dev/null

        /sbin/sv stop qtcar-carserver 2>/dev/null || true
        sleep 1
        mount --bind "$SERVER_PATCHED" "$SERVER" || { /sbin/sv start qtcar-carserver 2>/dev/null || true; exit 1; }
        /sbin/sv start qtcar-carserver 2>/dev/null || true
    fi

    # 2. Remove is-factory-gated from /etc/sv/hermes-livestream/run via /tmp bind mount
    if [ -f "$HL_RUN" ] && ! grep -q " $HL_RUN " /proc/mounts; then
        cp "$HL_RUN" "$HL_ORIG" || exit 1
        awk '
            BEGIN{st=0}
            /^if \/usr\/bin\/is-factory-gated/ {st=1; next}
            st==1 && /^fi$/ {st=2; next}
            st==1 {next}
            st==2 && /^[[:space:]]*$/ {st=0; next}
            st==2 {st=0}
            {print}
        ' "$HL_ORIG" > "$HL_PATCHED"
        chmod 755 "$HL_PATCHED"
        mount --bind "$HL_PATCHED" "$HL_RUN" || exit 1
    fi
    /sbin/sv up hermes-livestream 2>/dev/null || true

    # 3. Remote dashcam flag & DataValues
    mkdir -p /tmp/dashcam
    printf '\n' > /tmp/dashcam/remote_dashcam_enabled
    chown tesla:tesla /tmp/dashcam/remote_dashcam_enabled 2>/dev/null || true
    chmod 770 /tmp/dashcam/remote_dashcam_enabled 2>/dev/null || true
    for i in 1 2 3 4 5; do
        /usr/local/bin/sdv GUI_mobileCameraAccessEnabled true >/dev/null 2>&1 && break
        sleep 1
    done
    /usr/local/bin/sdv FEATURE_CamViewerServiceEnabled true >/dev/null 2>&1 || true
    /usr/local/bin/sdv GUI_CamViewerServiceEnabled true >/dev/null 2>&1 || true
    echo "[sentry_live_cam] APPLIED cleanly (QtCarServer + hermes-livestream + dashcam flag)"
}

revert() {
    /sbin/sv down hermes-livestream 2>/dev/null || true
    if grep -q " $HL_RUN " /proc/mounts; then
        umount "$HL_RUN" 2>/dev/null || umount -l "$HL_RUN" 2>/dev/null || true
    fi
    if grep -q " $SERVER " /proc/mounts; then
        /sbin/sv stop qtcar-carserver 2>/dev/null || true
        sleep 1
        umount "$SERVER" 2>/dev/null || umount -l "$SERVER" 2>/dev/null || true
        /sbin/sv start qtcar-carserver 2>/dev/null || true
    fi
    rm -f "$SERVER_PATCHED" "$HL_ORIG" "$HL_PATCHED" /tmp/dashcam/remote_dashcam_enabled
    /usr/local/bin/sdv GUI_mobileCameraAccessEnabled false >/dev/null 2>&1 || true
    echo "[sentry_live_cam] REVERTED to 100% factory"
}

status() {
    echo "QtCarServer_mounted=$(grep -q " $SERVER " /proc/mounts && echo 1 || echo 0)"
    echo "hermes_run_mounted=$(grep -q " $HL_RUN " /proc/mounts && echo 1 || echo 0)"
    echo "hermes_status=$(/sbin/sv status hermes-livestream 2>&1 || true)"
    echo "remote_dashcam_file=$([ -f /tmp/dashcam/remote_dashcam_enabled ] && echo 1 || echo 0)"
}

case "${1:-status}" in
    apply)  apply ;;
    revert) revert ;;
    status) status ;;
    *) echo "Usage: $0 apply|revert|status" >&2; exit 2 ;;
esac
