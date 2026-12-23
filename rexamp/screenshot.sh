FLAVOR=com.jdan.rexamp.player COLS=80 ROWS=20

# Makes one noisy track, then cuts it into a playlist of invented songs.
setup() {
  local real base=$DEMO/base.mp3 n=0
  real=$(command -v ffmpeg)
  "$real" -v error -f lavfi -i "anoisesrc=color=pink:amplitude=1:duration=330" \
    -f lavfi -i "aevalsrc='0.3*sin(2*PI*55*t)*exp(-4*mod(t\,0.5))+0.1*sin(2*PI*440*t)+0.06*sin(2*PI*1760*t)':d=330" \
    -filter_complex "[0]tremolo=f=4:d=0.7[n];[n][1]amix=2:normalize=0,volume=4,alimiter,pan=stereo|c0=c0|c1=c0" -b:a 192k "$base"
  mkdir "$DEMO/music"
  while IFS='|' read -r seconds artist title; do
    n=$((n + 1))
    "$real" -v error -nostdin -i "$base" -t "$seconds" -c copy \
      -metadata artist="$artist" -metadata title="$title" "$DEMO/music/$n.mp3"
  done <<'SONGS'
214|The Null Pointers|Segfault Serenade
187|Cursor & The Blinks|Insert Mode
251|Pane Relief|Split Right
203|The Null Pointers|Dangling Reference
305|DJ Scrollback|64 Megabytes
176|Tabitha Stop|Four Spaces
229|Pane Relief|Detach Me Gently
SONGS

  # Plays silently: the same ffmpeg command, without the speakers.
  cat > "$DEMO/bin/ffmpeg" <<SHIM
#!/bin/bash
args=(-re)
for arg in "\$@"; do [ "\$arg" = audiotoolbox ] && arg=null; args+=("\$arg"); done
exec "$real" "\${args[@]}"
SHIM
  chmod +x "$DEMO/bin/ffmpeg"
  echo "{\"path\":\"$DEMO/music\"}"
}

pose() {
  sleep 1
  call play_track '{"index":3}'
  call seek '{"seconds":83}'
  sleep 2
}
