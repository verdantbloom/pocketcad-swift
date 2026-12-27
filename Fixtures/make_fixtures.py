#!/usr/bin/env python3
"""Writes this track's extra conformance fixtures. Expected values come from closed-form maths only.

These cover cases the shared fixtures do not: a boolean on curved solids, a turned extrude with
clockwise input, nested booleans, and more rejected documents.
"""
import json
from math import cos, pi, radians, sin
from pathlib import Path

HERE = Path(__file__).parent


def save(name, features, root, expected):
    doc = {"format": "pocketcad", "version": 1, "name": name, "features": features, "root": root}
    save_text(name, json.dumps(doc, indent=1), expected)


def save_text(name, text, expected):
    (HERE / f"{name}.pcad").write_text(text + "\n")
    (HERE / f"{name}.expected.json").write_text(json.dumps(expected, indent=2) + "\n")


def solid(volume, lo, hi, derivation):
    return {"volume": volume, "bbox": [lo, hi], "derivation": derivation}


def ngon(n, r):
    return n / 2 * r * r * sin(2 * pi / n)


def box(i, x, y, z):
    return {"id": i, "type": "box", "x": x, "y": y, "z": z}


def cylinder(i, r, h, n):
    return {"id": i, "type": "cylinder", "r": r, "h": h, "segments": n}


def move(i, of, t, r=(0, 0, 0)):
    return {"id": i, "type": "transform", "input": of, "translate": list(t), "rotate": list(r)}


def combine(i, kind, *inputs):
    return {"id": i, "type": kind, "inputs": list(inputs)}


# A sphere of 32 meridians and 16 bands, keeping only what is above z = 1. The cut is inside the band
# between rings 7 and 8, where the cross-section radius runs linearly from ring to ring.
r, n, m, cut = 10.0, 32, 16, 1.0
ring = [(r * cos(pi * j / m), r * sin(pi * j / m)) for j in range(m + 1)]
(z7, a7), (z8, a8) = ring[7], ring[8]
at_cut = a8 + (a7 - a8) * (cut - z8) / (z7 - z8)
above = ring[:8] + [(cut, at_cut)]
volume = n / 6 * sin(2 * pi / n) * sum(
    (z0 - z1) * (a0 * a0 + a0 * a1 + a1 * a1) for (z0, a0), (z1, a1) in zip(above, above[1:]))
save("intersect-sphere-box",
     [{"id": "s", "type": "sphere", "r": r, "segments": n}, box("b", 40, 40, 40), move("up", "b", (0, 0, cut)),
      combine("i", "intersect", "s", "up")], "i",
     solid(volume, [-at_cut, -at_cut, cut], [at_cut, at_cut, r], "frusta of the sphere above z = 1"))

# The same L outline as the shared fixture, clockwise, turned about all three axes.
outline = [[0, 20], [10, 20], [10, 10], [30, 10], [30, 0], [0, 0]]
t, angles = (5, -6, 7), (20, 30, 40)


def turn(p):
    x, y, z = p
    a, b, c = map(radians, angles)
    y, z = y * cos(a) - z * sin(a), y * sin(a) + z * cos(a)
    x, z = x * cos(b) + z * sin(b), -x * sin(b) + z * cos(b)
    x, y = x * cos(c) - y * sin(c), x * sin(c) + y * cos(c)
    return x + t[0], y + t[1], z + t[2]


corners = [turn((x, y, z)) for x, y in outline for z in (0, 5)]
save("extrude-cw-turned",
     [{"id": "e", "type": "extrude", "points": outline, "h": 5}, move("m", "e", t, angles)], "m",
     solid(2000, [min(c[k] for c in corners) for k in range(3)], [max(c[k] for c in corners) for k in range(3)],
           "volume is invariant; corners through Rz Ry Rx + t"))

# A plate with a round hole, a square hole and a ring-shaped groove right through it.
save("subtract-nested",
     [box("plate", 80, 40, 10),
      cylinder("c", 5, 20, 24), move("hole", "c", (-25, 0, -5)),
      box("q", 8, 12, 20), move("slot", "q", (0, 0, -5)),
      cylinder("outer", 8, 20, 32), cylinder("inner", 4, 30, 32), move("core", "inner", (0, 0, -5)),
      combine("ring", "subtract", "outer", "core"), move("groove", "ring", (25, 0, -5)),
      combine("part", "subtract", "plate", "hole", "slot", "groove")], "part",
     solid(80 * 40 * 10 - 10 * (ngon(24, 5) + 8 * 12 + ngon(32, 8) - ngon(32, 4)), [-40, -20, 0], [40, 20, 10],
           "plate minus prisms of height 10; the groove is a 32-gon ring"))

# A hollow box: the inside surface has no contact with the outside one.
save("subtract-cavity",
     [box("o", 20, 20, 20), box("i", 10, 10, 10), move("m", "i", (0, 0, 5)), combine("s", "subtract", "o", "m")], "s",
     solid(7000, [-10, -10, 0], [10, 10, 20], "20^3 - 10^3"))

# An empty intermediate result is legal, and a feature the root does not need is not evaluated.
save("empty-intermediate",
     [box("a", 10, 10, 10), move("far", "a", (50, 0, 0)), combine("none", "intersect", "a", "far"),
      combine("s", "subtract", "a", "none"), combine("unused", "intersect", "a", "far")], "s",
     solid(1000, [-5, -5, 0], [5, 5, 10], "subtracting nothing"))

INVALID = {"error": "E_INVALID"}
square = [[0, 0], [10, 0], [10, 10], [0, 10]]


def extrude(points):
    return [{"id": "e", "type": "extrude", "points": points, "h": 5}]


save("invalid/malformed-id", [box("no spaces", 1, 1, 1)], "no spaces", INVALID)
save("invalid/polygon-repeated-point", extrude([square[0], square[0]] + square[1:]), "e", INVALID)
save("invalid/polygon-touching", extrude([[0, 0], [10, 0], [5, 5], [10, 10], [0, 10], [5, 5]]), "e", INVALID)
save("invalid/polygon-spike", extrude([[0, 0], [10, 0], [20, 0], [10, 0], [10, 10]]), "e", INVALID)
save("invalid/unreachable-feature", [box("a", 1, 1, 1), box("b", 1, 1, -1)], "a", INVALID)
save("invalid/number-as-text", [box("a", 1, 1, "1")], "a", INVALID)
save("invalid/empty-after-subtract",
     [box("a", 10, 10, 10), box("b", 20, 20, 20), move("m", "b", (0, 0, -5)), combine("s", "subtract", "a", "m")],
     "s", {"error": "E_EMPTY_RESULT"})
save_text("invalid/number-overflow",
          '{"format":"pocketcad","version":1,"name":"x","features":'
          '[{"id":"a","type":"box","x":1e999,"y":1,"z":1}],"root":"a"}', INVALID)
save_text("invalid/missing-root",
          '{"format":"pocketcad","version":1,"name":"x","features":[{"id":"a","type":"box","x":1,"y":1,"z":1}]}',
          INVALID)
save_text("invalid/not-json", '{"format":"pocketcad","version":1,', INVALID)
