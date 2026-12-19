class_name Villager
extends RefCounted
## One person in the village: who they are, what they are doing and how they feel about the tree.

enum Job { FARMER, WOODCUTTER, HERBALIST, SMITH, ELDER, CHILD, WANDERER, MERCHANT, GUARD }
const JOB_NAMES := ["farmer", "woodcutter", "herbalist", "smith", "elder", "child", "wanderer", "merchant", "guard"]
const MAX_MEMORIES := 10
const MAX_TRANSCRIPT := 8

var id := 0
var first_name := ""
var family_name := ""
var job := Job.FARMER
var home := 0
var age := 30
var traits := PackedStringArray()
var spouse := -1
var children := PackedInt32Array()
var parents := PackedInt32Array()

var pos := Vector3.ZERO
var target := Vector3.ZERO
var waypoints: Array = []  ## Points to walk through after `target`, in order.
var activity := "home"  ## home, work, gather, to_tree, at_tree, return, chop, flee
var errand := ""  ## Why they are going to the tree: offering, visit, chop, wander.
var activity_time := 0.0
var think_time := 0.0
var inside := true  ## Hidden indoors.
var carrying := ""  ## "water" or "compost" when bringing an offering.
var heard := false  ## Near enough to the tree's roots to be overheard.
var bubble := ""  ## Text shown above their head.
var bubble_time := 0.0
var speak_cooldown := 0.0
var task := ""  ## The chore they're on, from Chores: water_crops, fell, tend_sick...
var task_subject := ""  ## What the chore is about: a crop, or the sick person's name.
var plan: Array = []  ## Steps left in the chore: [{at, pose, time, prop, effect}].
var doing := false  ## At the current step's spot and working on it.
var pose := ""  ## What the body acts out: hoe, chop, kneel, draw, pour, hammer, sit, pray...
var prop := ""  ## What they hold: bucket, logs, basket, hoe, sickle, sheaf, sack, broom.
var last_mass_day := -1
var chores_day := -1

var love := 0.3
var fear := 0.08
var hunger := 0.2
var health := 1.0
var sick := false

var memories: Array = []  ## [{type, time, text}], newest last.
var transcript: Array = []  ## Recent lines said or heard, for the listen-in panel.


func full_name() -> String:
	return "%s %s" % [first_name, family_name]


func job_name() -> String:
	return JOB_NAMES[job]


## How strongly they feel bound to serve the tree, out of love or fear.
func devotion() -> float:
	return love + fear * 0.6


func remember(type: String, time: float, text: String = "") -> void:
	for m in memories:
		if m["type"] == type and time - float(m["time"]) < 30.0:
			return  # Same thing a moment ago; don't repeat it.
	memories.append({"type": type, "time": time, "text": text})
	if memories.size() > MAX_MEMORIES:
		memories.pop_front()


func latest_memory(since: float) -> Dictionary:
	for i in range(memories.size() - 1, -1, -1):
		if float(memories[i]["time"]) >= since:
			return memories[i]
	return {}


## Adds to what the player has overheard. Words spoken out of the tree's hearing are lost.
func log_line(speaker: String, text: String) -> void:
	if not heard:
		return
	transcript.append("%s: %s" % [speaker, text])
	if transcript.size() > MAX_TRANSCRIPT:
		transcript.pop_front()


func say(text: String) -> void:
	bubble = text
	bubble_time = 4.5
	log_line(first_name, text)


func to_dict() -> Dictionary:
	return {
		"pos": [pos.x, pos.y, pos.z], "activity": activity, "errand": errand, "inside": inside,
		"carrying": carrying, "love": love, "fear": fear, "hunger": hunger, "health": health,
		"sick": sick, "memories": memories, "transcript": transcript,
	}


func from_dict(d: Dictionary) -> void:
	var p: Array = d.get("pos", [pos.x, pos.y, pos.z])
	pos = Vector3(p[0], p[1], p[2])
	target = pos
	waypoints.clear()
	task = ""
	plan.clear()
	doing = false
	pose = ""
	prop = ""
	activity = d.get("activity", "home")
	errand = d.get("errand", "")
	inside = d.get("inside", true)
	carrying = d.get("carrying", "")
	love = d.get("love", love)
	fear = d.get("fear", fear)
	hunger = d.get("hunger", hunger)
	health = d.get("health", health)
	sick = d.get("sick", false)
	memories = d.get("memories", [])
	transcript = d.get("transcript", [])
