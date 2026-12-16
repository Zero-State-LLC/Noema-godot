extends Node3D

# The graph defines connectivity. Deck coordinates are presentation only.
const View = preload("res://projection.gd")
const DARK := Color("152737")
const STEEL := Color("355067")
const JADE := Color("65ebcd")
const GOLD := Color("ffab5d")
const ICE := Color("c2e3ee")
const RUST := Color("a4523a")
const STEP := 8.0
const DECK_CLEARANCE := 9.0
const LEVEL_HEIGHT := 4.5
const DIRS := {
	"north":Vector2(0,-1), "n":Vector2(0,-1), "south":Vector2(0,1), "s":Vector2(0,1),
	"east":Vector2(1,0), "e":Vector2(1,0), "west":Vector2(-1,0), "w":Vector2(-1,0),
	"up":Vector2(0.35,-0.65), "down":Vector2(-0.35,0.65),
	"northeast":Vector2(1,-1), "northwest":Vector2(-1,-1),
	"southeast":Vector2(1,1), "southwest":Vector2(-1,1)
}
var places := {}
var batches := {}
var static_batches := {}
var batch_nodes := {}
var resident_anchor_keys: Array[Array] = []
var static_shape_count := 0
var caption_nodes := {}
var anchors := {}
var marker: Label3D
var facility_slots := {}
var center := Vector3.ZERO
var span := 12.0
var shape_count := 0

func _place(rooms: Dictionary) -> void:
	# Port the WATCH grid layout. Godot uses its own scale for deck clearance.
	var keys := rooms.keys()
	keys.sort()
	places.clear()
	if keys.is_empty():
		center = Vector3.ZERO
		span = 12.0
		return
	var levels := _layout_levels(rooms, keys)
	var grid := _layout_grid(rooms, keys)
	var columns: Array[Vector2] = []
	var total := Vector2.ZERO
	for id in keys:
		var column := _reserve_deck(grid[id] * STEP, columns)
		columns.append(column)
		total += column
	var average := total / columns.size()
	for i in keys.size():
		var column := columns[i] - average
		places[keys[i]] = Vector3(column.x, levels[keys[i]] * LEVEL_HEIGHT, column.y)
	var bounds := AABB(places.values()[0], Vector3.ZERO)
	for point in places.values():
		bounds = bounds.expand(point)
	center = bounds.get_center()
	span = bounds.size.length() + 13.0

func _sorted_exits(room: Dictionary) -> Array:
	var exits: Array = room.exits.duplicate()
	exits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var da := str(a.get("direction", ""))
		var db := str(b.get("direction", ""))
		return da < db if da != db else str(a.to_room_id) < str(b.to_room_id))
	return exits

func _layout_grid(rooms: Dictionary, keys: Array) -> Dictionary:
	var taken := {}
	var first: String = keys[0]
	var grid := {first: Vector2.ZERO}
	taken[_occupy_key(Vector2.ZERO)] = true
	var queue: Array[String] = [first]
	var seen := {first: true}
	while not queue.is_empty():
		var id: String = queue.pop_front()
		var exits := _sorted_exits(rooms[id])
		var here: Vector2 = grid[id]
		@warning_ignore("integer_division")
		var utf16_length := id.to_utf16_buffer().size() / 2
		for i in exits.size():
			var to := str(exits[i].to_room_id)
			if seen.has(to):
				continue
			var direction := str(exits[i].get("direction", "")).to_lower().strip_edges()
			var shift: Vector2 = DIRS.get(direction, _fallback_direction(i + utf16_length))
			var parked := _nudge(here + shift * 2.0, taken)
			grid[to] = parked
			taken[_occupy_key(parked)] = true
			seen[to] = true
			queue.append(to)
	var extra := 0
	for id in keys:
		if grid.has(id):
			continue
		var parked := _nudge(Vector2(extra * 2.0, 2.0), taken)
		grid[id] = parked
		taken[_occupy_key(parked)] = true
		extra += 1
	return grid

