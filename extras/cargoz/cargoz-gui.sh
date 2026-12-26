#!/bin/bash
# cargoz GUI - .cargoz paketlərini zenity dialoqları ilə idarə edir.
CARGOZ="${CARGOZ:-/usr/local/bin/cargoz}"

show() {
    # $1 = başlıq, $2 = mətn
    zenity --info --title="$1" --width=640 --text="$2" 2>/dev/null
}

pick_file() {
    zenity --file-selection --title=".cargoz paketi seç" \
        --file-filter="cargoz paketləri | *.cargoz" --file-filter="Bütün fayllar | *"
}

action=$(zenity --list --title="cargoz" --text="<b>.cargoz paket meneceri</b>" --height=340 --width=480 \
    --column="Əməliyyat" --column="İzah" \
    run "Paketi işə sal" \
    build "Binary qur və paketə runtime kimi yaz" \
    info "Manifesti göstər" \
    extract "Paketi qovluğa aç") || exit 0

[ -z "$action" ] && exit 0
file=$(pick_file) || exit 0
[ -z "$file" ] && exit 0

case "$action" in
    run)
        out=$("$CARGOZ" run "$file" 2>&1); rc=$?
        show "cargoz run (rc=$rc)" "$out"
        ;;
    build)
        out=$("$CARGOZ" build "$file" 2>&1); rc=$?
        show "cargoz build (rc=$rc)" "$out"
        ;;
    info)
        out=$("$CARGOZ" info "$file" 2>&1); rc=$?
        show "cargoz info (rc=$rc)" "$out"
        ;;
    extract)
        dir=$(zenity --file-selection --directory --title="Hədəf qovluq") || exit 0
        [ -z "$dir" ] && exit 0
        out=$("$CARGOZ" extract "$file" "$dir" 2>&1); rc=$?
        show "cargoz extract (rc=$rc)" "$out"
        ;;
esac
