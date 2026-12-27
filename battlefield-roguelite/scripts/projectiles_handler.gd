class_name ProjectilesHandler
extends Node3D

# GLOBALS ------------------------------------------------------------------------------------------
# constants --------------------------------------------------------------------
const MAX_PROJECTILES: int = 512
const MAX_IMPACT_EMITTERS: int = 64
const TRACER_MIN_SCALE_Z: float = 0.5
const TRACER_MAX_SCALE_Z: float = 1.5
const TRACER_SPEED_SCALE: float = 0.015	
const IMPACT_LIGHT_LIFETIME: float = 0.12
const IMPACT_LIGHT_FADE: bool = true

# references -------------------------------------------------------------------
@export var impact_particles_scene: PackedScene
@onready var hud: HUD = get_parent().get_node("canvas/hud")

var player: Player = null


# variables --------------------------------------------------------------------
var _pos: PackedVector3Array = PackedVector3Array()
var _vel: PackedVector3Array = PackedVector3Array()
var _life: PackedFloat32Array = PackedFloat32Array()
var _active: PackedByteArray = PackedByteArray()
var _exclude_rids: Array[RID] = []
var _cursor: int = 0

var _impact_pool: Array[GPUParticles3D] = []
var _impact_lights: Array[Light3D] = []
var _impact_light_base_energy: PackedFloat32Array = PackedFloat32Array()
var _impact_light_life: PackedFloat32Array = PackedFloat32Array()
var _impact_cursor: int = 0

# references -------------------------------------------------------------------
@onready var multimesh_tracer: MultiMeshInstance3D = $multimesh_tracer


# CODE ---------------------------------------------------------------------------------------------
func _ready() -> void:
	_pos.resize(MAX_PROJECTILES)
	_vel.resize(MAX_PROJECTILES)
	_life.resize(MAX_PROJECTILES)
	_active.resize(MAX_PROJECTILES)
	_exclude_rids.resize(MAX_PROJECTILES)

	if multimesh_tracer and multimesh_tracer.multimesh:
		var mm: MultiMesh = multimesh_tracer.multimesh
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.instance_count = MAX_PROJECTILES

	_init_impact_pool()


func _init_impact_pool() -> void:
	if impact_particles_scene == null:
		return

	var pool_root := Node3D.new()
	pool_root.name = "impact_pool"
	add_child(pool_root)

	_impact_pool.resize(MAX_IMPACT_EMITTERS)
	_impact_lights.resize(MAX_IMPACT_EMITTERS)
	_impact_light_base_energy.resize(MAX_IMPACT_EMITTERS)
	_impact_light_life.resize(MAX_IMPACT_EMITTERS)

	for i in MAX_IMPACT_EMITTERS:
		var emitter := impact_particles_scene.instantiate() as GPUParticles3D
		if emitter == null:
			push_warning("impact_particles_scene root must be a GPUParticles3D.")
			return
		emitter.emitting = false
		emitter.one_shot = true
		pool_root.add_child(emitter)
		_impact_pool[i] = emitter

		var light := _find_impact_light(emitter)
		_impact_lights[i] = light
		if light:
			_impact_light_base_energy[i] = light.light_energy
			_impact_light_life[i] = 0.0
			light.light_energy = 0.0
			light.visible = false

func _find_impact_light(root: Node) -> Light3D:
	for child in root.get_children():
		if child is Light3D:
			return child as Light3D
		var nested := _find_impact_light(child)
		if nested:
			return nested
	return null

