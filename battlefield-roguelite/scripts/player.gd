class_name Player
extends CharacterBody3D

# GLOBALS ------------------------------------------------------------------------------------------
# constants --------------------------------------------------------------------
# movement
const WALK_SPEED: float = 5.0
const SPRINT_SPEED: float = 7.5
const JUMP_VELOCITY: float = 4.5
const GRAVITY: float = 9.8
const FRICTION_GROUND: float = 7.0
const FRICTION_AIR: float = 3.0
# camera
const SENSITIVITY: float = 0.005
const MAX_LOOK_UP_DEGREES: float = 70.0
const MAX_LOOK_DOWN_DEGREES: float = 80.0
const HEAD_BOB_FREQUENCY: float = 2.0
const HEAD_BOB_AMPLITUDE: float = 0.08
const FOV_BASE = 80.0
const FOV_CHANGE = 1.5
# weapon
const FIRE_COOLDOWN: float = 0.15
const PROJECTILE_SPEED: float = 343.0
const PROJECTILE_TTL: float = 2.0
const AIM_MAX_RANGE: float = 250.0
const GUN_AIM_SPEED: float = 28.0
const MIN_AIM_DISTANCE: float = 1.5

# variables --------------------------------------------------------------------
var speed_current: float = 0.0
var head_bob_t: float = 0.0
var weapon_fire_cooldown_remaining: float = 0.0
var weapon_fire_buffered: bool = false
var _gun_rest_transform: Transform3D

# references -------------------------------------------------------------------
@onready var head: Node3D = $head
@onready var cam: Camera3D = $head/cam
@onready var gun: Node3D = $head/cam/gun
@onready var muzzle: Node3D = $head/cam/gun/muzzle
@onready var projectiles: ProjectilesHandler = get_parent().get_node("projectiles_handler")


# CODE ---------------------------------------------------------------------------------------------
func _ready() -> void:
	projectiles.player = self
	
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	_gun_rest_transform = gun.transform
	if projectiles == null and get_parent() != null:
		projectiles = get_parent().get_node_or_null("projectiles_handler") as ProjectilesHandler

func _unhandled_input(event: InputEvent) -> void:
	# handle escape
	if event.is_action_pressed("menu_escape"):
		if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		else:
			Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	
	# check that player is not in menu
	if not Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		return
	
	# handle head and camera rotation via mouse movement
	if event is InputEventMouseMotion:
		head.rotate_y(-event.relative.x * SENSITIVITY)
		cam.rotate_x(-event.relative.y * SENSITIVITY)
		cam.rotation.x = clamp(cam.rotation.x, deg_to_rad(-MAX_LOOK_DOWN_DEGREES), deg_to_rad(MAX_LOOK_UP_DEGREES))
	elif event.is_action_pressed("weapon_fire"):
		weapon_fire_buffered = true

func _headbob(t) -> Vector3:
	var pos: Vector3 = Vector3.ZERO
	pos.y = sin(t * HEAD_BOB_FREQUENCY) * HEAD_BOB_AMPLITUDE
	pos.x = cos(t * HEAD_BOB_FREQUENCY/2) * HEAD_BOB_AMPLITUDE
	return pos

func _get_aim_target() -> Dictionary:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var origin: Vector3 = cam.global_position
	var forward: Vector3 = -cam.global_transform.basis.z.normalized()
	var end: Vector3 = origin + forward * AIM_MAX_RANGE

	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, end)
	query.collide_with_areas = false
	query.exclude = [self.get_rid()]

	var hit: Dictionary = space.intersect_ray(query)
	if not hit.is_empty():
		return { "point": hit.position, "has_hit": true }
	return { "point": end, "has_hit": false }

