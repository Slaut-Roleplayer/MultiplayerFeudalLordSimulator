# Sprite bake

Renders the battle's men and horses from straight above into sheets (assets/battle/men).
A Godot project of its own (.gdignore keeps the game from importing it).

The models are not in the repository: put these Quaternius packs (CC0) under `src/`:
- `src/UAL1_Standard.glb`, `src/UAL2_Standard.glb` (Universal Animation Library 1 and 2, Standard)
- `src/base/` (Universal Base Characters, Standard, the Godot folder)
- `src/outfits/` Male_Peasant, Male_Ranger, Female_Peasant, Female_Ranger (.gltf and textures)
- `src/Horse.gltf`, `src/Horse_White.gltf` (Ultimate Animated Animals)
- `src/items/` Sword.fbx, Sword_big.fbx, Axe_small.fbx, Axe_Double.fbx, Bow_Wooden.fbx, Dagger.fbx, Arrow.fbx (Ultimate RPG Items)

Then, from this folder:

    godot --headless --import
    godot --rendering-driver opengl3 --script res://tools/bake.gd -- --all --out=/tmp/men
    godot --rendering-driver opengl3 --script res://tools/bake.gd -- --preview=spear --rot_shield=0,90,0

Each sheet: one row per action (men.json "rows"), 8 frames a row, 192 px a frame covering
2.8 m (rendered at 384 and shrunk); the man faces down the sheet. `<sheet>_team.png` is where the team colour goes (the shield);
the game stores it as white with alpha. Horses: 288 px frames covering 3.36 m.
