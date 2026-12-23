-- Hello world block, as a Rex plugin written in Lua.
--
--   rex block new com.jdan.hello.hello '{"name":"Ada"}'
--   rex block call -b BLOCK set_name '{"name":"Grace"}'

local COLORS = { "cyan", "magenta", "yellow", "green", "blue" }

local greeting = {}
for i, color in ipairs(COLORS) do
  greeting[i] = rex.tui.style{ fg = color, bold = true }
end
local dim = rex.tui.style{ dim = true }

-- self.state is saved with the session, so the name and color survive restarts.
local function next_color(self)
  self.state.color = self.state.color % #COLORS + 1
  self:redraw()
end

return rex.block_type{
  name        = "com.jdan.hello.hello",
  title       = "Hello",
  description = "Shows a centered greeting.",

  options = { name = "string?" },

  -- Also runs when a saved block is restored, so keep what's already there.
  create = function(self)
    self.state.name  = self.state.name or self.options.name or "world"
    self.state.color = self.state.color or 1
  end,

  draw = function(self, frame)
    local lines = {
      { "Hello, " .. self.state.name .. "!", greeting[self.state.color] },
      { "" },
      { frame.width .. "x" .. frame.height, dim },
      { "space: color   q: quit", dim },
    }
    local top = math.max(0, math.floor((frame.height - #lines) / 2))
    for i, line in ipairs(lines) do
      local text, style = rex.text.truncate(line[1], frame.width), line[2]
      local x = math.floor((frame.width - rex.text.width(text)) / 2) + 1  -- cells count from 1
      frame:print(x, top + i, style and style(text) or text)
    end
  end,

  keys = {
    space = next_color,
    q     = function(self) self:close() end,
  },

  methods = {
    set_name = {
      description = "Change who the block greets.",
      args        = { name = "string" },
      run         = function(self, args)
        self.state.name = args.name
        self:redraw()
      end,
    },
    next_color = {
      title       = "Hello: Next Color",
      description = "Switch to the next greeting color.",
      run         = next_color,
    },
  },
}
