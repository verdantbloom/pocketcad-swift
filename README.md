# pocketcad-swift

Parametric CAD (FreeCAD-style): Swift for iPhone and iPad. Part of [pocketcad](https://github.com/verdantbloom/pocketcad).

Status: first version. It opens a `.pcad` file or a sample, shows the solid, and exports STL. Editing comes next.

- [SPEC.md](SPEC.md): what gets built, milestone by milestone
- [RESEARCH.md](RESEARCH.md): sources, and what was not verified
- [Shared file format](https://github.com/verdantbloom/pocketcad/blob/main/SPEC.md), which overrides this repo's SPEC.md where they differ
- [Shared test fixtures](https://github.com/verdantbloom/pocketcad/tree/main/fixtures/cad)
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

The shared fixtures are read from `../fixtures/cad`, which is where they are when this repo is checked out inside
[pocketcad](https://github.com/verdantbloom/pocketcad). Anywhere else, set `POCKETCAD_FIXTURES` to that folder.

The app needs a Mac with Xcode 26 or newer. Open `App/PocketCAD.xcodeproj` and run the `PocketCAD` scheme. For a real
device, pick your own team under Signing. CI builds the app without signing, runs it on a simulated iPhone, and keeps
the screenshots as an artifact of the run.

## Feedback and the network

The app uses the network for one thing: *Open > Send feedback*. What you write there becomes a **public** issue in this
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

- `Sources/PocketCADCore`: documents, checks, tessellation, evaluation, STL, camera. Pure Swift, no Apple frameworks
- `Sources/PocketCADKernel`: booleans, through Manifold's C API
- `Sources/Feedback`: what the feedback form sends, and the queue of what still has to go. Knows nothing about CAD
- `Sources/PocketCADConformance`, `Sources/pocketcad`: fixture runner and command line tool
- `ThirdParty/manifold`: Manifold v4.0.0, unmodified. `scripts/vendor-manifold.sh --check` compares it with upstream
- `App`: the iOS app, its samples and its tests

## Licence

0BSD. Third-party dependencies keep their own licences, see [THIRD-PARTY.md](THIRD-PARTY.md).
