extends VBoxContainer

# Validate the whole capture before rendering. Keep bounded raw bytes rather
# than open paths so seeking cannot load a different file after validation.
const View = preload("res://projection.gd")
const MAX_CAPTURE_BYTES := 32 * 1024 * 1024
const MAX_FRAMES := 1024
signal selected(frame: Dictionary)
var frames: Array[PackedByteArray] = []
var index := 0
var error := ""
var clock := Timer.new()
var slider := HSlider.new()
var counter := Label.new()
var previous_button := Button.new()
var play_button := Button.new()
var next_button := Button.new()

func _init() -> void:
	add_child(clock)
	clock.wait_time = 2.0
	clock.timeout.connect(func(): _display(index + 1))
	add_child(counter)
	slider.min_value = 1
	slider.step = 1
	slider.custom_minimum_size.y = 28
	slider.accessibility_name = "Recorded public frame"
	slider.value_changed.connect(func(value: float): seek(int(value)-1))
	add_child(slider)
	var row := HBoxContainer.new()
	add_child(row)
	for button in [previous_button,play_button,next_button]:
		row.add_child(button)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 44
	previous_button.text = "Previous"
	previous_button.pressed.connect(func(): seek(index - 1))
	play_button.pressed.connect(_toggle)
	next_button.text = "Next"
	next_button.pressed.connect(func(): seek(index + 1))
	var help := Label.new()
	help.text = "J / L step    P play or pause    2 s / frame"
	help.add_theme_font_size_override("font_size",14)
	add_child(help)

func load_files(paths: PackedStringArray) -> bool:
	if paths.is_empty() or paths.size() > MAX_FRAMES:
		error = "Expected 1–%d public frames" % MAX_FRAMES
		return false
	var validator := View.new()
	var capture: Array[PackedByteArray] = []
	var total := 0
	for i in paths.size():
		var file := FileAccess.open(paths[i], FileAccess.READ)
		error = "Frame %d unreadable or too large" % (i+1)
		if file == null:
			return false
		var size := file.get_length()
		total += size
		if size <= 0 or size > View.MAX_BYTES or total > MAX_CAPTURE_BYTES:
			return false
		var bytes := file.get_buffer(size)
		file.close()
		if bytes.size() != size:
			return false
		if not validator.accept(JSON.parse_string(bytes.get_string_from_utf8())):
			error = "Frame %d • %s" % [i+1,validator.error]
			return false
		capture.append(bytes)
	frames = capture
	slider.max_value = frames.size()
	error = ""
	return true

func _display(position: int) -> void:
	index = clampi(position,0,frames.size()-1)
	if index == frames.size()-1:
		clock.stop()
	slider.set_value_no_signal(index+1)
	previous_button.disabled = index == 0
	next_button.disabled = index == frames.size()-1
	play_button.disabled = frames.size() == 1
	_labels()
	selected.emit(JSON.parse_string(frames[index].get_string_from_utf8()))

func _labels() -> void:
	counter.text = "Frame %d of %d   ·   %s" % [index+1,frames.size(),"Paused" if clock.is_stopped() else "Playing"]
	play_button.text = ("Replay" if index == frames.size()-1 and frames.size() > 1 else "Play") if clock.is_stopped() else "Pause"

func seek(position: int) -> void:
	clock.stop()
	_display(position)

func _toggle() -> void:
	if play_button.disabled:
		return
	if clock.is_stopped():
		if index == frames.size()-1:
			_display(0)
		clock.start()
	else:
		clock.stop()
	_labels()

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.is_command_or_control_pressed() or event.alt_pressed:
		return
	match event.keycode:
		KEY_J: seek(index-1)
		KEY_L: seek(index+1)
		KEY_P: _toggle()
		_: return
	get_viewport().set_input_as_handled()
