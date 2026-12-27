# pocketcad-swift

Parametric CAD (FreeCAD-style): Swift for iPhone and iPad. Part of [pocketcad](https://github.com/verdantbloom/pocketcad).

Status: an editor for box, cylinder, sphere, extrude, move and turn, union, subtract and intersect, and for sketches with
constraints that are padded or cut out as a pocket (format version 2). Corners of sketches and edges of solids can be
rounded and bevelled. There is no revolve yet, no sketch on a face and no trimming.

- Add, change, rename, reorder and delete features. The solid is built again with every digit you type. Outlines are
  edited as a list of points. The format has no way to suppress a feature; *Show as result* shows the part up to an
  earlier one instead.
- A change that would break the document is refused, and the reason stands at the number or feature it is about. When a
  solid cannot be built, the last one that worked stays on screen in grey.
- Sketches on XY, XZ or YZ, moved along the normal if wanted: line chain, rectangle, circle, arc, point and construction
  curves. A magnifying glass shows what is under the finger, points go to the grid and to other points, and coordinates
  can be typed. Every constraint of the format can be added to what is chosen. Curves can be dragged while the
  constraints hold.
- A corner between two lines of a sketch can be rounded or bevelled: tap the corner or both lines. Its size is a
  constraint like any other.
- *Round edges* and *Bevel edges* work on the top and bottom outline of a box, cylinder, extrusion or pad, on the opening
  and floor of a pocket, and on the foot of a boss, for whole outlines or single sides. Tap an edge in the 3D view or
  choose it from the list. Edges between a wall and a wall, edges of spheres, and edges that only exist because two solids
  were combined cannot be rounded, and the app says so.
- The panel says how many degrees of freedom are left, which constraints repeat others, and which ones cannot hold
  together. Changing a sketch later builds the solid again. A pocket is a pad and a subtraction made in one step.
- The solver is our own (Levenberg-Marquardt with exact derivatives). A sketch with a constraint that the app does not
  know can be looked at and padded, but not changed until that constraint is deleted.
- Undo and redo, also in the middle of a sketch. Save and *Save as* keep fields the app does not know. The app keeps
  unsaved work when it is ended, with the open sketch, and asks before throwing it away.
- On an iPhone the numbers are below the 3D view, on an iPad and on an iPhone held sideways beside it.

- [SPEC.md](SPEC.md): what gets built, milestone by milestone
- [RESEARCH.md](RESEARCH.md): sources, and what was not verified
- [Shared file format](https://github.com/verdantbloom/pocketcad/blob/main/SPEC.md), which overrides this repo's SPEC.md where they differ
- [Shared test fixtures](https://github.com/verdantbloom/pocketcad/tree/main/fixtures)
- SHARED.md: this track's original format proposal, superseded

## Build and test

The core needs Swift 6.3 or newer, on Linux or macOS. There is nothing else to install.

```sh
swift test --disable-xctest           # all core tests
swift run pocketcad conformance       # the shared fixtures
swift run pocketcad conformance Fixtures
swift run pocketcad eval App/Samples/2-bearing-plate.pcad
swift run pocketcad export App/Samples/2-bearing-plate.pcad --stl plate.stl
```

The shared fixtures are read from `../fixtures/cad` and from `cad-v2`, `cad-v2-solve`, `cad-v2-rims` and `cad-v2-corners`
beside it, which is where they are when this repo is checked out inside [pocketcad](https://github.com/verdantbloom/pocketcad). Anywhere else, set
`POCKETCAD_FIXTURES` to the `cad` folder; the others are looked for beside it.

The app needs a Mac with Xcode 26 or newer. Open `App/PocketCAD.xcodeproj` and run the `PocketCAD` scheme. For a real
device, pick your own team under Signing. CI builds the app without signing, runs it on a simulated iPhone, and keeps
the screenshots as an artifact of the run.

## Feedback and the network

The app uses the network for one thing: *File > Send feedback*. What you write there becomes a **public** issue in this
repository, through the service at `cad.verdantbloom.bar`. Nothing is sent before you tap Send.

- Sent: your words, the kind you picked, the versions of the app and the system, the device model, the window size, the
  time, the number of features and triangles, and the error on screen without names of files or features.
- Sent only while the switch is on: a picture of the app's own window. Titles and names in errors are hidden in it, but
  the part itself is visible.
- Never sent: the document, its name, or anything that identifies the device.
- Without a connection the report waits in the app's private storage, outside backups, and goes when the app is next
  opened. At most 10 reports and 4 MB wait; the oldest pictures and reports make room.

`App/PocketCAD/PrivacyInfo.xcprivacy` declares this, and the use of `UserDefaults` for launch arguments. Apple asks for
both: see [data use](https://developer.apple.com/documentation/bundleresources/describing-data-use-in-privacy-manifests)
and [required reason API](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api).

Tests must never reach the real service. Debug builds send to this machine instead when started with
`-feedbackPort <port>`, and every UI test does that. For another app, copy `Sources/Feedback`, `Tests/FeedbackTests` and
`App/PocketCAD/Feedback`; only `AppFeedback.swift` changes. The view that draws with Metal must implement `DrawsItself`.

## Layout

- `Sources/PocketCADCore`: documents, checks, sketches with their solver and tools, editing with undo, tessellation,
  evaluation, STL, camera. Pure Swift, no Apple frameworks
- `Sources/PocketCADKernel`: booleans, through Manifold's C API
- `Sources/Feedback`: what the feedback form sends, and the queue of what still has to go. Knows nothing about CAD
- `Sources/PocketCADConformance`, `Sources/pocketcad`: fixture runner and command line tool
- `ThirdParty/manifold`: Manifold v4.0.0, unmodified. `scripts/vendor-manifold.sh --check` compares it with upstream
- `App`: the iOS app, its samples and its tests

## Licence

0BSD. Third-party dependencies keep their own licences, see [THIRD-PARTY.md](THIRD-PARTY.md).
