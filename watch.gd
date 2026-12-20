extends Node3D

const Replay = preload("res://replay.gd")
const View = preload("res://projection.gd")
const District = preload("res://district.gd")
const TEAL := Color("76f8d4")
const PAPER := Color("dfedf5")
const AMBER := Color("ffb875")
const COMPACT_WIDTH := 760.0
const DESKTOP_STAGE_LEFT := 365.0
const COMPACT_CONTROLS_STRIP := 64.0
const REPEAT_FRAME_LIMIT := 64 * 1024
var local_feed := preload("res://local_feed.gd").new()
var view := View.new()
var district := District.new()
var sounds := preload("res://workshop_audio.gd").new()
var camera := Camera3D.new()
var overlay := CanvasLayer.new()
var panel := PanelContainer.new()
var compact_button := Button.new()
var compact_controls_open := false
var status := Label.new()
var details := Label.new()
var scroll := ScrollContainer.new()
var inspector := preload("res://inspector.gd").new()
var jump := OptionButton.new()
var picker := OptionButton.new()
var request := HTTPRequest.new()
var timer := Timer.new()
var endpoint := ""
var browser_feed: JavaScriptObject
var browser_callback: JavaScriptObject
var browser_test_mode := false
var delay := 5.0
var last_feed_body := ""
var focus := ""
var yaw := 0.42
var bearing := 0.42
var aim := Vector3.ZERO
var target := Vector3.ZERO
var scale_target := 15.0
var reduced := false
var recorded := false
var timeline: Replay

func _ready() -> void:
	if OS.has_feature("web"):
		reduced = bool(JavaScriptBridge.eval("window.matchMedia('(prefers-reduced-motion: reduce)').matches", true))
	add_child(district)
	add_child(request)
	add_child(timer)
	add_child(camera)
	add_child(sounds)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.far = 2400.0
	camera.current = true
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("07121f")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("a5d6eb")
	env.ambient_light_energy = 0.68
	camera.environment = env
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-51,-38,10)
	sun.light_color = Color("ffe5c3")
	sun.light_energy = 1.4
	add_child(sun)
	_ui()
	_orbit(1.0)
	var args := OS.get_cmdline_user_args()
	# A separate build preset embeds a reviewed public recording. No live fallback.
	if ProjectSettings.get_setting("noema/mill_study",false) == true:
		var paths := PackedStringArray()
		for i in int(ProjectSettings.get_setting("noema/frame_count",162)):
			paths.append("res://study/%03d.snapshot" % i)
		if not _replay(paths):
			push_error(status.text)
		elif not OS.has_feature("web") and args == PackedStringArray(["--verify-history"]):
			_verify_history.call_deferred()
		return
	if not OS.has_feature("web") and args.size() and args[0] == "--follow-file":
		if args.size() != 2 or not local_feed.configure(args[1]):
			_unavailable("Expected an absolute local file path")
			get_tree().quit(2)
			return
		timer.timeout.connect(_poll_local)
		timer.start(0.25)
		_poll_local()
		return
	if not OS.has_feature("web") and args.size() and args[0] in ["--replay","--verify-history"]:
		if not _replay(args.slice(1)):
			push_error(status.text)
			get_tree().quit(1)
		elif args[0] == "--verify-history":
			_verify_history.call_deferred()
		return
	if not OS.has_feature("web") and args.size() and args[0] in ["--verify", "--snapshot"]:
		recorded = true
		if args.size() < 2:
			get_tree().quit(2)
			return
		for i in range(1,args.size()):
			if not _file(args[i]):
				push_error(status.text)
				get_tree().quit(1)
				return
			print("WATCH_OK ",JSON.stringify({"sequence":view.sequence,"rooms":district.places.size(),"agents":view.agents.size(),"building":view.building_count,"instances":district.shape_count}))
		if args[0] == "--verify":
			get_tree().quit()
		return
	if OS.has_feature("web"):
		browser_test_mode = bool(JavaScriptBridge.eval("new URLSearchParams(location.search).get('noema_test') === '1'", true))
		browser_feed = JavaScriptBridge.get_interface("NoemaWatch")
		if browser_feed == null:
			_unavailable("Browser adapter missing")
			return
		browser_callback = JavaScriptBridge.create_callback(_browser_received)
	elif args.size() == 2 and args[0] == "--feed" and (args[1].begins_with("https://") or args[1].begins_with("http://127.0.0.1:")):
		endpoint = args[1].trim_suffix("/") + "/v1/watch/live"
	else:
		status.text = "OFFLINE   /   No public feed selected"
		details.text = "Open with --feed https://your-gateway or --snapshot /path/to/public.json"
		return
	request.timeout = 10
	request.body_size_limit = View.MAX_BYTES
	request.max_redirects = 0
	request.request_completed.connect(_received)
	timer.one_shot = true
	timer.timeout.connect(_fetch)
	_fetch()

