# cad-swift: research findings

Date of research: 2026-12-26. Five research subagents ran in parallel (FreeCAD feature inventory; kernels
usable from Swift; rendering and touch/Pencil; licences, App Store, formats, testing, Mac access;
parametric-core design). The track lead then re-checked the claims the design rests on.

Marking used in this file:

- **[V]** checked by the track lead against the primary source named, on the date above.
- **[S]** reported by a research subagent with a source URL; not re-checked by the lead.
- **[U]** UNVERIFIED: no primary source was read. Treat as a lead, not a fact.

Nothing was installed, built or run. No claim below is a measurement made by this project.

---

## 1. Toolchain: Swift on this machine

- **[V]** swift.org's release feed lists Swift 6.4.2 (2026-10-29), 6.4.3 (2026-11-19) and 6.4.4
  (2026-12-14), each with "Ubuntu 26.04" among its platforms, next to Ubuntu 22.04 and 24.04.
  https://www.swift.org/api/v1/install/releases.json
- **[V]** `swift` is not on PATH on the dev machine (`which swift` returns nothing).
- **[V]** C++ interoperability is supported in Swift 5.9 and later, "for development and deployment on all
  platforms that Swift supports". On Ubuntu the default C++ standard library is libstdc++; libc++ can be
  selected, and the page lists `libc++-20-dev` for Ubuntu 26.04. C++ types that import as reference types
  need iOS 16.4 / macOS 13.3 or later. A C++14 or newer standard is required.
  https://www.swift.org/documentation/cxx-interop/status/
- **[S]** SwiftPM C++ interop is enabled per target with `swiftSettings: [.interoperabilityMode(.Cxx)]`.
  https://www.swift.org/documentation/cxx-interop/project-build-setup/
- **[V]** Swift Testing (swiftlang/swift-testing) is Apache-2.0 (LICENSE.txt header).
  https://raw.githubusercontent.com/swiftlang/swift-testing/main/LICENSE.txt
- **[U]** That Swift Testing ships inside the Linux 6.4 toolchain and runs under `swift test` there.
  Expected, not read on a primary page. XCTest is the fallback.
- **[U]** libFuzzer through `swiftc -sanitize=fuzzer` on Linux, and coverage through `llvm-cov`.
- **[S]** SwiftCheck (property testing) is MIT but its last push was 2022-04-03: stale, do not depend on it.
  https://github.com/typelift/SwiftCheck
- **[S]** pointfreeco/swift-snapshot-testing is MIT. Linux support **[U]**. Not needed by this design.

## 2. Geometry kernels

### 2.1 Manifold (C++)

- **[V]** Apache-2.0. https://raw.githubusercontent.com/elalish/manifold/master/LICENSE
- **[V]** Newest release tag is `v4.0.0` (tags end v3.5.4, v3.5.5, v4.0.0; `git ls-remote --tags`).
  `master` declares version 4.1.0-alpha.0. Release date of v4.0.0 **[U]**.
- **[V]** C++17 by default; CMake 3.18 minimum; options include `MANIFOLD_PAR` (default OFF),
  `MANIFOLD_NO_THREADS`, `MANIFOLD_NO_IOSTREAM`, `MANIFOLD_CBIND` (default ON).
  https://raw.githubusercontent.com/elalish/manifold/master/CMakeLists.txt
- **[V]** README: "Manifold no longer has **any** required dependencies"; TBB is optional and only used
  with `MANIFOLD_PAR=ON`. "Only CMake and a C++ compiler are required". Stated primary goal: "guaranteed
  manifold output without caveats or edge cases". Input must be manifold, otherwise an error status.
  README also says: "Please avoid saving to STL files! They are lossy and inefficient" and recommends 3MF.
  The user list in the README includes OpenSCAD, Blender, Nomad Sculpt (an iPad app) and Valence 3D
  (an iPad app). https://raw.githubusercontent.com/elalish/manifold/master/README.md
- **[V]** Official C binding lives in `bindings/c` (files: `manifoldc.cpp`, `box.cpp`, `cross.cpp`,
  `rect.cpp`, `conv.cpp`, `conv.h`, `include/manifold/manifoldc.h`, `types.h`).
  https://github.com/elalish/manifold/tree/master/bindings/c
