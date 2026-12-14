# Desktop companions

A desktop companion is a small character that Wallnetic draws on top of a live
wallpaper. There are two, and one is shown at a time:

- the **Peeking Cat** looks over the bottom edge of the display and follows
  the pointer with its eyes;
- the **Walking Cat** walks along the bottom of the display, stops to look at
  the pointer and sits down now and then.

The companion is off by default.

The artwork is Wallnetic's own: both cats are pictures of one
three-dimensional cat that is described in code and drawn by the Mac's GPU.
No image, model or scene from another product is used, and no picture file is
shipped.

## Settings

Settings > Effects > **Desktop Companion**:

- **Show companion**, off by default.
- **Companion**: Peeking Cat (the default) or Walking Cat.
- **Position**, for the Peeking Cat: Bottom Left, Bottom Center or Bottom Right
  (the default). The Walking Cat has the whole bottom edge.
- **Size**: Small, Medium (the default) or Large, relative to the height of each
  display's visible area, and never wider than 45% of its width. The Walking
  Cat, which shows its whole body, is 80% as long as the Peeking Cat is wide.
- **Coat**: Charcoal (the default), Ginger, Gray or Cream.

Changes apply to every display at once and persist across launches. Reset All
Effects does not change them. If the saved preferences cannot be read, the
defaults apply; a value that this version does not know takes its default and
the others are kept.

## What both cats do

- **Their eyes follow the pointer**, also when the pointer is on another
  display. The pupils move less as the pointer comes close, so the eyes settle
  instead of jumping.
- **They blink** every 3 to 8 seconds.
- **They sleep** with closed eyes while their display's wallpaper is paused,
  for any reason: by you, by the playback timer, Calm Mode, a Playback Rule,
  heat, battery, Low Power Mode or a fullscreen app. The Walking Cat lies
  down for it. A sleeping cat does not follow the pointer, blink or move.
- **They are hidden** while the display sleeps, while the session is locked or
  switched away, while a screen saver runs, and on a display that shows no
  wallpaper frame.

## The Peeking Cat

- **It ducks** behind its edge while the pointer is close to its head, and
  comes back up when the pointer has moved away. The two distances differ, so
  it does not bob at the border. Its paws stay on the edge and it looks over
  them.
- With Reduce Motion on, the eyes still follow the pointer, and the cat
  neither blinks nor ducks.

## The Walking Cat

- **It walks** along the bottom of the display at a stroll, to a place chosen
  at random. It moves as far in each cycle of its walk as its feet reach, so
  its feet do not slide over the ground. Where the walk ends it stands for a
  moment, then sets off for the next place. It turns at the ends of the
  display's visible width and never leaves its display.
- **It turns round** where it stands when the next place lies behind it: its
  front comes past you, its head first and looking at you, a front paw and
  the hind paw across from it step, and then it sets off.
- **It sits down** after about one walk in three, for 4 to 9 seconds, and
  walks on.
- **It stops to look** when the pointer comes near: it stands towards the
  pointer's side and turns its head to you. A pointer that rests in its way
  stops it too: the walk ends where the pointer is near. A moment after the
  pointer has left, it walks on. The two distances differ, so it does not
  start and stop at the border.
- **It loses interest** in a pointer that stays near for 5 to 10 seconds, and
  goes on with its walk. It stops for the pointer again once the pointer has
  been away.
- **Paused, it lies down where it is** and sleeps; it wakes in the same
  place, sitting.
- With Reduce Motion on, the cat sits in place and only its eyes follow the
  pointer. It neither walks nor blinks.
- A display too narrow for a walk has a cat that sits in the middle.

## Where it appears

- The companion is drawn inside each display's existing wallpaper window,
  above the video and the wallpaper effects and below the
  [desktop clock](DESKTOP_CLOCK.md). No window is added, so it shares that
  window's place: below desktop icons and app windows, on every Space, with
  clicks passing through to the desktop.
- The Peeking Cat in a corner stands on the display's own bottom edge, 6% of
  the visible width in from the side, clear of a Dock on that side. In the
  middle it stands on the visible area's bottom edge: on top of the Dock when
  the Dock is at the bottom.
- The Walking Cat walks on the display's own bottom edge. It passes behind a
  Dock at the bottom, like everything else in the wallpaper window, and turns
  beside a Dock at the side.
