class_name Dialogue
extends RefCounted
## Builds what villagers say from their real state: their job, family, needs, memories and
## feelings about the tree. Tokens in {braces} are filled in from the speaker.

const LINES := {
	"wanderer_at_tree": [
		"A tree, sprouting alone out here? You've an old soul, little one.",
		"I've walked this valley forty years. You weren't here last spring.",
		"Grow strong. I'll tell them in {village} about you. Not that they'll listen.",
		"The soil hums around you. The old songs spoke of trees like this.",
	],
	"caravan": [
		"Would you look at that tree! That wasn't there last time we came through.",
		"Keep the wagon moving, the ox won't wait all day.",
		"Thornwick will want to hear about this.",
		"It's looking at us. I swear that tree is looking at us.",
		"Lovely shade. Shall we rest a moment?",
	],
	"caravan_tale": [
		"The Millwards say there's a great tree out by the west road. Grew there in a season!",
		"Tobin swears a tree on the west road watched his wagon go by.",
		"They say a strange tree has rooted beside the west road.",
	],
	"sick": [
		"My chest burns. I can barely stand.",
		"Don't come close, {listener}. Whatever this is, you don't want it.",
		"If I don't mend soon, who'll do my work?",
	],
	"hungry": [
		"The stores are near empty. I gave my bread to {child}.",
		"My belly's been growling since dawn.",
		"If the harvest fails again, we won't see the thaw.",
	],
	"fruit": [
		"Did you taste the fruit from {tree}? Sweet as honey!",
		"{tree} fed us when the stores ran thin. I won't forget it.",
		"Fruit, falling from {tree} like a gift. What does it want from us?",
	],
	"healed": [
		"I was dying, and {tree} drew the sickness out of me. I felt its roots in my blood.",
		"I owe {tree} my life. I'll bring it water every day I live.",
	],
	"healed_other": [
		"{tree} healed {other}! I saw it with my own eyes.",
		"They say {tree} mended {other} overnight. A miracle, or a bargain?",
	],
	"writhe": [
		"The ground moved! Roots, thrashing like snakes!",
		"I'm not going near that tree again. It nearly took my leg.",
		"{tree} is angry. We should bring it something before it comes for us.",
	],
	"roots_in_fields": [
		"There are roots in the barley field, thick as my arm. The soil's gone dry.",
		"{tree} is drinking our fields. Soon it will drink us.",
		"Crops are wilting where the pale roots run. That's no coincidence.",
	],
	"offering": [
		"I'm taking water to {tree}. It's only right.",
		"A bucket for the tree, and maybe it will keep us safe.",
		"Compost for {tree}. Grandmother always said: feed what feeds you.",
	],
	"offering_fear": [
		"Better to feed it than to be fed to it.",
		"I'll leave the bucket and run. Don't look at me like that.",
	],
	"chop": [
		"One good axe and this tree's problem is over.",
		"Hold still, you overgrown weed.",
		"The elders are too scared to act. So I will.",
	],
	"chop_seen": [
		"{other} took an axe to {tree}! Madness.",
		"Someone's been hacking at {tree}. I hope it doesn't blame all of us.",
	],
	"tree_grew": [
		"Have you seen {tree} lately? It's taller every morning.",
		"{tree} towers over the old oaks now.",
	],
	"rain": [
		"Good rain. The barley needed it.",
		"Rain again! My boots will never dry.",
	],
	"adore": [
		"I like to sit in {tree}'s shade at midday. It feels like being watched over.",
		"When I'm old, I want to be buried among its roots.",
		"{village} has never been luckier than since {tree} came.",
	],
	"afraid": [
		"Keep your voice down near the west field. It listens.",
		"I dream of roots under my bed.",
		"Whatever that tree is, it isn't a tree.",
	],
	"resent": [
		"That tree takes and takes. What has it ever given {village}?",
		"Someone should burn it before it grows any bigger.",
		"{tree} is a weed with ambition.",
	],
	"job_farmer": ["The barley's coming up thin this year.", "My back aches from the furrows.", "Rain or sun, the field needs tending."],
	"job_woodcutter": ["Oak's good timber, but it fights the axe.", "I hear wolves in the deep wood some nights.", "Every winter the forest gives a little less."],
	"job_herbalist": ["Found yarrow and feverfew by the stream today.", "The western meadow grows the best herbs I've ever seen.", "Willow bark for fevers. Remember that, {listener}."],
	"job_smith": ["Three plowshares to mend before supper.", "The forge is hungry for charcoal again.", "Good iron's hard to come by out here."],
	"job_elder": ["In my day the valley was all forest.", "Mind the old ways and the old ways mind you.", "I've buried two wives and a son. I'll not bury this village."],
	"job_merchant": ["Salt, cloth and iron nails. Best prices this side of the river.", "The roads are getting worse every year.", "I've a buyer in the east for good timber."],
	"job_guard": ["Quiet day. I like quiet days.", "Wolves won't come near the wagon while I'm here.", "My sword arm's gone stiff from all this walking."],
	"job_child": ["Race you to the well!", "I found a beetle as big as my thumb!", "Mum says I can't go near the west meadow."],
	"family": ["{spouse} is cross with me again. Something about the goat.", "{child} grows like a weed.", "{spouse} makes the best pottage in {village}."],
	"gossip": ["Did you hear {other} owes the smith three coins?", "{other} has been sweet on the miller's lad.",
		"I saw {other} sneaking extra bread from the store.",
		"The lord's reeve wants two more days' work on the demesne. As if we had days to spare.",
		"{other} was in the alehouse till the bell. Again.",
		"Father Aldric says the strips by the brook go to wheat this year, and the south field lies fallow.",
		"Someone let their pig into my croft. If it was {other}'s, there'll be words.",
		"The thatch on our roof leaks over the hearth. Smoke and rain both."],
	"bloom": [
		"Did you see {tree} in blossom? White as snow, out of season!",
		"The whole air smelled of flowers. I think {tree} is happy with us.",
		"{tree} bloomed, and I wept. I don't know why.",
	],
	"dead_walk": [
		"I saw old Wat in the lane last night. We buried him at Michaelmas.",
		"The dead are walking out by {tree}. Bar your doors.",
		"Father says pray. I say we burn that tree before it takes us all.",
		"The ground by the roots is black and stinking. Nothing grows there now.",
	],
	"lightning": [
		"Lightning from a clear sky, right where I was standing! That tree called it down.",
		"My ears are still ringing. The bolt struck not ten paces from me.",
		"The storm follows {tree}. Keep your children indoors.",
	],
	"spores": [
		"The air smells sweet... I should bring {tree} something. It's only right.",
		"Everything is soft and violet. I want to go and sit by the roots.",
		"Mother {tree} is calling. Can't you hear her?",
	],
	"sanctuary": [
		"{tree} shone like the sun and my fever just... left me.",
		"I've never felt so light. That golden glow mended my old knee.",
		"It's a holy tree. Father should say a mass beneath it.",
	],
	"whisper": [
		"I heard a voice in the roots last night. It said my name.",
		"Something is calling me to {tree}. I have to go and see.",
		"{tree} spoke to me. Not in words, but I understood.",
	],
}