- **[V]** `manifoldc.h` on master (623 lines) declares, among others: `manifold_boolean`,
  `manifold_batch_boolean`, `manifold_union`, `manifold_difference`, `manifold_intersection`,
  `manifold_extrude`, `manifold_revolve`, `manifold_hull`, `manifold_minkowski_sum`,
  `manifold_minkowski_difference`, `manifold_split_by_plane`, `manifold_trim_by_plane`, `manifold_slice`,
  `manifold_project`, `manifold_transform`, `manifold_mirror`, `manifold_warp`, `manifold_simplify`,
  `manifold_refine_to_tolerance`, `manifold_level_set`, `manifold_volume`, `manifold_surface_area`,
  `manifold_bounding_box`, `manifold_genus`, `manifold_num_tri`, `manifold_is_empty`, `manifold_status`,
  `manifold_error_string`, `manifold_epsilon`, `manifold_original_id`, `manifold_as_original`,
  `manifold_reserve_ids`, `manifold_meshgl64`, `manifold_of_meshgl64`, `manifold_get_meshgl64`,
  `manifold_meshgl64_face_id`, `manifold_meshgl64_run_original_id`, `manifold_meshgl64_run_index`,
  `manifold_meshgl64_run_transform`, `manifold_meshgl64_merge_from_vert`,
  `manifold_cross_section_of_polygons`, `manifold_cross_section_offset` (join types square, round, miter,
  bevel), `manifold_triangulate`, and an execution context with `..._cancel`, `..._cancelled`,
  `..._progress`.
  https://raw.githubusercontent.com/elalish/manifold/master/bindings/c/include/manifold/manifoldc.h
- **[V]** Error enum in the C binding: `NO_ERROR`, `NON_FINITE_VERTEX`, `NOT_MANIFOLD`,
  `VERTEX_OUT_OF_BOUNDS`, `PROPERTIES_WRONG_LENGTH`, `MISSING_POSITION_PROPERTIES`,
  `MERGE_VECTORS_DIFFERENT_LENGTHS`, `MERGE_INDEX_OUT_OF_BOUNDS`, `TRANSFORM_WRONG_LENGTH`,
  `RUN_INDEX_WRONG_LENGTH`, `FACE_ID_WRONG_LENGTH`, `INVALID_CONSTRUCTION`, `RESULT_TOO_LARGE`,
  `INVALID_TANGENTS`, `CANCELLED`.
  https://raw.githubusercontent.com/elalish/manifold/master/bindings/c/include/manifold/types.h
