shader_type canvas_item;
// Terrain symbols: each instance carries its atlas rectangle in INSTANCE_CUSTOM and its tint
// (the land's colour, for the symbol's white inside) in its colour; the ink stays dark.
void vertex() {
	UV = INSTANCE_CUSTOM.xy + UV * INSTANCE_CUSTOM.zw;
}
