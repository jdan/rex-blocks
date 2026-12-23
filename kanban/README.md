# Kanban

A Rex block that shows a Markdown file as a kanban board and saves your changes back to it. Its flavor is `com.jdan.kanban.board`.

![A board with Todo, Doing, and Done columns, and one card selected](screenshot.png)

## Install

Follow the [install steps](../README.md#install) with `kanban` as the block's folder and as the plugin's `name` and `module`.

## Open

```sh
rex block new com.jdan.kanban.board '{"path":"~/kanban.md"}'
rex block new com.jdan.kanban.board "{\"path\":\"$PWD/TODO.md\"}"
```

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `path` | string, required | none | The Markdown file. Give the full path, or start it with `~`. |

If the file doesn't exist, the block shows an empty board with Todo, Doing, and Done columns, and creates the file when you add the first card.

## File format

```markdown
# Launch plan

## Todo

- [ ] Write the announcement
- [ ] Fix the login bug
  Indented lines are notes, and move with the card.

## Done

- [x] Pick a name
```

- Each `##` heading is a column, and each top-level list item below it is a card. Checkboxes are optional.
- The first `#` heading is the board's title.
- Everything else in the file is kept as it is, including frontmatter and the settings that Obsidian's Kanban plugin stores.
- Moving a card with a checkbox into a column named Done, Complete, Completed, or Finished checks it. Moving it out unchecks it.

You can edit the file elsewhere while the board is open. The block checks for changes every second, and again before each save.

## Keys

| Key | Action |
| --- | --- |
| `←` `↓` `↑` `→` or `h` `j` `k` `l` | Select a card |
| `shift+←`, `shift+→` or `H`, `L` | Move the card to the previous or next column |
| `shift+↑`, `shift+↓` or `K`, `J` | Move the card up or down |
| `a` | Add a card to the selected column |
| `e`, `enter` | Edit the card's text |
| `x`, `space` | Check or uncheck the card |
| `d` | Delete the card and its notes |
| `u` | Undo, unless the file has changed since |
| `C` | Add a column |
| `q` | Close the block |

You can also click a card to select it, drag it to another place, and scroll with the mouse wheel. To edit notes, or to rename or delete a column, edit the file.

## Methods

`column` and `to` are column names, in any case. `index` is the card's place in its column, counting from 1.

| Method | Arguments | Description |
| --- | --- | --- |
| `board` | none | Get every column and card. |
| `add_card` | `text`, `column` (optional) | Add a card to the end of a column, or of the first one. |
| `edit_card` | `column`, `index`, `text` | Change a card's text. |
| `move_card` | `column`, `index`, `to`, `position` (optional) | Move a card. It goes to the end unless `position` is given. |
| `set_done` | `column`, `index`, `done` (boolean) | Check or uncheck a card. |
| `delete_card` | `column`, `index` | Delete a card and its notes. |

```sh
rex block call -b BLOCK add_card '{"text":"Fix the login bug","column":"Todo"}'
rex block call -b BLOCK move_card '{"column":"Todo","index":1,"to":"Done"}'
```

`add_card`, `edit_card`, `move_card`, and `set_done` return the card's new `column` and `index`. Methods wait while the block is asking for text.
