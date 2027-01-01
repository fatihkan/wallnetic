# Scaling: Fill and Fit with Blurred Backdrop (#348)

A wallpaper's video rarely has the display's exact shape. Each wallpaper has
a scaling choice that says what happens then.

| Choice | What it does |
| --- | --- |
| **Fill** (default) | Covers the display and crops what does not fit. |
| **Fit with Blurred Backdrop** | Shows the whole frame. The rest of the display shows a blurred, dimmed copy of the same frame. Nothing is cropped and there are no black bars. |

Choose it from a wallpaper's context menu: **Scaling**.

## Behavior

- The choice is saved per wallpaper, by file path, on this Mac. Removing a
  wallpaper from the Library removes its choice.
- A change shows at once on every display playing that wallpaper, also while
  playback is paused. It does not restart the video, so Pause After, Calm
  Mode and Trim carry on.
- A video that already has the display's shape (within half a percent) is
  simply filled, since there is nothing to fill around it.
- Wallpaper effects and the Desktop Clock apply to the finished picture, in
  both choices. The still image synced to the system wallpaper always fills.

## Framing: zoom and position (#419)

Fill crops around the centre. **Adjust Framing…** in the same context menu
opens a sheet that changes which part of the picture stays on screen. The
video plays there in the shape of a display: the one that shows the
wallpaper, or the main display. With several displays, a **Display** menu
picks another.

| Control | What it does |
| --- | --- |
| Drag, pinch | Move the picture and zoom it. |
| Zoom | From 1× to 3×. 1× shows as much of the picture as Fill can. |
| Horizontal Position, Vertical Position | 0 % shows the picture's left or top edge, 100 % its right or bottom edge. A direction in which nothing is cropped has no room to move, and its slider is off. |
| Reset | Back to the centre at 1×. |
| Save (Return), Cancel (Esc) | Everything in the sheet is a draft. The desktop changes only on Save, at once and without restarting the video. |

- There is one framing per wallpaper, used on every display. Each display
  crops to its own shape around the same point of the picture and stops at the
  picture's edge, so no empty edge ever shows.
- It is saved by file path on this Mac, like the scaling choice, and goes when
  the wallpaper is removed from the Library. The video file is not changed.
- If the wallpaper leaves the Library, or its file is replaced, while the
  sheet is open, Save stores nothing and says so.
- Fit with Blurred Backdrop shows the whole picture and ignores the framing.
  The menu item is off while that choice is in use. The AVPlayer renderer
  always fills, so there the item is always available.
- With [System Wallpaper Sync](../README.md#system-wallpaper-still-frame-sync)
  on, the still image macOS shows on the lock screen and in Mission Control is
  cropped to the same part of the picture, for each display's own shape. Saving
  a framing refreshes it only on the displays that show the wallpaper.
- An optimized copy starts with its original's framing. After that, each
  video's framing is edited on its own.

For maintainers: a saved anchor can lie closer to an edge than a given display
can centre on. The sheet shows and drags from the point that is really in the
centre (`WallpaperFramingModel`), and replaces the anchor of an axis only when
the user moves that axis.

A framed still (`SystemWallpaperStill`) is one file per video, loop range,
framing and display size in pixels, so displays of the same size share one. It
has the display's own resolution where the video has enough pixels. Without a
framing, and in Fit with Blurred Backdrop on the Metal renderer, all displays
share one still of the whole picture, under the same file name as before, and
macOS scales it to fill. When saves follow each other quickly, a display takes
only the still it asked for last. The eight newest stills are kept, and any
still a display uses is kept as well.

## How it is drawn

The Metal renderer draws the backdrop from the frame it already has. No
second player or decoder runs.

1. The aspect-filled frame is shrunk into a small offscreen texture, 256
   pixels on its long side.
2. That texture is blurred there with two rounds of a 9-tap Gaussian.
3. The drawable gets the blurred texture, dimmed, over the whole view, then
   the whole frame centred on top.

Blurring at a small size keeps the extra work low and hides the low
resolution.

## Limits

- **AVPlayer renderer.** It always fills. Its video layer cannot be drawn a
  second time, so the Scaling menu is offered only with the Metal renderer.
- The backdrop's blur and dimming are fixed.
