// Paints the world hex by hex, live, for every pixel on screen.
//
// Each hex is a patch of its biome's colour, a little bigger than the hex, with a noisy
// outline, so neighbouring hexes overlap like brushstrokes. Land patches are laid in a random
// order (fixed per hex) over the water ones. Where land meets water an ink line follows the
// visible edge. Relief shades the land; depth shades the sea, with contour lines.
// Everything is computed from small data textures, so the map is sharp at any zoom.

shader_type canvas_item;

#include "res://src/campaign/hex_common.gdshaderinc"

varying vec2 wpos;

void vertex() {
	wpos = VERTEX;
}

void fragment() {
	vec2 us = wpos / unit; // squashed map units
	ivec2 best_h;
	ivec2 second_h;
	float best_margin;
	float best_p;
	float second_p;
	top_patches(wpos, best_h, second_h, best_margin, best_p, second_p);

	float elev = elevation(us);
	vec4 db = texelFetch(hexdata, best_h, 0);
	vec4 ds = texelFetch(hexdata, second_h, 0);
	float hb = hash2(vec2(best_h) * 0.731 + 4.17);
	float hs = hash2(vec2(second_h) * 0.731 + 4.17);
	vec3 col_b = hex_colour(db, hb, elev);
	vec3 col_s = hex_colour(ds, hs, elev);
	bool water_b = db.g > 0.002;
	bool water_s = ds.g > 0.002;

	// edge between the top patch and the one under it: crisp at coasts, a soft blend
	// between two kinds of land
	float aa = max(fwidth(best_margin), 0.0001);
	float soft = (water_b || water_s) ? aa * 1.5 : max(blend, aa * 1.5);
	float t = smoothstep(0.0, soft, best_margin);
	vec3 col = second_p > -9.0 ? mix(col_s, col_b, t) : col_b;

	// relief on land: light from the north-west
	if (!water_b) {
		float e = 0.5 / relief_res;
		float ex = elevation(us + vec2(e, 0.0)) - elevation(us - vec2(e, 0.0));
		float ey = elevation(us + vec2(0.0, e)) - elevation(us - vec2(0.0, e));
		// small hills and folds on top of the big relief: the rougher the land, the deeper
		vec2 ut = vec2(us.x / squash, us.y) * 1.4;
		float amp = 14.0 + 0.05 * clamp(elev, 0.0, 4000.0);
		float d = 0.08;
		float f0 = fbm(ut);
		ex += (fbm(ut + vec2(d, 0.0)) - f0) * amp * (2.0 * e * 1.4 / squash / d);
		ey += (fbm(ut + vec2(0.0, d)) - f0) * amp * (2.0 * e * 1.4 / d);
		float light = clamp(1.0 + (-ex * 0.7 - ey * 0.7) / 700.0, 0.55, 1.4);
		col *= light;
		col = mix(col, vec3(0.93, 0.92, 0.88), 0.18 * clamp(elev / 3500.0, 0.0, 1.0));
	} else if (int(db.g * 255.0 + 0.5) == 1) {
		// depth contours in the sea
		float depth = -elev;
		float k = abs(fract(depth / 450.0) - 0.5);
		float line_w = fwidth(depth / 450.0) * 1.2;
		col = mix(col, col * 1.12, (1.0 - smoothstep(0.0, line_w, 0.5 - k)) * 0.35 * clamp(1.0 - depth / 3000.0, 0.0, 1.0));
	}

	// ink where land meets water, along the visible edge
	if (second_p > -9.0 && water_b != water_s) {
		float line = 1.0 - smoothstep(aa * 0.5, aa * 2.5, best_margin);
		col = mix(col, ink, 0.8 * line);
	}

	// broad, smooth variations of tone on land (not per hex), and paper on everything
	if (!water_b) {
		col *= 0.95 + 0.1 * vnoise(us * 0.35 + 11.0);
	}
	col *= 0.97 + 0.06 * vnoise(us * 0.6);
	COLOR = vec4(col, 1.0);
}