func _replay(paths: PackedStringArray) -> bool:
	var capture := Replay.new()
	if not capture.load_files(paths):
		_unavailable(capture.error)
		capture.free()
		return false
	recorded = true
	timeline = capture
	var column := status.get_parent()
	column.add_child(timeline)
	column.move_child(timeline,status.get_index()+1)
	timeline.selected.connect(_show_recording)
	timeline.seek(0)
	print("WATCH_HISTORY frames=",timeline.frames.size()," sequence=",view.sequence)
	return true

# Accelerate only the replay clock. Exercise the same timer, buttons, projection
# and room removal path as interactive playback in the exported native binary.
func _verify_history() -> void:
	var first_rooms := view.rooms.duplicate(true)
	var first_seq := view.sequence
	var count := timeline.frames.size()
	if count > 1:
		get_tree().create_timer(count*0.5+10.0).timeout.connect(func(): get_tree().quit(1))
		timeline.clock.wait_time = 0.1
		timeline.play_button.pressed.emit()
		for i in range(1,count):
			await timeline.clock.timeout
			if timeline.index != i or not district.visible or district.places.size() != view.rooms.size():
				get_tree().quit(1)
				return
	var last_seq := view.sequence
	var last_rooms := view.rooms.size()
	while timeline.index > 0:
		var previous := timeline.index - 1
		timeline.previous_button.pressed.emit()
		if timeline.index != previous or not district.visible or district.places.size() != view.rooms.size():
			get_tree().quit(1)
			return
	if view.sequence != first_seq or view.rooms != first_rooms or not district.places.has_all(first_rooms.keys()) or not timeline.clock.is_stopped():
		get_tree().quit(1)
		return
	print("WATCH_REWOUND frames=",count," end=",last_seq," rooms=",last_rooms," start=",first_seq," rooms=",view.rooms.size())
	get_tree().quit()

func _show_recording(frame: Dictionary) -> void:
	# Fresh read-only projection per seek. Live sessions keep their sequence fence.
	view = View.new()
	_apply(frame)

