# World Tree

You are a seed in a fantasy valley. Grow roots toward water and nutrients, grow taller, and one day span the world.

This is **Phase 1: the valley** from the project plan. You start alone in the wild beside an old road. When you
reach 4 m, your view widens and a merchant caravan rolls by, stops to stare, and carries the tale to the village
of Thornwick, far down the road. Much later you discover Thornwick yourself: about 60 people with homes, jobs,
families and daily routines. Listen in on them, feed them, heal them or frighten them. They remember.

## Run it

1. Install [Godot 4.7 or newer](https://godotengine.org/download) (the standard build, not .NET).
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
| Left-click a person (surface view) | Listen in: see who they are, how they feel about you, and what they've said |
| F / Esc | Follow the selected person / deselect |
| 1 | Bear fruit: feeds the village, people love you more (needs 2 m height) |
| 2 | Heal the selected person: a cured sick person and their family will adore you |
| 3 | Writhe your roots: anyone near you or your roots is terrified, and choppers flee |
| Ctrl+S / Ctrl+L | Save / load |
| Space | Pause / resume |
| F3 | Switch between high and low graphics (low renders at 75% and skips the blur) |
| + / - (or the buttons at the top) | Game speed: 1x, 2x, 4x, 8x, 10x |

## How it plays

- Leaves turn sunlight into **energy**, but only if the tree has **water**.
- Growing taller costs energy and **nutrients**.
- In root view, blue soil holds water and gold soil holds nutrients. Roots drain the cells they pass through.
  Water refills slowly, and quickly when it rains. Nutrients do not come back, so keep spreading.
- Each meter of new root costs energy. Your reach (the white circle) grows as the tree grows.
- First goal: reach **Sapling** (4 m). A test bot gets there in about 8.5 minutes.

### The village

- You start in the wild. A dirt road runs past about 38 m away (up and to the right with the starting camera).
- At 4 m (Sapling) you rise above the grass and your senses stretch about 20 m further. A merchant caravan with
  an ox-drawn wagon comes along the road, stops to stare at you for a while (click them to listen in), then
  carries on to Thornwick and tells everyone about you. After that, villagers may make the long walk to visit.
- Thornwick is about 150 m away, down the road. You discover it when your senses or roots get close,
  usually around the time you become a Young Tree (15 to 18 minutes in at normal speed).
- Each person has love and fear for you. Love comes from fruit, healing and your shade; fear from writhing roots
  and from your roots drinking their fields dry. Both fade over time.
- Love or fear high enough, and people bring offerings: buckets of water and compost.
- Love low and fear low, and a woodcutter may come with an axe. Writhe to drive them off.
- What people say comes from their real state: their job, family, hunger, sickness and what they've seen.

## Tests

```
godot --headless --path . --script res://tests/pacing_test.gd
```

Plays 20 simulated minutes with a simple bot and fails if Sapling takes more than 15 minutes.

```
godot --headless --path . --script res://tests/village_test.gd
```

Plays 30 minutes with a bot that also uses tree powers. Checks that the caravan comes after the tree reaches 4 m,
that Thornwick is discovered between 12 and 28 minutes, and that villagers bring offerings. It also prints how
long one simulation step takes, since 10x speed runs ten of them per frame.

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
| `scripts/camera_rig.gd`, `hud.gd` | Camera, on-screen info and the listen-in panel |
| `scripts/world_layout.gd` | Where things are: map size, the road, the village position and discovery distance |
| `scripts/village/village.gd` | Village layout, villager routines, food, feelings and tree powers |
| `scripts/village/villager.gd`, `villager_view.gd` | One person's data, and their body and speech bubble |
| `scripts/village/dialogue.gd`, `names.gd` | What people say, built from their state and memories |
| `scripts/village/village_builder.gd` | Houses, well, forge, fields and paths |
| `scripts/save_game.gd` | Save and load to `user://save.json` |