- **[V]** Provenance fields in `mesh.h`: `runIndex`, `runOriginalID` ("be sure to set unique values from
  ReserveIDs()"), `runTransform`, `mergeFromVert`, and `faceID`: "Length NumTri, contains the source face
  ID this triangle comes from. Simplification will maintain all edges between triangles with different
  faceIDs. Input faceIDs will be maintained to the outputs." faceIDs must be in [0, INT_MAX].
  https://raw.githubusercontent.com/elalish/manifold/master/include/manifold/mesh.h
- **[V]** `MeshGL` is `MeshGLP<float>`, `MeshGL64` is `MeshGLP<double, uint64_t>`; the default relative
  precision for factory-built meshes is float epsilon.
  https://raw.githubusercontent.com/elalish/manifold/master/include/manifold/common.h
- **[V]** v3.5.0 release notes state Manifold was pushed "to be double-precision deterministic across
  architectures". https://github.com/elalish/manifold/releases
  **[U]** whether that covers the TBB-parallel build. This design builds serial, which sidesteps it.
- **[S]** `CircularQuality` defaults: `minAngle` 10 degrees, `minEdgeLength` 1.0; explicit `segments` > 2
  wins; automatic counts round up to a multiple of four. Not used by this design (we tessellate ourselves).
- **[S]** `CrossSection::Offset(delta, JoinType::Round, ...)` exists; `Refine`, `RefineToTolerance`,
  `SmoothByNormals`, `CalculateNormals` exist. They are subdivision and shading tools, not constant-radius
  edge fillets.
- **[S]** v3.4.0 notes call Minkowski "slow and memory-intensive".
- **[U]** Published performance numbers. The README only says "dramatically faster" than OpenSCAD.
- **[U]** That the C binding (`bindings/c/*.cpp`) compiles as a SwiftPM C++ target on Linux and iOS.
  Strongly suggested by 2.2, which compiles `src/` that way, but nobody here has built it.

### 2.2 manifold-swift (existing Swift package)

- **[V]** MIT. https://raw.githubusercontent.com/tomasf/manifold-swift/main/LICENSE
- **[V]** Listed in Manifold's own README binding table (Swift, SPM, external).
- **[V]** `Package.swift`: tools version 6.0; platforms macOS 13, iOS 16, tvOS 16, watchOS 9, visionOS 1;
  targets `Clipper2`, `oneTBB`, `ManifoldCPP`, `ManifoldBridge`, `Manifold3D`; C++17; Manifold, Clipper2
  and a oneTBB fork are git submodules; `Manifold3D` uses `.interoperabilityMode(.Cxx)`; Linux, Windows,
  Android and WASI appear in its platform conditions; one upstream source file
  (`src/cross_section/cross_section_boolean2.cpp`) is excluded with the comment that upstream offers two
  CrossSection backends. Latest tag 1.2.1.
  https://raw.githubusercontent.com/tomasf/manifold-swift/main/Package.swift
- **[V]** README: clients "need to enable C++ interoperability"; "covers most of the Manifold API"; badge
  lists Linux. https://raw.githubusercontent.com/tomasf/manifold-swift/main/README.md
- **[U]** Which Manifold commit it pins; whether it exposes `faceID` and `runOriginalID`; whether its CI
  actually runs on Linux (the badge says so; the workflow file was not read).

This package is the proof that SwiftPM can compile Manifold without CMake, and is the reference for our
own packaging.

### 2.3 SwiftManifold (pure Swift port)

- **[V]** Apache-2.0; a single tag `0.1.0`. https://github.com/artembobkin/SwiftManifold
- **[S]** Claims bit-for-bit parity with sequential C++ Manifold at an upstream commit after 3.5.1;
  ports booleans, extrude, revolve, hull, level set, split, volume, area, Minkowski, smoothing; does
  **not** port CrossSection or ExecutionContext; last push 2026-11-03; single author.
- Value to this project: a no-C++ fallback, and possibly the only kernel usable inside Swift Playgrounds
  on iPad (**[U]**).

### 2.4 manifold-rust

- **[V]** Apache-2.0. Tags up to v0.19.6. Manifold's README describes it as "a native Rust port ... which
  passes Manifold's full test suite with identical results and has no C++ dependency".
  https://github.com/larsbrubaker/manifold-rust
- **[S]** Port of Manifold v3.5.4; ships `ffi/manifold_rs.h` and builds `cdylib` and `staticlib`; adds an
  exact-rational "robust" boolean engine; repository created 2026-03-29.
- **[U]** Linking recipe: prebuilt `libmanifold_rs.a` behind a SwiftPM system-library or binary target;
  SwiftPM cannot run cargo. For iOS: rustup targets `aarch64-apple-ios` and `aarch64-apple-ios-sim`, then
  an XCFramework, which needs Xcode on a Mac.

### 2.5 OpenCascade (OCCT)

- **[S]** LGPL-2.1 with the Open CASCADE exception; current tag V8_0_2 (2026-11-22).
  https://dev.opencascade.org/resources/licensing
- **[S]** Exception text: "The object code (i.e. not a source) form of a 'work that uses the Library' can
  incorporate material from a header file that is part of the Library. As a special exception ... you may
  distribute such object code incorporating material from header files provided with the Open CASCADE
  Technology libraries ... under terms of your choice, provided that you give prominent notice in
  supporting documentation ... that it makes use of or is based on facilities provided by the Open
  CASCADE Technology software."
  https://raw.githubusercontent.com/Open-Cascade-SAS/OCCT/master/OCCT_LGPL_EXCEPTION.txt
- Reading (not legal advice, **[U]**): the exception covers header material only; the LGPL relinking duty
  for the library itself remains, which is awkward for a statically linked App Store binary.
- **[S]** OCCTSwift (SecondMouseAU) is LGPL-2.1, wraps OCCT 8.0.2 and ships a prebuilt XCFramework for
  macOS and iOS; Linux is not mentioned. https://github.com/SecondMouseAU/OCCTSwift
- **[U]** OCCT binary size on iOS.

### 2.6 Others

- **[V]** Euclid: MIT. https://raw.githubusercontent.com/nicklockwood/Euclid/main/LICENSE.md
  **[S]** Pure Swift, runs on Linux, BSP-based CSG credited to csg.js, used by ShapeScript. No manifold
  guarantee is claimed.
- **[S]** truck (Rust B-rep): Apache-2.0, no C API listed. Fornjot: 0BSD, self-described "early-stage and
  experimental". Maturity of truck's booleans **[U]**.
- **[V]** Clipper2: Boost Software License 1.0.
  https://raw.githubusercontent.com/AngusJohnson/Clipper2/main/LICENSE
- **[V]** oneTBB: Apache-2.0. https://raw.githubusercontent.com/uxlfoundation/oneTBB/master/LICENSE.txt

### 2.7 Sketch constraint solvers

- **[S]** SolveSpace / libslvs: GPL-3.0-or-later. Not usable (see section 5).
  https://github.com/solvespace/solvespace
- **[S]** FreeCAD planegcs: `SPDX-License-Identifier: LGPL-2.1-or-later`, depends on Eigen. Algorithms
  `BFGS`, `LevenbergMarquardt`, `DogLeg` (default DogLeg). Reports `dofs`, `conflictingTags`,
  `redundantTags`, `partiallyRedundantTags`. Diagnosis by full-pivot Householder QR of the transposed
  Jacobian. Defaults: `maxIter` 100, convergence 1e-10, QR pivot threshold 1e-13, LM `eps` 1e-10 and
  `tau` 1e-3.
  https://raw.githubusercontent.com/FreeCAD/FreeCAD/main/src/Mod/Sketcher/App/planegcs/GCS.h
  https://raw.githubusercontent.com/FreeCAD/FreeCAD/main/src/Mod/Sketcher/App/planegcs/GCS.cpp
- **[S]** SolveSpace solves by modified Newton with a least-squares step using rank-revealing QR, computes
  DOF as `n - rank`, and has a substitution pre-pass.
  https://raw.githubusercontent.com/solvespace/solvespace/master/src/system.cpp
- **[S]** No permissively licensed embeddable 2D constraint solver and no pure-Swift one were found (the
  search was not deep).
- **[U]** Dragging strategy, decomposition into subsystems, and solve times in either project.

## 3. FreeCAD feature inventory

- **[S]** Workbenches: Assembly, BIM, CAM, Draft, FEM, Inspection, Material, Mesh, OpenSCAD, PartDesign,
  Part, Points, Reverse Engineering, Robot, Sketcher, Spreadsheet, Surface, TechDraw and others.
  https://wiki.freecad.org/Workbenches
- **[S]** Part is a CSG workflow of independent solids; PartDesign is a feature-based Body where each
  feature builds on the previous result. https://wiki.freecad.org/Part_Workbench
  https://wiki.freecad.org/PartDesign_Workbench
- **[S]** Sketcher constraint enum in source: `None, Coincident, Horizontal, Vertical, Parallel, Tangent,
  Distance, DistanceX, DistanceY, Angle, Perpendicular, Radius, Equal, PointOnObject, Symmetric,
  InternalAlignment, SnellsLaw, Block, Diameter, Weight, Group, Text`. The GUI adds Lock (DistanceX plus
  DistanceY). Dimensional constraints can be driving or reference, named, and expression-driven. A line
  has 4 DoF; fully constrained means 0 DoF.
  https://raw.githubusercontent.com/FreeCAD/FreeCAD/main/src/Mod/Sketcher/App/Constraint.h
  https://wiki.freecad.org/Sketcher_Workbench
- **[S]** PartDesign confirmed on the wiki page: Body, Sketch, Pad, Pocket, additive and subtractive
  primitives, datum planes, local coordinate systems. **[U]** from that fetch (the page was truncated):
  Revolution, Groove, Loft, Pipe, Fillet, Chamfer, Draft, Thickness, Hole, LinearPattern, PolarPattern,
  Mirrored, MultiTransform, Boolean. These are well known to exist.
- **[S]** Topological naming: 1.0 was the first stable release with Realthunder's algorithm; the wiki
  still recommends datum planes and local coordinate systems for robust models.
  https://wiki.freecad.org/Topological_naming_problem
- **[S]** FCStd is a zip holding `Document.xml` (objects and typed properties), `GuiDocument.xml`
  (presentation), and `.brp` OpenCASCADE B-rep blobs. https://wiki.freecad.org/File_Format_FCStd
- **[S]** Expressions support maths functions; named sketch constraints can be referenced.
  https://wiki.freecad.org/Expressions
- **[S]** FreeCAD is LGPL-2.1. https://github.com/FreeCAD/FreeCAD/blob/main/LICENSE
- **[U]** FreeCAD's current stable version number. The wiki mixes "1.0", "1.1" and "26.3" labels.
- **[U]** Everything about Shapr3D, Onshape mobile, Fusion mobile, uMake feature sets and gestures. No
  vendor page with a feature list was retrieved. The interaction model in SPEC.md is therefore our own
  design and must be validated by using those apps, not by citing them.

Feasibility on a mesh kernel (design judgement by the lead, informed by the above):

| Feature | On a mesh kernel |
|---|---|
| Primitives, transform, union/subtract/intersect | Direct |
| Pad/pocket from a sketch, revolve/groove | Direct (we generate the swept mesh, the kernel does the boolean) |
| Linear/polar pattern, mirror | Direct (copies plus union) |
| Hole | Direct (profile revolve, subtract) |
| Rounded and chamfered profile corners | Direct in 2D, before extrusion |
| Shell, offset | Approximate; planar-faced convex cases only at first |
| Fillet/chamfer on an arbitrary 3D edge | Hard; no kernel support; restricted cases only |
| Loft, sweep | Feasible for compatible profiles; later |
| STEP/IGES, NURBS, exact blends, FCStd geometry | Needs B-rep; out |
| TechDraw-style drawings | Approximate from feature edges; out of scope |

## 4. Rendering and input

- **[V]** SceneKit is marked Deprecated on every platform ("iOS 8.0-26.0 Deprecated").
  https://developer.apple.com/documentation/scenekit
- **[S]** The Simulator's Metal feature set differs "significantly" from Apple GPUs.
  https://developer.apple.com/documentation/metal/developing-metal-apps-that-run-in-simulator
- **[S]** `DocumentGroup` works with `FileDocument`; the app must declare `CFBundleDocumentTypes` and
  export the custom type under `UTExportedTypeDeclarations`.
  https://developer.apple.com/documentation/swiftui/documentgroup
- **[S]** Pencil touches carry azimuth, altitude and force, some as estimates updated later
  (`estimatedPropertiesExpectingUpdates`).
  https://developer.apple.com/documentation/uikit/handling-input-from-apple-pencil
- **[S]** `UIPencilInteraction` delivers double-tap and squeeze on "certain models"; `UIPencilHoverPose`
  exists. https://developer.apple.com/documentation/uikit/uipencilinteraction
- **[V]** Apple Pencil compatibility page (published 2026-11-05): Pencil Pro works only with listed iPad
  Pro, iPad Air and iPad mini models on iPadOS 17.5 or later. Apple Pencil (USB-C) works with listed
  iPads "and with iPhone Duo with iOS 27.2". So Pencil input on iPhone exists on exactly one listed
  model; every other iPhone is finger-only. https://support.apple.com/en-us/108937
- **[V]** HIG: "a button needs a hit region of at least 44x44 pt".
  https://developer.apple.com/design/human-interface-guidelines/buttons
- **[U]** Which Pencil model supports hover, double-tap, squeeze and barrel roll individually;
  `UIHoverGestureRecognizer` behaviour with Pencil; `UIPointerInteraction` and `UIKeyCommand` details;
  coalesced and predicted touch APIs (standard UIKit, not re-read).
- **[U]** Triangle budgets on current iPhones. No sourced number exists in this research. All figures in
  SPEC.md are targets to be measured.
- **[U]** CAD viewport techniques (edge pass with depth bias, ID-buffer picking, section caps) are
  general graphics practice; no source was fetched.

## 5. Licences and distribution

- **[S]** FSF position: the App Store terms' usage rules impose restrictions that the GPL forbids; the
  FSF applies this to all GPL and AGPL versions; GNU Go was removed in 2010.
  https://www.fsf.org/blogs/licensing/more-about-the-app-store-gpl-enforcement
- **[S]** VLC for iOS is MPL-2.0 today (secondary source: Wikipedia).
  https://en.wikipedia.org/wiki/VLC_media_player  The 2010-2011 removal and relicensing history **[U]**.
- **[S]** ShapeScript (MIT, built on Euclid, Swift) ships on the Mac and iOS App Stores: an open-source
  Swift modelling app on the store exists. https://github.com/nicklockwood/ShapeScript
- **[U]** LGPL relinking mechanics on iOS and LGPL-3 installation-information concerns.
- **[U]** Apache-2.0 duties as applied here (ship licence text, carry NOTICE content, mark changed
  files). Standard reading of the licence; the licence text itself was not re-read for this document.
- **[U]** AltStore, EU alternative marketplaces, their requirements.

## 6. Getting a Mac, or doing without one

- **[V]** Xcode and Apple SDKs Agreement, opening note: "USE OF APPLE SOFTWARE IS GOVERNED BY THIS
  AGREEMENT AND IS AUTHORIZED ONLY FOR EXECUTION ON AN APPLE-BRANDED PRODUCT RUNNING MACOS. ANY OTHER
  DOWNLOAD OR USE OF APPLE SOFTWARE IS NOT AUTHORIZED AND IS IN BREACH OF THIS AGREEMENT." "Apple
  Software" is defined as the Xcode Developer Tools and the Apple SDKs.
  https://www.apple.com/legal/sla/docs/xcode.pdf
- **[V]** xtool is MIT and describes itself as a "Cross-platform Xcode replacement". Its Linux install
  guide requires downloading Xcode 27.1's `Xcode.xip` from Apple (login and licence acceptance), from
  which it extracts the iOS SDK, plus `usbmuxd`, plus an Apple login: either an App Store Connect API key
  (paid membership) or password login that "relies on private Apple APIs".
  https://xtool.sh/documentation/xtool/installation-linux/
  Conclusion by the lead: using the extracted SDK on this Ubuntu machine is outside the quoted licence
  grant. It is technically available and is rejected for this project unless the owner decides otherwise.
- **[V]** GitHub Actions: "Use of the standard GitHub-hosted runners is free and unlimited on public
  repositories." The public-repo table lists macOS arm64 runners (3-core M1, 7 GB) under labels
  `macos-latest`, `macos-15`, `macos-26`, `xcode-27`, and Intel under `macos-15-intel`, `macos-26-intel`.
  https://docs.github.com/en/actions/how-tos/write-workflows/choose-where-workflows-run/choose-the-runner-for-a-job
  https://docs.github.com/en/billing/concepts/product-billing/github-actions
- **[S]** Private repositories: standard macOS runner 0.062 USD per minute against Linux 0.006 USD per
  minute. https://docs.github.com/en/billing/reference/actions-runner-pricing
- **[U]** Which Xcode versions each macOS runner image carries.
- **[V]** Apple Developer Program: "99 USD per membership year". Fee waiver exists for nonprofits,
  accredited educational institutions and government entities, and explicitly not for individuals or
  sole proprietors. https://developer.apple.com/programs/whats-included/
  https://developer.apple.com/support/membership-fee-waiver/
- **[V]** Xcode Cloud: 25 compute hours per month "Included with Apple Developer Program membership";
  100 hours for 49.99 USD per month. https://developer.apple.com/xcode-cloud/
- **[V]** Free Personal Team: up to 10 App IDs and 3 devices, 3 apps per device, and provisioning
  profiles "expire 7 days from issuance"; rebuild and reinstall after expiry. Distribution needs program
  membership. https://developer.apple.com/support/compare-memberships/
- **[V]** App Store upload rules: built with Xcode 26 or later and an iOS/iPadOS 26 SDK (since
  2026-04-28); must target iOS 13 or later (since 2026-09-09); DSA trader status required for EU
  distribution (since 2025-02-17); app privacy details required at submission.
  https://developer.apple.com/news/upcoming-requirements/
- **[U]** That an iOS Simulator build and XCTest run need no signing identity (expected).
- **[U]** That a signed build can be produced on a hosted macOS runner with an App Store Connect API key
  and delivered to a phone through TestFlight without the owner ever touching a Mac (believed to work
  through `xcodebuild -allowProvisioningUpdates` with an authentication key; not read on a primary page).
- **[U]** Prices of MacinCloud, AWS EC2 Mac (and its minimum allocation period), Scaleway Mac mini,
  Codemagic, Bitrise, CircleCI, and of a used Mac mini. None was retrieved; none is quoted.
- **[U]** Swift Playgrounds on iPad as a way to build the app without a Mac, and whether it accepts
  packages with C++ targets.
- **[U]** Privacy manifest and export compliance specifics.

## 7. File formats

All **[U]** against the specifications themselves; background knowledge only.

- Binary STL: 80-byte header, little-endian uint32 triangle count, then 50 bytes per triangle (normal and
  three vertices as float32, 2-byte attribute). Unitless, no topology.
- 3MF: zip (OPC) with an XML core model, carries units, designed for manifold solids; recommended by
  Manifold's README over STL **[V]**. Specification licence and whether store-only zip entries are
  acceptable to common slicers **[U]**.
- OBJ, glTF 2.0, USDZ (AR Quick Look), SVG and DXF for 2D, STEP (ISO 10303-21): not researched to
  primary sources.

## 8. Tessellation, numerics, JSON

- **[S]** OpenSCAD defaults `$fa` = 12 degrees, `$fs` = 2 mm, `$fn` = 0; shapes are inscribed polygons;
  the manual warns not to rely on the fragment formula.
  https://en.wikibooks.org/wiki/OpenSCAD_User_Manual/Other_Language_Features
- Sagitta relation (derivation, not a citation): an inscribed regular polygon of n sides on radius r
  deviates by r(1 - cos(pi/n)); so n = ceil(pi / acos(1 - tol/r)).
- **[S]** swift-foundation's `JSONEncoder` has `.sortedKeys`; non-finite numbers throw by default; number
  output uses `Double.description` (shortest round-trip form).
  https://raw.githubusercontent.com/apple/swift-foundation/main/Sources/FoundationEssentials/JSON/JSONEncoder.swift
- **[U]** Whether the Linux toolchain's Foundation behaves identically to Apple's for JSON. Covered by a
  golden-file test in M0 instead of trust.
- **[U]** Bit-exact agreement of `sin`/`cos` across Swift, JS, Rust and Kotlin runtimes. Not needed: the
  shared conformance tolerance is 1e-3.

## 9. Claims the design rests on, and their status

| Claim | Status |
|---|---|
| Swift toolchain exists for Ubuntu 26.04 | [V] |
| Manifold is Apache-2.0 with no required dependencies and an official C binding | [V] |
| The C binding exposes booleans, face IDs, original IDs, volume, status, cancellation | [V] |
| Face IDs survive booleans | [V] (header documentation; behaviour to be tested in M0) |
| SwiftPM can compile Manifold's C++ without CMake | [V] by existence of manifold-swift's manifest; not built here |
| SwiftPM can compile `bindings/c` too, on Linux and iOS | [U], first spike of M0 |
| Swift/C++ interop is not needed if we go through the C header | Design inference, [U] until built |
| GPL and LGPL libraries are unsafe for an App Store binary | [S] for GPL; [U] for LGPL detail |
| SceneKit is deprecated, so the renderer is Metal | [V] |
| Free macOS CI exists for public repositories | [V] |
| The iOS SDK may not be used on Linux | [V] (licence text) |
| A paid membership costs 99 USD per year and includes 25 Xcode Cloud hours per month | [V] |

## M0 kernel spike, 2026-12-27: result

Route (a) of SPEC.md section 5.2 works. Manifold's `src/` and `bindings/c` compile unmodified as one SwiftPM C++
target, with Swift 6.4.4 on Ubuntu 26.04, and Swift calls them through the C header without C++ interop. Vendored:
tag v4.0.0, commit 2800e3b453e4c16b4c28530d8cdaa6451d423369. Routes (b) and (c) were not tried.

- `version.h` is normally generated by CMake. `scripts/vendor-manifold.sh` fills in the template.
- `MANIFOLD_PAR=-1` gives the single-threaded build, so there is no TBB dependency.
- `-ffp-contract=off` needs `unsafeFlags`. SwiftPM accepts that in a root or local package, but refuses it in a
  package that is fetched by version.
