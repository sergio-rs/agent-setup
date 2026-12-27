# The storyboard

A TOML file in the repo. Paths are inside `material`, except `logo`, which is beside the storyboard. Times are in
seconds at normal speed (a take's `.times` are in slowed ones), places in the 2560x1440 recording's pixels. dots-hyprland's `demo/tour/tour.toml` uses all of it.

| Key | What it is |
|---|---|
| `name`, `logo` | Shown at both ends; `name` also names the files in `material/out` |
| `material` | The folder outside git (the `MATERIAL` variable overrides it) |
| `wall` | The blurred picture behind everything |
| `slow`, `lead` | How many times slower the takes were recorded; what their recording leads their notes by |
| `[start]`, `[end]` | The monitor: `line`, `small` and its `screen` (an `image`, or a `take`, `mark` and `from`). Both optional |
| `[pane]` | Each sidebar's place: `name = [left, top, width, height]` |
| `[installer]` | Optional: `title`, `line`, `command`, `states` (from `menu.py`; the box fits 14 lines) and `shown`, when each state shows: one time per state, five unless you say |
| `[[section]]` | `title` (up to about 17 letters on one line), `line`, and `shots` |

## Shots

Where the picture comes from, one of:

- `take`, `mark`, `from`, `to`, `pace`, `until`: from `mark` plus `from` to `mark` (or `until`) plus `to`. A take is
  `takes/NAME.mkv` with `takes/NAME.times`, lines of `SECONDS mark NAME`, `SECONDS to X Y MS` and `SECONDS click`
- `clip`, `from`, and `to` or `seconds`: any video
- `image`, `seconds`
- `stills` (a pattern), `every` (0.25 s; 0.14 in `grow = "stills"`), `skip`, `seconds`: pictures one after another

Where it shows, one of:

- `pane = "left"`: a sidebar, whole, from anything but an `image`. Neighbouring shots stay in the same one
- `grow = "video"`, `"image"` or `"stills"`, with `over = "left"`: grows out of `place = [x, y, width]` in that sidebar
  to a card and goes back (to `back`, if given). `width` and `ratio` (height over width) give its size
- `card = true`: a window that rises. `size = [w, h]`; `view = [left, top, scale]` is what it shows of the recording,
  and the camera glides between neighbours' views. `keys = [{ mark, press, does }]` names the keys pressed; on an
  image, `closer = 1.18` moves in slowly, and `becomes` with `origin` opens another image over it
