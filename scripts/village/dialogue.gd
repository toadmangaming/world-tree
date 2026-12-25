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
	"prayer_answered": [
		"I asked, and it answered. I don't know what to do with my hands.",
		"I knelt there feeling like a fool. Then it happened.",
		"{tree} heard me. I'm taking it something. It's only manners.",
	],
	"prayer_answered_other": [
		"{other} prayed to {tree} and got what was asked for. I might have a word with it myself.",
		"Did you hear about {other}? Knelt down by a root and it listened.",
	],
	"prayer_ignored": [
		"I went on my knees to a tree. Don't tell anyone.",
		"It heard me. I'm sure it heard me, and it did nothing.",
	],
	"season_0": [
		"Lambs by the end of the week, if the ewe has any sense.",
		"First warm morning since the thaw. I left my cloak at home and regretted it by noon.",
	],
	"season_1": [
		"The brook's down to a trickle. I could step over it.",
		"Mind your pipe near that grass. One spark and we'll lose the hill.",
	],
	"season_2": [
		"Every barrel we fill now is one we'll thank ourselves for come the snow.",
		"The geese went over this morning. That's autumn, then.",
	],
	"season_3": [
		"I broke the ice on the bucket with my elbow. Still hurts.",
		"We've wood for a week. After that I start on the chairs.",
	],
	"feast": [
		"I ate so much at the feast I had to be rolled home.",
		"{other} sang at the feast. Nobody asked for it.",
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
	# What people say about the chore they're doing. {crop} is the field's crop, {subject} the chore's subject.
	"task_water_crops": [
		"The {crop} is gasping. Two buckets now and two more after dinner.",
		"Ground's cracked like an old pot out here.",
		"Hand me that bucket. The {crop} won't water itself.",
		"I pour and the soil drinks it gone. Where's it all going?",
	],
	"task_hoe": [
		"Stones. Every spring this field grows a fresh crop of stones.",
		"Break the clods now or curse them at harvest.",
		"Mind my feet, I've only got the two.",
	],
	"task_weed": [
		"Thistles again. They come up faster than the {crop}.",
		"Pull it by the root or it's back in a week.",
		"My knees are older than this field.",
	],
	"task_sow": [
		"One for the rook, one for the crow, one to rot and one to grow.",
		"Seed's thin this year. We'll sow it thin and hope.",
	],
	"task_harvest": [
		"Good heavy ears on this {crop}. We'll eat this winter.",
		"Get the sheaves in the barn before the reeve comes counting.",
		"This sickle tears more than it cuts. I'll have the smith look at it.",
	],
	"task_scare_birds": [
		"Off with you! Go and rob the manor's field!",
		"Crows. Fat, thieving crows, every one of them.",
	],
	"task_fell": [
		"Timber!",
		"This one's been standing since my grandfather was a boy.",
		"Watch where it falls. I'm not carrying you home.",
	],
	"task_split": [
		"Split it now and it's dry by first frost.",
		"Mind the chips, they fly.",
		"Wood warms you twice. Once when you cut it, once when you burn it.",
	],
	"task_charcoal": [
		"The smith wants wood again. That forge eats more than my children do.",
	],
	"task_gather_herbs": [
		"Yarrow for cuts, feverfew for headaches. The verge is full of it this year.",
		"Never take the whole patch, or there's none next spring.",
		"Willow bark for fevers. Remember that, {listener}.",
	],
	"task_tend_sick": [
		"Drink this, {subject}. It tastes foul on purpose.",
		"Keep the fire low and the shutters closed.",
		"Rest, {subject}. The cows can wait a day.",
	],
	"tend_better": [
		"There. Your fever's broken, {listener}.",
		"You'll be up by Sunday, {listener}. Don't overdo it.",
	],
	"tended": [
		"{other} sat with me through the worst of it. Bitter stuff, but it worked.",
		"I'd be in the churchyard if {other} hadn't come by with that basket of herbs.",
	],
	"task_dry_herbs": [
		"Hang them stalk up and out of the sun.",
		"The whole house smells of sage now. Better than smoke.",
	],
	"task_hammer": [
		"Hot iron won't wait for anyone.",
		"Stand back, {listener}. Sparks.",
		"Three more plowshares, then supper.",
	],
	"task_bellows": [
		"Breathe, you old bag. Breathe.",
		"I want those coals white, not orange.",
	],
	"task_quench": [
		"Fresh water for the tub. The last lot was more scale than water.",
	],
	"task_mend_tools": [
		"Whoever bent this hoe, it wasn't on a stone.",
		"Bring it back before it's snapped next time, not after.",
	],
	"task_sit": [
		"Sit with me a while. My knees have done their day's work.",
		"I watched them dig this well. Nobody believes me.",
	],
	"task_stories": [
		"Sit down and I'll tell you about the winter the wolves came to the church door.",
		"Before there was a road, this whole valley was one forest. Hush and listen.",
		"Have I told you how old Wat lost his boot in the bog? He went in after it.",
	],
	"task_pray": [
		"Lord, keep the rain gentle and the reeve kinder.",
		"I light a candle for my wife every day. She'd laugh at me for it.",
	],
	"task_stroll": [
		"To the end of the street and back. That's my pilgrimage these days.",
	],
	"task_play": ["You're it!", "Can't catch me!", "Bet I can throw farther than you."],
	"task_help_water": [
		"I can carry it! Look, I'm hardly spilling any.",
		"Mum said a full bucket, not half.",
	],
	"task_chase_sheep": [
		"Come back, sheep! I only want to ride you!",
		"That one's called Grumble. He bit me.",
	],
	"task_draw_water": [
		"First bucket of the day is always the coldest.",
		"This rope's fraying again. Someone tell the reeve.",
	],
	"task_tend_garden": [
		"The cabbages are coming on nicely. The slugs think so too.",
		"Leeks and onions, mostly. Enough for the pot.",
	],
	"task_sweep": [
		"Mud, mud and more mud. The pig walks it all in.",
	],
	"task_sell": [
		"Needles and good knives! Come and look, looking's free.",
		"Salt from the coast, cheaper than the lord's man sells it.",
	],
	"task_shelter_child": [
		"Mum says come in before we catch our deaths.",
		"I wanted to jump in the puddles but they won't let me.",
	],
	"task_patrol": [
		"Quiet street. I'll take it.",
		"That dog's been watching me all morning.",
	],
	"task_mass": [
		"Hurry, the bell's stopped. Father Aldric hates latecomers.",
		"Wash your face, it's Sunday.",
	],
	"task_shelter": [
		"Nobody can work in this. Wait under the eaves till it eases.",
		"Rain on the field is good. Rain down my neck is not.",
	],
}

