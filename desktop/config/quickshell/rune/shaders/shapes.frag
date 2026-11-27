#version 440
// The wallpaper (Wallpaper.qml): the session's colour, deep, tiled with PlayStation's four
// shapes (triangle, circle, cross, square) as thin outlines in a lighter shade of it, the way
// product pages lay a pattern behind their content.
//
// A staggered grid of `cell`-pixel cells (every other row shifted half a cell, like brickwork).
// Each cell holds one shape, all the same size and upright: triangle point up, square level,
// cross as an X. They run △ ○ ✕ □ along a row, one step on per row, so each shape lines up in
// diagonals. The pattern fades from the top-right corner towards the bottom-left: at the far
// end it keeps `1 - fade` of its strength. Each outline is `stroke` pixels, anti-aliased over one
// pixel, laid over the ground at `alpha`.
//
// Build: ./build.sh (qsb, from qt6-shadertools).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 resolution;   // pixels
    float cell;        // grid cell, pixels
    float radius;      // shape size, pixels
    float stroke;      // outline width, pixels
    float alpha;       // how strongly the outlines show, 0–1
    float fade;        // how much the pattern fades towards the bottom-left, 0–1
    vec4 ground;       // the base colour
    vec4 ink;          // the shapes' colour, a lighter shade of it
};

float sdCircle(vec2 p, float r) { return length(p) - r; }

float sdBox(vec2 p, float h) {
    vec2 d = abs(p) - vec2(h);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// Equilateral triangle centred on the origin, point up in y-up coordinates (Inigo Quilez).
float sdTriangle(vec2 p, float r) {
    const float k = 1.7320508;
    p.x = abs(p.x) - r;
    p.y = p.y + r / k;
    if (p.x + k * p.y > 0.0) p = vec2(p.x - k * p.y, -k * p.x - p.y) / 2.0;
    p.x -= clamp(p.x, -2.0 * r, 0.0);
    return -length(p) * sign(p.y);
}

// Distance to the segment a–b.
float sdSegment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
}

void main() {
    vec2 p = qt_TexCoord0 * resolution;

    // Which cell: rows first, then every odd row shifted half a cell.
    float row = floor(p.y / cell);
    float shift = mod(row, 2.0) * 0.5 * cell;
    float col = floor((p.x - shift) / cell);
    vec2 q = p - vec2(col * cell + shift, row * cell) - 0.5 * cell;

    // △ ○ ✕ □ along the row, one step on per row.
    int kind = int(mod(col + row, 4.0));
    float r = radius;
    float d;
    if (kind == 0)      d = abs(sdTriangle(vec2(q.x, -q.y), r * 1.15));   // screen y is down: flip, point up
    else if (kind == 1) d = abs(sdCircle(q, r));
    else if (kind == 2) {                                               // the cross: an X of two strokes
        float h = r * 0.85;
        d = min(sdSegment(q, vec2(-h), vec2(h)), sdSegment(q, vec2(-h, h), vec2(h, -h)));
    }
    else                d = abs(sdBox(q, r * 0.82));                    // about a circle's area
    float cover = clamp(0.5 + stroke * 0.5 - d, 0.0, 1.0);

    // Strongest at the top-right, fading towards the bottom-left.
    vec2 uv = p / resolution;
    float along = clamp((uv.x + (1.0 - uv.y)) * 0.5, 0.0, 1.0);
    float strength = alpha * mix(1.0 - fade, 1.0, smoothstep(0.0, 1.0, along));

    fragColor = vec4(mix(ground.rgb, ink.rgb, cover * strength), 1.0) * qt_Opacity;
}
