# Desktop companions

A desktop companion is a small character that Wallnetic draws on top of a live
wallpaper. The first one is a cat that looks over the bottom edge of the
display and follows the pointer with its eyes. It is off by default.

The artwork is Wallnetic's own: the cat is drawn in code with shape layers.
No image, model or scene from another product is used.

## Settings

Settings > Effects > **Desktop Companion**:

- **Show companion**, off by default.
- **Position**: Bottom Left, Bottom Center or Bottom Right (the default).
- **Size**: Small, Medium (the default) or Large, relative to the height of each
  display's visible area, and never wider than 45% of its width.
- **Coat**: Charcoal (the default), Ginger, Gray or Cream.

Changes apply to every display at once and persist across launches. Reset All
Effects does not change them. If the saved preferences cannot be read, the
defaults apply; a value that this version does not know takes its default and
the others are kept.

## What the cat does

- **Its eyes follow the pointer**, also when the pointer is on another
  display. The pupils move less as the pointer comes close, so the eyes settle
  instead of jumping.
- **It blinks** every 3 to 8 seconds.
- **It ducks** behind its edge while the pointer is close to its head, and
  comes back up when the pointer has moved away. The two distances differ, so
  it does not bob at the border.
- **It sleeps** with closed eyes while its display's wallpaper is paused, for
  any reason: by you, by the playback timer, Calm Mode, a Playback Rule, heat,
  battery, Low Power Mode or a fullscreen app. A sleeping cat does not follow
  the pointer, blink or duck.
- **It is hidden** while the display sleeps, while the session is locked or
  switched away, while a screen saver runs, and on a display that shows no
  wallpaper frame.

With Reduce Motion on, the eyes still follow the pointer, and the cat neither
blinks nor ducks.

## Where it appears

- The companion is drawn inside each display's existing wallpaper window,
  above the video and the wallpaper effects and below the
  [desktop clock](DESKTOP_CLOCK.md). No window is added, so it shares that
  window's place: below desktop icons and app windows, on every Space, with
  clicks passing through to the desktop.
- In a corner the cat stands on the display's own bottom edge, 6% of the
  visible width in from the side, clear of a Dock on that side. In the middle
  it stands on the visible area's bottom edge: on top of the Dock when the
  Dock is at the bottom.
- Wallpaper effects never alter the companion. Like the clock, it is a sibling
  of the renderer view, outside the layer the effects filter.
- The clock is drawn above the companion, so the cat never covers it.

## What runs, and when

The feature costs nothing while it is off, and nothing while every companion
is asleep or hidden:

| State of the displays | Pointer monitoring | Blink timer |
| --- | --- | --- |
| Companion off | none | none |
| Every companion hidden or asleep | none | none |
| At least one companion awake | on | one one-shot timer, 3 to 8 s |
| Awake with Reduce Motion | on | none |

- **Pointer, another app in front:** movement arrives as events through a
  global `NSEvent` monitor for mouse-moved and mouse-dragged events. Nothing
  runs while the pointer rests.
- **Pointer, Wallnetic in front:** an app is not sent, through that monitor,
  the movement that goes to its own windows. While Wallnetic is the active app
  the pointer's position is read 30 times a second, and only a changed
  position is passed on.
- The cat is drawn once for a size, a display scale and a coat. Its fur, ears,
  whiskers and nose are one cached bitmap; following the pointer only moves
  the two pupil layers. The blink and the duck are Core Animation animations.
  There is no display link and no per-frame drawing.
- The companion only reads the pause state. It never pauses, resumes or
  reloads a wallpaper, and never moves, orders or reveals a window.

## Privacy and permissions

- No new permission. Mouse-moved events need neither Accessibility nor Input
  Monitoring, and the sandboxed App Store build receives them.
- Only the pointer's position is read, and only to turn the eyes. No key
  press, click target or window content is read. Nothing is stored and nothing
  leaves the Mac.

## Accessibility

The companion is decorative. It is not a VoiceOver element and makes no
announcements. Each Settings control has a text label for VoiceOver.

## Not shown

