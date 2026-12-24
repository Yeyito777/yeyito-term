// A picture of the Kitty protocol.
struct View { size: vec2f, pad: vec2f };
@group(0) @binding(0) var<uniform> view: View;
@group(0) @binding(1) var picture: texture_2d<f32>;
@group(0) @binding(2) var smooth_: sampler;

struct V { @builtin(position) pos: vec4f, @location(0) uv: vec2f };

@vertex fn vs_main(@builtin(vertex_index) i: u32, @location(0) place: vec4f, @location(1) src: vec4f, @location(2) how: vec4f) -> V {
    let t = vec2f(f32(i & 1u), f32(i >> 1u));
    let p = place.xy + place.zw * t;
    var o: V;
    o.pos = vec4f(p.x / view.size.x * 2.0 - 1.0, 1.0 - p.y / view.size.y * 2.0, 0.0, 1.0);
    o.uv = src.xy + (src.zw - src.xy) * t;
    return o;
}

@fragment fn fs_main(v: V) -> @location(0) vec4f {
    return textureSampleLevel(picture, smooth_, v.uv, 0.0);
}
