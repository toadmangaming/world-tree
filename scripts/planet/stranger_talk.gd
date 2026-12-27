class_name StrangerTalk
extends RefCounted
## Who a passer-by in a generated town or on a road is, and what the tree overhears them say.
## Everything comes from the person's seed (Crowds hands it over) and the game clock, so the same
## person always has the same name and says the same thing at the same hour. Tokens in {braces}:
## {town} where they are or live, {from} and {to} the ends of their road, {capital} the kingdom's
## seat, {name} a neighbour's first name.

const SAY_EVERY := 9.0  ## Game seconds between overheard lines.
const KEEP := 4  ## Lines shown in the panel.

const JOBS_TOWN := ["baker", "cooper", "weaver", "tanner", "chandler", "fishwife", "carpenter", "mason",
	"servant", "apprentice", "watchman", "beggar", "brewer", "merchant", "priest's clerk", "child"]
const JOBS_ROAD := ["carter", "pedlar", "drover", "pilgrim", "farmhand", "tinker", "messenger", "minstrel"]

const LINES := {
	"market": [
		"Eggs went up a penny again. A penny! For eggs.",
		"If the baker shorts me one more loaf I'll be having words with his mother.",
		"Fresh herring, they said. Fresh last Tuesday, maybe.",
		"I'll give you four for the lot and you'll thank me for it.",
		"Market's thin today. Everyone's saving for the fair.",
	],
	"town": [
		"The well on Cooper's Row tastes of rust again. Nobody listens.",
		"{name} owes me two shillings and crosses the street whenever I come by.",
		"They're mending the wall by the north gate. Took them three years to notice.",
		"My feet ache. This town has too many hills for one pair of boots.",
		"Did you hear about {name}'s daughter? No? Well, I can't say. But you'll hear.",
	],
	"capital": [
		"My cousin went to {capital} for work and came back with a cough and no money.",
		"In {capital} they eat off silver and still complain about the soup.",
		"The king's tax man was in {town} again. Took half my wool and smiled about it.",
		"Everyone in {capital} is in a hurry and none of them get anywhere.",
	],
	"seat": [
		"Half this city works for the palace and the other half sells them pies.",
		"The cathedral bell woke me three times last night. Three!",
		"My sister wants to come live in {town}. I told her the rent would eat her alive.",
		"You can walk all day here and never see a field.",
		"The archbishop rode out with his purple banners again. Off to burn something, I expect.",
		"They're saying prayers at the cathedral against the wild woods now. Every evening.",
	],
	"church": [
		"The bishop's men were in the square again, asking who still leaves milk out for the old spirits.",
		"Father says the wild woods are full of devils. Father says a lot of things.",
		"Candles cost more than bread now. The saints must be doing well.",
		"Mass ran long. I counted the roof beams twice.",
	],
	"tree": [
		"A shepherd swore he saw a tree move out in the wild. He'd been at the ale.",
		"There's talk of a tree that grew taller than a church in one summer. Nonsense, surely.",
		"My gran used to say the old trees listen. I keep my voice down in the woods, just in case.",
		"Someone left bread at the foot of the big oak again. Who are they feeding?",
	],
	"crusade": [
		"The archbishop's men are going door to door for oil and torches. For a tree, they say.",
		"My brother took the purple cord yesterday. He's marching on the wild tree with the rest of them.",
		"They burned roots in the cathedral yard this morning. Up through the cobbles like fingers, they were.",
		"If a tree can crawl all the way to {capital}, I don't see what a few torches will do about it.",
		"The last lot came home soaked through and shaking. None of them would say what they saw.",
		"Anyone caught leaving bread for the tree goes on the fire with it. That's what the priests say.",
	],
	"met": [
		"There's roots coming up in the barley that never came from any hedge. Thick as your arm.",
		"Old {name} says the roots in the east field are warm to the touch. I'm not putting my hand on one.",
		"Folk say it's one tree, far off, and those are all its roots. One tree!",
	],
	"fond": [
		"I left a loaf by the big root this morning. My mother did the same for the old spirits.",
		"Since the roots came, the well's never run dry. Say what the priest likes.",
		"The tree gave us fruit when the harvest failed. I'll not hear a word against it.",
		"My little one sings to the roots on the way to the field. I don't stop her.",
	],
	"afraid": [
		"The ground heaved under the mill last week. The roots did it. I saw them move.",
		"I don't let the children past the last house now. Not with those roots out there.",
		"The priest says the tree wants our souls. After what I saw, I believe him.",
		"Lock the door tonight. And the shutters.",
	],
	"hungry": [
		"The roots drink the fields dry. The barley's half what it was.",
		"We'll be eating bark by spring at this rate. That tree's bark, if anyone's brave enough.",
		"Every ditch is full of roots, and every pot is empty.",
	],
	"road": [
		"They say the bridge past {from} washed out last spring. Let's hope they fixed it.",
		"Keep walking. We sleep in {to} tonight or we sleep in a ditch.",
		"I left {from} before dawn and my legs have been arguing with me since.",
		"If {to} hasn't got a bed for us, I'm sleeping in their church.",
	],
	"cart": [
		"We'll make {to} by dark if the axle holds.",
		"Watch the ruts here. Lost a wheel on this stretch once.",
		"Come on, you lazy beast. There's oats in {to}.",
		"Hauled this load all the way from {from} and they'll haggle me down to nothing.",
	],
	"child": [
		"Race you to the well!",
		"Mam says I'm not to go past the gate. I'm only going a little bit past it.",
		"I saw a rat as big as a cat. Bigger. As big as a dog!",
		"When I'm grown I'll be a knight and never wash.",
	],
	"fallen": [
		"Wooden men in the cathedral close. They don't eat, they don't sleep, they just stand there.",
		"The archbishop ran off in his nightshirt, they say. Took the gold plate with him.",
		"No more crusades, then. My boy can come home and dig the turnips.",
		"There's a green flag over the cathedral now. My mother won't look at it.",
		"Bells haven't rung since the close fell. It's too quiet at night.",
	],
	"sworn": [
		"We swore to the tree at the market cross. The priest wouldn't come out of the church.",
		"There's a root up through the floor of the tithe barn now. We leave the best sheaf beside it.",
		"My mother still says her prayers. She just says them facing the roots these days.",
		"The archbishop's men came preaching again. We gave them bread and sent them home.",
		"Since we swore, the wells are full and the barley stands up straight.",
	],
	"raid": [
		"They're burning the roots by the well. Get inside and bar the door.",
		"A friar read out our names in the market. Mine was third.",
		"They say we can still be forgiven if we light the fires ourselves.",
		"My uncle hid the tithe sheaf under the hay. They'll not find it.",
		"Where's our levy? Where's the tree's men? We swore, didn't we?",
	],
	"levy": [
		"My brother went with the levy. He took his grandfather's spear and a cheese.",
		"They go down into the roots and come up miles off. He says it smells of wet earth the whole way.",
		"Half the young men are out with the levy. Who's going to get the hay in?",
		"The tabards were sewn in the church hall. The priest pretended not to see.",
		"If those zealots come here, our lads will be waiting for them.",
	],
	"taken": [
		"Half the harvest goes to the roots now. Nobody voted for that.",
		"Keep your head down and your voice low. The roots hear everything.",
		"They say if we pay on time it leaves the children alone.",
		"One day we'll take torches to those roots. Not today. But one day.",
		"The reeve counts out the tribute every dawn and won't look anyone in the eye.",
	],
	"trade": [
		"Three wagons of {good} going out in the morning, if the axle's mended.",
		"The carters were in last night. They'd drunk half the news before they told it.",
		"You can't give {good} away here. Two valleys over they'll fight you for it.",
		"My cousin drives the {good}. He says the road moves some nights. He also drinks.",
	],
	"war": [
		"They want one man from every third house for the war with {enemy}. We're the third house.",
		"No wagons from {enemy} since the fighting started. You don't know how much you like their cheese till it stops.",
		"My boy marched on Tuesday. He took his good boots. I told him not to.",
		"{enemy} burned two farms at the border, or we burned theirs. Depends who's drunk.",
		"The crown took half the oats for the horses. The horses eat better than I do.",
	],
	"realm": [
		"{crown} has a new tax on windows. So we've fewer windows.",
		"I met a man from {enemy} once. He talked funny and paid in full.",
		"All of {realm} and they put the worst road here.",
	],
	"lord": [
		"{lord}'s steward was round about the rent. He counted the hens, the thief.",
		"House {house} wants the road mended before the frost. We're to do it, naturally.",
		"I saw {lord} ride through once. Smaller than you'd think.",
		"They've asked at the big house what's to be done about the roots. No answer yet.",
	],
	"lord_ally": [
		"{lord} had the priest's collector turned back at the ford. Said nobody marches on that tree.",
		"A wagon of muck went out to the roots this morning, with House {house}'s arms on the side. Good muck, too.",
		"The steward says we're to plough round the roots. {lord}'s orders.",
		"{lord} walks out to the roots of an evening. Talks to them, the groom says.",
	],
	"lord_foe": [
		"House {house} is paying a penny a day for men with their own axe.",
		"{lord} swears those roots will be firewood by winter.",
		"They took my brother for the root cutting. He's got one good hand as it is.",
		"The smith's done nothing but axe heads all week. {lord}'s paying.",
	],
	"ward_market": [
		"Get here before the bell or the good stalls are gone.",
		"Three fishwives on one corner. You can hear them from the walls.",
		"Somebody cut my purse strings in the crush. Again.",
		"Butter's dear this week. The dairy carts got stuck at the gate.",
	],
	"ward_close": [
		"Keep your voice down. The canons don't like noise in the close.",
		"The dean counts the candles every night, and heaven help us if one's short.",
		"We sing the hours seven times a day. My knees gave up years ago.",
		"Brother {name} fell asleep in the choir stalls again. Snored right through the Gloria.",
	],
	"ward_wealthy": [
		"They've put glass in every window on {district} now. Glass!",
		"My lady wants silk from the south and the ships are late.",
		"Another feast at the guildhall tonight. I can't face another swan.",
		"Lock the strongbox before you go out. There's beggars about again.",
	],
	"ward_craft": [
		"Ask any {craft} in {district} and they'll tell you the guild's robbing us.",
		"The guild wants another levy for its feast. I've never once been asked to it.",
		"My apprentice spoiled a week's work and then asked for his wages.",
		"Up before dawn, done after dark. That's {district} for you.",
	],
	"ward_castle": [
		"The sergeant has us polishing helmets nobody will ever wear.",
		"Horses in the bailey, horses in the street. I'm sick of horses.",
		"They doubled the watch on the walls. Nobody will say why.",
	],
	"ward_suburb": [
		"Rent's cheaper out here, but the ditch floods every spring.",
		"They shut the gates at dusk and leave us out here with the carters and the wolves.",
		"City folk only come out past the gate to buy cheap and sell dear.",
		"Nobody in {district} has paid the priest in a twelvemonth. He's stopped coming.",
	],
	"night": [
		"Hurry home. The watch is out and they're in a mood.",
		"Mind the gutter. Somebody emptied a pot out the window.",
		"One more cup, then home. I mean it this time.",
	],
}


