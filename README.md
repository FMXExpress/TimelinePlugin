# TimelinePlugin for FireMonkey

This branch adds a native Object Pascal motion editor and runtime alongside the
original TTimeLine component. Existing forms keep their frame containers. There
is no automatic conversion or Rust dependency.

## Try it

1. From a Delphi 11 RAD Studio command prompt run `Tests\verify.cmd` on Windows.
   It runs the console and FMX tests, builds the example, then builds the
   design package for the Win32 IDE. The package is not installed by the script.
2. Open `TimeLinePlugin.dproj` in Delphi and install the built package. Add
   `TimeLineComponent` to your application search path. Applications need only
   MotionCore and MotionTimeline for motion playback.
3. Open `Demo\MotionBall.dpr`. Run it to see one circle bounce twice in 120
   frames. Stop debugging and double-click Motion on the form to edit the keys.
   The original container demo remains in Demo/TimeLineDe.dpr.

## Author a tween

Drop an unaligned TCircle and a TMotionTimeline from xComponent onto an FMX
form. Set AutoPlay to True. Double-click the timeline. Choose Circle1 and
click **+ Track**. This records the control's initial pose at frame 1.

Click frame 31 on the same row. Press F6 and drag in the preview, or use
**Edit pose** to enter X, Y, rotation in degrees, scale and opacity. Click
frame 1 and choose **Ease in**. Enter toggles preview. Use the onion skin
checkbox to see neighboring poses. Apply commits the draft to the form.
Revert reloads the source. In the modal dialog, Cancel discards the draft. Save and reopen the form to check the result.

| Action | Behavior |
| --- | --- |
| F5 | Extend the selected track by shifting later keys one frame and lengthening the document. Inside a tween this stretches its timing. |
| F6 | Capture the evaluated pose as a key. On a blank, start with the bound control's pose. |
| F7 | Start a blank span until the next visible key. |
| Shift+click or Shift+drag | Select a rectangle from the current track and playhead. |
| Drag a key / Ctrl+drag | Move / duplicate the selected keys horizontally. A green preview indicates a valid drop. |
| Ctrl+C / Ctrl+X / Ctrl+V | Copy, cut or paste authored keys across tracks. Paste starts at the current track and frame. |
| Home / End | Go to the first or last frame. |
| Comma / period | Step one frame backward or forward. |
| Minus / plus buttons | Zoom the frame grid. |
| Delete / Clear keys | Remove selected keys. An empty track leaves the control untouched at runtime. |
| Ctrl+Z / Ctrl+Y | Undo or redo within the open editor. A drag is one step. Up to 64 snapshots are retained. |
| Drop track | Remove the binding and its keys from the draft. The FMX control stays on the form. |

The editor keeps a private key clipboard for the current session. It preserves
relative spacing, blank keys, empty rows, poses and outgoing easing. Empty
cells never overwrite destination keys. Copying part of a tween copies only
the authored keys in that range. No extra keys are sampled at the edges.
A collision on any track blocks the entire edit. Extend the document or add
tracks before pasting beyond its bounds.

## Review a section

Scrub to a start frame and click **Mark in**, then scrub to the end and click
**Mark out**. Both endpoints play. Drag the green handles along the bottom
of the ruler to adjust the bounds. For a faster setup, Shift-select a frame
range and right-click inside the selection to choose **Loop selection**.
Press Enter to play. Playback starts at the first marked frame if the
playhead is outside the range. **Full range** clears both markers.

Right-click a frame cell to access key creation, cut/copy/paste, pose,
easing and path commands. Right-clicking inside a selection preserves it.

**Solo track** isolates the selected row in both previews. **Onion skin**
shows the two neighboring frames on either side of the playhead. The inline
stage uses tinted outlines. The FMX preview uses translucent visual copies
at 35% and 16% opacity, skipping repeated held poses. Solo, onion skin and
loop bounds are local to the editor session. They do not change runtime
visibility, duration, playback position or saved animation data.