func _layout_levels(rooms: Dictionary, keys: Array) -> Dictionary:
	var levels := {}
	var group := {}
	var members := {}
	var vertical := []
	var horizontal := []
	for id in keys:
		levels[id] = 0
		group[id] = id
		members[id] = [id]
		for link in _sorted_exits(rooms[id]):
			var direction := str(link.get("direction", "")).to_lower().strip_edges()
			var rise := 1 if direction == "up" else (-1 if direction == "down" else 0)
			var edge := [id, link.to_room_id, rise]
			if rise == 0:
				horizontal.append(edge)
			else:
				vertical.append(edge)
	# Each link constrains both endpoint heights, even if travel is one way.
	# Prefer explicit rises over inferred level links. Inconsistent cycles keep
	# the constraints already chosen in sorted room and exit order.
	for edge in vertical + horizontal:
		var from: String = group[edge[0]]
		var to: String = group[edge[1]]
		if from == to:
			continue
		var offset: int = levels[edge[0]] + edge[2] - levels[edge[1]]
		for id in members[to]:
			levels[id] += offset
			group[id] = from
		members[from].append_array(members[to])
		members.erase(to)
	var origins := {}
	for id in keys:
		var component: String = group[id]
		if not origins.has(component):
			origins[component] = levels[id]
		levels[id] -= origins[component]
	return levels

func _reserve_deck(preferred: Vector2, columns: Array[Vector2]) -> Vector2:
	# Scan outward from the chart position until the full deck footprint fits.
	# A finite set of decks blocks only finitely many points on this lattice.
	var point := preferred
	var direction := Vector2.RIGHT
	var run := 1
	while true:
		for side in 2:
			for step in run:
				if not columns.any(func(other: Vector2) -> bool:
					return absf(point.x - other.x) < DECK_CLEARANCE and absf(point.y - other.y) < DECK_CLEARANCE):
					return point
				point += direction * DECK_CLEARANCE
			direction = Vector2(-direction.y, direction.x)
		run += 1
	return preferred

func _fallback_direction(salt: int) -> Vector2:
	var step := posmod(salt, 4)
	return [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP][step]

func _occupy_key(point: Vector2) -> String:
	# JavaScript Math.round uses floor(x + .5), including negative ties.
	return "%s,%s" % [floorf(point.x * 2.0 + 0.5) / 2.0, floorf(point.y * 2.0 + 0.5) / 2.0]

func _nudge(point: Vector2, taken: Dictionary) -> Vector2:
	if not taken.has(_occupy_key(point)):
		return point
	var ring := [1, -1, 2, -2, 3, -3]
	for dx in ring:
		for dy in ring:
			var candidate := point + Vector2(dx, dy) * 0.5
			if not taken.has(_occupy_key(candidate)):
				return candidate
	return point + Vector2(0.75, 0.75)

# Keep decks in separate horizontal columns even when moving between levels.
func _column(point: Vector3) -> Vector2:
	return Vector2(point.x,point.z)

func pick(origin: Vector3, ray: Vector3) -> String:
	var nearest := INF
	var result := ""
	for id in places:
		var point: Vector3 = places[id]
		var hit: Variant = Plane(Vector3.UP,point.y).intersects_ray(origin,ray)
		if hit is Vector3 and hit.distance_to(point) <= 4.2:
			var distance := origin.distance_squared_to(hit)
			if distance < nearest:
				nearest = distance
				result = id
	return result

func _part(pos: Vector3, size: Vector3, color: Color, lit := false, tube := false, yaw := 0.0, pitch := 0.0, roll := 0.0) -> void:
	var key := int(lit) + 2 * int(tube)
	if not batches.has(key):
		batches[key] = []
	var basis := (Basis(Vector3.UP,yaw)*Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,roll)).scaled_local(size)
	batches[key].append([Transform3D(basis, pos), color])
	shape_count += 1

func _new_batch(key: int) -> MultiMeshInstance3D:
	var mesh: PrimitiveMesh
	if key & 2:
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.5
		cylinder.bottom_radius = 0.5
		cylinder.height = 1
		cylinder.radial_segments = 8
		mesh = cylinder
	else:
		mesh = BoxMesh.new()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	if key & 1:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = mat
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = mesh
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = batch
	add_child(instance)
	return instance

func _write_parts(batch: MultiMesh, parts: Array, start: int) -> void:
	for i in parts.size():
		batch.set_instance_transform(start+i, parts[i][0])
		batch.set_instance_color(start+i, parts[i][1])

