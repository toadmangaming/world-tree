# World Tree

You are a seed in a fantasy valley. Grow roots toward water and nutrients, grow taller, and one day span the world.

This is **Phase 0: Seed prototype** from the project plan. It has a top-down camera, a valley, a tree that grows,
and a root view where you draw roots that drink from the soil.

## Run it

1. Install [Godot 4.8](https://godotengine.org/download) (the standard build is enough for Phase 0).
2. Open Godot, click **Import**, and pick `project.godot` in this folder.
3. Press **F5** (Run).

## Controls

| Key | Action |
| --- | --- |
| Tab | Switch between the surface view and the root view |
| Left-drag (root view) | Start on a root, drag, release to grow a root there |
| Right-click | Cancel a root drag |
| WASD / arrows | Pan |
| Mouse wheel | Zoom |
| Q / E, right-drag | Rotate the camera |
| Middle-drag | Pan |
| G | Pause or resume auto-growth |

## How it plays

- Leaves turn sunlight into **energy**, but only if the tree has **water**.
- Growing taller costs energy and **nutrients**.
- In root view, blue soil holds water and gold soil holds nutrients. Roots drain the cells they pass through.
  Water refills slowly, and quickly when it rains. Nutrients do not come back, so keep spreading.
- Each meter of new root costs energy. Your reach (the white circle) grows as the tree grows.
- Goal for Phase 0: reach **Sapling** (4 m). A test bot gets there in about 8 minutes.

## Tests

```
godot --headless --path . --script res://tests/pacing_test.gd
```

Plays 20 simulated minutes with a simple bot and fails if Sapling takes more than 15 minutes.

## Layout

| Path | What it does |
| --- | --- |
| `scripts/main.gd` | Builds the scene, runs the simulation tick, input, day/night and rain |
| `scripts/tree_state.gd` | Tree size, resources and growth rules |
| `scripts/soil.gd` | Water and nutrient grids under the ground |
| `scripts/root_network.gd` | Root graph, absorption bookkeeping and root mesh |
| `scripts/tree_mesh_builder.gd`, `tree_visual.gd` | Procedural tree mesh that grows smoothly |
| `scripts/terrain.gd`, `root_view.gdshader` | Valley heightmap and the root-view soil shader |
| `scripts/decor.gd` | Grass, rocks and forest trees via MultiMesh |
| `scripts/camera_rig.gd`, `hud.gd` | Camera and on-screen info |
