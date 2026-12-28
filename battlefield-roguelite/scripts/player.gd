class_name Player
extends CharacterBody3D

# GLOBALS ------------------------------------------------------------------------------------------
# constants --------------------------------------------------------------------
# movement
const SPEED_WALK: float = 5.0
const SPEED_SPRINT: float = 7.5
const SPEED_CROUCH: float = 3.0
const SPEED_PRONE: float = 1.5

const HEIGHT_NORMAL: float = 2.0
const HEIGHT_CROUCH: float = 1.0
const HEIGHT_PRONE: float = 0.25

const JUMP_VELOCITY: float = 4.5
const GRAVITY: float = 9.8
const FRICTION_GROUND: float = 7.0
const FRICTION_AIR: float = 3.0

# camera
const SENSITIVITY: float = 0.0025
const MAX_LOOK_UP_DEGREES: float = 70.0
const MAX_LOOK_DOWN_DEGREES: float = 80.0
const HEAD_BOB_FREQUENCY: float = 2.0
const HEAD_BOB_AMPLITUDE: float = 0.08
const FOV_BASE: float = 65.0
const FOV_CHANGE: float = 1.5
const FOV_FIRE_CHANGE: float = 2.0

# variables --------------------------------------------------------------------
var movement_state: String = "walk"
var viewmodel_state: String = "idle"
var speed_current: float = 0.0
var head_bob_t: float = 0.0
var fire_allowed: bool = true

# references -------------------------------------------------------------------
@onready var collider: CollisionShape3D = $col
@onready var head: Node3D = $head
@onready var cam: Camera3D = $head/cam
@onready var fire_timer: Timer = $firerate
@onready var muzzle_flash_timer: Timer = $muzzle_flash
@onready var anim: AnimationPlayer = $head/cam/arms/anim
@onready var muzzle_flash_mesh: MeshInstance3D = $head/cam/arms/Armature/Skeleton3D/hand_r/rifle/muzzle_flash
@onready var raycast: RayCast3D = $head/cam/raycast


# CODE ---------------------------------------------------------------------------------------------
func _ready() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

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

func _headbob(t) -> Vector3:
	var pos: Vector3 = Vector3.ZERO
	pos.y = sin(t * HEAD_BOB_FREQUENCY) * HEAD_BOB_AMPLITUDE
	pos.x = cos(t * HEAD_BOB_FREQUENCY/2) * HEAD_BOB_AMPLITUDE
	return pos

func _physics_process(delta: float) -> void:
	# MOVEMENT -----------------------------------------------------------------
	# apply gravity
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	
	# handle jump
	if Input.is_action_just_pressed("move_jump") and is_on_floor():
		velocity.y = JUMP_VELOCITY
		movement_state = "walk"
		
	# handle sprint hold
	if Input.is_action_just_pressed("move_sprint"):
		movement_state = "sprint"
	if Input.is_action_just_released("move_sprint"):
		movement_state = "walk"
	
	# handle crouch toggle
	if Input.is_action_just_pressed("move_crouch") and not movement_state == "sprint":
		if not movement_state == "crouch":
			movement_state = "crouch"
		else:
			movement_state = "walk"
			
	# handle prone toggle
	if Input.is_action_just_pressed("move_prone") and not movement_state == "sprint":
		if not movement_state == "prone":
			movement_state = "prone"
		else:
			movement_state = "walk"
			
	# handle movement speeds
	match movement_state:
		"walk":
			speed_current = SPEED_WALK
			collider.shape.set("height", lerp(collider.shape.get("height"), HEIGHT_NORMAL, delta*8.0))
		"sprint":
			speed_current = SPEED_SPRINT
			collider.shape.set("height", lerp(collider.shape.get("height"), HEIGHT_NORMAL, delta*8.0))
		"crouch":
			speed_current = SPEED_CROUCH
			collider.shape.set("height", lerp(collider.shape.get("height"), HEIGHT_CROUCH, delta*8.0))
		"prone":
			speed_current = SPEED_PRONE
			collider.shape.set("height", lerp(collider.shape.get("height"), HEIGHT_PRONE, delta*4.0))
		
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
	
	# CAMERA -------------------------------------------------------------------
	# head bob
	head_bob_t += delta * velocity.length() * float(is_on_floor())
	cam.transform.origin = _headbob(head_bob_t)

	# fov
	var velocity_clamped = clamp(velocity.length(), 0.5, SPEED_SPRINT * 2.0)
	var target_fov = FOV_BASE + FOV_CHANGE * velocity_clamped
	cam.fov = lerp(cam.fov, target_fov, delta * 8.0)
	
	# WEAPON
	if Input.is_action_just_pressed("weapon_fire") and fire_allowed:
		fire_allowed = false
		fire_timer.start()
		muzzle_flash_timer.start()
		muzzle_flash_mesh.visible = true
		viewmodel_state = "fire"
		cam.fov += FOV_FIRE_CHANGE
		
		var target = raycast.get_collider()
		print(target)
	
	# ANIMATION ----------------------------------------------------------------
	match viewmodel_state:
		"idle":
			anim.play("global/idle")
		"fire":
			anim.play("global/fire")
	
	move_and_slide()


func _on_firerate_timeout() -> void:
	fire_allowed = true
	viewmodel_state = "idle"

func _on_muzzle_flash_timeout() -> void:
	muzzle_flash_mesh.visible = false