## Tracks and custom easing

Click a track name to select the row. Rename changes the track caption without
renaming the control. Move up/down changes the timeline row order only. FMX
still owns the form's stacking order. Lock protects keys from editing, moving,
pasting and deletion. A selection spanning a locked row blocks the whole write.
You can still copy from locked tracks or toggle their visibility.

Hide affects both preview and runtime. On evaluation it hides the bound
control without deleting keys. Show restores its keyed visibility on the next
evaluation. Empty tracks leave controls alone. Changes participate in editor
undo and are stored in the form on Apply.

For a custom tween, select a span between two visible keys, click **Edit
curve**, then drag the two handles or choose a preset. The horizontal axis
is elapsed time and the vertical axis is progress. Both are bounded to 0..1.
Apply the curve, preview with Enter, then Apply the timeline. The curve
belongs to the starting key and travels with it during copy and retiming.

## Track folders

Shift-select adjacent rows and right-click inside the selection. Choose
**Assign selection to folder** and enter a name. An empty name removes
membership. The folder name is saved in each track and can also be set in
the Object Inspector. Folder lock and visibility commands apply the opposite
of the current row's state to every track with that name.

**Collapse / expand folder** leaves the first track of each contiguous run
visible and editable. It never changes playback. The [+] prefix marks a
collapsed run. Expand all folders before editing multiple rows. Moving between
tracks can also expand the list to reveal a selected control.

Use **Layers and folders** to enter paths such as Scene/Actors/Heads or
Scene/Actors/Hands. **Parent folders** offers collapse, visibility and lock
commands at every ancestor. An operation on Scene/Actors includes both
examples and leaves Scene/Actors2 alone. Folding a parent preserves the folds
inside it. Folder paths do not change component parentage or FMX stacking.

## Guide and mask layers

In **Layers and folders**, toggle **Guide** for a reference visible in the
outline editor. Evaluation hides its target in the running application.
The FMX preview and SVG omit the guide. A guide and a mask are mutually
exclusive. To use a rectangular mask, parent the controls to the mask control
in the FMX designer, bind them and their parent, then toggle **Mask** on the
parent. The parent still draws its own content. Use transparent fill and
stroke for a plain window. The mask enables ClipChildren during evaluation.
The preview clips direct tracked children in the current mask's local space.
An arbitrary vector silhouette or an unrelated sibling cannot act as a mask.

## Transforming on the stage

Select an editable, visible pose and switch off **Drag motion path**.
Drag any square corner to resize while keeping the opposite corner fixed.
Hold Shift to preserve proportions. Drag the round handle to rotate about
the marked FMX RotationCenter. Shift snaps rotation to 15 degree increments.
Drag elsewhere on the stage to move. Each gesture takes one Undo step.

### Rotation pivot

Ctrl-drag on the stage with a visible, editable track selected to move
the pivot marker. Turn off **Drag motion path** first. For precise placement,
right-click the grid and choose **Set track pivot**. Enter percentages from
the left and top. For example, 50 and 100 place the pivot at bottom center.
**Use control pivot** returns to the FMX control's own RotationCenter.

The pivot applies to the whole track. Changing it keeps authored X and Y
keys intact, so rotated poses can shift on the stage. The draft does not
modify the designer control. At runtime the track saves the previous
RotationCenter on first use and restores it on unbind or override removal.
The Object Inspector exposes OverridePivot, PivotX and PivotY, with normalized
values from 0 to 1.

### Property graph

Right-click an unlocked local track with visible keys and choose **Property
graph**. Pick X position, Y position, Scale X, Scale Y, angle or opacity.
Drag a marker vertically, or use Previous and Next to select a key and
type a value. Set or Enter updates the graph. Opacity ranges from 0 to 1.
Apply commits the graph edits to the timeline draft in a single undo step.
Cancel discards them. The properties share the same key times, easing and
motion path. Use the timeline grid for retiming.

### Independent property keys

