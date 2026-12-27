> **Shared format:** [../SPEC.md](https://github.com/verdantbloom/pocketcad/blob/main/SPEC.md) overrides anything below that disagrees with it.
> This track's required changes are listed in [../RECONCILIATION.md](https://github.com/verdantbloom/pocketcad/blob/main/RECONCILIATION.md).
> **Licence:** settled as 0BSD for this project's own code. Dependencies keep their own licences.

# pocketcad cad-swift: specification

Track: FreeCAD-style parametric CAD for iPhone and iPad, written in Swift. One of eight pocketcad tracks.
Companion files: `RESEARCH.md` (findings and sources, with verification status) and `SHARED.md` (requests
to the shared document format).

Status: M0 is built, and an app that edits every v1 feature, with undo/redo, add/delete/reorder and errors per
feature from M2. Undo keeps whole documents, which share unchanged features, instead of inverse commands. Not built
from M1 and M2: the cache for unchanged features, and of document v2 everything but `sketch`, `pad`, `round` and
`bevel`. Picking in the 3D view finds features and the edges that can be rounded. M3 is built, for fingers: sketches on base planes, the solver, dragging, profiles, pad and pocket.
It differs from the plan below in these points: the shared format decides tolerances and error kinds; the solver does
not eliminate trivial constraints first; redundancy is tested by leaving out one constraint at a time; snapping knows
points, level and upright lines, and the grid; the camera does not move when a sketch is opened. From M4 the corner
fillet and chamfer of sketches are built, and from M7 the restricted 3D ones, both by the rules of the shared format:
`round` and `bevel` work on the end outlines of a prism before it is moved or combined. The app finds that prism
below a boolean by itself. README.md
says how to run them. The text below is the original plan.

Statements about third-party software carry the status given in RESEARCH.md. Anything marked UNVERIFIED
there is repeated as UNVERIFIED here where the design depends on it.

---

## 1. Goals and non-goals

### Goals

1. A parametric solid modeller usable with one hand on a phone and with Pencil and keyboard on an iPad:
   sketch, constrain, pad, pocket, revolve, pattern, combine, edit any earlier parameter, re-evaluate.
2. Opens and saves the shared pocketcad document. Every seed v1 file opens and evaluates per the seed.
3. A platform-independent Swift package, `PocketCADCore`, that holds all modelling logic, all file I/O,
   all view mathematics and all interaction logic, and that builds and passes its tests with Swift on
   Linux with no Apple framework.
4. A thin iOS layer that holds only what cannot exist on Linux: Metal drawing, UIKit and SwiftUI views,
   document plumbing, Pencil and pointer input adapters.
5. Entirely free and open source, with every dependency under a licence compatible with the App Store.
6. Printable output: closed, positively oriented meshes exported as 3MF and STL.

### Non-goals

- Exact B-rep geometry. No NURBS, no STEP or IGES, no reading of FCStd geometry.
- General fillets and chamfers on arbitrary 3D edges (restricted cases only, late).
- Assemblies with joints, 2D drawings, FEM, CAM, BIM, rendering, sculpting.
- Cloud accounts, sync services, telemetry. Files live in the Files app.
- macOS, visionOS or Catalyst targets (the core would allow them; they are not planned).
- Mesh editing of imported meshes beyond using them as a boolean operand. That is the mesh tracks' job.

## 2. Constraints of this track

- The only machine is Ubuntu 26.04. Swift is not installed. No Mac is known to be available.
- An iOS app cannot be compiled, signed, simulated or run there. The Xcode and Apple SDKs Agreement
  authorises the SDK only "for execution on an Apple-branded product running macOS", so extracting the
  iOS SDK on Linux (the xtool route) is rejected as a licence breach, not as a technical impossibility.
- `/home` is nearly full. The repository, build directory and caches go on `/data`
  (`swift build --scratch-path`, and `--cache-path` for package checkouts).
- Consequence: the design maximises what lives in the Linux-testable core, and section 13 states
  exactly what remains unverified until macOS is available.

## 3. Features and milestones

Priority: P0 must exist for the app to be a CAD tool; P1 expected of one; P2 valuable; P3 stretch.
"L" = verifiable on Linux. "A" = needs macOS CI or a device.

| Milestone | Theme | Contents | Where verified |
|---|---|---|---|
| **M0** | Seed conformance, end to end | Package skeleton; v1 document load, validate, save; pure-Swift primitive and extrude meshes; transform; booleans through the kernel; mesh checks; binary STL; `pocketcad` command-line tool; fixtures runner | L |
| **M1** | See it on a device | View core (cameras, orbit, fit, picking, feature edges, render buffers); iOS app shell: open a document from Files, shaded view with edges, orbit/pan/zoom, feature list, numeric edit of a v1 field, re-evaluate, share STL | L for core, A for app |
| **M2** | Parametric document | Document v2: parameters and expressions, capability check, incremental re-evaluation with cache, per-feature error state, undo/redo, face labels and references, cone, torus, scale, mirror, patterns, hull, datum planes; add/delete/reorder features in the UI | L, A for UI |
| **M3** | Sketcher | Sketch entities, constraint solver with DOF and conflict reporting, dragging, profile detection, pad, pocket (pad plus subtract), sketch on base planes; touch sketch UI with snapping and dimension entry | L for solver and tool logic, A for UI |
| **M4** | PartDesign depth | Revolve and groove, sketch on a planar face, hole feature, 2D corner fillet and chamfer, 2D offset, measure tool, section view, rollback bar | L, A |
| **M5** | Interchange | 3MF export and import, OBJ export, SVG and DXF sketch import/export, mesh import as operand, USDZ export for AR Quick Look (iOS layer) | L except USDZ |
| **M6** | iPad and release quality | Pencil sketching, hover preview, keyboard shortcuts, pointer support, multiple windows, VoiceOver for the feature tree and parameters, Dynamic Type, licences screen, privacy manifest, App Store or TestFlight readiness | A |
| **M7** | Stretch | Restricted 3D chamfer and fillet (convex edges between planar faces), shell of convex planar solids, loft and sweep between compatible profiles, spreadsheet-style parameter table, multi-body documents | L, A |

Feature priority list:

| P | Feature | Milestone |
|---|---|---|
| P0 | v1 primitives, extrude, transform, booleans, STL | M0 |
| P0 | Orbit view, feature list, parameter edit, re-evaluate | M1 |
| P0 | Undo/redo, error display per feature | M2 |
| P0 | Sketch with constraints, pad, pocket | M3 |
| P1 | Named parameters and expressions | M2 |
| P1 | Patterns, mirror, datum planes | M2 |
| P1 | Revolve, sketch on face, hole | M4 |
| P1 | 3MF export | M5 |
| P2 | Section view, measure, 2D fillet/offset | M4 |
| P2 | Pencil, keyboard, multiwindow, accessibility | M6 |
| P2 | SVG/DXF, mesh import, USDZ | M5 |
| P3 | Restricted 3D fillet/chamfer, shell, loft, sweep | M7 |
| Never | STEP, NURBS, FCStd geometry, assemblies, drawings, FEM, CAM | n/a |

## 4. Architecture

### 4.1 Layers

    +--------------------------------------------------------------+
    | PocketCADApp (iOS only, Xcode)                               |
    |  SwiftUI chrome | MTKView + Metal renderer | UIKit input     |
    |  DocumentGroup/FileDocument | share sheet | Quick Look       |
    +----------------------------- adapters -----------------------+
    | PocketCADCore (SwiftPM package, Linux + iOS)                 |
    |  PCEdit   editor session, commands, undo, tools              |
    |  PCView   camera, picking, snapping, gesture machines        |
    |  PCEval   evaluator, cache, face naming, errors              |
    |  PCSketch entities, constraints, solver, profiles            |
    |  PCIO     STL, 3MF, OBJ, SVG, DXF                            |
    |  PCDocument  model, JSON, validation, migration | PCExpr     |
    |  PCMesh   mesh, generators, checks, BVH | PCMath             |
    |  PCKernel (protocol) <- PCKernelManifold <- CManifold (C++)  |
    +--------------------------------------------------------------+

Rule: the app layer contains no modelling decision. It forwards abstract pointer events to `PCEdit`,
draws the buffers `PCView` produces, and renders the state `PCEdit` publishes. Any behaviour that can be
phrased as "given this input, the document or the selection becomes that" is core code with a Linux test.

### 4.2 Package layout

    cad-swift/
      SPEC.md  RESEARCH.md  SHARED.md
      Package.swift                      swift-tools-version 6.0 or later, C++17
      Sources/
        PCMath/            Vec2/3/4, Mat3/4, Quat, Plane, Ray, AABB, tolerances. No Foundation.
        PCMesh/            Mesh (double positions, UInt32 triangles, per-triangle faceID),
                           generators (box, prism, sphere, cone, torus, extrusion, revolution),
                           triangulation of polygons with holes, closedness, signed volume, bbox,
                           genus, BVH, feature-edge extraction, normals
        PCExpr/            tokenizer, parser, evaluator, dependency extraction
        PCDocument/        Codable model for v1 and v2, unknown-key preservation, validation,
                           canonical writer, v1 <-> v2 handling, capability list
        PCSketch/          entity store, constraint residuals and Jacobians, solver (LM + QR),
                           DOF and diagnosis, drag solve, profile loop detection
        PCKernel/          protocol Kernel: makeSolid(Mesh), boolean(op, [Solid]), transform,
                           hull, offset2D, split, mesh(of: Solid), cancel token
        CManifold/         vendored Manifold sources + bindings/c, exposed as a C module
        PCKernelManifold/  Kernel conformance over CManifold; owns handle lifetimes
        PCEval/            ordered evaluation, content-hash cache, face-name table, feature errors
        PCIO/              STL (bin, read both), 3MF, OBJ, SVG, DXF; minimal zip + CRC32
        PCView/            Camera (ortho/persp), orbit/pan/zoom/roll math, fit, view cube math,
                           ray picking against BVH (face, edge, vertex), snapping engine,
                           RenderBuffers (interleaved vertex/index/edge arrays, per-vertex face id),
                           section-plane clipping of buffers for capped sections
        PCEdit/            EditorSession (document + evaluation + selection + active tool),
                           Command protocol with undo, tool state machines fed by PointerEvent
                           (navigate, select, sketch line/arc/circle, dimension, drag), HUD model
        pocketcad/         executable: validate, eval, export, conformance
      Tests/               one test target per module + ConformanceTests + GoldenTests
      Fixtures/            track-local fixtures (shared ones are read from ../fixtures when present)
      App/                 iOS only: PocketCADApp.xcodeproj (or project.yml), Swift sources, shaders
      ThirdParty/          licence texts and a NOTICE aggregation

Dependency direction is strictly downward in the diagram. `PCDocument`, `PCExpr`, `PCSketch`, `PCMesh`,
`PCView`, `PCEdit` do not import `CManifold`; only `PCKernelManifold` does. Tests for those modules run
with a tiny `FakeKernel` (unions by concatenation of disjoint meshes) where a kernel is needed.

Foundation is used only in `PCDocument` and `PCIO` (JSON, Data) and in the CLI. Mathematics uses the
Swift standard library plus `sin`/`cos` from the platform C library through a single shim file, so that
no module depends on Darwin-only API.

### 4.3 Concurrency

- `EditorSession` is an actor-isolated object owned by the UI. Evaluation runs on a background task with
  a generation counter: a newer edit cancels the older evaluation (Manifold's execution context offers
  cancel and progress through the C binding).
- Results are immutable value snapshots (`EvaluatedModel`: meshes, buffers, errors, face table).
- Manifold is built serial (`MANIFOLD_PAR` off): no TBB, deterministic, smaller binary. Revisit only if
  measurements on a device demand it.
- Swift 6 language mode with strict concurrency from the first commit.

## 5. Kernel decision

### 5.1 Decision

**Manifold v4.0.0 (Apache-2.0, C++17), built serial, vendored and compiled by SwiftPM, called through
its official C binding (`manifoldc.h`) from a small Swift adapter that implements our own `Kernel`
protocol. We generate every primitive and swept mesh ourselves in pure Swift and use the kernel for
booleans, hull, 2D offset and splitting only.**

Reasons:

1. Licence is permissive and App Store safe; no required dependencies.
2. The project's stated guarantee is manifold output, which is exactly the shared conformance rule.
3. The C binding already exposes what the design needs: booleans and batch boolean, status codes,
   volume, bounding box, double-precision mesh in and out, per-triangle `faceID` documented as maintained
   from inputs to outputs, original IDs, cancellation.
4. Going through a C header means only one small target touches C++. No other target needs Swift's C++
   interoperability mode, whose rules are still evolving.
5. Generating primitives ourselves makes vertex positions follow the shared format's formulas exactly
   (the seed defines cylinder vertices; Manifold's own cylinder and sphere use different rules), keeps
   face labels under our control, and lets most of the evaluator be tested with no kernel at all.
6. Manifold's README lists shipping iPad apps among its users, so the library is known to run on iOS.

Hiding it behind `Kernel` keeps the fallbacks cheap.

### 5.2 Unverified parts of the decision, and the M0 spike that settles them

- UNVERIFIED: `bindings/c` compiles as a SwiftPM C++ target on Linux. Evidence for: manifold-swift
  compiles Manifold's `src/` with SwiftPM and no CMake.
- UNVERIFIED: the same package compiles for iOS (macOS CI needed).
- UNVERIFIED: whether CrossSection needs Clipper2 in v4.0.0 or can use the second backend present in
  upstream `src/cross_section/`. M0 does not need CrossSection; decide in M4 (2D offset).
- Spike order in M0, stop at the first that works: (a) own `CManifold` target over the C binding;
  (b) depend on `tomasf/manifold-swift` (MIT) and accept C++ interop mode in `PCKernelManifold` only;
  (c) `SwiftManifold` (Apache-2.0, pure Swift, v0.1.0).

### 5.3 Rejected alternatives

| Alternative | Why rejected |
|---|---|
| OpenCascade (LGPL-2.1 with exception), for example through OCCTSwift | The only real B-rep option, and it would give STEP and true fillets. Rejected: LGPL static linking on the App Store is legally unclear (the exception covers header material only); binary size and build complexity are high; the existing Swift wrapper does not document Linux, so the core could not be tested here; and the shared format is mesh-defined anyway. |
| manifold-swift as the primary route | Good package and our reference. Kept as fallback (b): it forces C++ interop mode on its client, bundles TBB and Clipper2 which we do not need, and it is unknown whether it exposes faceID and original IDs. |
| SwiftManifold, pure Swift port | Attractive (no C++, trivially portable). Rejected as primary: version 0.1.0, single author, no CrossSection. Kept as fallback (c) and as a candidate differential-testing oracle. |
| manifold-rust through C FFI | Adds a Rust toolchain and prebuilt static libraries to a Swift project; iOS slices need a Mac anyway; no advantage over the C++ original for us. Worth revisiting only if sharing one kernel binary with the rust tracks becomes a project goal. |
| Euclid (MIT, pure Swift) | BSP-based CSG with no manifold guarantee; closedness is the conformance criterion. |
| Writing our own boolean kernel | Robust mesh booleans are a research problem; Manifold's author calls it one. No. |
| truck, Fornjot (Rust B-rep) | Immature or experimental; FFI needed; no C API. |
| SolveSpace libslvs (GPL-3) and FreeCAD planegcs (LGPL-2.1) for sketch solving | Licences. We write our own solver (section 7). Their published designs are the reference; their code is not copied. |

## 6. Data model

### 6.1 Document

The file format is the shared pocketcad JSON: seed v1, plus the v2 proposal in SHARED.md Part B. Until
reconciliation, v2 keys written by this app are exactly those in SHARED.md, and the document carries
`"requires"` so that other tracks refuse cleanly.

In memory:

    Document      { format, version, name, parameters[], features[], root, requires[], view?, extra }
    Parameter     { id, value: Scalar }
    Scalar        = .number(Double) | .expression(text, cachedValue)
    Feature       { id, kind: FeatureKind, extra }       extra = unknown keys, preserved verbatim
    FeatureKind   = box | cylinder | sphere | extrude | transform | union | subtract | intersect   (v1)
                  | cone | torus | sketch | pad | revolve | linearPattern | polarPattern | mirror
                  | scale | hull | plane | importMesh                                              (v2)
    FaceRef       { featurePath, label }
    SketchPlane   = .base(XY|XZ|YZ, offset) | .datum(featureID) | .face(FaceRef, fallback)

Rules:

- Value types throughout; a document edit produces a new value. Undo stores commands with their inverse.
- Loading never loses information: unknown keys are kept in `extra` and written back.
- A v1 file stays v1 on save unless a v2 construct was added; then the app asks once and records
  `version: 2` and `requires`.
- Validation is a separate pass that returns every problem found (path, code, message), not just the
  first. The seed's reject list plus SHARED.md A4, A7, A10 are validity errors.

### 6.2 Evaluation

    for feature in document.features, in order:
        key = hash(kind, resolved scalar values, keys of inputs, kernel version tag)
        if cache[feature.id].key == key: reuse
        else: build -> Result<Value, FeatureError>, store with key
    Value = .solid(Solid, FaceTable) | .profiles([Profile], frame) | .plane(Frame)

- The list stays ordered and acyclic as the seed requires; the dependency graph is derived, not stored.
- A feature whose input failed is `blocked`, not `failed`; the UI shows the first failure, not a cascade.
- A failed or blocked feature keeps its last good value for display, drawn as stale.
- Only features reachable from `root` (and from the feature being edited) are built.
- Rollback: the editor may set an evaluation limit ("show the model as of feature k") without changing
  the file.
- Cache keys include resolved numbers, so changing a parameter that a feature does not use costs nothing.

### 6.3 Meshes and face naming

- `Mesh`: positions as doubles, triangles as UInt32 triples, one `faceID` per triangle.
- The evaluator owns a table `faceID -> (featurePath, label)`. Generators assign labels per SHARED.md B5;
  IDs are allocated per evaluation and are never written to the file.
- Solids enter the kernel with their faceIDs. After a boolean, each output triangle's faceID identifies
  the creating feature's face. That one mechanism serves: face selection, sketch-on-face, crisp feature
  edges (an edge is drawn where the two adjacent triangles have different faceIDs, or where they share a
  curved-face label and their dihedral angle exceeds a threshold), smooth shading of curved faces (same
  label, so normals are averaged), and highlighting "which feature made this".
- Edge name = unordered pair of face names. Vertex name = set of three or more. Used only from M7.
- Known limits, accepted: a label may resolve to several disconnected regions; coplanar faces from two
  features stay separately labelled; deleting or retyping the creating feature breaks references to its
  faces (reported as `E_BROKEN_REF`, with the stored fallback plane keeping the sketch evaluable).

### 6.4 Sketch and solver

- Unknowns: point coordinates, circle and arc radii. Lines, arcs and circles reference points by id.
- Each constraint contributes residual equations with analytic Jacobian rows.
- Solve: Levenberg-Marquardt on the stacked residuals, dense matrices, starting from the current
  positions so the result stays near what the user sees. Convergence 1e-10 on the residual norm, at most
  100 iterations (the same order as the values FreeCAD's solver uses).
- Diagnosis: column-pivoted QR of the Jacobian gives the rank. DOF = unknowns - rank. Constraints whose
  rows are dependent are redundant if their residual is zero at the solution and conflicting otherwise;
  the UI names them.
- Dragging: the dragged point gets a weak positional target added to the least-squares problem; driving
  constraints win over it.
- Before solving, trivial constraints are eliminated by substitution (coincident merges unknowns,
  horizontal and vertical share a coordinate, fix removes unknowns), which keeps systems small.
- Pure Swift, no linear-algebra dependency. Sketch sizes on a phone are small; a sparse solver is a later
  optimisation, not a requirement.
- The file stores solved positions (SHARED.md B4), so evaluation never runs the solver.

### 6.5 Expressions

Grammar and functions exactly as SHARED.md B2. Hand-written recursive-descent parser, no `eval`, no
Foundation `NSExpression`. Parameters are evaluated in list order; a reference to a later or unknown
parameter is a validity error. The evaluator records which parameters each feature read, for the UI
("used by") and for cache keys.

### 6.6 Editing model

- Every user action is a `Command` (`apply(to:) -> Document`, `inverse`). The undo stack is the command
  list; a drag coalesces into one command on release. The iOS layer bridges it to `UndoManager`.
- Commands are serialisable, which gives replayable test scripts and bug reports.
- Selection (`faces`, `edges`, `features`, `sketch entities`) lives in `EditorSession`, not in the file.

## 7. User interface and interaction

The interaction model below is this project's design. Conventions of existing touch CAD apps could not
be verified from vendor documentation (RESEARCH.md section 3) and should be checked by hands-on use
before M1's gestures are frozen.

### 7.1 Layout

- **iPhone (compact width):** full-screen viewport. Bottom tool strip (thumb reach) with the current
  mode's tools. Feature tree and parameters in a bottom sheet with three detents. Numeric entry in a
  compact keypad sheet that leaves the model visible. View cube top right. Undo and redo top left.
- **iPad (regular width):** three columns that collapse: feature tree, viewport, inspector. Tool palette
  along the viewport edge on the side of the dominant hand (setting). Multiple windows from M6.
- All controls have a hit region of at least 44 x 44 pt.

### 7.2 Navigation, always available and identical in every mode

| Gesture | Action |
|---|---|
| One-finger drag on empty space | Orbit (turntable about Z by default; free arcball as a setting) |
| Two-finger drag | Pan |
| Pinch | Zoom about the pinch centre |
| Two-finger twist | Roll (off by default on phone) |
| Double-tap empty space | Fit all; double-tap a face: look at it squarely |
| View cube tap | Standard views; long press toggles orthographic/perspective |
| Trackpad or mouse (iPad) | Scroll to zoom, secondary drag to orbit, modifier drag to pan |

Orthographic is the default projection. Two-finger gestures never select or draw, in any mode, so the
user can always navigate out of trouble.

### 7.3 Model mode

- Tap a face, edge or feature to select; tap empty space to clear. Selection picks the nearest of
  vertex, edge, face within a slop radius, in that priority.
- Long press opens a context menu for the thing under the finger (Edit feature, Sketch on this face,
  Hide, Delete, Measure).
- Selecting a feature shows its parameters as fields and, where meaningful, an on-canvas drag handle
  (extrusion height, pattern spacing, translation gizmo). Dragging a handle previews live and snaps to a
  step that depends on zoom; tapping its label opens exact numeric entry, which also accepts expressions.
- A failed feature is marked in the tree with its message; tapping it selects the cause.

### 7.4 Sketch mode

- Entering a sketch animates to look straight at the plane and locks orbit to it (unlockable).
- Tools: line (chained), rectangle, circle, arc, point, trim (M4), dimension, constraint palette,
  construction toggle.
- **Finger drawing (all iPhones, and iPads without Pencil):** the touch point is under the finger, so
  the cursor is drawn offset above the fingertip with a magnified loupe; lifting the finger commits the
  point. One-finger drag on empty space draws when a drawing tool is armed and orbits otherwise; an
  armed tool is shown prominently and disarms after use unless locked.
- **Pencil (iPad; M6):** Pencil draws and selects, fingers navigate, with no mode switch. Hover, where
  the hardware reports it, previews the snap target. Double-tap or squeeze, where available, toggles the
  last two tools. One iPhone model is listed as Pencil-compatible; it gets the same behaviour.
- Snapping, in priority order: existing point, endpoint, midpoint, centre, on-curve, intersection,
  horizontal/vertical alignment with the previous point, grid. The active snap is drawn and announced.
  Snaps create the matching constraint automatically (coincident, point-on, horizontal, vertical);
  an option turns this off.
- Dimensions: tap one or two entities, then place; the keypad opens with the measured value selected.
- Status chip shows degrees of freedom: under-constrained (count), fully constrained, or conflicting
  (tapping it lists the constraints involved). Free geometry and fixed geometry use different colours,
  paired with a shape or pattern cue so colour is not the only signal.
- Finishing the sketch offers Pad, Pocket or Revolve directly.

### 7.5 Rendering (iOS layer)

- Metal through `MTKView` hosted in SwiftUI by `UIViewRepresentable`. SceneKit is deprecated and
  RealityKit is not a CAD viewport.
- Passes: shaded triangles (per-face-group normals, simple two-light model, optional matcap later);
  feature-edge lines with depth bias; selection and hover overlay; sketch overlay; grid and axes; section
  cap; view cube. 4x MSAA. Render on demand, not continuously, to save battery.
- All vertex, index and edge buffers are produced by `PCView.RenderBuffers` in the core. The renderer
  uploads and draws them. Shaders hold no geometry logic.
- Picking is a CPU ray cast against the core's BVH. It is exact, testable on Linux, and returns the 3D
  hit needed for snapping. A GPU ID buffer is an optimisation to consider only if measurements require.
- Do not validate rendering on the Simulator alone: its Metal feature set differs from device GPUs.

### 7.6 Documents (iOS layer)

- `DocumentGroup` with a `ReferenceFileDocument` wrapping `EditorSession`; exported type identifier for
  the pocketcad extension, declared in Info.plist; opens in place from Files and iCloud Drive.
- The file extension and UTType identifier must be shared by all tracks (open question 5).
- Autosave through the document system; the core guarantees that a save is a complete, valid file.

### 7.7 Accessibility and input breadth (M6)

VoiceOver labels and actions for the tree, parameters and tools; the viewport exposes selected-feature
summaries rather than geometry. Dynamic Type in all panels. Reduce Motion disables view animations.
Hardware keyboard shortcuts for tools, undo, fit, standard views. Pointer hover highlights.

## 8. Import and export

| Format | Direction | Milestone | Notes |
|---|---|---|---|
| pocketcad JSON | read/write | M0 (v1), M2 (v2) | Native. Canonical writer for stable diffs. |
| STL binary | write | M0 | Per SHARED.md A12. Float32, mm. |
| STL binary and ASCII | read | M5 | As `import_mesh`; must be closed after vertex welding, else refused with a count of open edges. |
| 3MF | write M5, read M5 | | Preferred print format: carries units and indexed topology. Minimal core model only. Needs zip: writer is a small pure-Swift store-only archive with CRC32; reader needs inflate, through system zlib (UNVERIFIED that store-only archives are accepted by common slicers; if not, add deflate via zlib). |
| OBJ | write | M5 | Positions and faces, groups per feature face. |
| SVG | read/write sketches | M5 | Paths made of lines and arcs; curves flattened on import with a stated tolerance. |
| DXF | read/write sketches | M5 | LINE, ARC, CIRCLE, LWPOLYLINE only. Own minimal reader/writer; no library. |
| USDZ | write | M5 | iOS layer only, for AR Quick Look, through Apple frameworks. Not testable on Linux. |
| glTF | write | M7 | Only if a consumer appears. |
| STEP, IGES, FCStd | none | never | Need B-rep. FCStd could at most yield parameter names; not planned. |

Export always states units (mm) where the format allows and warns in the UI where it cannot (STL, OBJ).

## 9. Performance targets

These are design targets. None has been measured; there is no sourced triangle budget for current
iPhones (RESEARCH.md section 4). Each is turned into a recorded benchmark at the milestone named, on the
Linux dev machine first and on a device when one is available. A target that proves wrong is revised in
this file with the measurement beside it.

| Target | Value | From |
|---|---|---|
| Evaluate any shared fixture on Linux, release build | under 1 s each | M0 |
| Re-evaluation after one parameter change, model of about 50 features and 50k output triangles | under 100 ms on the dev machine; under 250 ms on device | M2 |
| Unchanged features re-evaluated after an edit | zero (cache hit count asserted in tests) | M2 |
| Sketch solve, 100 entities and 200 constraints | under 16 ms on the dev machine, so dragging is live | M3 |
| Pick ray cast, 500k triangles | under 2 ms | M1 |
| Viewport frame rate while orbiting, 500k triangles | 60 fps on device | M1, device only |
| Open a 100-feature document to first image | under 1 s on device | M2, device only |
| Core memory for a 500k-triangle result | under 150 MB peak | M2 |
| App download size | under 30 MB | M6, needs a release build |

Benchmarks live in a `Benchmarks` test target with fixed seeds and print JSON so runs can be compared.

## 10. Test plan and acceptance criteria

General rules:

- Swift Testing where the Linux toolchain provides it, otherwise XCTest. No test depends on Apple API.
- Expected numbers in tests come from closed-form formulas written next to the test, never from a
  previous run of our own code, except golden files that pin serialisation byte-for-byte.
- Every bug fixed adds a fixture or a command script that reproduces it.
- CI on Linux runs: build in debug and release, all tests, the conformance command, a thread-sanitizer
  and address-sanitizer run of the test suite, and a check that no core module imports an Apple-only
  framework.

Mesh checks used throughout (`PCMesh`): every directed edge has exactly one opposite (the seed's rule);
signed volume by the divergence theorem is positive; no degenerate triangle; bounding box; genus where a
fixture states it.

### M0 acceptance (Linux only; this is the first deliverable)

Scope is deliberately narrow: no UI, no v2, no solver.

1. `swift build` and `swift test` succeed on Ubuntu 26.04 with a pinned Swift 6.4.x toolchain, with the
   build directory on `/data`.
2. Kernel spike resolved and recorded in RESEARCH.md: which of routes (a), (b), (c) of section 5.2
   builds, with the exact Manifold commit or tag vendored.
3. `pocketcad validate <file>` accepts every valid fixture and rejects, with a message naming the
   feature id and the reason, one hand-written file for each entry of the seed's reject list: unknown
   type, missing input, later input, duplicate id, size <= 0, segments < 3, non-finite number, polygon
   with fewer than 3 points.
4. `pocketcad eval <file>` prints volume, bounding box, triangle count and closedness as JSON.
5. Generator tests without any kernel: box, cylinder for segments 3, 4, 7, 64, sphere, extrude in both
   windings and with a concave polygon. Each mesh is closed, positively oriented, and matches its
   closed-form volume and bounding box to 1e-9 relative. Cylinder vertex k lies at angle 360 * k /
   segments on radius r, checked per vertex.
6. Transform test: rotation order X, then Y, then Z, then translate, checked on a non-symmetric solid
   against hand-computed corner positions.
7. Boolean tests through the real kernel, each closed and within 1e-3 of closed-form values: two
   disjoint boxes; two boxes overlapping in a known box (union, subtract, intersect); box minus a
   through prism; nested booleans; subtract with three tools; an intersect that is empty as an
   intermediate; an empty root reported as an error.
8. Face labels survive a boolean: after box minus cylinder, every output triangle maps to a label of the
   box or of the cylinder, and the triangles labelled `z+` are coplanar at z = top. (This verifies the
   documented faceID behaviour that M2 to M4 rely on.)
9. `pocketcad export --stl` writes a file whose size is 84 + 50 * triangles, whose header does not start
   with `solid`, and which, read back by an independent reader inside the tests and welded, is closed
   and has the same volume to float precision.
10. JSON round trip: load then save of every fixture is semantically identical; unknown keys survive;
    canonical output of a fixed document equals a checked-in golden file byte for byte.
11. `pocketcad conformance <dir>` runs every file of the shared `fixtures/` directory when it exists and
    of the track's own `Fixtures/` otherwise, and exits non-zero on any failure.
12. Sanitizer runs are clean, including the C++ boundary (no leaked or double-freed kernel handles in a
    loop of 10,000 small booleans).

Not in M0: any iOS code. If macOS CI happens to exist, compiling the package for iOS is a bonus check,
not a gate.

### M1 acceptance

- Linux: camera matrices against hand-computed values; orbit keeps the up vector; fit frames a known
  box with a stated margin; pick ray through a known pixel hits the expected face label, including
  through a hole; feature-edge extraction on a box yields exactly 12 edges and on a 32-segment cylinder exactly
  64 (the two cap rings; the side facets share one label and stay below the crease threshold); gesture state machines replay recorded pointer scripts to expected camera
  states; render buffers for a fixture match a golden hash.
- macOS CI: the app target compiles for the iOS Simulator; a UI test opens a bundled fixture, and the
  feature list shows the expected rows; a snapshot of the rendered viewport is stored as an artifact for
  human review (not compared pixel-wise at first).
- Device (when available): orbit, pan and zoom are smooth on a real phone; opening from Files and
  sharing an STL work.

### M2 acceptance

- Expression parser: precedence, associativity, every function, every error, and a randomised
  round-trip (print then parse) over generated trees.
- v1 files remain byte-stable under load and save; v2 documents with `requires` listing an unknown
  capability are refused with that capability named.
- Cache: changing one parameter re-evaluates exactly the features that depend on it (count asserted).
- Error model: a broken middle feature yields one `failed`, its dependants `blocked`, earlier features
  unaffected, and the previous good mesh retained.
- Undo: for a randomised sequence of 1,000 commands, undoing all returns a document equal to the start,
  and redoing all returns the end state.
- New solids (cone, torus, patterns, mirror, scale, hull) each closed and matching closed-form volume.
- Face references resolve after transform, pattern and boolean; a deleted source reports `E_BROKEN_REF`.

### M3 acceptance

- Each constraint type: residual is zero on a satisfied configuration, and its analytic Jacobian matches
  a finite-difference Jacobian to 1e-6.
- Solver: a library of at least 30 hand-built sketches (rectangle with dimensions, tangent arc chain,
  symmetric slot, equal-radius hole pattern, and deliberately redundant and conflicting cases) solves to
  the expected DOF and the expected diagnosis; all constraints satisfied to 1e-8.
- Stability: solving an already-solved sketch moves no point by more than 1e-9.
- Dragging: scripted drags of a free point keep all driving constraints satisfied at every step.
- Profiles: nested loops give solid/hole correctly; crossing loops give `E_PROFILE_CROSSES`.
- Pad and pocket: closed, volume = profile area times height; pocket through a box matches the
  closed-form remainder.
- Tool state machines: recorded pointer scripts (finger and pencil variants) produce the expected
  entities and automatic constraints.
- macOS CI and device: the sketch UI is exercised by a UI test that draws a rectangle, dimensions it and
  pads it, and checks the resulting volume shown in the info panel.

### M4 to M7 acceptance (summary)

- M4: revolve of a rectangle equals the prism-ring closed form for the given segments; partial revolve
  has start and end faces; sketch on a face of a transformed solid lands on that face (plane distance
  under 1e-9); hole feature volume; 2D fillet tangency within 1e-8; section cap is closed and planar.
- M5: 3MF written by us is read back identically (vertex count, volume) and one sample is opened in at
  least two independent slicers by hand, recorded in RESEARCH.md; STL import refuses an open mesh with a
  count; SVG and DXF round-trip of a sketch preserves entities and dimensions to 1e-9.
- M6: checklist run on a device: Pencil draw, hover, keyboard shortcuts, two windows on one document
  type, VoiceOver traversal of the tree, largest Dynamic Type size without clipping. Licences screen
  lists every entry of section 11.
- M7: restricted chamfer and fillet produce closed solids whose volume matches the closed form for a box
  edge; unsupported edges are refused with a clear message, never approximated silently.

## 11. Licences of every dependency

The licence of pocketcad itself is an owner decision (open question 1). Recommendation: **Apache-2.0**,
the same as the kernel, with MPL-2.0 as the alternative if modifications must stay open. GPL and AGPL
are ruled out for anything linked into the app.

| Component | Use | Licence | Status |
|---|---|---|---|
| Manifold | boolean kernel, vendored source | Apache-2.0 | verified |
| Manifold C binding (`bindings/c`) | FFI surface, same repository | Apache-2.0 | verified (same LICENSE) |
| Swift toolchain, standard library, Foundation, SwiftPM | build and runtime | Apache-2.0 with Runtime Library Exception | UNVERIFIED in this research; well known |
| Swift Testing | tests only, not shipped | Apache-2.0 | verified |
| zlib (system library) | 3MF read, M5 | zlib licence | UNVERIFIED in this research |
| Apple frameworks (Metal, MetalKit, UIKit, SwiftUI, UniformTypeIdentifiers, QuickLook, ModelIO) | iOS layer | Apple SDK terms; proprietary, system-provided | not redistributed |
| Clipper2 | only if 2D offset needs it (M4) | BSL-1.0 | verified |
| manifold-swift | only if fallback (b) is taken | MIT | verified |
| oneTBB | only with fallback (b), or if parallel build is ever enabled | Apache-2.0 | verified |
| SwiftManifold | only if fallback (c) is taken | Apache-2.0 | verified |

No other third-party code is planned. The solver, expression parser, mesh generators, triangulator, BVH,
STL/3MF/OBJ/SVG/DXF code and zip writer are written for this project. Design references whose code must
not be copied: FreeCAD planegcs (LGPL-2.1-or-later), SolveSpace (GPL-3.0-or-later).

Obligations to implement: ship the Apache-2.0 text and any upstream NOTICE content in `ThirdParty/` and
on an in-app licences screen; keep upstream copyright headers in vendored files; record the vendored
commit and any local patch.

## 12. Getting from Linux to a device: options, cost, signing

| Route | What it gives | Cost | Requirements | Status |
|---|---|---|---|---|
| Linux only | Everything in `PocketCADCore` | none | Swift toolchain for Ubuntu 26.04 | toolchain availability verified; not installed |
| GitHub Actions, public repository, `macos-26` runner | Compile the package and the app for iOS, run unit and UI tests on the Simulator, keep screenshots as artifacts | free and unlimited for public repositories | repository must be public; a GitHub account | pricing verified; Xcode version on the runner UNVERIFIED; unsigned Simulator build UNVERIFIED |
| Same, private repository | Same | 0.062 USD per minute (subagent-sourced) | paid minutes beyond the plan's allowance | not re-checked |
| Apple Developer Program | Signing for devices, TestFlight, App Store; includes 25 Xcode Cloud hours a month | 99 USD per year; no waiver for individuals | Apple Account, identity verification | verified |
| CI-signed build delivered by TestFlight | App on the owner's phone with no Mac in hand | membership only | App Store Connect API key stored as a CI secret | UNVERIFIED end to end |
| Free Personal Team from a Mac | Install on own device | none | physical Mac with Xcode; profiles expire after 7 days; 3 devices | verified limits |
| Borrowed, rented or bought Mac | Interactive debugging, Instruments, shader iteration | UNVERIFIED (no price retrieved) | | not researched to a source |
| xtool on Linux | Build and install from Linux | none | Xcode.xip extracted on non-Apple hardware | **rejected**: outside the Xcode licence grant |
| Swift Playgrounds on an iPad | Possibly build the app on the tablet | none | an iPad; may not accept C++ targets | UNVERIFIED |

Recommended path: develop the core on Linux through M0. For M1, make the repository public (owner
decision) and add a macOS job that builds for the Simulator and runs UI tests. Buy the 99 USD membership
only when the app is worth putting on a real device; at that point attempt CI-signed TestFlight delivery
and fall back to a borrowed Mac if it fails. App Store submission additionally needs: a build made with
Xcode 26 or later against the iOS 26 SDK, app privacy answers, a privacy manifest and export-compliance
answer (details UNVERIFIED), and DSA trader status for EU distribution.

Deployment target: iOS and iPadOS 17.0 (decision for API convenience; the store minimum is iOS 13 and
the C++ interop floor, if fallback (b) is used, is iOS 16.4). Revisit when a device is known.

## 13. What stays unverified until macOS is available

Stated exactly, so nobody mistakes a green Linux run for a working app.

Verified on Linux (once built): document handling, validation, evaluation, kernel calls, meshes, I/O
except USDZ, expressions, solver, cameras and picking mathematics, snapping, gesture and tool state
machines, command and undo logic, render-buffer contents.

Not verifiable on Linux:

1. That `PocketCADCore`, including the vendored C++, compiles and links for iOS device and Simulator
   architectures with Apple's clang and libc++ (Linux uses libstdc++).
2. Numerical agreement between the Linux and iOS builds (different C++ standard library and math
   library). The conformance suite must be re-run on the Simulator and on a device.
3. Every line of the app layer: SwiftUI views, document opening and saving through Files and iCloud
   Drive, type declaration, share sheet, Quick Look.
4. All Metal code: shader compilation, correctness of each pass, MSAA, depth bias of edges, behaviour on
   real GPUs as opposed to the Simulator.
5. The gesture adapters: mapping of UIKit touches, Pencil, hover and pointer events to the core's
   `PointerEvent`, including gesture-recogniser conflicts between navigation and drawing.
6. All performance and memory targets marked "device", battery use, thermal behaviour.
7. Ergonomics: whether the phone layout is usable with a thumb, loupe offset, handle sizes.
8. Accessibility behaviour with VoiceOver and Dynamic Type.
9. Signing, provisioning, TestFlight and App Store review.
10. App size.

Mitigation: items 1 and 2 are closed by the first macOS CI run and are cheap; they should be attempted
as soon as a public repository exists, even before any app code. Items 3 to 5 are kept small by the rule
in section 4.1. Items 6 to 8 need a device and a person.

## 14. Risks

| Risk | Likelihood | Impact | Response |
|---|---|---|---|
| The C binding does not build under SwiftPM on Linux | medium | blocks M0 | Fallbacks (b) and (c), tried in the M0 spike; `Kernel` protocol isolates the choice |
| iOS build of the vendored C++ fails or differs numerically | medium | delays M1 | First macOS CI job targets only this; serial build; conformance re-run on Simulator |
| No macOS access for a long time | medium | app layer rots unseen | Keep the app layer thin; write it only when CI exists; never claim app features done without a CI run |
| Face labels lost or merged by the kernel in some operation | low to medium | breaks face references | M0 test 8; fall back to plane-fit matching against the creating feature's known planes |
| Own constraint solver is fragile (bad convergence, wrong diagnosis) | medium | sketcher feels broken | Large sketch corpus, Jacobian checks, substitution pre-pass; keep the constraint set small at first |
| Mesh kernel cannot deliver fillets users expect from "FreeCAD-style" | certain | expectation gap | State it in the app and docs; offer 2D corner rounding and restricted 3D cases; do not fake it |
| Polygonal circles surprise users (flats on printed holes) | high | quality complaints | Explicit segments with a sensible default and an "auto" helper; export warns when a hole has few segments |
| Cross-track drift of v2 | high | files stop opening elsewhere | `requires` list; SHARED.md; write only reconciled keys; conformance fixtures shared |
| Touch precision makes sketching tedious on a phone | high | core use case weak | Loupe, strong snapping, numeric entry first-class; treat iPad with Pencil as the full experience |
| Swift 6 strict concurrency friction with the C handles | medium | slows work | Handles wrapped in non-copyable or final classes confined to the evaluation task |
| Manifold major-version changes | low | rework of the adapter | Pin a tag; adapter is one file; upgrade deliberately with the conformance suite |
| Licence mistake in a transitive file | low | store removal | Vendored-source audit script listing SPDX headers; `ThirdParty/` kept current |
| Disk space on `/home` | high | failed builds | All scratch, cache and toolchain paths on `/data` |

## 15. Open questions

For the owner:

1. Licence of the app and core: Apache-2.0 (recommended) or MPL-2.0?
2. May the repository be public? That is what makes macOS CI free.
3. Is there an iPhone or iPad to test on, and which models? Is a Mac reachable at all (borrowed counts)?
4. Is the 99 USD per year Apple Developer Program acceptable, and from which milestone?
5. File extension and type identifier for the shared document (for example `.pocketcad`), one for all
   tracks, or separate for cad and mesh?
6. Is the App Store the target, or is TestFlight or personal use enough? This decides how much of M6 is
   required.
7. Is installing the Swift toolchain on this machine approved for the M0 work, and where on
   `/data`?
8. Is "no true fillets, no STEP" acceptable for a product described as FreeCAD-style, or should a B-rep
   kernel be re-examined later despite the licence problem?

For reconciliation across tracks (details in SHARED.md):

9. Sphere tessellation and the tolerance definition in the seed.
10. Stored solved sketch coordinates and stored expression values.
11. Face reference scheme on kernels other than Manifold.
12. Who owns `fixtures/`.

Technical, to be answered by spikes:

13. Which kernel route of section 5.2 builds.
14. Whether Manifold's CrossSection can be built without Clipper2 at the pinned version.
15. Whether store-only 3MF archives are accepted by common slicers.
16. Whether Swift Testing runs under `swift test` on the Linux toolchain.
