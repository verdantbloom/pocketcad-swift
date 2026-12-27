#include <metal_stdlib>
using namespace metal;

// Must match Renderer.Uniforms.
struct Uniforms {
    float4x4 clip;
    // The camera axes, and the surface colour in w.
    float4 right;
    float4 up;
    float4 viewer;
    float2 viewport;  // pixels
    float lineWidth;  // pixels
};

struct SurfaceVertex {
    packed_float3 position;
    packed_float3 normal;
};

struct SurfaceFragment {
    float4 position [[position]];
    float3 normal;
};

vertex SurfaceFragment surface_vertex(
    uint id [[vertex_id]], const device SurfaceVertex* vertices [[buffer(0)]], constant Uniforms& u [[buffer(1)]])
{
    const float3 n = vertices[id].normal;
    SurfaceFragment out;
    out.position = u.clip * float4(float3(vertices[id].position), 1);
    out.normal = float3(dot(n, u.right.xyz), dot(n, u.up.xyz), dot(n, u.viewer.xyz));
    return out;
}

fragment float4 surface_fragment(SurfaceFragment in [[stage_in]], constant Uniforms& u [[buffer(1)]])
{
    // The light moves with the viewer and comes from the upper left.
    const float light = 0.30 + 0.70 * saturate(dot(normalize(in.normal), normalize(float3(-0.30, 0.40, 0.85))));
    return float4(float3(u.right.w, u.up.w, u.viewer.w) * light, 1);
}

struct LineFragment {
    float4 position [[position]];
    float3 color;
};

// Metal's own lines are one pixel wide. Each line is drawn as a rectangle of four corners instead.
static float4 line_corner(float3 from, float3 to, uint corner, constant Uniforms& u)
{
    const float4 a = u.clip * float4(from, 1);
    const float4 b = u.clip * float4(to, 1);
    const float2 along = (b.xy - a.xy) * u.viewport;
    const float size = length(along);
    const float2 unit = size > 0 ? along / size : float2(1, 0);
    float4 out = (corner & 2) ? b : a;
    out.xy += float2(-unit.y, unit.x) * ((corner & 1) ? 1.0 : -1.0) * u.lineWidth / u.viewport;
    return out;
}

vertex LineFragment edge_vertex(
    uint corner [[vertex_id]], uint line [[instance_id]], const device packed_float3* ends [[buffer(0)]],
    constant Uniforms& u [[buffer(1)]])
{
    return { line_corner(ends[line * 2], ends[line * 2 + 1], corner, u), float3(0.07, 0.08, 0.10) };
}

struct GridEnd {
    packed_float3 position;
    packed_float3 color;
};

vertex LineFragment grid_vertex(
    uint corner [[vertex_id]], uint line [[instance_id]], const device GridEnd* ends [[buffer(0)]],
    constant Uniforms& u [[buffer(1)]])
{
    const device GridEnd& end = ends[line * 2];
    return { line_corner(end.position, ends[line * 2 + 1].position, corner, u), end.color };
}

fragment float4 line_fragment(LineFragment in [[stage_in]]) { return float4(in.color, 1); }