- Wallpaper effects never alter the companion. Like the clock, it is a sibling
  of the renderer view, outside the layer the effects filter.
- The clock is drawn above the companion, so a cat never covers it.

## What runs, and when

The feature costs nothing while it is off, and nothing while every companion
is asleep or hidden:

| State of the displays | Pointer monitoring | Timers |
| --- | --- | --- |
| Companion off | none | none |
| Every companion hidden or asleep | none | none |
| At least one companion awake | on | one for the next blink (3 to 8 s); for each awake Walking Cat, one for the end of what it is doing |
| Awake with Reduce Motion | on | none |

- **Pointer, another app in front:** movement arrives as events through a
  global `NSEvent` monitor for mouse-moved and mouse-dragged events. Nothing
  runs while the pointer rests.
- **Pointer, Wallnetic in front:** an app is not sent, through that monitor,
  the movement that goes to its own windows. While Wallnetic is the active app
  the pointer's position is read 30 times a second, and only a changed
  position is passed on.
- **Drawing:** a cat is a handful of pictures. Each is drawn by the GPU off
  screen and off the main thread, once for a pose, a size, a display scale
  and a coat, and then kept. A cat that stands, sits or sleeps is one picture
  that the window server composites; nothing is drawn for it again. There is
  no display link and no per-frame drawing.
- **Eyes:** a look is a small picture of the eyes alone, laid over the
  cat's own. The pupils move in a few steps, so a look that was drawn once is
  kept and shown again; while one is being drawn, the looks in between are
  skipped. A blink is five such pictures shown in turn.
- **Movement:** the blink, the duck, the walk and the turn are Core
  Animation animations. A walk is one move along the ground and the pictures
  of its 24 steps shown in turn, 30 a second; both end with the walk. The app
  starts a walk and arms one timer for its end; in between it does nothing.
  A walk's start, a turn and a stop each reach the screen in one
  transaction, so the cat is never shown at a walk's end before it has
  walked there. A cat does not set off before the pictures of its walk are
  there: it would glide along standing.
- **Turning:** a cat that faces left is the mirror image of one that faces
  right. A turn is eleven pictures in a little over a third of a second: six
  that bring the cat's front round to the viewer, and the first five of
  them again, mirrored, in the order back. The sixth is its own mirror
  image, light and all, so nothing jumps where the pictures change sides. A
  walk that begins with a turn waits where the cat stands and ends that much
  later; its one timer is armed for both.
- **Memory:** the pictures of the cat that is shown stay in memory. A Peeking
  Cat has two and its looks. A Walking Cat has 34: by their pixel counts
  about 3.5 MB for a Medium cat on a 1920 × 1080 display, and about 58 MB for
  a Large one on a 2560 × 1440 Retina display. The pictures of looks and of
  sizes no longer shown are kept up to 96 MB and dropped under memory
  pressure.
- **Where a walking cat is** follows from the time. The place it is drawn at
  is used only where it lies on the part of the walk that the time has
  covered: asked just after a walk began, a layer answers with the walk's
  end.
- **Timers** are one-shot and may fire up to a second late, so a cat can
  stand for a moment at the end of a walk before it turns.
- The companion only reads the pause state. It never pauses, resumes or
  reloads a wallpaper, and never moves, orders or reveals a window.

## Privacy and permissions

- No new permission. Mouse-moved events need neither Accessibility nor Input
  Monitoring, and the sandboxed App Store build receives them.
- Only the pointer's position is read, and only to turn the eyes and to
  decide whether the pointer is near. No key press, click target or window
  content is read. Nothing is stored and nothing leaves the Mac.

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

- One companion per display, the same one with the same settings on every
  display. It cannot be dragged, and it has no sound.
- A Dock at the bottom that reaches into a corner covers a Peeking Cat in that
  corner. Choose Bottom Center, where the cat stands on the Dock, or the other
  corner.
- A Dock at the bottom covers the Walking Cat's legs, and most of a small cat,
  while it passes behind. It does not walk on top of the Dock: the Dock is
  narrower than the display, and it would walk off its end.
- When the Dock or the menu bar changes without macOS reporting a display
  change, an awake cat moves at its next blink. A sleeping cat, and any cat
  with Reduce Motion on, moves at the next change of playback status or of
  the displays.
