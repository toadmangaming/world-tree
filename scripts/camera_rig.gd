class_name CameraRig
extends Node3D
## Tilted top-down camera. WASD or arrows pan, mouse wheel zooms, Q/E or right-drag rotates,
## middle-drag pans. Depth of field gives the close-up "miniature" look.

const MIN_DISTANCE := 3.0
const MAX_DISTANCE := 260.0

var camera := Camera3D.new()
## The world point the camera looks at. Kept as separate 64-bit numbers, because a Vector3 only holds
## steps of 6 cm at 1,000 km from the start and panning would shake.
var target_x := 0.0
var target_y := 0.0
var target_z := 0.0
var target: Vector3:  ## The same point, rounded to a Vector3.
	get:
		return Vector3(target_x, target_y, target_z)
	set(v):
		target_x = v.x
		target_y = v.y
		target_z = v.z
var yaw := 0.7
var pitch := deg_to_rad(-52.0)
var distance := 9.0
var bounds := 80.0
var max_distance := MAX_DISTANCE  ## Grows with the tree's stage (TreeState.STAGE_VIEW).
var height_at: Callable
var frozen := false  ## The planet view is open: keys and mouse leave the ground camera alone.

var _distance_goal := 9.0
var _attributes := CameraAttributesPractical.new()


func _ready() -> void:
	top_level = true  # Placed straight in drawn coordinates, not as a world position under Main.
	camera.fov = 38.0
	camera.near = 0.05
	camera.far = 2000.0
	_attributes.dof_blur_far_enabled = true
	_attributes.dof_blur_near_enabled = true
	_attributes.dof_blur_amount = 0.06
	camera.attributes = _attributes
	add_child(camera)
	camera.current = true
	_apply()


func _process(delta: float) -> void:
	if frozen:
		return
	var move := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move.y += 1
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move.x += 1
	if Input.is_key_pressed(KEY_Q):
		yaw += delta * 1.5
	if Input.is_key_pressed(KEY_E):
		yaw -= delta * 1.5
	if move != Vector2.ZERO:
		_pan(move.normalized() * distance * 0.9 * delta)
	distance = lerpf(distance, _distance_goal, clampf(delta * 8.0, 0.0, 1.0))
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if frozen:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_distance_goal = clampf(_distance_goal * 0.88, MIN_DISTANCE, max_distance)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_distance_goal = clampf(_distance_goal * 1.13, MIN_DISTANCE, max_distance)
	elif event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			_pan(-event.relative * distance * 0.0015)
		elif event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			yaw -= event.relative.x * 0.005
			pitch = clampf(pitch - event.relative.y * 0.004, deg_to_rad(-85.0), deg_to_rad(-25.0))


## Zoomed out as far as the tree's stage allows (scrolling out further opens the planet view).
func at_max_zoom() -> bool:
	return _distance_goal >= max_distance * 0.999 and distance >= max_distance * 0.9


func set_depth_of_field(enabled: bool) -> void:
	_attributes.dof_blur_far_enabled = enabled
	_attributes.dof_blur_near_enabled = enabled


func zoom_to(goal: float) -> void:
	_distance_goal = clampf(goal, MIN_DISTANCE, max_distance)


## Where the mouse ray meets the ground in world coordinates, or null.
func screen_to_ground(screen_pos: Vector2) -> Variant:
	var drawn = ground_under(screen_pos)
	return null if drawn == null else FloatingOrigin.to_world(drawn)


## Where the mouse ray meets the ground in drawn coordinates, which stay exact far out, or null.
func ground_under(screen_pos: Vector2) -> Variant:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var t := 0.0
	var step := maxf(distance * 0.02, 0.1)
	var prev_t := 0.0
	while t < distance * 6.0:
		var p := origin + dir * t
		if p.y <= height_at.call(p.x + FloatingOrigin.x, p.z + FloatingOrigin.z):
			var lo := prev_t
			var hi := t
			for i in 16:
				var mid := (lo + hi) * 0.5
				var q := origin + dir * mid
				if q.y <= height_at.call(q.x + FloatingOrigin.x, q.z + FloatingOrigin.z):
					hi = mid
				else:
					lo = mid
			return origin + dir * hi
		prev_t = t
		t += step
	return null


func _pan(screen_move: Vector2) -> void:
	var forward := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var step := right * screen_move.x - forward * screen_move.y
	target_x += step.x
	target_z += step.z
	var far := sqrt(target_x * target_x + target_z * target_z)
	if far > bounds:
		target_x *= bounds / far
		target_z *= bounds / far


func _apply() -> void:
	if height_at.is_valid():
		target_y = height_at.call(target_x, target_z)
	position = Vector3(target_x - FloatingOrigin.x, target_y, target_z - FloatingOrigin.z)
	rotation = Vector3(pitch, yaw, 0.0)
	camera.position = Vector3(0, 0, distance)
	# Keep the far/near ratio small (about 40,000) so depth stays precise however far out we zoom.
	camera.far = maxf(2000.0, distance * 30.0)
	camera.near = maxf(0.05, camera.far / 40000.0)
	_attributes.dof_blur_near_distance = distance * 0.35
	_attributes.dof_blur_near_transition = distance * 0.3
	_attributes.dof_blur_far_distance = distance * 1.4
	_attributes.dof_blur_far_transition = distance * 1.2
