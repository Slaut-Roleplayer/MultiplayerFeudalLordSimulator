// Rivers: drawn as lines over the hex map, with the same paper texture as the map shader,
// so a river's colour matches the lake or sea it flows into exactly.
shader_type canvas_item;

uniform float unit = 10.0;
varying vec2 wpos;

void vertex() {
	wpos = VERTEX;
}

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x), mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	COLOR.rgb *= 0.97 + 0.06 * vnoise(wpos / unit * 0.6);
}