func _update_gun_aim(delta: float, aim_data: Dictionary) -> void:
	var target_point: Vector3 = aim_data["point"]
	var has_hit: bool = aim_data["has_hit"]

	# If nothing is in range, smoothly return the gun to its rest transform.
	if not has_hit:
		gun.transform = gun.transform.interpolate_with(_gun_rest_transform, clampf(delta * GUN_AIM_SPEED, 0.0, 1.0))
		return

	var to_target: Vector3 = target_point - gun.global_position
	if to_target.length() < MIN_AIM_DISTANCE:
		gun.transform = gun.transform.interpolate_with(_gun_rest_transform, clampf(delta * GUN_AIM_SPEED, 0.0, 1.0))
		return

	# Compute desired world basis looking at target_point, then convert to parent (cam) space.
	var dir: Vector3 = to_target.normalized()
	var up_axis: Vector3 = cam.global_transform.basis.y
	if absf(dir.dot(up_axis)) > 0.999:
		up_axis = cam.global_transform.basis.x

	var desired_global_basis: Basis = Basis.looking_at(dir, up_axis).orthonormalized()
	var parent_inv_basis: Basis = gun.get_parent_node_3d().global_transform.basis.inverse()
	var desired_local_basis: Basis = (parent_inv_basis * desired_global_basis).orthonormalized()

	var current_quat: Quaternion = gun.transform.basis.get_rotation_quaternion()
	var target_quat: Quaternion = desired_local_basis.get_rotation_quaternion()
	var blended_quat: Quaternion = current_quat.slerp(target_quat, clampf(delta * GUN_AIM_SPEED, 0.0, 1.0))

	var next_transform: Transform3D = gun.transform
	next_transform.basis = Basis(blended_quat).scaled(gun.transform.basis.get_scale())
	next_transform.origin = _gun_rest_transform.origin
	gun.transform = next_transform

func _physics_process(delta: float) -> void:
	# MOVEMENT -----------------------------------------------------------------
	# apply gravity
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	
	# handle jump
	if Input.is_action_just_pressed("move_jump") and is_on_floor():
		velocity.y = JUMP_VELOCITY
		
	# handle sprint
	if Input.is_action_pressed("move_sprint"):
		speed_current = SPRINT_SPEED
	else:
		speed_current = WALK_SPEED
		
	# get input direction and handle movement / deceleration
	var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_backwards")
	var direction: Vector3 = (head.transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	if is_on_floor():
		if direction:
			velocity.x = direction.x * speed_current
			velocity.z = direction.z * speed_current
		else:
			velocity.x = lerp(velocity.x, direction.x * speed_current, delta * FRICTION_GROUND)
			velocity.z = lerp(velocity.z, direction.z * speed_current, delta * FRICTION_GROUND)
	else:
		velocity.x = lerp(velocity.x, direction.x * speed_current, delta * FRICTION_AIR)
		velocity.z = lerp(velocity.z, direction.z * speed_current, delta * FRICTION_AIR)
		
	# head bob
	head_bob_t += delta * velocity.length() * float(is_on_floor())
	cam.transform.origin = _headbob(head_bob_t)
	
	# fov
	var velocity_clamped = clamp(velocity.length(), 0.5, SPRINT_SPEED*2.0)
	var target_fov = FOV_BASE + FOV_CHANGE * velocity_clamped
	cam.fov = lerp(cam.fov, target_fov, delta*8.0)
	
	move_and_slide()

	# WEAPON -------------------------------------------------------------------
	var aim_data: Dictionary = _get_aim_target()
	_update_gun_aim(delta, aim_data)

	weapon_fire_cooldown_remaining = maxf(0.0, weapon_fire_cooldown_remaining - delta)
	var weapon_to_fire: bool = weapon_fire_buffered or Input.is_action_pressed("weapon_fire")
	if weapon_to_fire and weapon_fire_cooldown_remaining <= 0.0 and projectiles != null:
		var muzzle_pos: Vector3 = muzzle.global_position
		var target_point: Vector3 = aim_data["point"]
		var to_target: Vector3 = target_point - muzzle_pos
		var shot_dir: Vector3 = to_target.normalized() if to_target.length() > MIN_AIM_DISTANCE else -cam.global_transform.basis.z.normalized()

		# Force a single fresh transform sync before reading muzzle basis.
		gun.force_update_transform()
		muzzle.force_update_transform()

		projectiles.spawn_projectile(
			muzzle_pos,
			shot_dir,
			PROJECTILE_SPEED,
			PROJECTILE_TTL,
			[self.get_rid()]
		)
		weapon_fire_cooldown_remaining = FIRE_COOLDOWN
		weapon_fire_buffered = false