func _spawn_impact_particles(hit_pos: Vector3, hit_normal: Vector3) -> void:
	if _impact_pool.is_empty():
		return

	var idx: int = _impact_cursor
	var emitter: GPUParticles3D = _impact_pool[idx]
	_impact_cursor = (idx + 1) % _impact_pool.size()

	var n: Vector3 = hit_normal.normalized()
	if n.length_squared() < 0.0001:
		n = Vector3.UP

	var up_axis: Vector3 = Vector3.RIGHT if absf(n.y) > 0.999 else Vector3.UP
	var basis: Basis = Basis.looking_at(-n, up_axis)

	emitter.global_transform = Transform3D(basis, hit_pos + n * 0.02)
	emitter.restart()
	emitter.emitting = true

	var light: Light3D = _impact_lights[idx]
	if light:
		_impact_light_life[idx] = IMPACT_LIGHT_LIFETIME
		light.light_energy = _impact_light_base_energy[idx]
		light.visible = IMPACT_LIGHT_LIFETIME > 0.0

func _update_impact_lights(delta: float) -> void:
	for i in _impact_lights.size():
		var light: Light3D = _impact_lights[i]
		if light == null or not light.visible:
			continue

		_impact_light_life[i] -= delta
		if _impact_light_life[i] <= 0.0:
			_impact_light_life[i] = 0.0
			light.light_energy = 0.0
			light.visible = false
		elif IMPACT_LIGHT_FADE and IMPACT_LIGHT_LIFETIME > 0.0:
			var t: float = _impact_light_life[i] / IMPACT_LIGHT_LIFETIME
			light.light_energy = _impact_light_base_energy[i] * t


func spawn_projectile(
	origin: Vector3,
	direction: Vector3,
	speed: float,
	ttl: float = 2.0,
	exclude_rids: Array[RID] = []
) -> void:
	var i: int = _cursor
	_cursor = (_cursor + 1) % MAX_PROJECTILES

	_pos[i] = origin
	_vel[i] = direction.normalized() * speed
	_life[i] = ttl
	_active[i] = 1
	_exclude_rids[i] = exclude_rids[0] if not exclude_rids.is_empty() else RID()


func _on_hit(hit: Dictionary) -> void:
	print(hit)
	
	var hit_pos: Vector3 = hit.get("position", Vector3.ZERO)
	var hit_normal: Vector3 = hit.get("normal", Vector3.UP)
	_spawn_impact_particles(hit_pos, hit_normal)
	hud.get_node("hit").visible = true
	hud.get_node("hit_timer").start()


func _physics_process(delta: float) -> void:
	_update_impact_lights(delta)
	
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var mm: MultiMesh = multimesh_tracer.multimesh if multimesh_tracer else null
	var zero_transform: Transform3D = Transform3D().scaled(Vector3.ZERO)

	for i in MAX_PROJECTILES:
		if _active[i] == 0:
			if mm:
				mm.set_instance_transform(i, zero_transform)
			continue

		_life[i] -= delta
		if _life[i] <= 0.0:
			_active[i] = 0
			if mm:
				mm.set_instance_transform(i, zero_transform)
			continue

		var start: Vector3 = _pos[i]
		var end: Vector3 = start + _vel[i] * delta

		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(start, end)
		query.collide_with_areas = false
		if _exclude_rids[i].is_valid():
			query.exclude = [_exclude_rids[i]]

		var hit: Dictionary = space.intersect_ray(query)
		if not hit.is_empty():
			_on_hit(hit)
			_active[i] = 0
			if mm:
				mm.set_instance_transform(i, zero_transform)
			continue

		_pos[i] = end

		if mm:
			var speed: float = _vel[i].length()
			var dir: Vector3 = _vel[i] / speed if speed > 0.0001 else Vector3.FORWARD
			var up_axis: Vector3 = Vector3.RIGHT if absf(dir.y) > 0.999 else Vector3.UP
			var bolt_basis: Basis = Basis.looking_at(dir, up_axis)
			var stretch_z: float = clampf(speed * TRACER_SPEED_SCALE, TRACER_MIN_SCALE_Z, TRACER_MAX_SCALE_Z)
			bolt_basis = bolt_basis.scaled(Vector3(1.0, 1.0, stretch_z))
			var local_pos: Vector3 = multimesh_tracer.to_local(end)
			mm.set_instance_transform(i, Transform3D(bolt_basis, local_pos))
