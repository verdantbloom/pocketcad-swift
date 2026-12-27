> **Superseded.** This is the track's original proposal, kept for the record.
> The settled format is [../SPEC.md](https://github.com/verdantbloom/pocketcad/blob/main/SPEC.md).

# cad-swift: requests to the shared document format

Input for reconciliation across the eight tracks. Part A lists gaps in the v1 seed
(`pocketcad/SPEC.md`) that block conformance as written. Part B proposes a
version 2 that every v1 file still opens in. Part C lists what cad-swift needs from the other tracks.

Rule this track follows regardless of the outcome: a v1 document is loaded and evaluated exactly as the
seed says, and is never rewritten as v2 unless the user adds a v2-only feature.

---

## Part A. Seed v1: ambiguities that need a ruling

These are changes or clarifications to the seed. None invalidates an existing v1 file.

| # | Issue | Proposed ruling |
|---|---|---|
| A1 | **Sphere tessellation is undefined.** `sphere(r, segments)` gives no vertex rule, yet conformance compares volume and bounding box to "analytically derived" values. A tessellated sphere's volume depends on the layout. | UV sphere. `n = segments` meridians, `m = max(2, floor(segments / 2))` latitude bands. Poles at (0, 0, -r) and (0, 0, +r). Ring i (1 <= i <= m-1) at polar angle theta_i = 180 * i / m from +Z, vertex k at azimuth 360 * k / n: (r sin theta_i cos phi_k, r sin theta_i sin phi_k, r cos theta_i). All vertices on radius r. Expected volume: V = (n/6) sin(360/n) r^3 * sum over i = 0..m-1 of (cos theta_i - cos theta_(i+1)) * (s_i^2 + s_i s_(i+1) + s_(i+1)^2), with s_i = sin theta_i. (Each band is a frustum between two regular n-gons; its side faces are planar trapezoids, so the diagonal choice does not change the volume.) |
| A2 | **Cylinder caps and axis.** Implied but not stated. | Axis is +Z, base ring at z = 0, top ring at z = h, caps are the regular n-gons. Expected volume (n/2) r^2 sin(360/n) h. Bounding box follows from the vertex rule, not from r. |
| A3 | **Extrude placement.** | Polygon lies in z = 0, extruded to z = h, h > 0. Consecutive duplicate points and a repeated closing point are rejected. Expected volume = abs(shoelace area) * h. |
| A4 | **"Simple polygon" is not in the reject list.** | Add to the reject list: self-intersecting or zero-area polygon. Tracks must detect it (O(n^2) segment test is enough). |
| A5 | **Relative tolerance on a bounding box.** A box face at coordinate 0 has no relative error. | Each of the six bounding-box numbers must be within 1e-3 * (length of the expected bounding-box diagonal) of its expected value. Volume: abs(V - V_expected) <= 1e-3 * V_expected. |
| A6 | **Empty results.** `intersect` of disjoint solids, or `subtract` that removes everything, has no mesh. | An empty solid is a legal intermediate value. An empty `root` is a readable error ("result is empty"), not a crash and not an empty STL. Fixtures should include one. |
| A7 | **Boolean arity.** | `union` and `intersect` need >= 1 input (one input is the identity); `subtract` needs >= 1 (base only is the identity). An id may not appear twice in one `inputs` list. Add to the reject list: empty `inputs`. |
| A8 | **Transform detail.** | Rotation is extrinsic about the fixed world axes X, then Y, then Z: p' = Rz * Ry * Rx * p + t. Positive angles are counter-clockwise looking down the axis toward the origin. |
| A9 | **Features not reachable from `root`.** | Legal. They are validated (a bad unused feature still rejects the file) but need not be meshed. |
| A10 | **Document-level rejects.** | Also reject: `format` not "pocketcad"; `version` not an integer the reader supports; missing `root`; `root` naming no feature; `features` not an array; `segments` not an integer. Unknown extra keys in a v1 file are ignored and preserved on save. |
| A11 | **Number type.** | All numbers are IEEE-754 doubles written as JSON numbers. No NaN, no Infinity, no numeric strings. Writers emit the shortest form that round-trips. |
| A12 | **STL export.** Not specified beyond "binary". | Little-endian, float32, millimetres, 80-byte header beginning `pocketcad` and never beginning `solid`, attribute bytes 0, facet normal computed from the CCW winding. Conformance is measured on the core's double-precision mesh, not on a re-read STL. |
| A13 | **`fixtures/` does not exist yet.** | One track must own it. Each fixture is `name.json` plus `name.expected.json` holding `volume`, `bbox` [[minx,miny,minz],[maxx,maxy,maxz]], or `error: true` for must-reject files. Expected values are computed by a formula written in the fixture's comment field, never by an app. cad-swift offers a starter list in Part C. |
| A14 | **"Closed" is weaker than "valid solid".** A closed mesh can still self-intersect or be inside-out. | Keep the seed's closed-edge rule and add: signed volume (divergence theorem) is positive. Self-intersection freedom is recommended, not tested. |

## Part B. Proposed version 2 (additive)

### B1. Compatibility rules

1. `"version": 2`. A v2 reader must read v1. A v1 file is a valid v2 file once `version` is changed.
2. Every v1 feature keeps its exact meaning and tessellation.
3. New top-level key `"requires": ["sketch", "expr", ...]` names the capability groups the document
   uses (B7). A reader lacking any listed capability refuses the file with a message naming it. It never
   silently drops a feature.
4. Unknown keys anywhere are preserved on round-trip. Each feature and the document may carry an `"ext"`
   object keyed by track or app name for private data; other readers preserve and ignore it.
5. The ordered-list rule stays: inputs and references name earlier features only.
6. Presentation state (camera, colours, visibility, selection) is not part of the geometry and lives in
   an optional top-level `"view"` object that conformance ignores.

### B2. Scalars with expressions

Any numeric field may be a number, or an object:

    { "expr": "width / 2 - 1", "value": 19 }

- `expr` is authoritative. `value` is the writer's evaluated result.
- A reader without the `expr` capability may evaluate the document from the `value`s (read-only use) but
  must not edit and save it.
- A reader with the capability recomputes and treats a mismatch above 1e-9 relative as a warning.

Top level:

    "parameters": [ { "id": "width", "value": 40 },
                    { "id": "half",  "value": { "expr": "width / 2", "value": 20 } } ]

Parameter ids match `[A-Za-z_][A-Za-z0-9_]*`, are unique, and may reference earlier parameters only.

Grammar (all tracks must agree exactly; this is the whole language):

    expr   := term (('+' | '-') term)*
    term   := unary (('*' | '/') unary)*
    unary  := ('-' | '+') unary | power
    power  := atom ('^' unary)?                      right associative
    atom   := number | ident | ident '(' expr (',' expr)* ')' | '(' expr ')'

Functions: `sin cos tan asin acos atan` (degrees), `atan2(y, x)` (degrees), `sqrt abs min max floor ceil
round`, constant `pi`. No units inside expressions: lengths are millimetres, angles are degrees. A
division by zero, a domain error or a non-finite result is a feature error.

### B3. New solid features

All curved features carry an explicit integer `segments`, as v1 does. No tolerance-driven tessellation
exists in the file, so every track produces the same vertex count. An editor may offer "auto" and write
the resolved integer.

| type | fields | notes |
|---|---|---|
| `cone` | r1, r2, h, segments | Frustum on z = 0, r1 at the base, r2 at the top; one may be 0. Vertex rule as cylinder. |
| `torus` | R, r, segments, tubeSegments | Axis Z, centred on the origin. R > r > 0. |
| `sketch` | plane, entities, constraints | 2D only; produces profiles, not a solid. See B4. |
| `pad` | sketch, h, h2 (default 0), profiles (optional list of profile indices) | Prism from z_local = -h2 to +h along the sketch normal. Outer loops with holes are honoured. |
| `revolve` | sketch, axis (id of a sketch line), angle (0 < a <= 360), segments | segments counts steps for the full given angle. Profile must lie on one side of the axis. |
| `linear_pattern` | input, direction [x,y,z], spacing, count | Union of count copies. count >= 1. |
| `polar_pattern` | input, axisPoint [x,y,z], axisDir [x,y,z], angle, count | Copies spread over `angle`; 360 means evenly spaced without duplicate. |
| `mirror` | input, planePoint, planeNormal, keep (bool, default true) | Reflected copy, unioned with the input when keep is true. Triangle winding is corrected. |
| `scale` | input, factor [x,y,z] | All factors non-zero; a negative determinant flips winding. |
| `hull` | inputs | Convex hull. |
| `plane` | origin [x,y,z], normal [x,y,z], xDir [x,y,z] | Datum. Produces no solid. xDir is orthogonalised against normal. |
| `import_mesh` | data (base64 of a binary STL) or path, units | Must be closed, else rejected. Capability `mesh-import`. |

`pad` and `revolve` only create solids. Cutting is expressed with the existing `subtract`, so that there
is one boolean path and the feature list stays a flat list. Editors present "Pocket" as a
pad-plus-subtract pair.

Deferred until at least two tracks have a working implementation: `chamfer`, `fillet`, `shell`, `loft`,
`sweep`. Proposed shape for later: `{type, input, edges|faces: [ref...], distance|radius}`.

### B4. Sketch

    { "id": "s1", "type": "sketch",
      "plane": { "type": "base", "base": "XY", "offset": 0 },
      "entities": [
        { "id": "p1", "type": "point", "x": 0, "y": 0 },
        { "id": "l1", "type": "line", "a": "p1", "b": "p2" },
        { "id": "c1", "type": "circle", "center": "p3", "r": 5, "segments": 32 },
        { "id": "a1", "type": "arc", "center": "p4", "start": "p5", "end": "p6", "segments": 8 }
      ],
      "constraints": [
        { "id": "k1", "type": "distance", "refs": ["p1", "p2"], "value": 30 },
        { "id": "k2", "type": "horizontal", "refs": ["l1"] }
      ] }

- **The file stores the solved coordinates.** A reader with no constraint solver evaluates the sketch
  from the stored numbers and gets the same solid. The solver is an editing tool, not an evaluation
  dependency. Capability `sketch` covers reading; capability `sketch-solve` covers editing.
- A reader with `sketch-solve` must not move stored geometry on load when all constraints are already
  satisfied within 1e-6 mm (or 1e-6 degrees).
- Entities: `point`, `line`, `circle`, `arc` (counter-clockwise from start to end in sketch
  coordinates). Any entity may set `"construction": true` and is then ignored for profiles.
- Arc and circle tessellation: circle vertex k at angle 360 * k / segments from the sketch +X axis. Arc:
  `segments` equal angular steps from start to end, endpoints included exactly.
- Profile rule: non-construction entities are chained by shared point ids into closed loops. Loops must
  not cross. Nesting depth decides solid (even) or hole (odd). Profiles are numbered by the smallest
  entity index they contain. Open chains are ignored by `pad` and are an error if no closed loop exists.
- Plane types: `{"type":"base","base":"XY"|"XZ"|"YZ","offset":d}`; `{"type":"plane","ref":"<plane
  feature id>"}`; `{"type":"face","ref":{face reference},"fallback":{origin,normal,xDir}}`.
  Base frames: XY has x = +X, y = +Y, normal +Z. XZ has x = +X, y = +Z, normal -Y. YZ has x = +Y,
  y = +Z, normal +X. All right-handed.
- Constraint types (first set): `coincident`, `horizontal`, `vertical`, `parallel`, `perpendicular`,
  `tangent`, `equal`, `point_on`, `midpoint`, `symmetric`, `fix`, `distance`, `distance_x`,
  `distance_y`, `angle`, `radius`, `diameter`. Dimensional ones take `value` (number or expression) and
  optional `"reference": true` (measured, not driving).

### B5. Face references

Needed for sketch-on-face and, later, for chamfer or shell. Proposal:

    { "feature": "<id of the feature that created the face>", "face": "<label>" }

Labels are defined by the creating feature and are part of the format:

| feature | labels |
|---|---|
| box | `x-`, `x+`, `y-`, `y+`, `z-`, `z+` |
| cylinder, cone | `bottom`, `top`, `side` |
| sphere, torus | `surface` |
| extrude (v1) | `bottom`, `top`, `side:<i>` for the edge from point i to point i+1 |
| pad | `bottom`, `top`, `side:<entity id>` |
| revolve | `side:<entity id>`, `start`, `end` (the last two only when angle < 360) |

Transforms, patterns and booleans keep labels. A pattern or mirror copy appends `#<copy index>` to the
feature part, for example `{"feature":"pat1#2/box1","face":"z+"}`: the path is the chain of copying
features from the outside in.

A reference resolves, in a given evaluated solid, to the set of surviving triangles carrying that label.
The set may be empty (reference is broken: feature error, the `fallback` plane is used if present) or
disconnected (legal). Edge references, when needed, are an unordered pair of face references.

Tracks on Manifold get this from per-triangle `faceID`, which Manifold documents as maintained from
inputs to outputs. Tracks on other kernels need an equivalent; this is the main thing to confirm in
reconciliation.

### B6. Errors

A document can be valid while a feature fails to evaluate (broken reference, empty profile, expression
error). Proposal: validity errors (Part A reject list) refuse the file. Evaluation errors are reported
per feature id with a stable code from this list, and conformance fixtures may expect them:
`E_EMPTY_RESULT`, `E_BROKEN_REF`, `E_NO_PROFILE`, `E_PROFILE_CROSSES`, `E_EXPR`, `E_AXIS`,
`E_NOT_CLOSED`, `E_KERNEL`.

### B7. Capability groups for `requires`

`expr`, `sketch`, `sketch-solve` (never required for reading), `revolve`, `pattern`, `solids2` (cone,
torus, scale, mirror, hull), `datum`, `face-ref`, `mesh-import`.

### B8. Canonical form (recommended, for diffable files and golden tests)

UTF-8, object keys sorted, two-space indent, LF, numbers in shortest round-trip form, integers without a
decimal point. Not required for validity.

## Part C. What cad-swift needs from the other tracks

1. A ruling on A1 to A14, above all A1 (sphere) and A5 (tolerance definition).
2. Agreement that solved sketch coordinates and evaluated expression values are stored (B2, B4). This is
   what lets a track ship reading before it ships a solver.
3. Agreement on explicit `segments` everywhere, with no tolerance-driven tessellation in the format.
4. Agreement on the expression grammar in B2, including degrees for trigonometry.
5. A decision on face references (B5): whether non-Manifold kernels can carry labels through booleans.
6. A shared `fixtures/` set. Starter list this track will propose, each with a closed-form expected
   value: unit box; box 10x20x30; cylinder segments 3, 4, 32; sphere segments 4, 8, 32 (after A1);
   extrude of an L polygon in both windings; transform rotate-only, translate-only, combined; union of
   two disjoint boxes; union of two boxes overlapping by a known box; subtract a through-hole prism from
   a box; intersect of two offset boxes; intersect of disjoint boxes as root (expects `E_EMPTY_RESULT`);
   nested boolean of booleans; and one must-reject file per entry in the reject list.
7. The mesh tracks: whether they will read `import_mesh` and whether a common mesh interchange (3MF) is
   wanted between cad and mesh apps.