func _finish() -> void:
	# Static parts are the prefix of a single MultiMesh per primitive/material.
	# Only a growing batch needs to replace that prefix after Godot reallocates it.
	for key in 4:
		var fixed: Array = static_batches.get(key, [])
		var moving: Array = batches.get(key, [])
		var count := fixed.size() + moving.size()
		var instance: MultiMeshInstance3D = batch_nodes.get(key)
		if instance == null:
			if count == 0:
				continue
			instance = _new_batch(key)
			batch_nodes[key] = instance
		var batch := instance.multimesh
		if batch.instance_count < count:
			batch.instance_count = count
			_write_parts(batch, fixed, 0)
		_write_parts(batch, moving, fixed.size())
		batch.visible_instance_count = count
	batches.clear()

func _deck(point: Vector3, room: Dictionary) -> void:
	var active: bool = room.get("active",false)
	var building: bool = room.entities.any(func(entity): return entity.get("in_progress",false))
	var accent := GOLD if building else (JADE if active else Color("617c8e"))
	# Riveted landing apron and an inset perimeter beacon for active sites.
	for i in 8:
		var angle := (i+0.5)*PI/4.0
		var radial := Vector3(sin(angle),0,cos(angle))
		_part(point+radial*3.65+Vector3.UP*0.08,Vector3(2.73,0.08,0.28),STEEL,false,false,angle)
		if active or building:
			_part(point+radial*3.65+Vector3.UP*0.13,Vector3(1.65,0.03,0.11),accent,true,false,angle)
	for i in range(-1,2):
		_part(point+Vector3(i*0.44,0.09,2.86),Vector3(0.2,0.04,0.58),accent,true,false,0.45)
	_part(point - Vector3.UP*1.2, Vector3(5.4,1.9,5.4), DARK, false, true)
	_part(point - Vector3.UP*0.48, Vector3(8.2,0.68,8.2), STEEL, false, true)
	_part(point - Vector3.UP*0.15, Vector3(8.25,0.1,8.25), accent, true, true)
	_part(point - Vector3.UP*0.04, Vector3(8.4,0.18,8.4), DARK, false, true)
	for x in range(-2,3):
		_part(point + Vector3(x,0.055,0), Vector3(0.025,0.01,5.2), STEEL)
	for x in [-1,1]:
		_part(point + Vector3(x*2.4,0.33,-1.75), Vector3(0.5,0.55,0.6), STEEL)
		_part(point + Vector3(x*2.4,0.67,-1.75), Vector3(0.32,0.1,0.32), accent, true)
	var title := Label3D.new()
	title.text = str(room.name)
	if building:
		title.text += "   /   BUILD"
	elif active:
		title.text += "   /   ACTIVE"
	title.position = point + Vector3(0,3.45,0)
	title.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	title.pixel_size = 0.015
	title.font_size = 32
	title.outline_size = 8
	title.modulate = accent if (active or building) else ICE
	title.outline_modulate = Color("04111c")
	add_child(title)
	caption_nodes[room.room_id] = title

# Open hydraulic press.
func _workshop(base: Vector3, light: Color, unclaimed: bool) -> void:
	_part(base+Vector3.UP*0.44,Vector3(1.27,0.4,1.09),DARK)
	for i in 6:
		_part(base+Vector3(-0.45+i*0.18,0.44,0.55),Vector3(0.09,0.22,0.04),STEEL)
	_part(base+Vector3.UP*0.7,Vector3(1.34,0.12,1.24),STEEL)
	_part(base+Vector3(0,0.8,0.11),Vector3(0.81,0.085,0.88),ICE)
	for side in [-1,1]:
		var rail: Vector3 = base+Vector3.RIGHT*side*0.55
		_part(rail+Vector3(0,1.29,-0.29),Vector3(0.21,1.08,0.43),RUST)
		_part(rail+Vector3(0,1.29,0.33),Vector3(0.106,1.08,0.106),ICE,false,true)
		for y in [0.86,1.71]:
			_part(rail+Vector3(0,y,0.33),Vector3(0.19,0.19,0.19),GOLD,false,true)
	_part(base+Vector3.UP*1.55,Vector3(0.39,0.5,0.39),STEEL,false,true)
	_part(base+Vector3.UP*1.37,Vector3(0.47,0.1,0.47),ICE,false,true)
	_part(base+Vector3.UP*1.24,Vector3(0.81,0.16,0.77),RUST)
	_part(base+Vector3.UP*1.94,Vector3(1.39,0.34,1.09),RUST)
	_part(base+Vector3.UP*2.16,Vector3(0.61,0.13,0.61),STEEL,false,true)
	_part(base+Vector3(0,1.94,0.56),Vector3(1.11,0.09,0.05),DARK if unclaimed else light,not unclaimed)
	if unclaimed:
		for y in [0.96,1.32]:
			_part(base+Vector3(0,y,0.59),Vector3(1.28,0.085,0.075),GOLD,true)
	var panel := base+Vector3(0,1.94,0.6)
	_part(panel,Vector3(0.58,0.46,0.08),DARK)

