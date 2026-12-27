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

## Layout

- `Sources/PocketCADCore`: documents, checks, tessellation, evaluation, STL, camera. Pure Swift, no Apple frameworks
- `Sources/PocketCADKernel`: booleans, through Manifold's C API
- `Sources/PocketCADConformance`, `Sources/pocketcad`: fixture runner and command line tool
- `ThirdParty/manifold`: Manifold v4.0.0, unmodified. `scripts/vendor-manifold.sh --check` compares it with upstream
- `App`: the iOS app, its samples and its tests

## Licence

0BSD. Third-party dependencies keep their own licences, see [THIRD-PARTY.md](THIRD-PARTY.md).