Click **Lanes** in the footer to expand the selected track into X, Y, Scale X,
Scale Y, angle and opacity rows. Each row shows its current value, a curve
over the visible frame range and a diamond at each independent key. Click
or scrub an empty cell to move the playhead. Double-click a cell to add or
change a value. Drag a diamond horizontally to move it or hold Ctrl to
duplicate it. An occupied destination blocks the edit. Right-click a diamond
to remove it. Each change is undoable. Locked and linked rows allow scrubbing
only. Use **Make independent** to copy both the linked pose and property keys.

Dragging a control on the stage writes changed properties to their existing
independent lanes. Properties without their own lane keys still use the
base pose. Removing the last key on a lane restores the base animation.

Choose **Independent property keys** on a local track with pose keys. The
dialog shows the current sampled values next to six fields. Enter a number
to key just that property at the playhead. Clear a field to remove its key
at that time. An empty field at a frame with no key leaves the property
unchanged. Between independent keys values interpolate linearly, holding
the first and last values outside the span.

Independent keys override the corresponding base pose properties. The graph,
motion paths, clips and grid retiming still edit base pose keys. Blank poses
hide the target. The stage, preview and exporters sample the combined pose.

### Scene markers

Right-click **Manage scenes** to create, rename, move or delete markers.
Apply selects a loop from the chosen start through the frame before the next
marker. Use **Full range** to leave that loop. Apply the timeline to save
markers with its other frame labels. At runtime use TryMotionScene from
MotionScenes to look up an inclusive zero-based range. A scene named Intro
starting at the first frame is stored as `scene:Intro=0`.

### Polygon tween

Bind an FMX TPath with a pose key and choose **Polygon tween**. Enter two
frames and two lists of 3 to 512 local vertices in matching order. For
example, change `0,0 100,0 100,100 0,100` to `50,0 100,50 50,100 0,50`.
The last edge closes automatically. Use a dot for decimals. Each vertex
moves linearly and the endpoints hold outside the range. Clear the start
points to remove the tween. The FMX preview shows the animated path. The
inline stage displays its bounds.

For animated polygon clipping in SVG and HTML, mark the tweened path as a
mask and make its contents children in the FMX designer. The runtime, FMX
preview, GIF and AVI still use rectangular clipping. Keep path coordinates
within the control bounds for consistent sizing.

## Multi-track motion symbols

Right-click the first destination row and choose **Browse motion symbols**.
Search by timeline or track name. The animated thumbnails show sampled motion
paths for up to eight tracks. Press Enter or double-click to link the selected
symbol to existing rows. This also works for a single named source row.


Create another TMotionTimeline on the same form. Give every source row a
unique explicit name and local keys. A source row may have a nil Target.
Right-click the first of enough consecutive unlocked, unlinked destination
tracks and choose **Link symbol from**. Each source row drives one existing
destination control in order. The editor checks the whole set first and
extends the duration if needed. Try **BouncePair** on the first harness row.

The links follow names after insertion. Changing poses on the source updates
all instances on evaluation. Each destination keeps its target, layer flags
and timing. New source rows require relinking. This is motion reuse across
existing controls. It does not instantiate an FMX component tree. Select the
linked rows to **Make independent** or **Unlink** in one undoable operation.
A cached name index rebuilds on rename or membership changes. Duplicate
names use the existing local fallback. Run `MotionFMXTests.exe -bench` to
check and time one million linked pose samples. This measures lookup and
sampling without control layout or painting.

## Runtime symbol instances

Use MotionSymbols to create a new visual hierarchy under an FMX control.
Choose a definition with uniquely named tracks bound to supported standard
controls and local keys. The host owns the instance. Free it earlier to remove
the instance. Give each instance its own playback position.

```pascal
Instance := InstantiateMotionSymbol(Definition, Host);
Instance.GotoAndPlay(0);
```

Each instance follows named key changes from the definition. The local keys
captured at creation serve as a fallback if the definition disappears. This
API copies supported visuals and leaves event handlers behind.

