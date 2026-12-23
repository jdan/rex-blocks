# rex-blocks

Custom blocks for [Rex](https://www.superlogical.com/rex/docs), written in Lua.

| Block | Description |
| --- | --- |
| [hello](hello/) | A centered greeting. A small template for new blocks. |
| [kanban](kanban/) | A kanban board that reads and writes a Markdown file. |
| [rexamp](rexamp/) | A music player with a spectrum analyzer, inspired by Winamp. |

## Install

Clone the repository, then link the block you want into Rex's configuration folder:

```sh
git clone https://github.com/jdan/rex-blocks.git
cd rex-blocks
mkdir -p ~/.config/rex
ln -s "$PWD/rexamp" ~/.config/rex/rexamp
```

Declare it in `~/.config/rex/init.lua`:

```lua
rex.plugin{ name = "rexamp", module = "rexamp" }
```

Then load it and open a block:

```sh
rex config reload
rex block new com.jdan.rexamp.player
```

## Compatibility

These blocks use `rex.plugin` and `rex.block_type`, which Rex doesn't document yet. They were written for Rex 1.1.0-preview.2 on macOS, and an update to Rex may break them.

## License

[MIT](LICENSE)
