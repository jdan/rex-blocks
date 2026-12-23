-- Kanban: a board block that reads and writes a Markdown file. See README.md.
--
-- The file is the only copy of the board. Parsing keeps every line, so writing
-- changes just the cards that were edited. Each edit re-reads the file first,
-- so changes made in an editor aren't overwritten.

local STARTER = "# Board\n\n## Todo\n\n## Doing\n\n## Done\n"
local MIN_WIDTH, MAX_WIDTH, CARD_LINES, UNDO_LIMIT = 22, 44, 4, 50

local function style(light, dark, more)
  local fields = more or {}
  fields.fg = { light = light, dark = dark }
  return rex.tui.style(fields)
end
local CARD     = { light = "#e9ebf0", dark = "#2a2e38" }
local SELECTED = { light = "#cfe0ff", dark = "#3a4a6e" }
local S = {
  title    = style("#1f2430", "#f0f2f8", { bold = true }),
  dim      = style("#7a8194", "#7d8598"),
  error    = style("#b3261e", "#ff7b72"),
  heading  = style("#4a5166", "#aab2c8", { bold = true }),
  active   = style("#1a56c4", "#7fb0ff", { bold = true }),
  drop     = style("#b26a00", "#ffc857", { bold = true }),
  card     = style("#1f2430", "#e4e7ef", { bg = CARD }),
  done     = style("#7a8194", "#8b93a7", { bg = CARD, strikethrough = true }),
  edge     = style("#a9b0c0", "#565e73", { bg = CARD }),
  selected = style("#0d1b3d", "#ffffff", { bg = SELECTED, bold = true }),
  sel_done = style("#4a5166", "#c0c8dc", { bg = SELECTED, strikethrough = true }),
  sel_edge = style("#1a56c4", "#7fb0ff", { bg = SELECTED }),
}