- A Walking Cat notices a pointer when the pointer moves, when a walk
  starts, at each blink and when the playback status is refreshed. A pointer
  that came to rest ahead of a walk already under way can be passed.
- The poses are still pictures: a cat that stands, sits or sleeps does not
  breathe or move its tail, and it changes from one pose to the next at
  once. A cat that faces left is lit from the other side than one that
  faces right, and only a cat on its legs turns round: one that sits faces
  the other way at once.
- After the companion is turned on, or its size or coat changes, a Walking
  Cat sits for a moment until the pictures of its walk are drawn.
- The cats have no outline: white whiskers and paws show little against a
  very light wallpaper.
- The cats are drawn with Metal. On a Mac whose GPU does not take the cat's
  shader no companion shows; the reason is logged.
- Resource use is not measured yet. No CPU, GPU or energy figure, and no
  savings claim, is made.

## How it is built

| Part | File | Role |
| --- | --- | --- |
| Rules | `Engine/DesktopCompanionPolicy.swift` | Pure functions: hidden, resting or active from the pause reasons; size and place on a display; the pupil's offset for a point; where and how long a walk goes (`CompanionWalkRules`). |
| Settings | `Services/DesktopCompanionSettings.swift` | The stored preferences (`desktopCompanion.v1`). |
| Pointer | `Engine/CompanionPointerMonitor.swift` | The pointer's position, behind the `CompanionPointerSource` protocol. |
| Coordinator | `Engine/DesktopCompanionCoordinator.swift` | One view per display; starts and stops the pointer source and the timers with need. It receives the same values as the clock's coordinator. |
| Walker | `Engine/CompanionWalker.swift` | One per display that shows a Walking Cat: decides what the cat does next, with injected time, timers and randomness. |
| View | `Views/Components/DesktopCompanionView.swift` | Places the chosen character in the wallpaper window; click-through, not an accessibility element. |
| Characters | `Views/Components/PeekingCatLayer.swift`, `Views/Components/WalkingCatLayer.swift` | What each cat shows and how it moves: eyes, blink, duck, walk, sit and sleep. |
| Figure | `Views/Components/CompanionArt.swift` | `CatFigureLayer`: the picture of a pose with the picture of its eyes over it, the blink and the steps of a walk. Both cats are made of it. |
| Model | `Engine/CatModel.swift` | The cat itself: its body, legs, tail and head in each pose and each step of the walk, the coats, the view each picture is taken from and the pixels it covers. Pure values. |
| Shader | `Engine/CatShader.swift` | The Metal shader that draws the model: its shapes, its fur, its eyes and its light. |
| Renderer | `Engine/CatRenderer.swift` | Draws pictures off screen in the background and keeps them, behind the `CatFrameSource` protocol. |

`DesktopWindowController` creates the view with each wallpaper window, passes
every status refresh to the coordinator, and removes the view with its
display.

## Adding a character

A character is a `CALayer` subclass that is told what to do and holds no
timer and no input source. To add one:

1. Give it its own layer file under `Views/Components/`, with the origin at
   the middle of the edge or the ground it stands on. Use only original
   artwork. A cat in another pose is a new case of `CatPose` with its figure
   and its view in `CatModel`; its layer shows it with `CatFigureLayer`.
   Another animal needs a model and a shader of its own behind
   `CatFrameSource`. Whatever draws it, draw off the main thread, once for a
   look, and keep the result: a layer only shows pictures. Put what moves
   apart (a head that ducks, eyes that look) into pictures of its own.
2. Give it calls for what it can do, as the cats have: `build(width:scale:coat:)`,
   a `look(at:)`, `setAsleep(_:)`, `blink()` and `clear()`, and its own
   movements.
3. Disable implicit actions on its layers (`CompanionArt.noActions`), so
   nothing animates unless the character says so, and make every animation
   end by itself. A character must be still when it is asleep.
4. Add its case to `DesktopCompanionSettings.Character`, let
   `DesktopCompanionView` hold and build its layer, and tell the coordinator
   what it does when it is active and when it rests.
5. A character that decides things over time gets a driver of its own beside
   `CompanionWalker`: the decisions and the timers live there, with the time,
   the schedule and the randomness injected, and never in the layer.