## Embedded WAV and publishing

Right-click **Audio and publishing** and load an 8-bit or 16-bit PCM WAV,
mono or stereo, 8–192 kHz, up to 128 MiB of sample data. The ruler displays
the peak for each visible frame. Playback starts at the playhead and follows
the editor loop. Apply embeds the PCM samples in the form. Undo, Revert and
Cancel cover WAV edits. Original file paths and extra RIFF metadata are
discarded. Large audio increases the form size and memory needed by undo.
**Remove embedded WAV** clears the draft sound. Apply to persist removal.

Windows playback uses the root timeline's audio. Include MotionAudio.pas
in the Windows unit search path. Child timelines use the parent clock and
do not mix their own sound. Other targets retain the data without playback.
Use WaveBytes and SetWave for programmatic access.

**Trim, gain and fades** starts with the selected range or the timeline
duration. Frame numbers are one-based and inclusive. The kept audio moves
to frame 1. Set volume as a percentage and fade lengths in frames.
**Mix WAV at playhead** combines a second WAV with the current sound starting
at the current frame. Both files must match in channel count, bit depth and
sample rate. Mixing clips peaks at the PCM limits. Start with low levels.
The result is a single WAV. Undo restores the earlier mix. Editing sound
does not resize the timeline.

**Publish AVI with audio** saves a single pass of the animation with
uncompressed 24-bit video and the embedded PCM sound, if present.
Long sound is cut to the video duration. The renderer shares the GIF
limits and visual support, with frame rates up to 240 fps and full color.
At 640 by 360 and 24 fps, video alone uses about 16 MiB per second.

**Publish HTML with audio** writes one offline file with playback controls,
the SVG animation and the full embedded WAV if present. The audio is included
even when the timeline ends before the WAV does. Use a silent format to
omit it. Preview in a modern browser with JavaScript enabled.

**Publish animated GIF** makes a silent indexed-color animation. GIF timing
is quantized to hundredths of a second. Use 1 to 100 fps. The renderer uses
a white background and a fixed 256-color palette. The maximum size is 4096
pixels per side and 100 million pixels across all frames.

**Publish animated SVG** exports the full draft, including descendants,
using discrete frame samples and the root Loop setting. Open the result
in an SVG animation capable browser. Solid rectangles, circles, ellipses,
simple text and labels are supported. Buttons are simplified. Other controls
including images use named placeholders. Export uses the form dimensions
when available and otherwise a 640 by 360 canvas. Limits are 2,048 layers,
200,000 layer frames and 64 nesting levels.

## Reusable clips

Right-click a track and choose **Animation clips** then **Save animation clip**. A single cell saves the
whole track within the document duration. Shift-select a range on one row to
save just its authored keys and relative timing. The default folder is
Documents/TimelinePlugin/Clips. Each .motionclip stores one track, including
blank keys, absolute positions, easing and path bends. Clips contain no
component instances, event handlers or executable scripts.

Choose a destination track and frame and right-click **Insert from library**.
A clip is copied into editable keys, extending the document when needed.
An occupied destination key blocks the whole insertion. Empty cells in a clip
leave existing keys in place. The first frame of a newly bound track normally
has a key, so start later or clear that key. Undo removes the insertion.
Files are independent of the draft. Cancel and Revert do not remove saved files.

## Nested playback

Set a second TMotionTimeline's ParentTimeline to the root timeline in the
Object Inspector. Set ParentStart to a zero-based parent frame. Before that
point the child holds frame 0. From that point each parent frame advances one
child frame. Use mcLoop for repeating motion, mcOnce to hold the final pose,
or mcFixed to hold FixedFrame. Children can drive further children. A cycle
raises EArgumentException. Bind separate controls to avoid conflicting writes.

