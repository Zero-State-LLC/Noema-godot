extends Node3D

# Original short struck-metal notification, synthesized locally on opt-in.
const RATE := 24000
const SAMPLES := 14400
var source := AudioStreamPlayer3D.new()
var ear := AudioListener3D.new()
var enabled := false
var cues := 0
var previous := -1
var world := ""

func _ready() -> void:
	add_child(source)
	add_child(ear)
	source.unit_size = 12.0
	source.max_distance = 95.0
	source.volume_db = -8.0

func _strike() -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = RATE
	var samples := PackedByteArray()
	samples.resize(2*SAMPLES)
	for i in SAMPLES:
		var t := float(i)/RATE
		var phase := TAU*t
		var body := 0.42*sin(330.0*phase)*exp(-9.0*t)
		var overtone := 0.21*sin(827.3*phase)*exp(-13.0*t)
		var strike := 0.18*sin(1781.0*phase)*exp(-78.0*t)
		var envelope := minf(1.0,float(i)/72.0)*minf(1.0,float(SAMPLES-1-i)/480.0)
		samples.encode_s16(i*2,roundi((body+overtone+strike)*envelope*32767.0))
	clip.data = samples
	return clip

func enable(on: bool) -> void:
	enabled = on
	if on:
		if source.stream == null:
			source.stream = _strike()
		ear.make_current()
	else:
		source.stop()
		ear.clear_current()

func listen_at(focus: Vector3, orientation: Basis) -> void:
	# The orthographic camera sits far outside the model. Listen near its aim.
	ear.transform = Transform3D(orientation,focus+orientation.z*10.0)

func observe(id: String, sequence: int, rooms: Dictionary, places: Dictionary) -> void:
	var last := previous
	previous = sequence
	if world != id or sequence < last or last < 0:
		world = id
		source.stop()
		return
	if not enabled or sequence == last:
		return
	# Coalesce a reconnect burst into a single location cue for the newest event.
	var latest := last
	var room := ""
	for key in rooms:
		if not places.has(key):
			continue
		for item in rooms[key].entities:
			var completion: Dictionary = item.get("fabrication",{})
			if completion.get("sequence",0) > latest and completion.sequence <= sequence:
				latest = int(completion.sequence)
				room = key
	if not room.is_empty():
		source.position = places[room]
		source.play()
		cues += 1