const REPLIES := {
	"agree": ["Aye.", "True enough.", "Just what I was thinking.", "You're not wrong."],
	"disagree": ["I don't see it that way.", "You've been in the sun too long.", "Hmph. If you say so."],
	"fear": ["Hush! It might hear you.", "Don't talk about it."],
	"love": ["Bless that tree.", "It's been good to us."],
}


static func tree_name(v: Villager) -> String:
	if v.love > 0.6:
		return "the Mother Tree"
	if v.fear > 0.5:
		return "the Hungering Root"
	if v.love < 0.15:
		return "that cursed tree"
	return "the strange tree"


## Chooses what `v` would talk about right now. `village` gives context, `now` is sim time.
static func pick_topic(v: Villager, village, now: float, rng: RandomNumberGenerator) -> String:
	if v.activity == "caravan":
		return "caravan"
	if v.sick:
		return "sick"
	if v.activity == "chop":
		return "chop"
	if v.activity == "to_tree" and v.errand == "offering":
		return "offering_fear" if v.fear > v.love else "offering"
	var m := v.latest_memory(now - 240.0)
	if not m.is_empty() and m["type"] == "rain" and now - float(m["time"]) > 40.0:
		m = {}  # Rain is only worth mentioning while it's falling.
	if not m.is_empty() and rng.randf() < 0.7 and LINES.has(m["type"]):
		return m["type"]
	if v.hunger > 0.6:
		return "hungry"
	if village.knows_tree and rng.randf() < 0.5:
		if v.love > 0.6:
			return "adore"
		if v.fear > 0.45:
			return "afraid"
		if v.love < 0.18:
			return "resent"
	var r := rng.randf()
	if r < 0.45:
		return "job_" + v.job_name()
	if r < 0.7 and (v.spouse >= 0 or not v.children.is_empty()):
		return "family"
	return "gossip"


static func line(v: Villager, topic: String, village, rng: RandomNumberGenerator, listener: Villager = null) -> String:
	var pool: Array = LINES.get(topic, LINES["gossip"])
	var text: String = pool[rng.randi() % pool.size()]
	var other := ""
	var m := v.latest_memory(-INF)
	if not m.is_empty() and m["type"] == topic:
		other = m.get("text", "")
	if other == "":
		other = village.random_name(rng, v.id)
	var spouse_name := "my spouse"
	if v.spouse >= 0:
		spouse_name = village.villagers[v.spouse].first_name
	var child_name := "the little one"
	if not v.children.is_empty():
		child_name = village.villagers[v.children[rng.randi() % v.children.size()]].first_name
	var out := text.format({
		"tree": tree_name(v), "village": WorldLayout.VILLAGE_NAME, "other": other,
		"spouse": spouse_name, "child": child_name,
		"listener": listener.first_name if listener else "friend",
	})
	return out.left(1).to_upper() + out.substr(1)


static func reply(listener: Villager, topic: String, rng: RandomNumberGenerator) -> String:
	var kind := "agree" if rng.randf() < 0.6 else "disagree"
	if topic in ["adore", "fruit", "healed", "healed_other"] and listener.fear > listener.love:
		kind = "fear"
	elif topic in ["resent", "chop", "afraid", "writhe"] and listener.love > 0.6:
		kind = "love"
	elif topic in ["resent", "chop"] and listener.fear > 0.45:
		kind = "fear"
	var pool: Array = REPLIES[kind]
	return pool[rng.randi() % pool.size()]
