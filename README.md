# World Tree

You are a seed in a fantasy valley. Grow roots toward water and nutrients, grow taller, and one day span the world.

This is **Phase 1: the valley** from the project plan. You start alone in the wild beside an old road. You
only see and hear what is near your trunk and roots; everything else is dark. When you reach 4 m a merchant
caravan rolls by, stops to stare, and carries the tale to the village of Thornwick, far down the road. Much later
your roots reach Thornwick itself: a medieval street village of about 60 people with homes, crofts, a church,
a manor, open fields, jobs, families and daily routines. Listen in on them, feed them, heal them or frighten
them. They remember. Grow taller and win offerings to earn skill points for the skill tree (K).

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
| C | Read the cards of finished Ages again |
| N | Plant a ripe seed, or go back to an older tree |
| F / Esc | Follow the selected person / deselect |
| 1 | Bear fruit: feeds the village, people love you more (needs 2 m height) |
| 2 | Heal the selected person: a cured sick person and their family will adore you |
| 3 | Writhe your roots: anyone near you or your roots is terrified, and choppers flee |
| K (or the Skill Tree button) | Skill tree: a map of 39 skills under fog of war. Drag to move it, wheel to zoom, Space to fit, click a skill to learn it. Points come from height (1 per meter) and offerings (1 per 4). The game pauses while it is open |
| 9 | Let a woken spirit loose (dig one up first) |
| 7 | Your evolution's power: raise the dead, lightning (at the mouse), sanctuary, or a spore cloud (at the mouse) |
| 0 | Your second evolution's power, once an Elder Tree has one |
| O (root view) | Sprout an offshoot at the root under the mouse (needs the Offshoot skill) |
| 4 / 5 / 6 | Call the Rain / Whisper to the selected person / Bloom (each needs its skill) |
| Ctrl+S / Ctrl+L | Save / load |
| Space | Pause / resume |
| F3 | Switch between high and low graphics (low renders at 75%, without shadows or the blur) |
| + / - (or the buttons at the top) | Game speed: 1x, 2x, 4x, 8x, 10x |

## How it plays

- Leaves turn sunlight into **energy**, but only if the tree has **water**.
- Growing taller costs energy and **nutrients**.
- In root view, blue soil holds water and gold soil holds nutrients. Roots drain the cells they pass through.
  Water refills slowly, and quickly when it rains. Nutrients do not come back, so keep spreading.
- Each meter of new root costs energy. Your reach (the white circle) grows as the tree grows.
- You only see and hear around your trunk (wider as you grow) and around every root. Unseen land is dark grey,
  and people there are hidden and unheard. Listening Roots widens the circle around each root.
- Offshoots are new trunks sprouted from a root. Each sees around itself and has its own reach circle, so a
  chain of offshoots lets your roots travel far.
- First goal: reach **Sapling** (4 m). A test bot gets there in about 11 minutes. A day lasts 5 minutes 20 seconds.

### Evolutions

At Sapling (4 m) you can choose one evolution in the crown of the skill tree, and an Elder Tree (30 m) can take a second. Both are permanent
for that game.

- **Death Tree:** black bark and ashen leaves. Your roots rot the land: grass greys, crops fail, people on the rot grow
  afraid, and you draw 50% more nutrients plus energy from the rot. Raise the Dead (7) brings up to 3 dead (8 with Legion), from the churchyard if
  your roots reach it. They wander your roots, drag nutrients back to you, frighten people and hunt down woodcutters.
- **Storm Oak:** storms gather around you. Rain comes much more often and lasts longer, your roots drink more, and
  during rain lightning strikes on its own, often on your trunk or roots. Every strike that hits you heals you and feeds
  you energy, nutrients and water. Lightning (7) strikes where the mouse points (aim it at yourself to feed), terrifies
  anyone nearby and its ash enriches the soil. Thunderhead makes storms and strikes even more frequent.
- **Sun Tree:** golden, glowing leaves. You take 25% more energy from sunlight and still drink a little light at night
  (15%; Dawnlight raises that to 30%). People who can see you slowly come to love you. Sanctuary (7) heals and blesses
  everyone you can see; Pilgrims doubles offerings.
