// Paints the world hex by hex, live, for every pixel on screen.
//
// Each hex is a patch of its biome's colour, a little bigger than the hex, with a noisy
// outline, so neighbouring hexes overlap like brushstrokes. Land patches are laid in a random
// order (fixed per hex) over the water ones. Where land meets water an ink line follows the
// visible edge. Relief shades the land; depth shades the sea, with contour lines.
// Everything is computed from small data textures, so the map is sharp at any zoom.

shader_type canvas_item;

uniform sampler2D hexdata : filter_nearest; // r: biome, g: water kind (0 land, 1 sea, 2 lake, 3 salt), b: river
uniform sampler2D relief : filter_linear; // metres + 10000, divided by 20000
uniform vec2 grid; // cols, rows
uniform float unit = 10.0; // pixels per map unit
uniform float squash = 0.6;
uniform float row_h = 0.8660254;
uniform vec2 relief_px; // relief raster size in texels
uniform float relief_res = 2.0; // relief texels per map unit
uniform vec3 palette[24];
uniform vec3 lake_col = vec3(0.31, 0.49, 0.58);
uniform vec3 salt_col = vec3(0.58, 0.72, 0.72);
uniform vec3 sea_shallow = vec3(0.30, 0.48, 0.58);
uniform vec3 sea_deep = vec3(0.12, 0.25, 0.37);
uniform vec3 ink = vec3(0.13, 0.12, 0.11);
uniform float land_grow = 1.3; // how far a land patch reaches past its hex edge (1 = the edge)
uniform float land_noise = 0.8; // how much its outline wobbles
uniform float water_grow = 1.1;
uniform float water_noise = 0.5;
uniform float warp = 0.55; // smooth bending of the grid before painting, in hex widths
uniform float blend = 0.22; // width of the soft blend between two lands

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

// map point in unsquashed units -> hex column, row
ivec2 hex_at(vec2 u) {
	float size = 1.0 / sqrt(3.0);
	float qa = (sqrt(3.0) / 3.0 * u.x - u.y / 3.0) / size;
	float ra = (2.0 / 3.0 * u.y) / size;
	vec3 c = vec3(qa, -qa - ra, ra);
	vec3 r = round(c);
	vec3 d = abs(r - c);
	if (d.x > d.y && d.x > d.z) {
		r.x = -r.y - r.z;
	} else if (d.y > d.z) {
		r.y = -r.x - r.z;
	} else {
		r.z = -r.x - r.y;
	}
	int row = int(r.z);
	int col = int(r.x) + (row - (row & 1)) / 2;
	return ivec2(col, row);
}

vec2 hex_centre(ivec2 h) {
	return vec2(float(h.x) + 0.5 * float(h.y & 1), float(h.y) * row_h);
}

// 1.0 on the edge of a pointy-top hex of column spacing 1, 0 at its centre
float hex_norm(vec2 d) {
	float a = abs(d.x);
	float b = abs(dot(d, vec2(0.5, 0.8660254)));
	float c = abs(dot(d, vec2(0.5, -0.8660254)));
	return max(a, max(b, c)) * 2.0;
}

float elevation(vec2 u_squashed) {
	vec2 uv = u_squashed * relief_res / relief_px;
	return texture(relief, uv).r * 20000.0 - 10000.0;
}

vec3 hex_colour(vec4 d, float id_hash, float elev) {
	int w = int(d.g * 255.0 + 0.5);
	if (w == 1) {
		float depth = clamp(-elev / 2200.0, 0.0, 1.0);
		return mix(sea_shallow, sea_deep, smoothstep(0.0, 1.0, depth));
	}
	if (w == 2) {
		return lake_col;
	}
	if (w == 3) {
		return salt_col;
	}
	int b = int(d.r * 255.0 + 0.5);
	return palette[clamp(b, 0, 23)];
}

void fragment() {
	vec2 us = wpos / unit; // squashed map units
	vec2 u_true = vec2(us.x / squash, us.y); // unsquashed: hexes are regular here
	// Bend the grid smoothly before painting, so patches become blobs, not hexagons.
	vec2 u = u_true + (vec2(vnoise(u_true * 0.7), vnoise(u_true * 0.7 + vec2(5.2, 1.3))) - 0.5) * warp
		+ (vec2(vnoise(u_true * 1.9 + 3.1), vnoise(u_true * 1.9 + vec2(7.7, 2.9))) - 0.5) * warp * 0.4;
	ivec2 h0 = hex_at(u);

	// Find the patch on top at this pixel, and the one just under it.
	float best_p = -10.0;
	float second_p = -10.0;
	ivec2 best_h = h0;
	ivec2 second_h = h0;
	float best_margin = 1.0;
	for (int dy = -1; dy <= 1; dy++) {
		for (int dx = -1; dx <= 1; dx++) {
			ivec2 c = h0 + ivec2(dx, dy);
			if (c.x < 0 || c.y < 0 || c.x >= int(grid.x) || c.y >= int(grid.y)) {
				continue;
			}
			vec4 d = texelFetch(hexdata, c, 0);
			bool is_water = d.g > 0.002;
			float hh = hash2(vec2(c) * 0.731 + 4.17);
			float n = hex_norm(u - hex_centre(c));
			// each patch's own wobbly outline: broad lobes plus fine brush texture
			float wob = (vnoise(u * 2.3 + hh * 41.0) - 0.5) + 0.5 * (vnoise(u * 6.1 + hh * 13.0) - 0.5) + 0.12 * (vnoise(u * 17.0 + hh * 7.0) - 0.5);
			float reach = is_water ? water_grow + water_noise * wob : land_grow + land_noise * wob;
			// its own hex always shows where no other patch reaches
			if (c == h0) {
				reach = max(reach, 0.85);
			}
			if (n < reach) {
				float pr = is_water ? hh * 0.5 - 1.0 : hh; // land over water, random order within
				if (c == h0) {
					pr -= 0.0001;
				}
				if (pr > best_p) {
					second_p = best_p;
					second_h = best_h;
					best_p = pr;
					best_h = c;
					best_margin = reach - n;
				} else if (pr > second_p) {
					second_p = pr;
					second_h = c;
				}
			}
		}
	}

	// Near the centre of its true hex, a hex always shows itself: settlements stand on their
	// land and rivers end in their water.
	ivec2 ht = hex_at(u_true);
	if (ht.x >= 0 && ht.y >= 0 && ht.x < int(grid.x) && ht.y < int(grid.y) && ht != best_h) {
		float nt = hex_norm(u_true - hex_centre(ht));
		bool water_t = texelFetch(hexdata, ht, 0).g > 0.002;
		bool water_w = texelFetch(hexdata, best_h, 0).g > 0.002;
		if (nt < 0.55 && water_t != water_w) {
			second_h = best_h;
			second_p = best_p;
			best_h = ht;
			best_margin = 0.55 - nt;
		}
	}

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
