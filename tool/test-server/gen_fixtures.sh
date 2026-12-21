#!/usr/bin/env bash
# Generates stream fixtures (HLS + DASH) and a self-signed TLS cert into ./fixtures
# Needs ffmpeg (with libx264+aac) and openssl. Override ffmpeg with FFMPEG=/path.
set -euo pipefail
cd "$(dirname "$0")"
FF=${FFMPEG:-/opt/homebrew/bin/ffmpeg}; [ -x "$FF" ] || FF=$(command -v ffmpeg)
DUR=${DUR:-14}            # seconds of test media
OUT=fixtures
rm -rf "$OUT"; mkdir -p "$OUT/hls" "$OUT/dash" "$OUT/tls"
SRC=(-f lavfi -i "testsrc2=size=1280x720:rate=25" -f lavfi -i "sine=frequency=440:sample_rate=44100")
ENC=(-c:v libx264 -preset veryfast -g 50 -keyint_min 50 -sc_threshold 0 -pix_fmt yuv420p -c:a aac -b:a 96k)

# hls_var <dir> <WxH> <video kbps> [extra output flags...]   (TS segments, ~2 s each)
hls_var() { local d=$1 wh=$2 vb=$3; shift 3; mkdir -p "$d"
  "$FF" -v error -y "${SRC[@]}" -t "$DUR" -vf "scale=$wh" "${ENC[@]}" -b:v "${vb}k" "$@" \
    -f hls -hls_time 2 -hls_playlist_type vod -hls_segment_filename "$d/seg%03d.ts" "$d/index.m3u8"; }

echo "[hls] single";  hls_var $OUT/hls/single 640x360 800
echo "[hls] multi"
hls_var $OUT/hls/multi/q240 426x240 300; hls_var $OUT/hls/multi/q480 854x480 800; hls_var $OUT/hls/multi/q720 1280x720 1800
cat > $OUT/hls/multi/index.m3u8 <<M
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-STREAM-INF:BANDWIDTH=450000,RESOLUTION=426x240
q240/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1000000,RESOLUTION=854x480
q480/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720
q720/index.m3u8
M
echo "[hls] audio (separate rendition)"
hls_var $OUT/hls/audio/video/v480 854x480 800 -an; hls_var $OUT/hls/audio/video/v720 1280x720 1800 -an
mkdir -p $OUT/hls/audio/audio
"$FF" -v error -y -f lavfi -i "sine=frequency=440:sample_rate=44100" -t "$DUR" -c:a aac -b:a 96k \
  -f hls -hls_time 2 -hls_playlist_type vod -hls_segment_filename "$OUT/hls/audio/audio/seg%03d.ts" "$OUT/hls/audio/audio/index.m3u8"
cat > $OUT/hls/audio/index.m3u8 <<M
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="English",LANGUAGE="en",DEFAULT=YES,AUTOSELECT=YES,URI="audio/index.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=854x480,AUDIO="aud"
video/v480/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1900000,RESOLUTION=1280x720,AUDIO="aud"
video/v720/index.m3u8
M
echo "[hls] aes-128 (key served openly at key.bin)"
mkdir -p $OUT/hls/aes; openssl rand 16 > $OUT/hls/aes/key.bin
printf 'key.bin\n%s\n%s\n' "$PWD/$OUT/hls/aes/key.bin" "$(openssl rand -hex 16)" > $OUT/hls/aes/keyinfo
hls_var $OUT/hls/aes 640x360 800 -hls_key_info_file "$OUT/hls/aes/keyinfo"; rm $OUT/hls/aes/keyinfo
echo "[hls] missing segment (server 404s seg002.ts)"; cp -R $OUT/hls/single $OUT/hls/missing
echo "[hls] byterange (EXT-X-BYTERANGE, one .ts file)"; mkdir -p $OUT/hls/byterange
"$FF" -v error -y "${SRC[@]}" -t "$DUR" -vf scale=640x360 "${ENC[@]}" -b:v 800k -f hls -hls_time 2 -hls_playlist_type vod \
  -hls_flags single_file -hls_segment_filename "$OUT/hls/byterange/stream.ts" "$OUT/hls/byterange/index.m3u8"

# dash <dir> <adaptation_sets> <ffmpeg map/encode flags...>   (fMP4 segments)
dash() { local d=$1 as=$2; shift 2; mkdir -p "$d"
  "$FF" -v error -y "${SRC[@]}" -t "$DUR" "$@" -g 50 -keyint_min 50 -sc_threshold 0 -pix_fmt yuv420p -c:v libx264 -preset veryfast -c:a aac -b:a 96k \
    -f dash -seg_duration 2 -use_template 1 -use_timeline 1 -init_seg_name 'init-$RepresentationID$.m4s' \
    -media_seg_name 'chunk-$RepresentationID$-$Number%05d$.m4s' -adaptation_sets "$as" "$d/manifest.mpd"; }
echo "[dash] single (video only)"; dash $OUT/dash/single "id=0,streams=v" -map 0:v -s:v:0 640x360 -b:v:0 800k
echo "[dash] audio (video + separate audio AdaptationSet)"; dash $OUT/dash/audio "id=0,streams=v id=1,streams=a" -map 0:v -map 1:a -s:v:0 640x360 -b:v:0 800k
echo "[dash] multi (3 video reps + audio)"
dash $OUT/dash/multi "id=0,streams=v id=1,streams=a" -map 0:v -map 0:v -map 0:v -map 1:a \
  -s:v:0 426x240 -b:v:0 300k -s:v:1 854x480 -b:v:1 800k -s:v:2 1280x720 -b:v:2 1800k

echo "[tls] self-signed cert"
SAN="DNS:localhost,IP:127.0.0.1"; LAN=${LAN_IP:-$(ipconfig getifaddr en0 2>/dev/null || true)}; [ -n "$LAN" ] && SAN="$SAN,IP:$LAN"
openssl req -x509 -newkey rsa:2048 -nodes -keyout $OUT/tls/key.pem -out $OUT/tls/cert.pem -days 825 \
  -subj "/CN=trawl-test" -addext "subjectAltName=$SAN" 2>/dev/null
echo "done: $(find $OUT -type f | wc -l | tr -d ' ') files in $OUT/"