Only the root runs a clock. Seeking the root evaluates descendants without
firing OnFrame. A child's Playing reports its own timer state, so it stays
False while parent-driven. Open **FMX preview** on the parent to see its draft
alongside all descendants. Onion skins follow each child's loop, hold and start
settings. Solo isolates a row from the open timeline. The inline editing stage
continues to show only the open timeline.

Use the selector at the top of the IDE dock to open a parent or direct child
on the same form. Apply edits before switching. If a draft is dirty, switching
offers to discard it or cancel navigation.

## Linked track motion

Give a track a unique name with **Rename** and apply its keys. In another
timeline on the same form, right-click a destination track and choose
**Link motion from**. The source needs an explicit track name and at least
one key. The receiving track keeps its own control, clock and original keys.
It samples the source's absolute poses at the receiving frame. Changes to
the source appear on the next evaluation. Links use one level of local keys.

Linked keys are read-only. **Make independent** copies the current source keys
over the local keys. **Unlink** restores the original local keys. Both actions
support Undo. If the name becomes ambiguous, changes or loses its keys, the
track displays **[missing]** and falls back to its local keys. Removing the
source timeline clears the reference. The published properties are
SourceTimeline and SourceTrackName.

In the harness, open **FMX preview** to see the smaller circle on the child
timeline. Choose **Link motion from** and **Orbit / Glide** on the ball to
try the same motion on the parent's clock.

## Motion paths and animation presets

Select a span between two visible keys and enable **Drag motion path**.
Drag anywhere in the outline stage to offset the midpoint of the path.
The guide follows the control's top-left position. **Straighten** removes the
bend. Dragging a hold converts it to a linear tween. Existing easing determines
how fast the control travels along the path. A path has one bend per span.
Disable path mode to move poses again.

For a quick animation, choose Fade in, Fade out, Slide in, Pulse, Spin or
Bounce. Set the length in frames (both endpoints included, at least four)
and click **Apply preset (frames)**. The preset starts at the playhead and
extends the document when needed. It replaces the starting pose and its
outgoing easing with editable keys. The editor blocks an existing custom
curve or path at the start and any later key within the requested interval.
Undo removes the entire preset in one step. Fade out ends at zero opacity
while the control remains visible.

Ruler flags mark named frames. Text appears where there is room. Arrows
identify tweens and arcs indicate spans with a bend.

MotionKeys versions 1 through 3 are readable. Paths use version 3, custom
easing on straight tracks uses version 2, and other tracks use version 1.
Upgrade the runtime and design package together before saving custom curves or paths.

## Runtime

The editor numbers frames starting at 1. The API starts at 0. MotionKeys is a
versioned list in the FMX stream. A key owns the interval up to the next key,
with the last pose held to the end. The first frame before any key is blank.
Each track references a real control. Use one track per control.

```pascal
// Uses MotionCore, MotionTimeline. Ball is an existing unaligned TCircle.
var Track := Motion.Tracks.Bind(Ball);
var Pose := Track.Capture;
Track.Channel.Put(0, Pose, meIn);
Pose.Y := 250;
Track.Channel.Put(30, Pose, meHold);
Motion.Seek(0);
Motion.Play;
```

Stop pauses. Seek updates the bound controls without firing OnFrame. Play
resumes from the current frame. OnFrame signals a newly displayed playback
frame. The elapsed-time clock can skip intermediate frames during stalls.
Do not use this event for actions that must run on every crossed frame.
FrameCount supports 1 to 1,000,000. Shortening it preserves out-of-range keys.

### Named frames

Edit FrameLabels in the Object Inspector, one name and zero-based index per
line. Names ignore case. Labels stay at absolute frame numbers while retiming.

```pascal
Motion.FrameLabels.Values['Contact'] := '30';
Motion.GotoAndStop('contact'); // editor frame 31
Motion.GotoAndPlay(0);
```

TryGetLabelFrame returns False for unknown, duplicate or invalid entries.
Jumping to an invalid name raises EArgumentException without changing playback.

## Docked authoring

Double-click TMotionTimeline to open the dock. The component context menu
also offers a modal dialog. The original TTimeLine keeps its own dock.

