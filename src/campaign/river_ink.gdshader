// The dark outline of rivers: drawn under the river's colour, a little wider, and only
// over land, using the map's own land/water test, so it joins the coast ink and never
// draws into a lake or the sea.
shader_type canvas_item;

#include "res://src/campaign/hex_common.gdshaderinc"

varying vec2 wpos;

void vertex() {
	wpos = VERTEX;
}

void fragment() {
	if (is_water_at(wpos)) {
		discard;
	}
	COLOR = vec4(ink, 0.8);
}