- The lock screen, Mission Control previews and Space-switch animations show
  the still image from
  [System Wallpaper Sync](../README.md#system-wallpaper-still-frame-sync),
  which never includes the companion.
- [Preview before applying](PREVIEW.md) and the
  [standalone screen saver](STANDALONE_SCREEN_SAVER.md) have no companion.

## Limits

- One character, one companion per display, the same settings on every
  display. It cannot be dragged, and it has no sound.
- A Dock at the bottom that reaches into a corner covers a cat in that corner.
  Choose Bottom Center, where the cat stands on the Dock, or the other corner.
- When the Dock or the menu bar changes without macOS reporting a display
  change, an awake cat moves at its next blink. A sleeping cat, and any cat
  with Reduce Motion on, moves at the next change of playback status or of
  the displays.
- Resource use is not measured yet. No CPU, GPU or energy figure, and no
  savings claim, is made.

## How it is built

| Part | File | Role |
| --- | --- | --- |
| Rules | `Engine/DesktopCompanionPolicy.swift` | Pure functions: hidden, resting or active from the pause reasons; size and place on a display; the pupil's offset for a point. |
| Settings | `Services/DesktopCompanionSettings.swift` | The stored preferences (`desktopCompanion.v1`). |
| Pointer | `Engine/CompanionPointerMonitor.swift` | The pointer's position, behind the `CompanionPointerSource` protocol. |
| Coordinator | `Engine/DesktopCompanionCoordinator.swift` | One view per display; starts and stops the pointer source and the blink timer with need. It receives the same values as the clock's coordinator. |
| View | `Views/Components/DesktopCompanionView.swift` | Places the character in the wallpaper window; click-through, not an accessibility element. |
| Character | `Views/Components/PeekingCatLayer.swift` | The cat: shapes, coats, eyes, blink, duck and sleep. |

`DesktopWindowController` creates the view with each wallpaper window, passes
every status refresh to the coordinator, and removes the view with its
display.

## Adding a character

A character is a `CALayer` subclass that is told what to do and holds no
timer and no input source. To add one:

1. Draw it in its own file under `Views/Components/`, in a design space with
   the origin at the middle of the edge it stands on. Use only original
   artwork. Draw what never changes into one rasterized container, and keep
   the parts that move (eyes, head) as separate layers.
2. Give it the calls the coordinator makes on the cat: `build(width:scale:palette:)`,
   `look(at:)`, `setAsleep(_:)`, `setDucked(_:animated:)` and `blink()`. A
   character without one of these behaviours does nothing in that call.
3. Disable implicit actions on its layers, so nothing animates unless the
   character says so, and make every animation finite. A character must be
   still when it is asleep.
4. Add its choice to `DesktopCompanionSettings` with a tolerant default, let
   `DesktopCompanionView` build the layer for that choice, and add the picker
   row to Settings > Effects.
5. Add its strings to the catalog with all four translations, and cover it in
   `DesktopCompanionTests`: its eyes for points on every side, its sleeping
   and ducked states, and that it is drawn again only when its size, scale or
   look changes.

A character that walks, or that needs a timer of its own, belongs in the
coordinator's schedule and not in the layer (#371).

## Verification

### Automated

`DesktopCompanionTests` covers:

- the rule for every pause reason: hidden, resting or active;
- size and placement for each position, with a bottom Dock, a side Dock and a
  display narrower than the margins;
- the gaze: direction, the limit of the reach on every side, and the easing as
  the point comes close;
- settings defaults, persistence, the fallback for missing, unknown and
  corrupt data, and that only real changes are published, with injected
  `UserDefaults`;
- the coordinator with an injected pointer, timer, display geometry and Reduce
  Motion setting: showing on every display with a frame, following the pointer
  across displays in each window's own coordinates, resting on a paused
  display, hiding for sleep, lock and screen saver, ducking with its gap,
  blinking and re-arming, Reduce Motion, a moved Dock, removing a display and
  cleanup;
- that the pointer source and the timer run only while some companion is
  awake, and that nothing is left after it is turned off or cleaned up;
- the pointer monitor: no polling while another app is in front, polling
  while Wallnetic is active, a resting pointer reported once, and no observer
  after it stops;
- the cat: drawn once for a size, scale and coat, its eyes for points around
  it, sleeping, ducking with the paws left on the edge;
- the view hierarchy: the companion sits between the renderer view and the
  clock, outside the renderer view, click-through and not an accessibility
  element.

### Manual

Not covered by the automated tests, and to be checked in the running app:

- the cat on a real desktop over a playing wallpaper, in each position, with
  the Dock at the bottom, at a side and hidden;
- the eyes following the pointer while another app is in front and while
  Wallnetic is in front, on one display and on two;
- sleeping when playback pauses and waking when it resumes;
- Reduce Motion, and clicks reaching desktop icons through the cat.
