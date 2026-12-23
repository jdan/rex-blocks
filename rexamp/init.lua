-- Rexamp: a music player block inspired by Winamp. See README.md.
--
-- One ffmpeg process per playing track does two jobs: it plays the audio, and
-- it writes the spectrum to stdout, one byte per band, FPS times a second.
-- Audio output paces ffmpeg, so counting spectrum frames gives the position.
-- Pausing and seeking stop ffmpeg and start it again at the new position.

local BANDS, FPS = 32, 20
local MIN_KB = 1000 -- skip small files before probing them

local function style(fg, bg, bold) return rex.tui.style{ fg = fg, bg = bg, bold = bold } end

local PANEL, LCD, SELECT = "#2b2b45", "#000000", "#0000c6"
local S = {
  panel    = style("#8c8cb4", PANEL),
  title    = style("#ffffff", PANEL, true),
  gold     = style("#b8a05a", PANEL),
  button   = style("#1c1c2c", "#bdc6d6", true),
  on       = style("#00ff00", PANEL, true),
  off      = style("#62628a", PANEL),
  lcd      = style("#00e800", LCD),
  lcd_bold = style("#00ff00", LCD, true),
  lcd_dim  = style("#007800", LCD),
  error    = style("#ff5050", LCD),
  peak     = style("#a8a8b8", LCD),
  current  = style("#ffffff", LCD, true),
  selected = style("#00e800", SELECT),
  both     = style("#ffffff", SELECT, true),
}
-- Spectrum rows, bottom to top.
local HEAT = { style("#18a010", LCD), style("#94de21", LCD), style("#efb510", LCD), style("#ef3110", LCD) }
local BLOCKS = { "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" }

local DIGITS = {
  ["0"] = { "█▀█", "█ █", "▀▀▀" }, ["1"] = { " ▄█", "  █", "  ▀" },
  ["2"] = { "▀▀█", "█▀▀", "▀▀▀" }, ["3"] = { "▀▀█", " ▀█", "▀▀▀" },
  ["4"] = { "█ █", "▀▀█", "  ▀" }, ["5"] = { "█▀▀", "▀▀█", "▀▀▀" },
  ["6"] = { "█▀▀", "█▀█", "▀▀▀" }, ["7"] = { "▀▀█", "  █", "  ▀" },
  ["8"] = { "█▀█", "█▀█", "▀▀▀" }, ["9"] = { "█▀█", "▀▀█", "▀▀▀" },
  [":"] = { "▄", "▄", " " },       ["-"] = { "  ", "▀▀", "  " },
}

local function clamp(n, low, high) return math.max(low, math.min(high, n)) end

local function clock(seconds)
  seconds = math.floor(math.max(0, seconds))
  return string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- The server's PATH may not include Homebrew, so look there too.
local function find_program(name)
  local path = (os.getenv("PATH") or "") .. ":/opt/homebrew/bin:/usr/local/bin:/usr/bin"
  for dir in path:gmatch("[^:]+") do
    local file = io.open(dir .. "/" .. name, "r")
    if file then file:close() return dir .. "/" .. name end
  end
end

-- Playlist ------------------------------------------------------------------

local SCAN = [[
find "$1" -name '.*' -prune -o -type f \( -iname '*.mp3' -o -iname '*.m4a' \
  -o -iname '*.flac' -o -iname '*.ogg' -o -iname '*.wav' \) -size +"$2"k -print0 |
xargs -0 -n 1 -P 8 sh -c '
  json=$("$0" -v error -select_streams a:0 -of json -show_entries \
    format=filename,duration,bit_rate:format_tags=artist,title:stream=sample_rate,channels "$1" | tr -d "\n")
  printf "%s\n" "$json" # one short line each, so parallel results stay whole
' "$3"
]]

local function read_track(json)
  local ok, info = pcall(rex.json.decode, json)
  if not ok or type(info) ~= "table" or not info.format or not info.streams or not info.streams[1] then return end
  local format, stream, tags = info.format, info.streams[1], {}
  for key, value in pairs(format.tags or {}) do tags[key:lower()] = value end
  local name = tags.title
  if name and tags.artist then name = tags.artist .. " - " .. name end
  return {
    path     = format.filename,
    name     = name or format.filename:match("([^/]+)%.%w+$") or format.filename,
    seconds  = tonumber(format.duration) or 0,
    kbps     = math.floor((tonumber(format.bit_rate) or 0) / 1000 + 0.5),
    khz      = math.floor((tonumber(stream.sample_rate) or 0) / 1000),
    channels = stream.channels or 0,
  }