- **Spore Mother:** a violet fungus spreads out from every root and keeps creeping wider over time (up to 14 m, 20 m
  with Mycelium). It eats everything it covers: grass and crops wither, and you digest it into nutrients and energy. Small violet
  mushrooms sprout across it. Roots cost
  less and sense farther. Spore Cloud (7) at the mouse sends everyone inside walking to you with gifts. Fruiting Bodies
  sprouts mushrooms along your roots.

A second path gives you its skills and its power (0), and the two together become something new with its own colors:

- **Blight Storm** (Death and Storm): every lightning strike rots the ground it hits and wakes one of the dead there, up to 4.
- **Pale Sun** (Death and Sun): your dead heal the sick and calm people, nobody fears your rot, and your leaves drink more at night.
- **Grave Garden** (Death and Spore): the fungus raises the dead by itself, and they carry home twice as much.
- **Sunstorm** (Storm and Sun): rain doesn't dim your sunlight, and lightning on the tree heals everyone you can see.
- **Spore Rain** (Storm and Spore): rain spreads the fungus faster and further, and people grow fond of you while it falls.
- **Golden Garden** (Sun and Spore): crops grow a third better on the fungus, and it gathers up to 20% more energy for you.

### Health

The tree has health. Axes hurt it (Ironbark softens them) and so does long thirst. It heals slowly while it is
watered and fed. Below 80% health it grows more slowly. At 0 it dies back: it loses up to 15% of its height (never dropping
below its current stage) and a fifth of its roots, trimmed from the tips, then recovers at 35 health. Anyone at the trunk runs, and nothing can hurt it for 30 seconds. Lightning heals the
Storm Oak and Sanctuary heals the Sun Tree.

### Threats

Trouble starts long before the church notices you. One threat comes at a time: the first about three minutes in,
then another 2.5 to 4 minutes after the last one leaves. Each kind comes first as soon as the tree is tall enough
for it, with a banner the first time. Writhe (3) frightens anyone near your trunk or a root; lightning, your
evolution's power and your wardens fight them just as they fight zealots. Enough fear and a band runs.

| Comes at | Threat | What it does | How to beat it |
| --- | --- | --- | --- |
| 1.5 to 10 m | Deer | Browse your leaves: a little energy and health | One Writhe |
| 3 m | Firewood gatherers | Strangers off the road hack branches from your trunk | Two Writhes |
| 4 m | Wild boars | Root up the soil and tear out the ends of your roots, patch after patch | Three Writhes |
| 12 m | Bandits | Camp by the road, dig a fire pit through your roots and cut your branches for days | Four Writhes or more. They leave their stolen grain, which feeds you, and Thornwick thanks you |
| 18 m | The lord's surveyor | Marks your trunk for timber. Let him go and a timber crew of six woodsmen comes a day later | Frighten him off and no crew comes |
| 30 m | Witch-hunter | Comes with torches to burn you, before the church itself turns on you | Rain puts the fire out, or frighten them off |

The HUD shows the threat that's here and how many are still bold.

### Lords

Every walled town is the seat of a noble house, and each village answers to the nearest seat. Once your roots
reach a place, press H to see its lord, what they want, and what they remember you doing. Houses want full barns,
the church's favour, the crown, or peace, so the same deed can please one lord and anger the next.

- A friend sends water and nutrients every few days, keeps their people out of the crusades, and lets their towns
  swear to you faster. Hold a close friend's seat with your roots and they swear fealty, and their other towns follow.
- An enemy sends axemen to cut your roots in their towns every two days. Writhe (3), or wardens or a levy standing
  there, turns them back.

### Kingdoms

Your valley lies in one of four kingdoms, each with a capital, a crown and a temper: devout, warlike, trading, or of the
old ways. You hear of your own ruler with the first village you meet, and of the others from carters after that. The top
of the lords panel (H) shows what each crown thinks of you, and lets you send gifts.

- A friendly crown sends tribute, warms its lords to you, and asks the archbishop to hold off his crusades.
- A hostile crown turns its lords against you and sends knights to the crusades.
- Kingdoms go to war with each other. Traders stop crossing the border, barns empty, and soldiers march out of towns
  you know. You can feed either army from the panel, or Writhe (3) under a column that crosses your roots.
- The winner takes land. Zoom out to the planet view (M) to see the borders.

### Traders

