class_name VoiceCodec
extends RefCounted
## T-564: the voice chat's sound format, pure functions. Mono IMA ADPCM at 4 bits a sample. Every packet carries the
## decoder's state, so a lost packet costs its own 40 ms and nothing after it.
##   byte 0      VERSION
##   byte 1-2    sequence number (u16, wraps)
##   byte 3-4    predictor (s16)
##   byte 5      step index (0..88)
##   byte 6..    two samples a byte, the low nibble first
## About 0.2 ms of script per 40 ms spoken and 0.04 ms per 40 ms heard on the owner's PC, so it runs on the main thread.

const VERSION: int = 0x11
const HEADER: int = 6
const MAX_INDEX: int = 88
const INDEX_STEP: PackedInt32Array = [-1, -1, -1, -1, 2, 4, 6, 8]
const STEPS: PackedInt32Array = [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66,
	73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724,
	796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358,
	5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767]

static var _diff: PackedInt32Array = []   # (index << 4 | nibble) -> change of the predictor
static var _next: PackedInt32Array = []   # (index << 4 | nibble) -> the next index


static func _tables() -> void:
	if not _diff.is_empty():
		return
	for i: int in STEPS.size():
		var s: int = STEPS[i]
		for n: int in 16:
			var d: int = s >> 3
			if n & 4:
				d += s
			if n & 2:
				d += s >> 1
			if n & 1:
				d += s >> 2
			_diff.append(-d if n & 8 else d)
			_next.append(clampi(i + INDEX_STEP[n & 7], 0, MAX_INDEX))


static func packet_size(samples: int) -> int:
	return HEADER + (samples >> 1)


## What anything from the network has to be before it is relayed or decoded.
static func valid(packet: PackedByteArray, samples: int) -> bool:
	return packet.size() == packet_size(samples) and packet[0] == VERSION and packet[5] <= MAX_INDEX


static func seq_of(packet: PackedByteArray) -> int:
	return packet.decode_u16(1)


## How far `seq` is ahead of `last` (negative: older), across the u16 wrap.
static func seq_ahead(seq: int, last: int) -> int:
	var d: int = (seq - last) & 0xFFFF
	return d - 0x10000 if d >= 0x8000 else d


## One packet from samples in -1..1. `state` is [predictor, index], carried by the caller between packets.
static func encode(samples: PackedFloat32Array, seq: int, state: PackedInt32Array) -> PackedByteArray:
	_tables()
	var pred: int = state[0]
	var ix: int = state[1]
	var out: PackedByteArray = []
	out.resize(packet_size(samples.size()))
	out[0] = VERSION
	out.encode_u16(1, seq & 0xFFFF)
	out.encode_s16(3, pred)
	out[5] = ix
	var low: int = 0
	for i: int in samples.size():
		var d: int = clampi(int(samples[i] * 32767.0), -32768, 32767) - pred
		var n: int = 0
		if d < 0:
			n = 8
			d = -d
		n |= mini(7, (d << 2) / STEPS[ix])
		var k: int = (ix << 4) | n
		pred = clampi(pred + _diff[k], -32768, 32767)
		ix = _next[k]
		if i & 1:
			out[HEADER + (i >> 1)] = low | (n << 4)
		else:
			low = n
	state[0] = pred
	state[1] = ix
	return out


## The sound of one valid() packet as stereo frames (what AudioStreamGenerator takes).
static func decode(packet: PackedByteArray) -> PackedVector2Array:
	_tables()
	var pred: int = packet.decode_s16(3)
	var ix: int = packet[5]
	var out: PackedVector2Array = []
	out.resize((packet.size() - HEADER) * 2)
	var j: int = 0
	for b: int in range(HEADER, packet.size()):
		var x: int = packet[b]
		var k: int = (ix << 4) | (x & 15)
		pred = clampi(pred + _diff[k], -32768, 32767)
		ix = _next[k]
		out[j] = Vector2.ONE * (pred / 32768.0)
		k = (ix << 4) | (x >> 4)
		pred = clampi(pred + _diff[k], -32768, 32767)
		ix = _next[k]
		out[j + 1] = Vector2.ONE * (pred / 32768.0)
		j += 2
	return out


## Loudness in dB of samples in -1..1 (-80 for silence).
static func level_db(samples: PackedFloat32Array) -> float:
	var sum: float = 0.0
	for s: float in samples:
		sum += s * s
	return maxf(-80.0, linear_to_db(sqrt(sum / maxf(1.0, samples.size()))))


## The microphone's rate down (or up) to the voice chat's, as a stream: push() what came in, pull() fixed frames out.
## Each output sample is a triangle-weighted mean of the input around it, which keeps hiss from folding into the voice.
class Resampler extends RefCounted:
	var ratio: float = 3.0
	var _in: PackedFloat32Array = []
	var _pos: float = 0.0

	func _init(in_rate: float, out_rate: float) -> void:
		ratio = maxf(0.05, in_rate / out_rate)
		reset()

	func reset() -> void:
		_in.clear()
		_pos = maxf(1.0, ratio)

	func push(frames: PackedVector2Array, gain: float) -> void:
		var g: float = gain * 0.5
		for f: Vector2 in frames:
			_in.append(clampf((f.x + f.y) * g, -1.0, 1.0))

	## `n` samples, or an empty array while there is not enough input.
	func pull(n: int) -> PackedFloat32Array:
		var half: float = maxf(1.0, ratio)
		var out: PackedFloat32Array = []
		if _pos + ratio * (n - 1) + half >= _in.size():
			return out
		out.resize(n)
		for i: int in n:
			var sum: float = 0.0
			var weight: float = 0.0
			for j: int in range(maxi(0, ceili(_pos - half)), int(_pos + half) + 1):
				var w: float = 1.0 - absf(j - _pos) / half
				sum += _in[j] * w
				weight += w
			out[i] = sum / maxf(weight, 0.0001)
			_pos += ratio
		var used: int = maxi(0, int(_pos - half) - 1)
		_in = _in.slice(used)
		_pos -= used
		return out