# The check and beacon signal a public completion report, including in legacy captures.
func _fabrication_mark(base: Vector3) -> void:
	var panel := base+Vector3(0,1.94,0.6)
	_part(panel+Vector3(-0.115,-0.029,0.05),Vector3(0.2,0.079,0.035),JADE,true,false,0,0,-0.79)
	_part(panel+Vector3(0.074,0.024,0.05),Vector3(0.34,0.079,0.035),JADE,true,false,0,0,0.79)
	_part(base+Vector3.UP*2.29,Vector3(0.48,0.14,0.48),JADE,true,true)

func _facility(base: Vector3, entity: Dictionary) -> void:
	var band: String = entity.get("condition_band","")
	var light := Color("ff6048") if band == "failed" else (GOLD if band == "degraded" else JADE)
	_part(base+Vector3.UP*0.12,Vector3(1.42,0.24,1.36),STEEL)
	if entity.get("in_progress",false):
		# Open frame, safety rails and a stationary lifting gantry.
		for x in [-0.55,0.55]:
			for z in [-0.55,0.55]:
				_part(base+Vector3(x,0.94,z),Vector3(0.095,1.88,0.095),RUST)
			for y in [0.83,1.76]:
				_part(base+Vector3(x,y,0),Vector3(0.07,0.075,1.18),GOLD,true)
				_part(base+Vector3(0,y,x),Vector3(1.18,0.075,0.07),GOLD,true)
		_part(base+Vector3(-0.55,1.35,-0.45),Vector3(0.18,2.7,0.18),STEEL)
		_part(base+Vector3(-0.04,2.65,-0.45),Vector3(1.33,0.14,0.22),GOLD,true)
		_part(base+Vector3(0.37,2.33,-0.45),Vector3(0.034,0.56,0.034),ICE)
		_part(base+Vector3(0.37,2.03,-0.45),Vector3(0.14,0.16,0.14),RUST)
		return
	match entity.entity_type:
		"NODE":
			# Resource stores use low, strapped cargo housings.
			for i in 3:
				var p := base+Vector3(0,0.48+(0.52 if i==2 else 0.0),[-0.31,0.31,0.0][i])
				_part(p,Vector3(1.14,0.46,0.56),RUST)
				for x in [-0.38,0.38]:
					_part(p+Vector3.RIGHT*x,Vector3(0.09,0.5,0.6),STEEL)
				_part(p+Vector3(0,0,0.29),Vector3(0.24,0.08,0.025),ICE,true)
		"PRODUCTION":
			# Twin pressure vessels and segmented exhaust collars.
			_part(base+Vector3.UP*0.58,Vector3(1.27,0.68,1.22),RUST)
			for x in [-0.31,0.31]:
				var column := base+Vector3(x,0,-0.23)
				var h := 2.1 if x < 0 else 1.64
				_part(column+Vector3.UP*(h*0.5),Vector3(0.47,h,0.47),STEEL,false,true)
				for y in [1.08,h-0.12]:
					_part(column+Vector3.UP*y,Vector3(0.55,0.11,0.55),light,true,true)
				_part(column+Vector3.UP*h,Vector3(0.52,0.14,0.52),DARK,false,true)
			for i in range(-2,3):
				_part(base+Vector3(i*0.19,0.59,0.62),Vector3(0.08,0.33,0.05),DARK)
		"RUIN":
			for i in 4:
				var h: float = [0.38,0.76,1.2,0.49][i]
				var p := base+Vector3((i%2-0.5)*0.64,0,(floori(i/2.0)-0.5)*0.6)
				_part(p+Vector3.UP*h*0.5,Vector3(0.46,h,0.43),RUST,false,false,i*0.19)
				_part(p+Vector3.UP*h,Vector3(0.32,0.04,0.27),DARK,false,false,i*0.19)
		"PROJECT":
			# A fixed steel portal replaces the scaffold after the build flag clears.
			for x in [-0.56,0.56]:
				_part(base+Vector3(x,1.0,0),Vector3(0.17,1.6,0.28),RUST)
				_part(base+Vector3(x,0.53,0),Vector3(0.31,0.59,0.47),STEEL)
			_part(base+Vector3.UP*1.79,Vector3(1.42,0.24,0.36),STEEL)
			_part(base+Vector3(0,1.79,0.19),Vector3(1.2,0.06,0.04),ICE,true)
		"INFRASTRUCTURE":
			if entity.has("fabrication"):
				_fabrication_mark(base)
			if View.is_workshop(entity):
				_workshop(base,light,entity.get("unclaimed",false))
				return
			# Corrugated bay, recessed shutter, clerestory and roof cooling unit.
			_part(base+Vector3.UP*0.85,Vector3(1.27,1.28,1.12),STEEL)
			_part(base+Vector3(0,0.71,0.58),Vector3(0.89,0.95,0.08),DARK)
			for i in 4:
				_part(base+Vector3(0,0.38+i*0.19,0.64),Vector3(0.78,0.045,0.04),STEEL)
			for x in [-0.56,0.56]:
				_part(base+Vector3(x,0.81,0.57),Vector3(0.11,1.14,0.14),RUST)
			var unclaimed: bool = entity.get("unclaimed",false)
			_part(base+Vector3.UP*1.42,Vector3(1.31,0.12,1.17),DARK if unclaimed else light,not unclaimed)
			if unclaimed:
				# Two yellow rails across the shutter mark the public ownership flag.
				for y in [0.56,0.89]:
					_part(base+Vector3(0,y,0.71),Vector3(1.16,0.085,0.075),GOLD,true)
			_part(base+Vector3.UP*1.56,Vector3(1.39,0.16,1.3),DARK)
			_part(base+Vector3(-0.21,1.73,-0.22),Vector3(0.65,0.28,0.58),STEEL)
		_:
			_part(base+Vector3.UP*0.58,Vector3(1.09,0.72,1.09),STEEL,false,true)
			_part(base+Vector3.UP,Vector3(1.14,0.08,1.14),light,true,true)

