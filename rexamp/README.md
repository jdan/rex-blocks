# Rexamp

A Rex block that plays music, inspired by Winamp. It has a live spectrum analyzer, a scrolling title, and a playlist. Its flavor is `com.jdan.rexamp.player`.

```text
 ════════════════════════ REXAMP ════════════════════════
  ▶ █▀█ ▀▀█ ▄ ▀▀█ █▀█       2. Artist - Song Title
    █ █ █▀▀ ▄ ▀▀█ ▀▀█       320 kbps  44 kHz  stereo
    ▀▀▀ ▀▀▀   ▀▀▀ ▀▀▀       VOL ━━━━━━━━━━━━━━────── 70%
  ▄▄ ▆▆ ▂▂ ▁▁          ▂▂ ▄▄ ▁▁    ▃▃ ▂▂
  ██ ██ ██ ██ ▅▅ ▃▃ ▄▄ ██ ██ ██ ▆▆ ██ ██ ▅▅ ▄▄ ▆▆ ▃▃ ▂▂
 ━━━━━━━━━━━━━━━━━━━━━━   ───────────────────────────────
  |◀   ▶   ‖   ■   ▶|   ● SHUFFLE  ● REPEAT
```

## Install

Rexamp needs macOS and ffmpeg (`brew install ffmpeg`). Then follow the [install steps](../README.md#install).

## Open

```sh
rex block new com.jdan.rexamp.player '{"path":"~/Downloads"}'
```

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `path` | string | `~/Music` | The folder to look for music in, including its subfolders. |
| `min_seconds` | number | `60` | Leave out tracks shorter than this. |

It finds mp3, m4a, flac, ogg, and wav files, and leaves out files under 1 MB. The playlist is read when the block opens.

## Keys

| Key | Action |
| --- | --- |
| `space`, `c` | Pause or play |
| `x` | Play |
| `v` | Stop |
| `z`, `b` | Previous or next track |
| `←`, `→` | Move 5 seconds back or forward |
| `+`, `-` | Volume |
| `↑`, `↓`, `pageup`, `pagedown` | Move through the playlist |
| `enter` | Play the selected track |
| `s`, `r` | Turn shuffle or repeat on or off |
| `t` | Show the time elapsed or remaining |
| `q` | Close the block |

The mouse works too: click the buttons, drag the position and volume bars, scroll the playlist, and click a selected track to play it.

## Methods

| Method | Arguments | Description |
| --- | --- | --- |
| `play_pause` | none | Pause the music, or start it again. |
| `stop` | none | Stop and go back to the start of the track. |
| `next`, `previous` | none | Change the track. |
| `play_track` | `index` (integer) | Play a track by its number in the playlist. |
| `seek` | `seconds` (number) | Move to a position in the track. |
| `set_volume` | `volume` (number) | Set the volume, from 0 to 100. |
| `status` | none | Get the current track, position, and settings. |

```sh
rex block call -b BLOCK play_track '{"index":3}'
rex block call -b BLOCK status
```

The methods without arguments, except `status`, are also actions, such as "Rexamp: Play or Pause".

The track, position, volume, and settings are saved. Music never starts by itself: a block that was playing when Rex restarted comes back paused at the same place.

## How it works

One ffmpeg process plays the track and writes its spectrum to the block 20 times a second. Pausing and seeking stop ffmpeg and start it again at the new position.