## The person behind a seed: {name, first, job}. `on_road` picks a traveller's job, and `cart`
## makes them the carter walking beside a cart.
static func who(seed: int, on_road: bool, cart := false) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var female := rng.randf() < 0.5
	var first: String = (Names.FEMALE if female else Names.MALE)[rng.randi() % (Names.FEMALE if female else Names.MALE).size()]
	var family: String = Names.FAMILIES[rng.randi() % Names.FAMILIES.size()]
	var jobs: Array = JOBS_ROAD if on_road else JOBS_TOWN
	var job: String = jobs[rng.randi() % jobs.size()]
	if cart:
		job = "carter"
	elif on_road and job == "carter":
		job = "pedlar"  # Carters walk beside their carts.
	return {"name": "%s %s" % [first, family], "first": first, "job": job}


## What they've said lately, oldest first, as of game time `t`. `hour` picks night talk.
static func overheard(seed: int, person: Dictionary, ctx: Dictionary, t: float, hour: float) -> PackedStringArray:
	var out := PackedStringArray()
	var slot := int(floor(t / SAY_EVERY))
	for s in range(slot - KEEP + 1, slot + 1):
		var rng := RandomNumberGenerator.new()
		rng.seed = Crowds._mix(Crowds._mix(seed) + s * 0x9E3779B1)
		rng.randi()  # The first draw after seeding follows the seed too closely.
		if rng.randf() < 0.3:
			continue  # Quiet for a while.
		var topic := _topic(person, ctx, hour, rng)
		var lines: Array = LINES[topic]
		var k := rng.randi() % lines.size()
		var line := _fill(lines[k], ctx, rng)
		if out.has(line):  # Nobody says the same thing twice in a row.
			line = _fill(lines[(k + 1) % lines.size()], ctx, rng)
		if not out.has(line):
			out.append(line)
	return out


