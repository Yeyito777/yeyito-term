// A video's picture: brightness and two colour differences, into red, green
// and blue as its matrix (601, 709, 2020) and range say.
struct View { size: vec2f, pad: vec2f };
@group(0) @binding(0) var<uniform> view: View;
@group(0) @binding(1) var ytex: texture_2d<f32>;
@group(0) @binding(2) var ysamp: sampler;
@group(0) @binding(3) var utex: texture_2d<f32>;
@group(0) @binding(4) var usamp: sampler;
@group(0) @binding(5) var vtex: texture_2d<f32>;
@group(0) @binding(6) var vsamp: sampler;

struct V { @builtin(position) pos: vec4f, @location(0) uv: vec2f, @location(1) @interpolate(flat) how: vec4f };

@vertex fn vs_main(@builtin(vertex_index) i: u32, @location(0) place: vec4f, @location(1) src: vec4f, @location(2) how: vec4f) -> V {
    let t = vec2f(f32(i & 1u), f32(i >> 1u));
    let p = place.xy + place.zw * t;
    var o: V;
    o.pos = vec4f(p.x / view.size.x * 2.0 - 1.0, 1.0 - p.y / view.size.y * 2.0, 0.0, 1.0);
    o.uv = src.xy + (src.zw - src.xy) * t;
    o.how = how;
    return o;
}

// how: the matrix's Kr and Kb, and 1 for full range.
@fragment fn fs_main(v: V) -> @location(0) vec4f {
    let yuv = vec3f(textureSampleLevel(ytex, ysamp, v.uv, 0.0).r, textureSampleLevel(utex, usamp, v.uv, 0.0).r, textureSampleLevel(vtex, vsamp, v.uv, 0.0).r);
    let full = v.how.z > 0.5;
    let y = (yuv.x - select(16.0 / 255.0, 0.0, full)) * select(255.0 / 219.0, 1.0, full);
    let c = (yuv.yz - 128.0 / 255.0) * select(255.0 / 224.0, 1.0, full);
    let r = v.how.x; let b = v.how.y; let g = 1.0 - r - b;
    let rgb = vec3f(y + 2.0 * (1.0 - r) * c.y,
                    y - 2.0 * b * (1.0 - b) / g * c.x - 2.0 * r * (1.0 - r) / g * c.y,
                    y + 2.0 * (1.0 - b) * c.x);
    return vec4f(clamp(rgb, vec3f(0.0), vec3f(1.0)), 1.0);
}