func _resident(base: Vector3, agent: Dictionary) -> void:
	var color := Color.from_hsv(float(str(agent.get("resident_id",agent.label)).hash()%360)/360.0,0.55,1.0)
	for x in [-0.1,0.1]:
		_part(base+Vector3(x,0.21,0),Vector3(0.15,0.42,0.19),STEEL)
		_part(base+Vector3(x*2.3,0.61,0),Vector3(0.12,0.39,0.2),color)
	_part(base+Vector3.UP*0.58,Vector3(0.38,0.46,0.27),DARK)
	_part(base+Vector3.UP*0.78,Vector3(0.5,0.14,0.34),color)
	_part(base+Vector3.UP*1.0,Vector3(0.39,0.34,0.37),STEEL,false,true)
	_part(base+Vector3.UP*1.02,Vector3(0.42,0.1,0.4),color,true,true)
	_part(base+Vector3.UP*1.17,Vector3(0.54,0.05,0.54),DARK,false,true)

# Immutable values in draw order. Indices identify anchors, so permutations matter.
# Public prose and measured deliveries update the inspector independently.
var _room_draw_inputs: Array = []
var _resident_draw_inputs: Array = []

func _geometry(view: RefCounted) -> Array:
	var rooms := []
	for room in view.rooms.values():
		var exits := []
		for link in room.exits:
			exits.append([link.to_room_id,link.get("direction","")])
		var objects := []
		for entity in room.entities:
			objects.append([entity.label,entity.entity_type,entity.get("condition_band",""),
				entity.get("in_progress",false),entity.get("unclaimed",false),
				View.is_workshop(entity),entity.has("fabrication")])
		rooms.append([room.room_id,room.name,room.get("active",false),exits,objects])
	var residents := []
	for agent in view.agents:
		residents.append([agent.room_id,agent.get("resident_id",agent.label)])
	return [rooms,residents]