local function clamp(n, low, high) return math.max(low, math.min(high, n)) end
local function trim(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end
local function one_line(text) return trim((text:gsub("%s*[\r\n]+%s*", " "))) end

-- Markdown ------------------------------------------------------------------

-- A board is { preface = lines, columns = { { heading, name, items } } }.
-- An item is a card, { lines, text, done }, or any other line, { raw }.
-- `done` is nil for a list item with no checkbox.

local function read_card(card)
  local line = card.lines[1]:gsub("\r$", "")
  local mark, text = line:match("^[-*+]%s+%[([ xX])%]%s*(.*)$")
  card.done = nil
  if mark then card.done = mark ~= " " else text = line:match("^[-*+]%s+(.*)$") end
  card.text = trim(text)
  return card
end

local function parse(content)
  local board = { preface = {}, columns = {}, eol = content:find("\r\n", 1, true) and "\r" or "" }
  local column, card, fence, closed
  local number, front = 0, false
  for raw in (content .. "\n"):gmatch("(.-)\n") do
    number = number + 1
    local line = raw:gsub("\r$", "")
    local was_fenced = fence
    local marker = line:match("^%s*(```)") or line:match("^%s*(~~~)")
    if marker and not fence then fence = marker elseif marker == fence then fence = nil end
    if number == 1 and line == "---" then front = true
    elseif front and line == "---" then front = "last" end

    local plain = not (was_fenced or fence or front)
    local name = plain and line:match("^##%s+(.-)%s*#*%s*$")
    local is_card = plain and line:match("^[-*+]%s+%S") and not line:match("^[-*%s]+$")
    if name then
      column = { heading = raw, name = name, items = {} }
      board.columns[#board.columns + 1] = column
      card, closed = nil, false
    elseif not column then
      board.preface[#board.preface + 1] = raw
      board.title = board.title or (plain and line:match("^#%s+(.-)%s*$")) or nil
    elseif is_card and not closed then
      card = read_card{ lines = { raw } }
      column.items[#column.items + 1] = card
    else
      local items = column.items
      local follows = items[#items] == card
      if card and line:match("^%s+%S") then
        -- Indented lines belong to the card, with any blank lines before them.
        local at = #items
        while items[at] ~= card do at = at - 1 end
        while #items > at do card.lines[#card.lines + 1] = table.remove(items, at + 1).raw end
        card.lines[#card.lines + 1] = raw
      elseif card and follows and line:match("^[^%s#%%`~*_-]") then
        card.lines[#card.lines + 1] = raw
      else
        items[#items + 1] = { raw = raw }
        if line:match("%S") then card = nil end
        if plain and line:match("^#%s") then closed = true end
      end
    end
    if front == "last" then front = false end
  end
  return board
end

local function serialize(board)
  local out = {}
  for _, line in ipairs(board.preface) do out[#out + 1] = line end
  for _, column in ipairs(board.columns) do
    out[#out + 1] = column.heading
    for _, item in ipairs(column.items) do
      for _, line in ipairs(item.lines or { item.raw }) do out[#out + 1] = line end
    end
  end
  if board.eol ~= "" then
    -- Blank lines may have moved to or from the end of the file, which is the
    -- only line with no line ending.
    for i = 1, #out - 1 do if out[i] == "" then out[i] = board.eol end end
    if out[#out] == board.eol then out[#out] = "" end
  end
  return table.concat(out, "\n")
end

local function cards_of(column)
  local cards, places = {}, {}
  for place, item in ipairs(column and column.items or {}) do
    if item.lines then cards[#cards + 1] = item places[#places + 1] = place end
  end
  return cards, places
end

local function insert_card(board, column, card, position)
  local items = column.items
  local _, places = cards_of(column)
  if #places > 0 then
    position = clamp(position or #places + 1, 1, #places + 1)
    return table.insert(items, places[position] or places[#places] + 1, card)
  end
  -- An empty column: keep one blank line on each side of the card.
  local blank = function(item) return item and not item.raw:match("%S") end
  if not blank(items[1]) then table.insert(items, 1, { raw = board.eol }) end
  table.insert(items, 2, card)
  if not blank(items[3]) then
    -- The last line of the file has no line ending of its own.
    table.insert(items, 3, { raw = items[3] and board.eol or "" })
  end
end

local function remove_card(column, card)
  for place, item in ipairs(column.items) do
    if item == card then return table.remove(column.items, place) end
  end
end

local function set_text(card, text, eol)
  local line = card.lines[1]
  local prefix = line:match("^([-*+]%s+%[[ xX]%])") or line:match("^([-*+])")
  card.lines[1] = prefix .. " " .. text .. eol
  read_card(card)
end

local function set_done(card, done)
  local mark = done and "[x]" or "[ ]"
  if card.done == nil then
    card.lines[1] = card.lines[1]:gsub("^([-*+]%s+)", "%1" .. mark .. " ", 1)
  else
    card.lines[1] = card.lines[1]:gsub("%[[ xX]%]", mark, 1)
  end
  read_card(card)
end

local FINISHED = { done = true, complete = true, completed = true, finished = true }
local function finishes(column) return FINISHED[(column.name:lower():gsub("[^%a]", ""))] or false end

local function move_card(board, from, card, to, position)
  remove_card(from, card)
  insert_card(board, to, card, position)
  if from ~= to and card.done ~= nil and finishes(from) ~= finishes(to) then
    set_done(card, finishes(to))
  end
end

local function add_column(board, name)
  local column = { heading = "## " .. name .. board.eol, name = name, items = { { raw = board.eol } } }
  local last = board.columns[#board.columns]
  if last then
    -- Text after the last card, such as Obsidian's settings, stays at the end.
    local _, places = cards_of(last)
    local tail, has_text = {}, false
    for place = (places[#places] or 0) + 1, #last.items do
      tail[#tail + 1] = last.items[place]
      has_text = has_text or last.items[place].raw:match("%S") ~= nil
    end
    if has_text then
      for _ = 1, #tail do table.remove(last.items) end
      column.items = tail
      if tail[1].raw:match("%S") then table.insert(tail, 1, { raw = board.eol }) end
      last.items[#last.items + 1] = { raw = board.eol }
    else
      local final = last.items[#last.items]
      if not final or final.lines then last.items[#last.items + 1] = { raw = board.eol }
      else final.raw = board.eol end
      column.items = { { raw = "" } }
    end
  else
    local preface = board.preface
    if #preface > 0 and preface[#preface]:match("%S") then preface[#preface + 1] = board.eol end
    column.items = { { raw = "" } }
  end
  board.columns[#board.columns + 1] = column
end

-- File ----------------------------------------------------------------------

local function read_file(path)
  local file, err = io.open(path, "rb")
  if not file then
    if tostring(err):find("no such file", 1, true) then return nil end
    return nil, tostring(err)
  end
  local content = file:read("*a")
  file:close()
  if not content then return nil, "Can't read " .. path end
  return content
end

local function say(self, message, failed)
  self.cache.message, self.cache.failed = message, failed or false
  self:redraw()
end

local function key_of(card) return table.concat(card.lines, "\n") end

-- Remembers a card so it can be found again after the file is re-read.
local function target_of(self, column_index, row)
  local column = self.cache.board.columns[column_index]
  local card = cards_of(column)[row]
  return card and { key = key_of(card), name = column.name, column = column_index, row = row }
end

local function find_target(self, target)
  if not target then return end
  local best, distance
  for index, column in ipairs(self.cache.board.columns) do
    for row, card in ipairs(cards_of(column)) do
      if key_of(card) == target.key then
        local far = (column.name == target.name and 0 or 1000) + math.abs(row - target.row)
        if not best or far < distance then
          best, distance = { column = column, card = card, index = index, row = row }, far
        end
      end
    end
  end
  return best
end

local function select_card(self, column, row)
  local state, columns = self.state, self.cache.board.columns
  state.column = clamp(column, 1, math.max(1, #columns))
  state.row = clamp(row, 1, math.max(1, #cards_of(columns[state.column])))
  self:redraw()
end

local function selected(self) return target_of(self, self.state.column, self.state.row) end

-- Reads the file again if it changed. Returns false if it can't be read.
local function sync(self)
  local c = self.cache
  if c.bad_path then return false end
  local content, err = read_file(self.cache.path)
  if err then
    if not c.unreadable then c.unreadable = true say(self, err, true) end
    return false
  end
  if c.unreadable then c.unreadable = false say(self, nil) end
  if content == c.content and c.board then return true end
  if not content then
    -- No file. Keep showing the board if there was one. The next edit writes it.
    c.content = nil
    c.board = c.board or parse(STARTER)
    say(self, "New file: it's created when you add a card")
    return true
  end
  local target = c.board and selected(self)
  if not c.content then c.message = nil end
  c.content, c.board = content, parse(content)
  local found = find_target(self, target)
  if found then select_card(self, found.index, found.row)
  else select_card(self, self.state.column, self.state.row) end
  return true
end

local function write(self, content)
  local c = self.cache
  local file, err = io.open(c.path, "wb")
  local ok = file
  if file then
    ok, err = file:write(content)
    local closed, close_err = file:close()
    if ok and closed == false then ok, err = nil, close_err end
  end
  if not ok then
    c.board, c.content = nil, nil
    sync(self) -- show what the file really holds
    say(self, "Can't save: " .. tostring(err), true)
    return false
  end
  c.content = content
  return true
end

-- Runs change(board) on the current file and saves the result. `change`
-- returns the card to select, if any. Returns false if nothing was saved.
local function edit(self, change)
  local c = self.cache
  if not sync(self) then return false end
  local before = c.content
  local card = change(c.board)
  if card == false then return false end
  local after = serialize(c.board)
  if after == before then return true end
  if not write(self, after) then return false end
  c.undo[#c.undo + 1] = { before = before, after = after }
  if #c.undo > UNDO_LIMIT then table.remove(c.undo, 1) end
  c.message = nil
  local at, on = self.state.column, self.state.row
  for index, column in ipairs(c.board.columns) do
    for row, other in ipairs(cards_of(column)) do
      if other == card then at, on = index, row end
    end
  end
  select_card(self, at, on)
  return true
end

local function edit_card(self, target, change)
  if not target then return false end
  return edit(self, function(board)
    local found = find_target(self, target)
    if not found then
      say(self, "That card changed in the file, so nothing was done", true)
      return false
    end
    return change(board, found)
  end)
end

-- Actions -------------------------------------------------------------------

local function ask(self, title, text)
  local answer = self:input{ title = title, text = text }
  answer = answer and one_line(answer)
  return answer ~= "" and answer or nil
end

local function new_card(column, board, text)
  return read_card{ lines = { "- [" .. (finishes(column) and "x" or " ") .. "] " .. text .. board.eol } }
end

local function add(self)
  local column = self.cache.board.columns[self.state.column]
  if not column then return say(self, "Press C to add a column first") end
  local name, index = column.name, self.state.column
  local text = ask(self, "New card in " .. name)
  if not text then return end
  edit(self, function(board)
    local into = board.columns[index]
    if not into or into.name ~= name then
      into = nil
      for _, other in ipairs(board.columns) do if other.name == name then into = other end end
    end
    if not into then say(self, "The column " .. name .. " is gone", true) return false end
    local card = new_card(into, board, text)
    insert_card(board, into, card)
    return card
  end)
end

local function rename(self)
  local target = selected(self)
  if not target then return end
  local card = cards_of(self.cache.board.columns[target.column])[target.row]
  local text = ask(self, "Edit card", card.text)
  if not text then return end
  edit_card(self, target, function(board, found)
    set_text(found.card, text, board.eol)
    return found.card
  end)
end

local function delete(self)
  local done = edit_card(self, selected(self), function(_, found) remove_card(found.column, found.card) end)
  if done then say(self, "Deleted. Press u to undo") end
end

local function toggle(self)
  edit_card(self, selected(self), function(_, found)
    set_done(found.card, not found.card.done)
    return found.card
  end)
end

local function carry(step)
  return function(self)
    edit_card(self, selected(self), function(board, found)
      local to = board.columns[found.index + step]
      if not to then return false end
      move_card(board, found.column, found.card, to)
      return found.card
    end)
  end
end

local function shift(step)
  return function(self)
    edit_card(self, selected(self), function(board, found)
      local row = found.row + step
      if row < 1 or row > #cards_of(found.column) then return false end
      move_card(board, found.column, found.card, found.column, row)
      return found.card
    end)
  end
end

local function column_prompt(self)
  local name = ask(self, "New column")
  if not name then return end
  if edit(self, function(board) add_column(board, name) end) then
    select_card(self, #self.cache.board.columns, 1)
  end
end

local function undo(self)
  local c = self.cache
  if not sync(self) then return end
  local last = c.undo[#c.undo]
  if not last or not last.before then return say(self, "Nothing to undo") end
  if last.after ~= c.content then
    return say(self, "Can't undo: the file changed since then", true)
  end
  if not write(self, last.before) then return end
  table.remove(c.undo)
  c.board = parse(last.before)
  select_card(self, self.state.column, self.state.row)
  say(self, "Undone")
end

local function go(columns, rows)
  return function(self) select_card(self, self.state.column + columns, self.state.row + rows) end
end

-- Drawing -------------------------------------------------------------------

local function card_lines(card, width)
  local text = card.text ~= "" and card.text or "(empty)"
  if card.done then text = "✓ " .. text end
  local lines = rex.text.wrap(text, width)
  if #lines > CARD_LINES then
    lines[CARD_LINES] = rex.text.truncate(lines[CARD_LINES] .. " " .. lines[CARD_LINES + 1], width - 1) .. "…"
    for extra = #lines, CARD_LINES + 1, -1 do lines[extra] = nil end
  end
  if #card.lines > 1 then lines[#lines + 1] = "≡ notes" end
  return lines
end

local function draw_column(self, frame, index, x, y, width, height)
  local c, state = self.cache, self.state
  local column = c.board.columns[index]
  local cards = cards_of(column)
  local active = index == state.column
  local over = c.drag and c.drag.over
  local target = over and over.column == index
  local look = target and S.drop or active and S.active or S.heading

  local count = tostring(#cards)
  frame:print(x, y, look(rex.text.truncate(column.name, width - #count - 1, "…")))
  frame:print(x + width - #count, y, S.dim(count))
  frame:print(x, y + 1, look((active and "━" or "─"):rep(width)))
  y, height = y + 2, height - 2

  local wrapped = {}
  for row, card in ipairs(cards) do wrapped[row] = card_lines(card, width - 3) end

  -- Scroll just enough to show the selected card, keeping a row for "more".
  local room = height - 1
  local top = clamp(c.tops[index] or 1, 1, math.max(1, #cards))
  if active and #cards > 0 then
    top = math.min(top, state.row)
    local function used(from)
      local total = -1
      for row = from, state.row do total = total + #wrapped[row] + 1 end
      return total
    end
    while top < state.row and used(top) > room do top = top + 1 end
  end
  c.tops[index] = top

  local at, shown = y, top - 1
  for row = top, #cards do
    local lines = wrapped[row]
    if row > top and at + #lines > y + room then break end
    local card, chosen = cards[row], active and row == state.row
    local edge = chosen and S.sel_edge or S.edge
    local body = chosen and (card.done and S.sel_done or S.selected) or card.done and S.done or S.card
    for i, line in ipairs(lines) do
      if at + i - 1 >= y + room then break end
      frame:print(x, at + i - 1, edge("▌"))
      frame:print(x + 1, at + i - 1, edge((" "):rep(width - 1)))
      frame:print(x + 2, at + i - 1, body(line))
    end
    c.areas[#c.areas + 1] = { x = x, y = at, width = width, height = #lines, column = index, row = row }
    at, shown = at + #lines + 1, row
  end
  local more = {}
  if top > 1 then more[#more + 1] = "↑ " .. top - 1 end
  if shown < #cards then more[#more + 1] = "↓ " .. #cards - shown end
  if #more > 0 then frame:print(x, y + height - 1, S.dim(table.concat(more, "  "))) end
  if target then frame:print(x, y + height - 1, S.drop(rex.text.pad("▼ drop here", width))) end
end

local HELP = "a add  e edit  x done  d delete  ⇧←/→ move  ⇧↑/↓ reorder  u undo  C column  q close"

local function draw(self, frame)
  local c = self.cache
  c.areas, c.slots = {}, {}
  local width, height = frame.width, frame.height
  local board = c.board
  if width < 16 or height < 8 then return frame:print(1, 1, S.dim("Needs more room")) end
  if board then
    local file = c.path:match("[^/]+$") or c.path
    local title = board.title or file
    frame:print(2, 1, S.title(rex.text.truncate(title, width - 2, "…")))
    local left = rex.text.width(title) + 4
    if title ~= file and left + #file < width then frame:print(left, 1, S.dim(file)) end

    local count = #board.columns
    if count == 0 then
      frame:print(2, 3, S.dim(rex.text.truncate("No columns yet. Press C to add one.", width - 2)))
    else
      local visible = clamp(math.floor((width - 2 + 2) / (MIN_WIDTH + 2)), 1, count)
      local size = math.min(MAX_WIDTH, math.floor((width - 2 - (visible - 1) * 2) / visible))
      local column = self.state.column
      c.left = clamp(c.left or 1, math.max(1, column - visible + 1), column)
      c.left = clamp(c.left, 1, count - visible + 1)
      for slot = 0, visible - 1 do
        local x = 2 + slot * (size + 2)
        c.slots[#c.slots + 1] = { x = x, width = size, column = c.left + slot }
        draw_column(self, frame, c.left + slot, x, 3, size, height - 3)
      end
      if visible < count then
        local note = "columns " .. c.left .. "-" .. c.left + visible - 1 .. " of " .. count
        if left + #file + #note + 2 < width then frame:print(width - #note, 1, S.dim(note)) end
      end
    end
  end
  local look = c.message and c.failed and S.error or S.dim
  frame:print(2, height, look(rex.text.truncate(c.message or HELP, width - 2, "…")))
end

-- Mouse ---------------------------------------------------------------------

local function area_at(self, event)
  for _, area in ipairs(self.cache.areas or {}) do
    if event.x >= area.x and event.x < area.x + area.width
      and event.y >= area.y and event.y < area.y + area.height then return area end
  end
end

local function slot_at(self, event)
  for _, slot in ipairs(self.cache.slots or {}) do
    if event.x >= slot.x and event.x < slot.x + slot.width + 2 then return slot.column end
  end
end

-- Where a card dropped here would go: a column, and the card to go before.
local function drop_at(self, event)
  local column = slot_at(self, event)
  if not column then return end
  local before
  for _, area in ipairs(self.cache.areas) do
    if area.column == column and event.y < area.y + area.height / 2 then before = area.row break end
  end
  -- Below the last visible card, but above ones that are scrolled off.
  if not before then
    for _, area in ipairs(self.cache.areas) do
      if area.column == column and event.y < area.y + area.height + 1 then before = area.row + 1 end
    end
  end
  return { column = column, before = before }
end

local function drop(self, drag)
  local over = drag.over
  if not over then return self:redraw() end
  local name = self.cache.board.columns[over.column].name
  edit_card(self, drag.target, function(board, found)
    local to = board.columns[over.column]
    if not to or to.name ~= name then return false end
    local position = over.before
    if to == found.column then
      position = position or #cards_of(to) + 1
      if position > found.row then position = position - 1 end
      if position == found.row then return false end
    end
    move_card(board, found.column, found.card, to, position)
    return found.card
  end)
  self:redraw()
end

local function mouse(self, event)
  local c = self.cache
  if not c.board then return end
  if event.kind == "wheel" then
    local column = slot_at(self, event) or self.state.column
    if column == self.state.column then select_card(self, column, self.state.row + (event.dy or 0))
    else select_card(self, column, c.tops[column] or 1) end
  elseif event.kind == "press" and event.button == "left" then
    local area = area_at(self, event)
    if area then
      select_card(self, area.column, area.row)
      c.drag = { target = selected(self), x = event.x, y = event.y }
    else
      local column = slot_at(self, event)
      if column then select_card(self, column, 1) end
    end
  elseif event.kind == "move" and c.drag then
    if c.drag.over or event.x ~= c.drag.x or event.y ~= c.drag.y then
      c.drag.over = drop_at(self, event)
      self:redraw()
    end
  elseif event.kind == "release" and c.drag then
    local drag = c.drag
    c.drag = nil
    drop(self, drag)
  end
end

-- Methods -------------------------------------------------------------------

local function require_sync(self)
  if not sync(self) then error(self.cache.message or "can't read the file", 0) end
end

local function column_named(self, name)
  local names = {}
  for index, column in ipairs(self.cache.board.columns) do
    if column.name:lower() == name:lower() then return column, index end
    names[#names + 1] = column.name
  end
  error("there is no column " .. name .. ". The columns are: " .. table.concat(names, ", "), 0)
end

local function target_named(self, name, row)
  require_sync(self)
  local _, index = column_named(self, name)
  return target_of(self, index, row) or error("there is no card " .. row .. " in " .. name, 0)
end

local function check(self, saved)
  if not saved then error(self.cache.message or "nothing was saved", 0) end
  return { column = self.cache.board.columns[self.state.column].name, index = self.state.row }
end

local function describe(self)
  require_sync(self)
  local columns = {}
  for i, column in ipairs(self.cache.board.columns) do
    local cards = {}
    for row, card in ipairs(cards_of(column)) do
      local notes = {}
      for line = 2, #card.lines do notes[#notes + 1] = trim(card.lines[line]) end
      cards[row] = { text = card.text, done = card.done, notes = #notes > 0 and table.concat(notes, "\n") or nil }
    end
    columns[i] = { name = column.name, count = #cards, cards = #cards > 0 and cards or nil }
  end
  return { path = self.cache.path, title = self.cache.board.title, columns = columns }
end

local PLACE = { column = "string", index = "integer" }
local function place(more)
  local args = {}
  for name, kind in pairs(PLACE) do args[name] = kind end
  for name, kind in pairs(more or {}) do args[name] = kind end
  return args
end

return rex.block_type{
  name        = "com.jdan.kanban.board",
  title       = "Kanban",
  description = "A kanban board that reads and writes a Markdown file.",

  options = { path = "string" },

  create = function(self)
    self.state.column, self.state.row = self.state.column or 1, self.state.row or 1
    local c = self.cache
    c.undo, c.tops, c.areas, c.slots = {}, {}, {}, {}
    c.path = self.options.path:gsub("^~", os.getenv("HOME") or "~")
    if c.path:sub(1, 1) ~= "/" then
      -- The server's working directory isn't the caller's, so don't guess.
      c.bad_path = true
      return say(self, "Give the full path to the file, or start it with ~", true)
    end
    sync(self)
    if c.board then self:set_title(c.board.title or c.path:match("[^/]+$")) end
    self:every(1, function() if not c.drag then sync(self) end end)
  end,

  draw = draw,
  on   = { mouse = mouse },

  keys = {
    left = go(-1, 0), right = go(1, 0), up = go(0, -1), down = go(0, 1),
    h = go(-1, 0), l = go(1, 0), k = go(0, -1), j = go(0, 1),
    ["shift+left"] = carry(-1), ["shift+right"] = carry(1),
    ["shift+up"] = shift(-1), ["shift+down"] = shift(1),
    H = carry(-1), L = carry(1), K = shift(-1), J = shift(1),
    a = add, e = rename, enter = rename, x = toggle, space = toggle, d = delete,
    u = undo, C = column_prompt,
    q = function(self) self:close() end,
  },

  methods = {
    board = { description = "Get every column and card.", run = describe },
    add_card = {
      description = "Add a card to the end of a column. Without a column, it goes in the first one.",
      args = { text = "string", column = "string?" },
      run = function(self, args)
        require_sync(self)
        local text = one_line(args.text)
        if text == "" then error("the card needs some text", 0) end
        local first = self.cache.board.columns[1] or error("the board has no columns", 0)
        local name = args.column or first.name
        column_named(self, name)
        return check(self, edit(self, function(board)
          local column = column_named(self, name)
          local card = new_card(column, board, text)
          insert_card(board, column, card)
          return card
        end))
      end,
    },
    edit_card = {
      description = "Change a card's text.",
      args = place{ text = "string" },
      run = function(self, args)
        local text = one_line(args.text)
        if text == "" then error("the card needs some text", 0) end
        return check(self, edit_card(self, target_named(self, args.column, args.index), function(board, found)
          set_text(found.card, text, board.eol)
          return found.card
        end))
      end,
    },
    move_card = {
      description = "Move a card to another column, or to another position in its own. It goes to the end unless position is given.",
      args = place{ to = "string", position = "integer?" },
      run = function(self, args)
        local target = target_named(self, args.column, args.index)
        column_named(self, args.to)
        return check(self, edit_card(self, target, function(board, found)
          move_card(board, found.column, found.card, column_named(self, args.to), args.position)
          return found.card
        end))
      end,
    },
    set_done = {
      description = "Check or uncheck a card's checkbox.",
      args = place{ done = "boolean" },
      run = function(self, args)
        return check(self, edit_card(self, target_named(self, args.column, args.index), function(_, found)
          set_done(found.card, args.done)
          return found.card
        end))
      end,
    },
    delete_card = {
      description = "Delete a card and its notes.",
      args = place(),
      run = function(self, args)
        local target = target_named(self, args.column, args.index)
        if not edit_card(self, target, function(_, found) remove_card(found.column, found.card) end) then
          check(self, false)
        end
      end,
    },
  },
}