func _file(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > View.MAX_BYTES:
		_unavailable("Snapshot unreadable or too large")
		return false
	return _apply(JSON.parse_string(file.get_as_text()))

func _poll_local() -> void:
	var previously_stale := local_feed.stale
	var body := local_feed.read_snapshot()
	var error := local_feed.error
	if error == "":
		if local_feed.bytes == body:
			if not district.visible or previously_stale == local_feed.stale:
				return
			if not local_feed.stale:
				print("WATCH_FILE_FRESH")
		else:
			local_feed.bytes = body
			if view.accept(local_feed.decode(body)):
				_present()
				print("WATCH_FILE seq=", view.sequence, " rooms=", view.rooms.size())
			else:
				error = view.error
	else:
		local_feed.bytes.clear()
	if error != "":
		if district.visible or status.text != "OFFLINE   /   "+error:
			_unavailable(error)
			print("WATCH_FILE_OFFLINE ",error)
		return
	if local_feed.stale:
		print("WATCH_FILE_STALE")
	var state := "STALE" if local_feed.stale else view.freshness.to_upper()
	status.text = "LOCAL   /   %s   /   CYCLE %d   /   SEQ %d" % [state,view.cycle,view.sequence]

func _fetch() -> void:
	if browser_feed != null:
		browser_feed.read(View.MAX_BYTES, browser_callback)
	elif request.request(endpoint) != OK:
		_retry()

func _browser_received(args: Array) -> void:
	if args.size() != 1 or not args[0] is String or args[0].is_empty():
		_retry()
		return
	_consume(args[0])

func _received(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.size() > View.MAX_BYTES:
		_retry()
		return
	_consume(body.get_string_from_utf8())

func _consume(body: String) -> void:
	if last_feed_body.is_empty() or body != last_feed_body:
		if not _apply(JSON.parse_string(body)):
			_retry(view.error)
			return
		last_feed_body = body if body.length() <= REPEAT_FRAME_LIMIT else ""
	delay = 5.0
	timer.start(delay)

func _retry(reason := "Feed disconnected") -> void:
	_unavailable(reason)
	timer.start(delay)
	delay = minf(60.0,delay*2)

func _unavailable(reason: String) -> void:
	last_feed_body = ""
	status.text = "OFFLINE   /   " + reason
	details.text = ""
	picker.clear()
	jump.clear()
	inspector.selected = {}
	inspector.choices.clear()
	district.visible = false
	sounds.observe("",-1,{},{})
	_report_browser_state()

func _apply(payload: Variant) -> bool:
	if not view.accept(payload):
		_unavailable(view.error)
		return false
	_present()
	return true

func _present() -> void:
	var tracked := inspector.refresh(view)
	if not tracked.is_empty():
		focus = tracked
	district.rebuild(view)
	sounds.observe(view.world,view.sequence,view.rooms,district.places)
	district.visible = true
	picker.clear()
	picker.add_item("All districts")
	for id in district.places:
		picker.add_item(view.rooms[id].name)
		picker.set_item_metadata(picker.item_count-1,id)
		if id == focus:
			picker.select(picker.item_count-1)
	if not view.rooms.has(focus):
		focus = ""
	status.text = "%s   /   CYCLE %d   /   SEQ %d" % ["HISTORY" if recorded else view.freshness.to_upper(),view.cycle,view.sequence]
	_inspect()
	_orbit(1.0)
	_report_browser_state()

func _report_browser_state() -> void:
	if not browser_test_mode:
		return
	var room_ids: Array = district.places.keys()
	room_ids.sort()
	var resident_ids: Array[String] = []
	for resident in view.agents:
		resident_ids.append(str(resident.get("resident_id", "")))
	resident_ids.sort()
	var resident_anchor_count := 0
	for anchor in district.anchors:
		if anchor is Array and anchor.size() >= 2 and anchor[1] == "resident":
			resident_anchor_count += 1
	var recent_sequences := []
	if district.visible:
		for row in view.events.slice(0,12):
			if row.has("sequence"):
				recent_sequences.append(int(row.sequence))
	var state := {
		"recent_sequences": recent_sequences,
		"reduced_motion": reduced,
		"visible": district.visible,
		"sequence": view.sequence,
		"room_ids": room_ids,
		"resident_ids": resident_ids,
		"resident_anchor_count": resident_anchor_count,
		"geometry_instances": district.shape_count,
		"details_empty": details.text.is_empty(),
	}
	print("NOEMA_WATCH_BROWSER_TEST " + JSON.stringify(state))

func _ui() -> void:
	add_child(overlay)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("0d1d2df5")
	style.border_color = TEAL
	style.border_width_top = 3
	style.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel",style)
	overlay.add_child(panel)
	var panel_scroll := ScrollContainer.new()
	panel_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(panel_scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation",14)
	panel_scroll.add_child(column)
	var brand := Label.new()
	brand.text = "NOEMA    /    WATCH"
	brand.add_theme_font_size_override("font_size",22)
	brand.modulate = TEAL
	column.add_child(brand)
	status.text = "CONNECTING"
	status.modulate = AMBER
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status)
	picker.fit_to_longest_item = false
	picker.item_selected.connect(func(i: int): _select("" if i == 0 else picker.get_item_metadata(i)))
	column.add_child(picker)
	jump.fit_to_longest_item = false
	jump.accessibility_name = "Inspect fabrication, a delivery, institution, project, agent or active site, or follow a public exit"
	jump.item_selected.connect(_choose)
	column.add_child(jump)
	scroll.focus_mode = Control.FOCUS_ALL
	scroll.accessibility_name = "Observation details"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 72
	column.add_child(scroll)
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.modulate = PAPER
	scroll.add_child(details)
	var bar := HBoxContainer.new()
	column.add_child(bar)
	for title in ["−","+","Home","↶","↷"]:
		var button := Button.new()
		var labels := {"↶":"Left", "↷":"Right"}
		var actions := {"↶":"Rotate left", "↷":"Rotate right", "+":"Zoom in", "−":"Zoom out", "Home":"Reset view"}
		button.text = labels.get(title, title)
		button.accessibility_name = actions[title]
		button.tooltip_text = actions[title]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 44
		button.pressed.connect(_control.bind(title))
		bar.add_child(button)
	var motion := CheckButton.new()
	motion.text = "Reduce motion"
	motion.button_pressed = reduced
	motion.toggled.connect(func(enabled: bool): reduced = enabled)
	var options := HBoxContainer.new()
	column.add_child(options)
	options.add_child(motion)
	var audio := CheckBox.new()
	audio.text = "Sound"
	audio.accessibility_name = "Workshop completion sound"
	audio.tooltip_text = "Play a short spatial tone for new workshop completions"
	audio.toggled.connect(sounds.enable)
	options.add_child(audio)
	var hint := Label.new()
	hint.text = "I institutions    D delivery    U unclaimed\nF fabrication    PgUp / PgDn levels\nQ / E rotate     + / − zoom     H reset\nA active    R agent    W project    X exit"
	hint.modulate = Color("96b4c4")
	hint.add_theme_font_size_override("font_size",14)
	column.add_child(hint)
	overlay.add_child(compact_button)
	compact_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	compact_button.offset_left = -160
	compact_button.offset_right = -12
	compact_button.offset_top = -56
	compact_button.offset_bottom = -12
	compact_button.pressed.connect(_toggle_compact_controls)
	get_viewport().size_changed.connect(_layout_panel)
	_layout_panel()

func _toggle_compact_controls() -> void:
	compact_controls_open = not compact_controls_open
	_layout_panel()

func _compact_sheet_height(size: Vector2) -> float:
	return minf(440.0, size.y * 0.5)

func _layout_panel() -> void:
	var size := get_viewport().get_visible_rect().size
	var compact := size.x < COMPACT_WIDTH
	compact_button.visible = compact
	compact_button.text = "Hide controls" if compact_controls_open else "Show controls"
	if compact:
		panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		panel.offset_left = 12
		panel.offset_right = -12
		panel.offset_top = -COMPACT_CONTROLS_STRIP - _compact_sheet_height(size)
		panel.offset_bottom = -COMPACT_CONTROLS_STRIP
		panel.visible = compact_controls_open
	else:
		panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
		panel.offset_left = 20
		panel.offset_top = 20
		panel.offset_right = 345
		panel.offset_bottom = -20
		panel.visible = true
	_orbit(1.0)

func _stage_rect(size: Vector2) -> Rect2:
	if size.x >= COMPACT_WIDTH:
		return Rect2(DESKTOP_STAGE_LEFT, 0, maxf(1.0, size.x - DESKTOP_STAGE_LEFT), size.y)
	var reserved := COMPACT_CONTROLS_STRIP + (_compact_sheet_height(size) if compact_controls_open else 0.0)
	return Rect2(0, 0, size.x, maxf(1.0, size.y - reserved))

func _jump(kind: String) -> void:
	if kind == "fabrication":
		var reports: Array[Dictionary] = inspector.choices.filter(func(item): return item.get("fabrication",false))
		if not reports.is_empty():
			reports.sort_custom(func(a,b): return a.latest > b.latest)
			var next: Dictionary = reports[(reports.find(inspector.selected)+1)%reports.size()]
			_select(next.room,next)
		return
	var start := jump.selected
	if kind == "active":
		for i in range(1,jump.item_count):
			var option: Dictionary = jump.get_item_metadata(i)
			if option.kind == "active" and option.room == focus:
				start = i
				break
	for offset in range(1,jump.item_count+1):
		var index := (start+offset)%jump.item_count
		if index == 0:
			continue
		var choice: Dictionary = jump.get_item_metadata(index)
		if choice.kind == kind or (kind in ["delivery","unclaimed"] and choice.get(kind,false)):
			_choose(index)
			return

func _choose(index: int) -> void:
	if index == 0:
		_select(focus)
		return
	var choice: Dictionary = jump.get_item_metadata(index)
	_select(choice.room, choice if choice.kind in ["resident","work","object","institution"] else {})

func _select(id: String, choice := {}) -> void:
	if not district.visible or picker.item_count == 0:
		return
	scroll.scroll_vertical = 0
	inspector.selected = choice
	focus = id
	picker.select(district.places.keys().find(id)+1)
	_inspect()

func _inspect() -> void:
	inspector.populate(jump,view,focus)
	var institution: bool = inspector.selected.get("kind","") == "institution"
	var anchor: Variant = district.highlight({} if institution else inspector.selected)
	var text := "%d %s    ·    %d %s\n%d %s in progress\n\n" % [
		view.rooms.size(), "site" if view.rooms.size() == 1 else "sites",
		view.agents.size(), "agent" if view.agents.size() == 1 else "agents",
		view.building_count, "work" if view.building_count == 1 else "works"]
	if institution:
		target = district.center
		scale_target = district.span
		text = inspector.institution(view)
	elif not inspector.selected.is_empty():
		target = anchor if anchor is Vector3 else district.places[focus]
		scale_target = 6.5 if anchor is Vector3 else 10.0
		text = inspector.describe(view)
		if anchor == null:
			text += "\n\nOutside the visible model limit."
	elif focus.is_empty():
		target = district.center
		scale_target = district.span
		text += "%d public institutions   ·   I\n\n" % view.organizations.size()
		if inspector.choices.any(func(item): return item.get("fabrication",false)):
			text += "Fabrication reported this cycle   ·   F\n\n"
		if inspector.choices.any(func(item): return item.get("delivery",false)):
			text += "Delivery reported this cycle   ·   D\n\n"
		if inspector.choices.any(func(item): return item.get("unclaimed",false)):
			text += "Unclaimed property   ·   U\n\n"
		text += "ACTIVE SITES\n"
		for item in inspector.choices:
			if item.kind == "active":
				text += item.name+"\n"
		text += "\nRECENT PUBLIC EVENTS\n"
		for event in view.events.slice(0,12):
			text += "\n" + str(event.get("line","—"))
		if view.events.is_empty():
			text += "\nNo recent public events."
	else:
		target = district.places[focus]
		scale_target = 10
		var site: Dictionary = view.rooms[focus]
		text += str(site.name).to_upper()+"\n"+str(site.get("description","")).left(400)+"\n\n"
		for link in site.exits:
			text += "→  "+inspector.destination(view,link)+"\n"
		for row in site.get("room_activity",[]).slice(0,5):
			if row.kind == "deed":
				text += "\n#%d   %s\n" % [row.sequence,row.line]
		text += "\nFACILITIES & OBJECTS\n"
		for entity in site.entities:
			var state := "building" if entity.get("in_progress",false) else str(entity.get("condition_band",entity.entity_type))
			if entity.get("unclaimed",false):
				state = "unclaimed   ·   "+state
			text += "\n%s   ·   %s" % [entity.label,state]
		text += "\n\nPRESENT\n"
		for agent in view.agents:
			if agent.room_id == focus:
				text += "\n"+str(agent.label)
				if agent.get("last_verb") is String:
					text += "   ·   last "+agent.last_verb
	if not institution:
		text += "\n\nSchematic public view\nUp to 6 objects and 12 agents drawn per site. Select a site for its full list."
	details.text = text
	for id in district.caption_nodes:
		district.caption_nodes[id].visible = inspector.selected.is_empty() and (id == focus or (focus == "" and (district.places.size() <= 22 or view.rooms[id].get("active",false))))

func _control(title: String) -> void:
	match title:
		"−": scale_target = minf(1000,scale_target*1.25)
		"+": scale_target = maxf(4,scale_target/1.25)
		"Home":
			yaw = 0.42
			_select("")
		"↶": yaw -= PI/8
		"↷": yaw += PI/8

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed:
		if event.keycode in [KEY_PAGEUP,KEY_PAGEDOWN] and inspector.selected.get("kind") == "institution":
			scroll.scroll_vertical += int(scroll.size.y*0.8) * (1 if event.keycode == KEY_PAGEDOWN else -1)
			return
		if event.keycode in [KEY_PAGEUP,KEY_PAGEDOWN] and not event.echo and district.visible and view.rooms.has(focus):
			var direction := "up" if event.keycode == KEY_PAGEUP else "down"
			for link in view.rooms[focus].exits:
				if str(link.get("direction","")).to_lower() == direction:
					_select(link.to_room_id)
					return
		var jumps := {KEY_F:"fabrication",KEY_U:"unclaimed",KEY_D:"delivery",KEY_I:"institution",KEY_A:"active",KEY_R:"resident",KEY_W:"work",KEY_X:"exit"}
		if jumps.has(event.keycode) and not event.echo:
			_jump(jumps[event.keycode])
			return
		var controls := {KEY_Q:"↶",KEY_E:"↷",KEY_MINUS:"−",KEY_EQUAL:"+",KEY_PLUS:"+",KEY_H:"Home"}
		if controls.has(event.keycode):
			_control(controls[event.keycode])
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP: _control("+")
			MOUSE_BUTTON_WHEEL_DOWN: _control("−")
			MOUSE_BUTTON_LEFT:
				if focus != "" and district.visible:
					var closest := 38.0
					var selected_index := -1
					for i in range(1,jump.item_count):
						var item: Dictionary = jump.get_item_metadata(i)
						if item.room != focus or not item.has("index"):
							continue
						var key := [focus,"resident" if item.kind=="resident" else "object",item.index]
						if district.anchors.has(key):
							var distance := camera.unproject_position(district.anchors[key]).distance_to(event.position)
							if distance < closest:
								selected_index = i
								closest = distance
					if selected_index > 0:
						_choose(selected_index)
						return
				var deck := district.pick(camera.project_ray_origin(event.position),camera.project_ray_normal(event.position))
				if deck != "":
					_select(deck)

func _process(delta: float) -> void:
	_orbit(1.0 if reduced else 1.0-exp(-10.0*delta))

func _orbit(weight: float) -> void:
	bearing = lerp_angle(bearing,yaw,weight)
	aim = aim.lerp(target,weight)
	var direction := Vector3(sin(bearing),0.95,cos(bearing)).normalized()
	var basis := Basis.looking_at(-direction)
	var size := get_viewport().get_visible_rect().size
	var stage := _stage_rect(size)
	var span := scale_target * size.y / maxf(1.0, minf(stage.size.x, stage.size.y))
	camera.size = lerpf(camera.size,span,weight)
	var shift := stage.get_center() - size * 0.5
	var world_per_pixel := camera.size / maxf(1.0,size.y)
	var offset := (basis.x * shift.x - basis.y * shift.y) * world_per_pixel
	camera.transform = Transform3D(basis,aim-offset+direction*1100)
	sounds.listen_at(aim,camera.transform.basis)
