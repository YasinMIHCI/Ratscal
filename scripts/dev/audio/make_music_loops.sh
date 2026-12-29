#!/bin/bash
# scripts/dev/audio/make_music_loops.sh
#
# Rebuilds assets/music/*.ogg from the original CC0 downloads (OpenGameArt,
# see CREDITS.md), which are NOT kept in the project:
#
#     bash scripts/dev/audio/make_music_loops.sh <dossier des .mp3 téléchargés>
#
# Per track: cut [START, END] (Moil starts with 1.7 s of silence and ends
# with a long fade), gain to about -20 LUFS (GAIN dB, measured with
# ffmpeg's ebur128), then a seamless loop: the last 3 s are faded out under
# the first 3 s faded in (qsin, equal power), a limiter at -0.6 dBFS,
# Vorbis q4. Needs ffmpeg with libvorbis.
set -euo pipefail
SRC="${1:?dossier contenant ruskerdax_-_moil.mp3 et drunken_saloon.mp3}"
OUT="$(dirname "${BASH_SOURCE[0]}")/../../../assets/music"
mkdir -p "$OUT"
X=3

make_loop() {  # input output start end gain_db
    local in="$1" out="$2" s="$3" e="$4" g="$5"
    local len tail
    len=$(awk "BEGIN{print $e-$s}")
    tail=$(awk "BEGIN{print $len-$X}")
    ffmpeg -hide_banner -loglevel error -y -i "$SRC/$in" -filter_complex \
        "[0]atrim=start=$s:end=$e,asetpts=PTS-STARTPTS,volume=${g}dB,asplit=3[h][b][t];\
[h]atrim=end=$X,asetpts=PTS-STARTPTS,afade=t=in:d=$X:curve=qsin[hf];\
[t]atrim=start=$tail,asetpts=PTS-STARTPTS,afade=t=out:d=$X:curve=qsin[tf];\
[hf][tf]amix=inputs=2:normalize=0[head];\
[b]atrim=start=$X:end=$tail,asetpts=PTS-STARTPTS[body];\
[head][body]concat=n=2:v=0:a=1,alimiter=limit=0.93:level=false[o]" \
        -map "[o]" -ar 44100 -c:a libvorbis -q:a 4 "$OUT/$out"
    echo "$out : $(ffprobe -v error -show_entries format=duration -of csv=p=0 "$OUT/$out") s"
}

make_loop ruskerdax_-_moil.mp3 moil_loop.ogg 1.70 177.6 -4.3
make_loop drunken_saloon.mp3 drunken_saloon_loop.ogg 0 170.6 7.8
