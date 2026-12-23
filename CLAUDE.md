# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Custom block types for [Rex](https://www.superlogical.com/rex/docs), a terminal multiplexer, written as Lua plugins. There is no build step, linter, or test suite. The repository is public, at `jdan/rex-blocks`.

## Structure

Each plugin is a folder with an `init.lua` that returns `rex.block_type{...}`; `hello/` is the template, and `rexamp/` is a fuller example with mouse input, streaming processes, and saved state. `kanban/` shows text prompts, drag and drop, and safe file editing. Each folder has a `README.md` that documents the block's options, keys, and methods; keep it in step with `init.lua`, and list new blocks in the root `README.md`. To install one, symlink the folder into `~/.config/rex/` and declare it in `~/.config/rex/init.lua` with `rex.plugin{ name = "hello", module = "hello" }`.

## Commands

```sh
rex config check                                         # validate init.lua and plugin entries
rex config reload                                        # load new or changed rex.plugin entries
rex api call server.plugin_restart '{"name":"hello"}'    # load edits to a plugin's Lua (not automatic)
rex server status                                        # is the plugin running?
rex server logs                                          # plugin warnings, errors, and rex.log output
rex block new -b "$REX_BLOCK" com.jdan.hello.hello '{"name":"Ada"}'
rex capture -b BLOCK                                     # read its screen (--format vt includes colors)
rex send -b BLOCK ' '                                    # send it a key
rex block call -b BLOCK set_name '{"name":"Grace"}'      # call one of its methods
rex focus "$REX_BLOCK"                                   # return focus; new blocks take it
```

To experiment without touching the user's sessions, run a separate server with `rex server run --listen unix://DIR/s.sock --state-dir DIR/state --config DIR/init.lua` and set `REX_SERVER` to that socket. With no app attached, a block first draws after `rex block call -b BLOCK resize '{"columns":60,"rows":12}'`.

## Screenshots

Every block's `README.md` shows a `screenshot.png` right after its introduction. For a new block, or after changing how one looks:

1. Write `BLOCK/screenshot.sh`, which sets the scene. `tools/screenshot` explains the format, and `kanban/screenshot.sh` is a short example.
2. Run `tools/screenshot BLOCK`. With no arguments it redoes every block. It uses a temporary Rex server, so the user's sessions aren't affected.
3. Look at the image before using it. Check for cut-off text, wrong colors, and large empty areas, and adjust `COLS`, `ROWS`, or the scene.
4. Add it to the README with alt text that describes what it shows.

Use invented demo data only. This repository is public, so never show the user's own files, music, or paths. Scenes must not make sound: `rexamp/screenshot.sh` puts a silent `ffmpeg` in `$DEMO/bin`.

`tools/screenshot.html` draws block and line characters as shapes. If a new block uses one that looks wrong, add it to `shape()`.

## Plugin API (undocumented)

`rex.plugin` and `rex.block_type` are not in the public docs. These notes come from probing Rex 1.1.0-preview.2 and may change.

- `rex.block_type` accepts `name`, `title`, `description`, `options`, `create`, `close`, `draw`, `keys`, `on`, `methods`, and `events`. Unknown fields only log a warning; a field of the wrong type stops the block type from being declared.
- `create(self)` also runs when a saved block is restored, so only fill in missing `self.state` values. `self.state` survives plugin restarts.
- `draw(self, frame)`: `frame:print(x, y, text)` counts from 1. Also on `frame`: `width`, `height`, `print_right`, `row`, `fill`, `list`, `field`, `apply`, `hints`, `cut_top`/`cut_bottom`/`cut_left`/`cut_right`, `text_view`. A draw error is shown inside the block.
- `rex.tui.style{ fg = "cyan", bold = true }` returns a function that styles text. `rex.text` has `width`, `truncate`, `pad`, and `wrap`.
- On `self`: `redraw`, `close`, `input`, `after`, `every`, `emit`, `copy`, `set_title`, `options`, `state`, `cache`, `id`.
- A method's `args` are validated. Giving a method a `title` also makes it an action, so it must work with no arguments.
- `on.mouse(self, event)` gets `kind` (`press`, `release`, `move`, or `wheel`), `x`, `y`, `button`, `dy`, and `mods`. To simulate a click: `rex send -b BLOCK "$(printf '\033[<0;X;YM\033[<0;X;Ym')"`.
- `rex.exec.start` stops its command when the callback that started it returns, and `detach` isn't allowed in plugins. Waiting in a block's callback holds up that block's methods, and plugin-level `rex.after` callbacks run one at a time. `rexamp` runs every process from one shared plugin-level loop.
- `self:input{ title = "...", text = "starting text" }` asks for a line of text inside the block and returns `nil` if it's cancelled.
- `rex.json` encodes an empty table as an object, so leave out empty lists in method results.
- Plugins have `io` and `os`, but not `rex.fs`.
- `terminal` is the only visual UI kind.

Public docs: https://www.superlogical.com/rex/docs/llms.txt (append `.md` to a page's address for Markdown).
