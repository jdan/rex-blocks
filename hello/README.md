# Hello

A Rex block that shows a centered greeting. Its flavor is `com.jdan.hello.hello`.

![The hello block greeting Rex, with its size and keys below](screenshot.png)

## Install

Follow the [install steps](../README.md#install) with `hello` as the block's folder.

## Open

```sh
rex block new com.jdan.hello.hello '{"name":"Ada"}'
```

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `name` | string | `world` | Who to greet. |

The command prints the new block's ID, which the methods below take as `BLOCK`. `rex block ls` lists the IDs of open blocks.

## Keys

| Key | Action |
| --- | --- |
| `space` | Switch to the next color. |
| `q` | Close the block. |

## Methods

| Method | Arguments | Description |
| --- | --- | --- |
| `set_name` | `name` (string, required) | Change who the block greets. |
| `next_color` | none | Switch to the next greeting color. Also an action, "Hello: Next Color". |

```sh
rex block call -b BLOCK set_name '{"name":"Rex"}'
rex block call -b BLOCK next_color
```

Both return `null`. The name and color are saved, so they survive a plugin restart.