static func _topic(person: Dictionary, ctx: Dictionary, hour: float, rng: RandomNumberGenerator) -> String:
	if person["job"] == "child":
		return "child"
	if hour < 6.0 or hour > 21.0:
		return "night"
	if ctx.get("fallen", false) and rng.randf() < 0.35:
		return "fallen"  # The cathedral fell to the tree's wardens.
	if ctx.get("raid", false) and not ctx.has("to") and rng.randf() < 0.5:
		return "raid"  # Raiders are burning roots in their streets.
	if ctx.get("levy", false) and not ctx.has("to") and rng.randf() < 0.3:
		return "levy"  # Their own folk are out fighting for the tree.
	if ctx.get("crusade", false) and rng.randf() < 0.35:
		return "crusade"  # The church has turned on the tree; it's all anyone talks about.
	if ctx.get("mood", "") != "" and not ctx.has("to") and rng.randf() < 0.3:
		return ctx["mood"]  # Roots are in their fields: how the town feels about the tree.
	if ctx.get("at_war", false) and not ctx.has("to") and rng.randf() < 0.25:
		return "war"
	if ctx.get("enemy", "") != "" and not ctx.has("to") and rng.randf() < 0.07:
		return "realm"
	if ctx.get("good", "") != "" and not ctx.has("to") and rng.randf() < 0.12:
		return "trade"  # What the town sells, and the carters who take it.
	if ctx.get("lord_talk", "") != "" and not ctx.has("to") and rng.randf() < 0.15:
		return ctx["lord_talk"]  # Whoever holds the town, and what they make of the tree.
	var ward: String = ctx.get("district_kind", "")
	if ward != "" and ward != "village" and not ctx.has("to") and rng.randf() < 0.25:
		return "ward_" + ward  # Talk of the street they're on.
	if ctx.has("to"):  # On the road.
		if person["job"] == "carter" and rng.randf() < 0.5:
			return "cart"
		return "road" if rng.randf() < 0.6 else ["capital", "church", "tree"][rng.randi() % 3]
	var pool := ["market", "market", "town", "town", "capital", "church", "tree"]
	if ctx.get("in_capital", false):
		pool = ["market", "market", "town", "town", "seat", "church", "church", "tree"]
	return pool[rng.randi() % pool.size()]


static func _fill(text: String, ctx: Dictionary, rng: RandomNumberGenerator) -> String:
	var neighbour: String = (Names.MALE + Names.FEMALE)[rng.randi() % (Names.MALE.size() + Names.FEMALE.size())]
	return text.format({"town": ctx.get("town", "town"), "from": ctx.get("from", "the last town"),
		"to": ctx.get("to", "the next town"), "capital": ctx.get("capital", "the capital"), "name": neighbour,
		"district": ctx.get("district", "this street"), "craft": ctx.get("craft", ""),
		"lord": ctx.get("lord", "his lordship"), "house": ctx.get("house", ""),
		"good": ctx.get("good", "goods"), "realm": ctx.get("realm", "the kingdom"),
		"crown": ctx.get("crown", "The crown"), "enemy": ctx.get("enemy", "the neighbours")})