end

local function load_tracks(self)
  local c = self.cache
  local ffprobe = find_program("ffprobe")
  c.ffmpeg = find_program("ffmpeg")
  if not c.ffmpeg or not ffprobe then
    c.message, c.failed = "ffmpeg not found. Try: brew install ffmpeg", true
    return self:redraw()
  end
  local dir = (self.options.path or "~/Music"):gsub("^~", os.getenv("HOME") or "~")
  local result, err = rex.exec({ "sh", "-c", SCAN, "sh", dir, tostring(MIN_KB), ffprobe })
  local tracks = {}
  for json in (result and result.stdout or ""):gmatch("[^\n]+") do
    local track = read_track(json)
    if track and track.seconds >= (self.options.min_seconds or 60) then tracks[#tracks + 1] = track end
  end
  table.sort(tracks, function(a, b) return a.path < b.path end)
  c.tracks, c.current, c.selected = tracks, 1, 1
  for i, track in ipairs(tracks) do
    if track.path == self.state.path then c.current, c.selected, c.found = i, i, true end
  end
  if not c.found then self.state.position = 0 end
  c.failed  = #tracks == 0
  c.message = c.failed and (err or "No music found in " .. dir) or nil
  self:redraw()
end

-- Processes -----------------------------------------------------------------

-- Rex stops a command when the callback that started it returns, and waiting
-- inside one of a block's own callbacks holds up its keys and methods. So one
-- plugin-level timer starts the processes of every Rexamp block, and keeps
-- running until they have all exited.
local waiting, pumping = {}, false

local function pump()
  local active = {}
  while #waiting > 0 or #active > 0 do
    for _, job in ipairs(waiting) do
      if job.wanted() then
        local handle, err = rex.exec.start(job.command, {
          stdin = true, stdout = job.stdout, stderr = job.stderr,
        })
        job.handle = handle
        if handle then job.started(handle) else job.stderr(tostring(err)) end
        active[#active + 1] = job
      end
    end
    waiting = {}
    rex.sleep(0.05)
    local still = {}
    for _, job in ipairs(active) do
      if job.handle and job.handle:running() then
        still[#still + 1] = job
      else
        local ok, err = pcall(job.exited)
        if not ok then rex.log("error", "rexamp: " .. tostring(err)) end
      end
    end
    active = still
  end
  pumping = false
end

local function launch(job)
  waiting[#waiting + 1] = job
  if not pumping then
    pumping = true
    rex.after(0, pump)
  end
end

-- Playback ------------------------------------------------------------------

local function track_of(self) return self.cache.tracks[self.cache.current] end

local function gain(volume) return string.format("%.4f", (volume / 100) ^ 2) end

local function halt(self)
  local player = self.cache.player
  self.cache.player = nil -- first, so late output from the old process is ignored
  if player and player.handle then player.handle:kill() end
end

local function on_spectrum(self, player, data)
  local c = self.cache
  if c.player ~= player then return end
  player.buffer = player.buffer .. data
  local whole = math.floor(#player.buffer / BANDS)
  if whole == 0 then return end
  local last = player.buffer:sub((whole - 1) * BANDS + 1, whole * BANDS)
  player.buffer = player.buffer:sub(whole * BANDS + 1)
  player.frames = player.frames + whole
  self.state.position = player.start + player.frames / FPS
  for i = 1, BANDS do
    -- Bytes run from about 100 (quiet) to 230 (loud), lower for high bands.
    local level = clamp((last:byte(i) + i - 125) / 110, 0, 1) ^ 1.7
    c.levels[i] = math.max(level, (c.levels[i] or 0) - 0.12)
    c.peaks[i]  = math.max(level, (c.peaks[i] or 0) - 0.02)
  end
  self:redraw()
end

local track_ended -- defined below, because it calls skip

local function start(self, position)
  local c, track = self.cache, track_of(self)
  if not track or not c.ffmpeg then return end
  halt(self)
  position = clamp(position or 0, 0, math.max(0, track.seconds - 1))
  local player = { start = position, frames = 0, buffer = "", errors = "" }
  c.player, c.message, c.failed = player, nil, false
  self.state.path, self.state.position, self.state.status = track.path, position, "playing"
  local graph = table.concat{
    "[0:a:0]asplit[a][b];[a]volume=", gain(self.state.volume), "[out];",
    "[b]aformat=channel_layouts=mono,showfreqs=s=512x64:mode=bar:ascale=log:fscale=log",
    ":win_size=2048:rate=", FPS, ":colors=white,format=gray,scale=", BANDS, ":1:flags=area[v]",
  }
  local command = {
    c.ffmpeg, "-v", "error", "-nostats", "-ss", string.format("%.2f", position), "-i", track.path,
    "-filter_complex", graph, "-map", "[out]", "-f", "audiotoolbox", "-",
    "-map", "[v]", "-f", "rawvideo", "-flush_packets", "1", "pipe:1",
  }
  launch{
    command = command,
    wanted  = function() return c.player == player end,
    started = function(handle) player.handle = handle end,
    stdout  = function(data) on_spectrum(self, player, data) end,
    stderr  = function(data) player.errors = (player.errors .. data):sub(-500) end,
    exited  = function() if c.player == player then track_ended(self, player) end end,
  }
  self:redraw()
end

local function stop(self)
  halt(self)
  self.state.status, self.state.position = "stopped", 0
  self.cache.levels, self.cache.peaks = {}, {}
  self:redraw()
end

local function pause(self)
  if self.state.status ~= "playing" then return end
  halt(self)
  self.state.status = "paused"
  self:redraw()
end

local function play(self)
  if self.state.status ~= "playing" then start(self, self.state.position) end
end

local function toggle(self)
  if self.state.status == "playing" then pause(self) else play(self) end
end

local function play_index(self, index)
  if not self.cache.tracks[index] then return end
  self.cache.current, self.cache.selected = index, index
  start(self, 0)
end

-- Moves between tracks. While paused or stopped, it only changes the track.
local function skip(self, step)
  local c, count = self.cache, #self.cache.tracks
  if count == 0 then return end
  local index = (c.current - 1 + step) % count + 1
  if self.state.shuffle and count > 1 then
    index = (c.current - 1 + math.random(count - 1)) % count + 1
  end
  if self.state.status == "playing" then return play_index(self, index) end
  c.current, c.selected, self.state.path = index, index, c.tracks[index].path
  stop(self)
end

local function seek(self, position)
  local track = track_of(self)
  if not track then return end
  if self.state.status == "playing" then return start(self, position) end
  self.state.position = clamp(position, 0, math.max(0, track.seconds - 1))
  if self.state.status == "stopped" then self.state.status = "paused" end
  self:redraw()
end

local function set_volume(self, volume)
  self.state.volume = clamp(math.floor(volume + 0.5), 0, 100)
  local player = self.cache.player
  if player and player.handle then
    player.handle:write("cvolume -1 volume " .. gain(self.state.volume) .. "\n")
  end
  self:redraw()
end

function track_ended(self, player)
  local c = self.cache
  c.player = nil
  if player.frames == 0 then
    self.state.status = "stopped"
    c.message, c.failed = player.errors:match("[^\n]+") or "ffmpeg could not play this file", true
    return self:redraw()
  end
  local last = c.current == #c.tracks and not self.state.shuffle
  if last and not self.state.loop then return stop(self) end
  skip(self, 1)
end

local function select_row(self, index)
  self.cache.selected = clamp(index, 1, math.max(1, #self.cache.tracks))
  self:redraw()
end

local function flip(name)
  return function(self) self.state[name] = not self.state[name] self:redraw() end
end

-- Drawing -------------------------------------------------------------------

local function bar_title(frame, x, y, width, text)
  local side = math.max(0, math.floor((width - #text - 4) / 2))
  frame:print(x, y, S.panel((" "):rep(width)))
  frame:print(x + 1, y, S.gold(("═"):rep(side)))
  frame:print(x + side + 2, y, S.title(text))
  frame:print(x + side + #text + 3, y, S.gold(("═"):rep(width - side - #text - 4)))
end

-- Scrolls text that is too wide, one character at a time.
local function marquee(self, text, width)
  if rex.text.width(text) <= width then return text end
  local loop, chars = text .. "  ***  ", {}
  for char in (loop):gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = char end
  local offset, out = math.floor(self.state.position * 3) % #chars, {}
  for i = 1, width do out[i] = chars[(offset + i - 1) % #chars + 1] end
  return rex.text.truncate(table.concat(out), width)
end

local function draw_info(self, frame, x, y, width)
  local state, track = self.state, track_of(self)
  local position = self.cache.drag or state.position
  local time = clock(position)
  if state.remaining and track then time = "-" .. clock(track.seconds - position) end
  local icon = ({ playing = "▶", paused = "‖", stopped = "■" })[state.status]
  frame:print(x + 1, y, S.lcd_bold(icon))
  local at = x + 3
  for char in time:gmatch(".") do
    for row = 1, 3 do frame:print(at, y + row - 1, S.lcd_bold(DIGITS[char][row])) end
    at = at + rex.text.width(DIGITS[char][1]) + 1
  end

  local left, room = x + 27, width - 28
  if room < 8 then return end
  local c = self.cache
  if c.message then
    frame:print(left, y, (c.failed and S.error or S.lcd)(rex.text.truncate(c.message, room)))
  elseif track then
    frame:print(left, y, S.lcd(marquee(self, c.current .. ". " .. track.name, room)))
    local detail = string.format("%d kbps  %d kHz  %s", track.kbps, track.khz, track.channels == 1 and "mono" or "stereo")
    frame:print(left, y + 1, S.lcd_dim(rex.text.truncate(detail, room)))
  end
  local size = math.min(20, room - 9)
  if size < 4 then return end
  local fill = math.floor(state.volume / 100 * size + 0.5)
  frame:print(left, y + 2, S.lcd_dim("VOL "))
  frame:print(left + 4, y + 2, S.lcd(("━"):rep(fill)))
  frame:print(left + 4 + fill, y + 2, S.lcd_dim(("─"):rep(size - fill)))
  frame:print(left + 5 + size, y + 2, S.lcd(state.volume .. "%"))
  c.volume_bar = { x = left + 4, y = y + 2, size = size }
end

local function draw_spectrum(self, frame, x, y, width, height)
  local count = math.floor((width + 1) / 3)
  for row = 1, height do
    local bars, floor = {}, height - row
    for i = 1, count do
      local band = math.floor((i - 1) * BANDS / count) + 1
      local fill = clamp(math.floor((self.cache.levels[band] or 0) * height * 8 + 0.5) - floor * 8, 0, 8)
      local peak = math.floor((self.cache.peaks[band] or 0) * height * 0.99)
      bars[i] = (BLOCKS[fill] or " "):rep(2)
      if fill == 0 and peak == floor and (self.cache.peaks[band] or 0) > 0.02 then
        frame:print(x + (i - 1) * 3, y + row - 1, S.peak("▁▁"))
      elseif fill > 0 then
        frame:print(x + (i - 1) * 3, y + row - 1, HEAT[math.min(#HEAT, floor + 1)](bars[i]))
      end
    end
  end
end

local function draw_seek(self, frame, x, y, width)
  local track = track_of(self)
  local ratio = track and track.seconds > 0 and (self.cache.drag or self.state.position) / track.seconds or 0
  local knob = math.floor(clamp(ratio, 0, 1) * (width - 3) + 0.5)
  frame:print(x, y, S.gold(("━"):rep(knob)))
  frame:print(x + knob, y, S.button("   "))
  frame:print(x + knob + 3, y, S.off(("─"):rep(width - knob - 3)))
  self.cache.seek_bar = { x = x, y = y, size = width }
end

local BUTTONS = {
  { " |◀ ", function(self) skip(self, -1) end },
  { " ▶ ", play },
  { " ‖ ", toggle },
  { " ■ ", stop },
  { " ▶| ", function(self) skip(self, 1) end },
}

local function draw_buttons(self, frame, x, y, width)
  local hits, at = {}, x
  for _, button in ipairs(BUTTONS) do
    local size = rex.text.width(button[1])
    frame:print(at, y, S.button(button[1]))
    hits[#hits + 1] = { x = at, y = y, size = size, run = button[2] }
    at = at + size + 1
  end
  for _, toggle_button in ipairs{ { "SHUFFLE", "shuffle" }, { "REPEAT", "loop" } } do
    local label, name = toggle_button[1], toggle_button[2]
    if at + #label + 3 <= x + width then
      frame:print(at + 1, y, (self.state[name] and S.on or S.off)("● " .. label))
      hits[#hits + 1] = { x = at + 1, y = y, size = #label + 2, run = flip(name) }
      at = at + #label + 4
    end
  end
  self.cache.hits = hits
end

local function draw_playlist(self, frame, x, y, width, height)
  local c = self.cache
  -- Scroll just enough to keep the selected track on the screen.
  c.top = clamp(c.top or 1, math.max(1, c.selected - height + 1), c.selected)
  c.top = clamp(c.top, 1, math.max(1, #c.tracks - height + 1))
  for row = 0, height - 1 do
    local index = c.top + row
    local track = c.tracks[index]
    if not track then break end
    local look = S.lcd
    if index == c.selected and index == c.current then look = S.both
    elseif index == c.selected then look = S.selected
    elseif index == c.current then look = S.current end
    local time = clock(track.seconds)
    local name = rex.text.truncate(index .. ". " .. track.name, width - #time - 3)
    frame:print(x, y + row, look(" " .. rex.text.pad(name, width - #time - 2) .. time .. " "))
  end
  c.list = { x = x, y = y, size = width, height = height }
end

local function draw(self, frame)
  local c = self.cache
  frame:fill(S.panel)
  c.hits, c.seek_bar, c.volume_bar, c.list = {}, nil, nil, nil
  local width = math.min(frame.width, 90)
  local height = frame.height
  if width < 28 or height < 7 then
    return frame:print(1, 1, S.title("Rexamp needs more room"))
  end
  local x = math.floor((frame.width - width) / 2) + 1
  local inside = width - 2
  local spectrum = height >= 20 and 4 or height >= 14 and 2 or 0
  for row = 2, 4 + spectrum do frame:print(x + 1, row, S.lcd((" "):rep(inside))) end

  bar_title(frame, x, 1, width, "REXAMP")
  draw_info(self, frame, x + 1, 2, inside)
  if spectrum > 0 then draw_spectrum(self, frame, x + 2, 5, inside - 2, spectrum) end
  draw_seek(self, frame, x + 1, 5 + spectrum, inside)
  draw_buttons(self, frame, x + 1, 6 + spectrum, inside)

  local top = 7 + spectrum
  local rows = height - top - 1
  if rows >= 1 then
    bar_title(frame, x, top, width, "PLAYLIST")
    for row = 1, rows do frame:print(x + 1, top + row, S.lcd((" "):rep(inside))) end
    draw_playlist(self, frame, x + 1, top + 1, inside, rows)
    local total = 0
    for _, track in ipairs(c.tracks) do total = total + track.seconds end
    local help = "space pause  ↵ play  z/b skip  ←/→ seek  +/- volume"
    frame:print(x + 1, height, S.panel(rex.text.truncate(help, inside - 18)))
    local summary = #c.tracks .. " tracks " .. clock(total)
    frame:print(x + width - 1 - #summary, height, S.panel(summary))
  end
end

-- Input ---------------------------------------------------------------------

local function inside(area, event)
  return area and event.y == area.y and event.x >= area.x and event.x < area.x + area.size
end

local function along(bar, event)
  return clamp((event.x - bar.x) / math.max(1, bar.size - 1), 0, 1)
end

local function mouse(self, event)
  local c = self.cache
  if event.kind == "wheel" then return select_row(self, c.selected + (event.dy or 0)) end
  local track = track_of(self)
  if event.kind == "press" and event.button == "left" then
    for _, hit in ipairs(c.hits or {}) do
      if inside(hit, event) then return hit.run(self) end
    end
    if inside(c.volume_bar, event) then
      c.volume_drag = true
      return set_volume(self, along(c.volume_bar, event) * 100)
    elseif track and inside(c.seek_bar, event) then
      c.drag = along(c.seek_bar, event) * track.seconds
      return self:redraw()
    end
    local list = c.list
    if list and event.x >= list.x and event.x < list.x + list.size
      and event.y >= list.y and event.y < list.y + list.height then
      local index = c.top + event.y - list.y
      -- A second click on the selected track plays it.
      if index == c.selected then play_index(self, index) elseif c.tracks[index] then select_row(self, index) end
    end
  elseif event.kind == "move" and c.volume_drag and c.volume_bar then
    set_volume(self, along(c.volume_bar, event) * 100)
  elseif event.kind == "move" and c.drag and track and c.seek_bar then
    c.drag = along(c.seek_bar, event) * track.seconds
    self:redraw()
  elseif event.kind == "release" then
    local position = c.drag
    c.drag, c.volume_drag = nil, nil
    if position then seek(self, position) end
  end
end

local function by(fn, ...)
  local args = { ... }
  return function(self) return fn(self, unpack(args)) end
end
local function seek_by(step) return function(self) seek(self, self.state.position + step) end end
local function volume_by(step) return function(self) set_volume(self, self.state.volume + step) end end
local function select_by(step) return function(self) select_row(self, self.cache.selected + step) end end

local function status(self)
  local track = track_of(self)
  return {
    status   = self.state.status,
    track    = track and track.name,
    index    = track and self.cache.current,
    tracks   = #self.cache.tracks,
    position = math.floor(self.state.position),
    duration = track and math.floor(track.seconds),
    volume   = self.state.volume,
    shuffle  = self.state.shuffle,
    ["repeat"] = self.state.loop,
  }
end

return rex.block_type{
  name        = "com.jdan.rexamp.player",
  title       = "Rexamp",
  description = "A music player with a spectrum analyzer and a playlist, inspired by Winamp.",

  options = { path = "string?", min_seconds = "number?" },

  -- Also runs when a saved block is restored. Music never starts by itself:
  -- a block that was playing comes back paused at the same place.
  create = function(self)
    local state = self.state
    state.volume    = state.volume or 70
    state.position  = state.position or 0
    state.shuffle   = state.shuffle or false
    state.loop      = state.loop or false
    state.remaining = state.remaining or false
    state.status    = state.position > 0 and "paused" or "stopped"
    local c = self.cache
    c.tracks, c.current, c.selected, c.levels, c.peaks = {}, 1, 1, {}, {}
    c.message = "Loading music..."
    math.randomseed(os.time())
    self:after(0, function() load_tracks(self) end)
  end,

  close = halt,
  draw  = draw,
  on    = { mouse = mouse },

  keys = {
    space = toggle,
    enter = function(self) play_index(self, self.cache.selected) end,
    z = by(skip, -1), x = play, c = toggle, v = stop, b = by(skip, 1), -- as in Winamp
    left = seek_by(-5), right = seek_by(5),
    up = select_by(-1), down = select_by(1), pageup = select_by(-10), pagedown = select_by(10),
    ["+"] = volume_by(5), ["="] = volume_by(5), ["-"] = volume_by(-5),
    s = flip("shuffle"), r = flip("loop"), t = flip("remaining"),
    q = function(self) self:close() end,
  },

  methods = {
    play_pause = { title = "Rexamp: Play or Pause", description = "Pause the music, or start it again.", run = toggle },
    stop       = { title = "Rexamp: Stop", description = "Stop and go back to the start of the track.", run = stop },
    next       = { title = "Rexamp: Next Track", description = "Go to the next track.", run = by(skip, 1) },
    previous   = { title = "Rexamp: Previous Track", description = "Go to the previous track.", run = by(skip, -1) },
    play_track = {
      description = "Play a track by its number in the playlist.",
      args = { index = "integer" },
      run  = function(self, args)
        if not self.cache.tracks[args.index] then error("there is no track " .. args.index, 0) end
        play_index(self, args.index)
      end,
    },
    seek = {
      description = "Move to a position in the track, in seconds.",
      args = { seconds = "number" },
      run  = function(self, args) seek(self, args.seconds) end,
    },
    set_volume = {
      description = "Set the volume, from 0 to 100.",
      args = { volume = "number" },
      run  = function(self, args) set_volume(self, args.volume) end,
    },
    status = { description = "Get the current track, position, and settings.", run = status },
  },
}
