class_name VoiceSpeaker
extends AudioStreamPlayer
## T-564: one squadmate's voice. Packets go in as they arrive; a short head start (jitter.preroll_ms) hides uneven
## arrival, a lost packet becomes silence of the same length, and a backlog (after a loading hitch) is dropped so the
## voice is never far behind.

var heard: int = 0      # packets played
var peak: float = 0.0   # the loudest sample played
var _pb: AudioStreamGeneratorPlayback = null
var _room: int = 0      # what the empty buffer holds
var _last_seq: int = -1
var _last_ms: int = 0
var _cfg: Dictionary = {}
var _rate: int = 16000
var _frame: int = 640


func setup(cfg: Dictionary, bus_name: StringName) -> void:
	_cfg = cfg.get("jitter", {})
	_rate = int(cfg.get("rate_hz", 16000))
	_frame = int(cfg.get("frame_samples", 640))
	var gen: AudioStreamGenerator = AudioStreamGenerator.new()
	gen.mix_rate = _rate
	gen.buffer_length = 0.5
	stream = gen
	bus = bus_name


func _samples(key: String, fallback: int) -> int:
	return int(_cfg.get(key, fallback)) * _rate / 1000


## Samples waiting to be played.
func queued() -> int:
	return _room - _pb.get_frames_available() if _pb != null and playing else 0


## Plays a VoiceCodec.valid() packet. False: it was old, or the voice is too far behind.
func push(packet: PackedByteArray) -> bool:
	var now: int = Time.get_ticks_msec()
	var seq: int = VoiceCodec.seq_of(packet)
	var lost: int = 0
	if _last_seq >= 0 and now - _last_ms < 1000:
		var ahead: int = VoiceCodec.seq_ahead(seq, _last_seq)
		if ahead <= 0:
			return false
		lost = ahead - 1
	_last_seq = seq
	_last_ms = now
	if not playing or _pb == null:
		play()
		_pb = get_stream_playback() as AudioStreamGeneratorPlayback
		if _pb == null:
			return false
		_room = _pb.get_frames_available()
	var waiting: int = queued()
	if waiting > _samples("max_ms", 320):
		return false
	if waiting < _frame / 4:
		_silence(_samples("preroll_ms", 100))
	elif lost > 0 and lost <= int(_cfg.get("fill_lost_frames", 3)):
		_silence(lost * _frame)
	var frames: PackedVector2Array = VoiceCodec.decode(packet)
	for f: Vector2 in frames:
		peak = maxf(peak, absf(f.x))
	_pb.push_buffer(frames)
	heard += 1
	return true


func _silence(samples: int) -> void:
	var quiet: PackedVector2Array = []
	quiet.resize(samples)
	_pb.push_buffer(quiet)


## Stops the mixer's work once nobody has spoken for a while.
func rest() -> void:
	if playing and Time.get_ticks_msec() - _last_ms > int(_cfg.get("idle_stop_ms", 2000)):
		hush()


func hush() -> void:
	stop()
	_pb = null
	_last_seq = -1