const REPLIES := {
	"agree": ["Aye.", "True enough.", "Just what I was thinking.", "You're not wrong."],
	"disagree": ["I don't see it that way.", "You've been in the sun too long.", "Hmph. If you say so."],
	"fear": ["Hush! It might hear you.", "Don't talk about it."],
	"love": ["Bless that tree.", "It's been good to us."],
	"work": ["Back to it, then.", "Don't let me hold you up.", "Better you than me.", "Save some for tomorrow."],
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
	if v.task != "" and LINES.has("task_" + v.task) and rng.randf() < 0.5:
		return task_topic(v)
	if village.knows_tree and rng.randf() < 0.5:
		if v.love > 0.6:
			return "adore"
		if v.fear > 0.45:
			return "afraid"
		if v.love < 0.18:
			return "resent"
	var r := rng.randf()
	if v.job == Villager.Job.CHILD and r >= 0.45:
		r = 0.0  # Children talk about their games, not the reeve.
	if r < 0.45:
		return "job_" + v.job_name()
	if r < 0.7 and (v.spouse >= 0 or not v.children.is_empty()):
		return "family"
	return "season_%d" % village.season() if rng.randf() < 0.4 else "gossip"


## The line set for what `v` is doing. Children get their own where adults' lines wouldn't fit.
static func task_topic(v: Villager) -> String:
	var topic := "task_" + v.task
	if v.job == Villager.Job.CHILD and LINES.has(topic + "_child"):
		return topic + "_child"
	return topic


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
		"crop": v.task_subject if v.task_subject != "" else "barley", "subject": v.task_subject,
	})
	return out.left(1).to_upper() + out.substr(1)


static func reply(listener: Villager, topic: String, rng: RandomNumberGenerator) -> String:
	var kind := "agree" if rng.randf() < 0.6 else "disagree"
	if topic.begins_with("task_") and rng.randf() < 0.6:
		kind = "work"
	if topic in ["adore", "fruit", "healed", "healed_other", "prayer_answered", "prayer_answered_other"] and listener.fear > listener.love:
		kind = "fear"
	elif topic in ["resent", "chop", "afraid", "writhe"] and listener.love > 0.6:
		kind = "love"
	elif topic in ["resent", "chop"] and listener.fear > 0.45:
		kind = "fear"
	var pool: Array = REPLIES[kind]
	return pool[rng.randi() % pool.size()]