Each town your roots reach sells one thing (grain, wool, timber, ale, salt fish, cloth or iron) and sends wagons of it
to its neighbours by road. A load fills the buyer's barns, and the carters tell people about you, so a place you
haven't reached yet can already love or fear you when you get there.

- Traders from a town that is fond of you leave a share when they pass over your roots.
- Writhe (3) under the wagons tips them over and you take the whole load. Both towns and their lords remember it.
- Nobody trades with a town you took by fear.
- Thornwick trades too, once you've found it: its wool and its neighbour's wagons pass right by your trunk. It also has
  a lord, who hears about the fruit, rain and answered prayers there, and about any Writhe its people saw.

### Goals

Three goals sit at the top left: a quick one, a longer one and a big one (the next growth stage, then towns, the
capital and the cathedral). Quick goals pay energy and nutrients, the others pay skill points. A finished goal is
replaced at once. While a threat is about, the next quick goal is to drive it off.

### Ages

The run is told in five Ages. Each ends on something you do, and the game stops on a card: what you did in that Age, who
loves and fears you most, a few words from somebody who was there, and one lasting gift to choose out of three.

| Age | Ends when | Gifts |
| --- | --- | --- |
| Seed | you become a Sapling | Open Hands (gifts worth 25% more), Thorned Bark (20% less harm), Deep Memory (10% more water and nutrients) |
| Valley | you are a Young Tree and your roots have found Thornwick | Harvest Bond (fruit feeds 50% better), Quick Temper (Writhe at half cost), Far Roots (15% more reach) |
| Kingdom | a town is yours, by love or by fear | Crown of Leaves (15% more sun), Old Fear (towns fear Writhe twice as much), Root Roads (offshoots take root in half the time) |
| Realm | the cathedral falls | Even Seasons (summer drought and winter dark cost half), Undying (heal twice as fast), Skyward (growing costs 15% less) |
| World | it doesn't | |

C reads the finished cards again.

### Seeds

When the Age of the Valley ends, or a Sapling is broken and grows back, the tree drops a seed. N opens the panel where you
plant it: a new tree, on a new planet, in a land you choose. The old tree is saved first, and N takes you back to any tree
you have grown.

| Land | What is different |
| --- | --- |
| Woodland | The land the first tree has |
| Dry South (savanna) | 5% more sun. Soil holds 40% less water, refills at half speed and has 20% fewer nutrients |
| Cold North (boreal forest) | Roots cost 30% more, 25% fewer nutrients, water refills 20% slower |
| Deep Jungle | Richer, wetter soil and seasons half as hard. Roots cost 40% more |

Finished Ages leave memories (1, 2, 3 and 5), plus one for the first tree to finish two Ages in each land and one for each
evolution and each blend of two tried. Memories pay for a new tree's traits and are never used up, so every tree can carry as many as they cover.
Hardships give more to spend. The numbers are in `scripts/legacy.gd`.

Each tree has its own save (`save.json`, `save_2.json`, ...); `legacy.json` lists them. The game opens in the world of
the last tree you were, and Ctrl+L loads its save.

### Seasons

A year is four seasons of four days, starting in spring. The top left shows the date.

| Season | What changes |
| --- | --- |
| Spring | Growing taller costs 5% less |
| Summer | 12% more sun, half the rain and drier soil. Grass fires start near your roots: writhe (3) or rain puts them out, and you have 55 seconds |
| Autumn | 30% more minerals from the soil, a big harvest, and gifts count double. On the second day Thornwick holds a feast and, if it likes you, sends six people with a share |
| Winter | 30% less sun and less thirst. The fields give nothing, so Thornwick lives on its barns (six days of food at most) and sends people for firewood |

The land changes with the climate where you look: leaves turn and snow lies in the middle latitudes, the tropics stay
green, and the south has winter while the north has summer.

On a quiet night a star may fall near your roots. Grow a root to it within about two minutes for energy and nutrients.

### Prayers