6. Add its strings to the catalog with all four translations, and cover it in
   tests: its eyes for points on every side, its sleeping state, that its
   pictures are asked for again only when its size, scale or look changes,
   and that no timer is left when it rests or is hidden. Give its layer a
   picture source that needs no GPU, as `CatFrameSpy` is for the cats.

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
- the Peeking Cat: its two pictures asked for once for a size, scale and
  coat, its eyes for points around it, sleeping, ducking with the paws left
  on the edge;
- the view hierarchy: the companion sits between the renderer view and the
  clock, outside the renderer view, click-through and not an accessibility
  element.

`WalkingCatTests` covers, with injected time, timers and randomness:

- the rules: the range inside the visible width, beside a side Dock and on a
  display with no room; the next walk's end; a walk's duration and where it is
  at a time; when the drawn place counts; where a walk stops for a pointer in
  its way;
- the Walking Cat: its pictures asked for once for a size, scale and coat,
  the one it shows first; a walk whose two animations end with it; a turn
  whose pictures change sides after the one that faces the viewer, with the
  walk beginning when it is over; a turn that goes on when the walk is
  stopped and ends when the cat sits or sleeps; the shorter turn of a cat
  that looks at the viewer; stopping; standing still on whole pixels, also
  in a turn; its eyes on either side, also when it faces left and on a walk;
  lying asleep;
- the walker: sitting for a moment after waking, waiting for the pictures of
  its walk, walking, standing for a moment between walks, turning at the
  ends, a walk that ends later by the time of its turn, sitting down by
  chance,
  stopping for a pointer that comes near and
  for one that rests in its way, a pointer event just after a walk began,
  walking on after the pointer leaves, losing
  interest, sleeping where it is with no timer, keeping its place while
  hidden, Reduce Motion, a changed range, a display with no room, and a
  redrawn cat;
- the coordinator: one companion at a time, each display's cat on its own
  walk, the pointer in each window's coordinates, nothing running while every
  cat rests or is hidden, Reduce Motion, a changed display, removing a display
  and cleanup.

`CatModelTests` covers:

- the model: on every step of the walk a foot on the ground goes back as far
  as the cat moves, at least two feet stand, and the head is held still; the
  walking speed that follows from it;
- the pictures' geometry: whole pixels around the companion's origin, the
  eyes' piece inside its picture, the Peeking Cat's eyes a fifth of its width
  over the edge;
- the turn: every picture a little further round in the standing cat's
  room, about the point under the companion's origin, with the head ahead
  of the body and two feet on the ground; the last one with the cat's front
  to the viewer, its two sides alike and the light straight in front; every
  other pose lit as before;
- a look as one of a few steps, closed eyes as one picture, the coats, and
  that the shader is given as many values as its structure has;
- the renderer, on a Mac with a Metal device: the shader compiles; a standing
  cat is drawn whole, inside the room the walker leaves it, on the ground and
  in its coat's colour; the eyes' piece holds only the eyes; the Peeking Cat's
  paws are a picture of their own; the pictures of a turn are whole and on
  the ground, and the one that faces the viewer is its own mirror image but
  for a few pixels; pictures are drawn in the background, handed over on the
  main thread and kept; a cancelled request never answers;
- the figure layer, with pictures that arrive when the test says: a picture
  shows when it arrives and the one before stays until then, also after a
  change of coat; the latest look wins; a blink; the steps of a walk join in
  when they arrive, or begin at a later time; pictures played once over a
  pose, with the pose's own eyes hidden meanwhile; a figure without a
  picture source stays empty.

The renderer's pictures were also compared, outside the test suite, with
reference frames of the cat's design, which are not part of the repository:
for the standing, watching, sitting and lying cat in every coat, no colour
value of any pixel differs by more than 2 of 255.

### Manual

Not covered by the automated tests, and to be checked in the running app:

- each cat on a real desktop over a playing wallpaper, with the Dock at the
  bottom, at a side and hidden, and the Peeking Cat in each position;
- how the pictures look on a display: sharp at 1x and at 2x, no seam around
  the eyes or between the head and the paws, no flicker when the size or the
  coat changes, and a light and a dark wallpaper behind them;
- the eyes following the pointer while another app is in front and while
  Wallnetic is in front, on one display and on two;
- the Walking Cat's walk as it looks in motion: the pace against the legs,
  the turn, and stopping for the pointer;
- sleeping when playback pauses and waking when it resumes;
- Reduce Motion, and clicks reaching desktop icons through a cat.
