extends SceneTree

const Sound = preload("res://workshop_audio.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var sound := Sound.new()
	root.add_child(sound)
	var mark := {"cycle":1,"sequence":8,"completed":1}
	var rooms := {"deck":{"entities":[{"fabrication":mark}]}}
	var places := {"deck":Vector3(3,4,5)}
	sound.observe("study",7,{},places)
	sound.observe("study",8,rooms,places)
	check(sound.cues == 0 and sound.source.stream == null,"default silent and lazy")
	sound.enable(true)
	sound.observe("study",9,rooms,places)
	check(sound.cues == 0,"do not replay stale evidence on enable")
	mark.sequence = 10
	sound.observe("study",10,rooms,places)
	check(sound.cues == 1 and sound.source.position == places.deck,"new completion located on deck")
	sound.observe("study",10,rooms,places)
	sound.observe("study",11,rooms,places)
	check(sound.cues == 1,"one audible cue per completion sequence")
	var clip := sound.source.stream as AudioStreamWAV
	check(clip != null and clip.get_length() < 1.0 and clip.get_length() > 0.2,"short sample")
	if clip:
		var samples := clip.data
		var peak := 0
		for i in range(0,samples.size(),2):
			peak = maxi(peak,absi(samples.decode_s16(i)))
		check(peak > 2000 and peak < 30000,"audible sample and headroom")
		check(samples.decode_s16(0)==0 and samples.decode_s16(samples.size()-2)==0,"clean endpoints")
	sound.observe("study",7,{},places)
	check(not sound.source.playing,"seek backward stops the previous sound")
	sound.observe("study",10,rooms,places)
	check(sound.cues == 2,"replay crossing")
	mark.sequence = 12
	sound.observe("second",12,rooms,places)
	check(sound.cues == 2,"initial snapshot after world change is quiet")
	sound.enable(false)
	check(not sound.source.playing,"mute stops immediately")
	print("workshop audio failures = ",failures)
	quit(1 if failures else 0)