Once Thornwick has heard of the tree, its people pray for things its powers can do: heal a sick child (2), fruit for
empty barrels or a wedding (1, or 6 for blossom), rain for the barley (4, once Call the Rain is learned) and wolves
chased off the sheep (3, with a root near the fold). Anyone near a root is heard where they stand. Otherwise they walk
to the trunk by day and kneel. The top left shows who is praying, for what, and how long they'll wait, usually about a
day. An answered prayer gives energy, water and nutrients, makes the village fonder of the tree, and sends the
petitioner over with a gift. One that runs out costs love. Generated towns with roots in their land pray too. While
someone is praying, 2 heals the person they asked for unless another villager is selected.

### Buried finds

In root view, soft lights in the soil near your roots mark buried things. Grow a root into one to find out what it is.

| Find | What you get |
| --- | --- |
| Bone pit | A burst of nutrients |
| Amber | A burst of energy |
| Spring | Fills your water, then keeps feeding you while a root reaches it |
| Iron | Everything hurts you 3% less (up to 18%) |
| Shrine stones | 1 skill point |
| Sleeping spirit | Press 9 to let it loose: it heals you and scares off whoever is near your trunk |
| Older tree | A piece of its story and 2% more reach (up to 20%) |

### The village

- You start in the wild. A dirt road runs past about 24 m away, to the north.
- At 4 m (Sapling) a merchant caravan with an ox-drawn wagon comes along the road. Grow a root toward the road to
  see it. It stops to stare at you for 45 seconds (click them to listen in), then carries on to Thornwick and
  tells everyone about you. After that, villagers may make the long walk to visit, and you can see them once
  they come near your roots.
- Thornwick is about 150 m away, down the road. You discover it when your roots, or what they perceive, reach
  any of its houses or fields: usually around Young Tree (about 22 minutes in), sooner with Long Roots or offshoots.
- Thornwick is modelled on a late-medieval English village: one street with timber-framed, wattle-and-daub
  longhouses and cots under steep thatch (no chimneys), each with a fenced croft behind; a green with a well
  and pond; a stone church with a west tower; the lord's manor and barn; a smithy; an alehouse with its
  ale-stake; and three open fields ploughed in strips, one left fallow for sheep. People gather at the well at
  noon and at the alehouse in the evening.
- Each person has love and fear for you. Love comes from fruit, healing and your shade; fear from writhing roots
  and from your roots drinking their fields dry. Both fade over time.
- Love or fear high enough, and people bring offerings: buckets of water and compost.
- Love low and fear low, and a woodcutter may come with an axe. Writhe to drive them off.
- What people say comes from their real state: their job, family, hunger, sickness and what they've seen.
- Villagers work through real chores and act them out. Farmers haul buckets from the well to whichever field is
  driest, and the water really goes into the soil. They also hoe, weed, sow, cut sheaves for the barn and chase
  crows. Woodcutters fell trees, split firewood and carry logs to the forge. The smith hammers, works the bellows
  and mends hoes. Herbalists pick herbs along the road and visit the sick, which helps them get better. Elders sit
  by the well, tell the children stories and pray. Children play tag, chase the sheep and help fetch water. Most
  adults start the day drawing water, sweeping or weeding the croft garden, farmers shelter in the barn when it
  rains, and on Sunday morning the bell rings and the village goes to mass. People talk about the job in hand.

## Tests

```
godot --headless --path . --script res://tests/pacing_test.gd
```

Plays 30 simulated minutes with a simple bot and fails unless Sapling takes 10 to 15 minutes.

```
godot --headless --path . --script res://tests/goals_finds_test.gd
```

Digs up every kind of find, finishes goals, and saves and loads both.

```
godot --headless --path . --script res://tests/seasons_test.gd
godot --headless --path . --script res://tests/ages_test.gd
godot --headless --path . --script res://tests/legacy_test.gd
```

Runs through a year, a feast, grass fires, falling stars, and saves and loads a fire.

```
godot --headless --path . --script res://tests/petitions_test.gd
```

Asks for each kind of prayer, answers and ignores them, and saves and loads the open ones.

```
godot --headless --path . --script res://tests/threats_test.gd
```

Walks the threat ladder: who comes at which height, that each does its harm, and that Writhe, lightning and rain
drive them off.

```
godot --headless --path . --script res://tests/evolution_test.gd
```

Chooses each evolution in turn, buys its skills and uses its power on the village.

```
godot --headless --path . --script res://tests/blend_test.gd
```

Takes a second evolution as an Elder Tree and checks what each of the six blends does, both powers, and saving.