1. Select one bound FMX control on the same designer to select its track.
   For a new control, select it and click **+ Track**.
2. Choose a frame. **Capture pose** records the current control properties.
   With **Auto key** checked, changes to the selected control's position,
   scale, rotation, opacity or visibility record a full pose in the draft.
   The monitor samples every 125 ms and groups changes within 500 ms.
   It pauses during playback, on hidden or locked tracks and while scrubbing.
   Changes between samples may be missed. Capture pose records explicitly.
3. Click **FMX preview** to play or scrub against separate visual controls.
   The inline preview remains an outline editor. Close the FMX window to stop
   updates. Reopen it to preview again.
4. **Apply** commits the tracks and duration and marks the designer modified.
   **Revert** discards the draft and reloads current data. Changes to source
   tracks or duration made outside the panel block Apply until you reload.
   Apply before saving or closing the designer. Closing the designer or
   deleting the timeline disposes of unapplied edits.

Editing a control in the Form Designer changes the actual component. Timeline
undo and Revert affect the animation draft only. Scrubbing never writes poses
to those controls. Selection sync runs from the designer to the timeline only.

The FMX window uses visual copies for standard circles, ellipses, rectangles,
images, buttons, labels and text. Other controls get named placeholders.
Use a common parent and Align=None except for direct masked children.
Visual copies omit custom styles, effects and general layout hierarchies. Draw order follows the tracks.
The preview loops independently of the runtime Loop property.

To regression-test the original editor, open the original demo, switch between
two timelines, scrub past both edges, cancel a deletion, confirm a deletion
on a disposable copy, then delete the selected timeline and close the form.

## Standalone editor harness

On a Windows desktop, run **Capture.cmd** next to MotionHarness.exe. The
launcher creates a fresh folder and opens it after capturing timeline.bmp,
lanes.bmp, curve.bmp and graph.bmp. This uses the actual standalone editor on disposable
data. It omits the IDE dock and does not run the regression suite. For a
source build use Tests/Capture.cmd after building into build.


Build Tests/MotionHarness.dpr as a Windows console application and run it
without arguments to try the editor on a disposable two-track animation.
Use -dock for a resizable host with Apply and Revert. The harness and IDE
share the same VCL form, preview, curve dialog, handlers and draft commit logic.
MotionRegistration and MotionDock provide the IDE-specific integration.

On Windows, Tests/verify.cmd includes the harness in its Win32 checks.
For a Win64 build, use a RAD Studio command prompt at the repository root.

```bat
if not exist build mkdir build
dcc64 -B -Ebuild -N0build Tests\MotionTests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionClipTests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionAudioTests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionExportTests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionGIFTests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionShapeTests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionSceneTests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionPropertyTests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionAVITests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionHTMLTests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionSymbolTests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionPresetTests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionFMXTests.dpr
dcc64 -B -Ebuild -N0build Tests\MotionHarness.dpr
build\MotionHarness.exe -test -capture
```

The automated mode clicks buttons and invokes the real keyboard and pointer
handlers. It checks Cancel, locked edits, key creation, pose dragging,
retiming, undo/redo, blank keys, custom easing and Apply. It then tests
repeated embedded commits, external edit conflicts, Revert, target selection,
auto key, FMX preview and disposal while playing. Optional -capture
writes timeline.bmp, lanes.bmp, curve.bmp and graph.bmp in the working directory. A passing run
prints PASS and exits with code 0. Use a desktop session.

On Linux, copy the fourteen Win64 executables into build and run
`bash Tests/run-wine.sh build`. Set WINE to the path of your Wine launcher
if necessary. Without DISPLAY the script uses xvfb-run (requires Xvfb and
xauth). Wine needs local Unix socket support. Use a dedicated Wine prefix.

The harness doesn't verify physical input routing, IDE docking, Object
Inspector notifications or IDE persistence. Test those in RAD Studio.