func _rebuild_rooms(view: RefCounted) -> void:
	for node in get_children():
		node.free()
	batch_nodes.clear()
	static_batches.clear()
	anchors.clear()
	resident_anchor_keys.clear()
	caption_nodes.clear()
	facility_slots.clear()
	shape_count = 0
	_place(view.rooms)
	var links := {}
	for id in places:
		var room: Dictionary = view.rooms[id]
		var p: Vector3 = places[id]
		_deck(p, room)
		for link in room.exits:
			var dest: String = link.to_room_id
			if dest == id or links.has([dest,id]) or links.has([id,dest]):
				continue
			links[[id,dest]] = true
			var d: Vector3 = places[dest] - p
			var mid := p + d*0.5
			var yaw := atan2(d.x,d.z)
			# Connect deck edges so the incline never crosses the lower site.
			var run := _column(d).length()-7.8
			var pitch := -atan2(d.y,run)
			var length := Vector2(run,d.y).length()
			_part(mid-Vector3.UP*0.46,Vector3(1.1,0.35,length),STEEL,false,false,yaw,pitch)
			_part(mid-Vector3.UP*0.24,Vector3(0.095,0.035,length),JADE,true,false,yaw,pitch)
			if d.y != 0:
				# Paired edge lights distinguish inclines without animating traffic.
				for sign_x in [-1,1]:
					var edge: Vector3 = Vector3(cos(yaw),0,-sin(yaw))*0.49*sign_x
					_part(mid+edge-Vector3.UP*0.22,Vector3(0.08,0.1,length),GOLD,true,false,yaw,pitch)
		# Stable label/type ordering prevents a state transition from moving a facility.
		# Reserve visibility for work sites only when a deck exceeds its display cap.
		var facilities := range(room.entities.size())
		if facilities.size() > 6:
			facilities.sort_custom(func(a,b): return room.entities[a].get("in_progress",false) and not room.entities[b].get("in_progress",false))
			facilities.resize(6)
		facilities.sort_custom(func(a,b): return [room.entities[a].label,room.entities[a].entity_type] < [room.entities[b].label,room.entities[b].entity_type])
		facility_slots[id] = []
		for i in facilities.size():
			var entity: Dictionary = room.entities[facilities[i]]
			facility_slots[id].append(entity.label)
			var pos := p+Vector3((i%3-1)*1.58,0.06,-1.7+floori(i/3.0)*1.52)
			anchors[[id,"object",facilities[i]]] = pos+Vector3.UP
			_facility(pos,entity)
	static_batches = batches
	batches = {}
	static_shape_count = shape_count

func _rebuild_residents(view: RefCounted) -> void:
	for key in resident_anchor_keys:
		anchors.erase(key)
	resident_anchor_keys.clear()
	shape_count = static_shape_count
	var counts := {}
	for index in view.agents.size():
		var agent: Dictionary = view.agents[index]
		var id: String = agent.room_id
		var i: int = counts.get(id,0)
		if i < 12:
			var pos: Vector3 = places[id]+Vector3((i%6-2.5)*0.75,0.06,1.12+floori(i/6.0)*0.85)
			var key := [id,"resident",index]
			anchors[key] = pos+Vector3.UP*0.72
			resident_anchor_keys.append(key)
			_resident(pos,agent)
		counts[id] = i+1
	_finish()

func rebuild(view: RefCounted) -> void:
	var inputs := _geometry(view)
	var rooms_changed: bool = inputs[0] != _room_draw_inputs or not is_instance_valid(marker)
	if not rooms_changed and inputs[1] == _resident_draw_inputs:
		marker.visible = false
		return
	_room_draw_inputs = inputs[0]
	_resident_draw_inputs = inputs[1]
	if rooms_changed:
		_rebuild_rooms(view)
	_rebuild_residents(view)
	if is_instance_valid(marker):
		marker.free()
	marker = Label3D.new()
	marker.visible = false
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.modulate = GOLD
	marker.outline_modulate = DARK
	marker.outline_size = 8
	marker.pixel_size = 0.009
	marker.font_size = 32
	marker.no_depth_test = true
	add_child(marker)

func highlight(item: Dictionary) -> Variant:
	marker.visible = false
	if item.is_empty():
		return null
	var kind := "resident" if item.kind == "resident" else "object"
	var anchor: Variant = anchors.get([item.room,kind,item.index])
	if anchor is Vector3:
		marker.visible = true
		marker.position = anchor+Vector3.UP*(1.1 if kind == "resident" else 2.25)
		marker.text = item.name.left(32)+"\n▼"
	return anchor