```
godot --headless --path . --script res://tests/village_test.gd
```

Plays 40 minutes with a bot that also buys skills, uses tree powers and pushes roots toward the village. Checks
that the caravan comes after the tree reaches 4 m, that Thornwick is discovered between 12 and 38 minutes, and that villagers bring offerings. It also prints how
long one simulation step takes, since 10x speed runs ten of them per frame.

```
godot --headless --path . --script res://tests/chores_test.gd
```

Plays a week of village life and prints which chores each trade did and a sample of what they said. Fails if
farmers never water or hoe, woodcutters never fell, the smith never hammers, children never play, fewer than 60%
go to Sunday mass, anyone gets stuck for half a day, or anyone walks into water.

```
godot --path . --rendering-driver opengl3 --script res://tests/model_gallery.gd -- <out_dir>
```

Lays every model (the world tree at five heights, forest trees, rocks, buildings, the wagon, sheep and one
villager of each job) out in daylight, saves close-up shots to `<out_dir>` and prints each model's triangle
and draw-call count. Needs a window (or `xvfb-run` on Linux).

```
godot --headless --path . --script res://tests/perf_bench.gd
```

Times each system's per-frame work on the main thread (simulation, streaming, HUD and so on) in a few
situations: a fresh seed, a grown tree beside Thornwick at 1x and 10x, the root view, panning fast over the wild
and flying over the capital. Prints the average and worst milliseconds per frame for each.

```
xvfb-run godot --path . --script res://tests/render_stats.gd [-- <out_dir> [breakdown]]
```

Prints how many objects, draw calls and triangles the GPU draws in typical views. `breakdown` re-draws each view
with one group (decor, forest, towns, village, terrain, tree, shadows) left out, to show what costs the most.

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
| `scripts/legacy.gd`, `seed_panel.gd` | Every tree grown so far, seeds, lands, traits and hardships, and the panel for them |
| `scripts/ages.gd`, `age_card.gd` | The five Ages, their gifts and the recap card |
| `scripts/seasons.gd`, `starfall.gd` | The year, grass fires and the harvest feast, and falling stars |
| `scripts/petitions.gd` | What people pray to the tree for, and what answering or ignoring them does |
| `scripts/finds.gd`, `goals.gd` | Things buried in the soil, and the three goals on screen |
| `scripts/feedback.gd` | Words that rise from the ground and the reward bell |
| `scripts/threats.gd` | The threat ladder: deer, gatherers, boars, bandits, surveyor and timber crew, witch-hunter |
| `scripts/camera_rig.gd`, `hud.gd` | Camera, on-screen info and the listen-in panel |
| `scripts/world_layout.gd` | Where things are: map size, the road, the village position and discovery distance |
| `scripts/village/village.gd` | Village layout, villager routines, food, feelings and tree powers |
| `scripts/village/villager.gd`, `villager_view.gd` | One person's data, and their body and speech bubble |
| `scripts/village/chores.gd` | Picks each villager's next chore from their trade, the hour, the weather and what needs doing |
| `scripts/village/dialogue.gd`, `names.gd` | What people say, built from their state and memories |
| `scripts/village/village_builder.gd` | Houses, well, forge, fields and paths |
| `scripts/save_game.gd` | Save and load to `user://save.json` |

## Models

The villagers are built in Blender from code: `tools/blender/people.py` writes them to
`assets/models/people/` (`blender --background --python tools/blender/people.py`, or with the
`bpy` Python module). The game gives each person their own skin, hair and clothing colours
(`scripts/village/people_models.gd`). `tests/people_preview.gd` renders them all.
The church's zealots, the levies, the root wardens and the raiders come from
`tools/blender/figures.py` the same way (`tests/figures_preview.gd`).
Deer, boar, sheep, wolves and the wagon's ox come from `tools/blender/animals.py`
(`tests/animals_preview.gd`).
The village buildings and the well come from `tools/blender/buildings.py`, each with a light
version for towns and far off (`tests/buildings_preview.gd`).
The wagon's cart comes from `tools/blender/wagon.py`, and the pines, firs, oaks and boulders from
`tools/blender/nature.py`. Land is covered with their light versions, and the ones close to the
camera are drawn in full (`scripts/near_detail.gd`).
