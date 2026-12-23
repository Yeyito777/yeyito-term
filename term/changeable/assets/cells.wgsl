// Everything but pictures: rectangles, characters, emoji, tints. One record
// each, drawn as a strip of four corners.
struct View { size: vec2f, pad: vec2f };
@group(0) @binding(0) var<uniform> view: View;
@group(0) @binding(1) var atlas: texture_2d<f32>;

struct V {
    @builtin(position) pos: vec4f,
    @location(0) @interpolate(flat) shift: vec2i,       // from the window's pixels to the atlas's
    @location(1) @interpolate(flat) paint: u32,
};

// a: x, y; b: width, height; c: place in the atlas, each 16 bits.
// d: 0xRRGGBB, bit 24 halves it (faint), bits 26 up are what it is.
@vertex fn vs_main(@builtin(vertex_index) i: u32, @location(0) a: u32, @location(1) b: u32, @location(2) c: u32, @location(3) d: u32) -> V {
    let at = vec2i(i32(a << 16u) >> 16u, i32(a) >> 16u);
    let size = vec2i(i32(b & 0xffffu), i32(b >> 16u));
    let corner = vec2f(at + size * vec2i(i32(i & 1u), i32(i >> 1u)));
    var o: V;
    o.pos = vec4f(corner.x / view.size.x * 2.0 - 1.0, 1.0 - corner.y / view.size.y * 2.0, 0.0, 1.0);
    o.shift = vec2i(i32(c & 0xffffu), i32(c >> 16u)) - at;
    o.paint = d;
    return o;
}

@fragment fn fs_main(v: V) -> @location(0) vec4f {
    var rgb = vec3f(f32((v.paint >> 16u) & 255u), f32((v.paint >> 8u) & 255u), f32(v.paint & 255u)) / 255.0;
    if ((v.paint & 0x1000000u) != 0u) { rgb *= 0.5; }
    let kind = v.paint >> 26u;
    if (kind == 0u) { return vec4f(rgb, 1.0); }
    if (kind == 3u) { return vec4f(rgb, 0.45); }
    let s = textureLoad(atlas, vec2i(floor(v.pos.xy)) + v.shift, 0);
    if (kind == 1u) { return vec4f(rgb, s.a); }
    return vec4f(s.rgb / max(s.a, 0.001), s.a);          // a colour picture, premultiplied in the atlas
}
