extends Node
## VoiceChannel
##
## Streams microphone audio between the two players CallManager has put in
## a call, over the SAME multiplayer peer the rest of the game uses (EOS P2P
## in real play, ENet in scripts/dev/test_call.sh) — no extra addon and no
## separate NAT traversal. Starts/stops itself from
## CallManager.local_state_changed; nothing else needs to call into it.
##
## Pipeline, per 20 ms packet:
##   mic -> muted "VoiceCapture" bus -> AudioEffectCapture (local mix rate,
##   typically 44.1 or 48 kHz) -> mono -> low-pass + resample to WIRE_RATE
##   -> 16-bit PCM -> unreliable RPC to the host -> host checks the two are
##   really in a call together -> unreliable RPC to the partner ->
##   AudioStreamGenerator running at WIRE_RATE. Godot itself resamples that
##   generator to the listener's own mix rate, so a 44.1 kHz and a 48 kHz
##   player always hear each other at the correct pitch and speed.
##
## Audio always goes through the host (peer 1) explicitly, rather than via
## SceneMultiplayer's automatic client-to-client relay, so the host can drop
## audio between players who aren't in a call together.
##
## Bandwidth: 16 kHz * 16-bit = 32 KB/s per direction per call, plus the
## host relaying it for client<->client calls. Uncompressed on purpose;
## 8-bit mu-law would halve it if the host's upload ever becomes a problem.
## Each packet is 640 bytes of PCM + RPC header, well under EOS P2P's
## 1170-byte packet limit.
##
## Anonymous mode (CallManager.set_anonymous, "La radio"): the partner's id
## is an anonymous id; the host relay translates it both ways
## (CallManager.peer_of / wire_id), so a packet never tells a client who is
## talking.
##
## Disguise (set_disguise, "La radio"): an AudioEffectPitchShift on the
## SENDER's own VoiceCapture bus, before the capture — the voice leaves
## already changed. Native code, nothing for the host to compute, and the
## listener can't take it off (nor can the "phone_filter" setting, which
## only touches the Voice bus). The speaker could, but would only unmask
## themselves, which they can do by saying their name anyway.
##
## Hall voice (every mini-game in the shared house, owner 2026-10-17): while
## the local player stands in the house's hall (house.gd ->
## set_hall_active), the mic is open too and every 20 ms packet with some
## sound in it (a level gate, HALL_GATE_RMS) also goes to the host
## (_rpc_hall_up); the host relays it to every OTHER player who is in the
## hall too (house.peer_zone(): the hall is zone 0), and each of them plays
## it from the speaker's rat (AudioStreamPlayer3D, bus "VoiceHall": no
## phone filter) — live, positional, no phone. Someone in a room neither
## hears the hall nor is heard there. Independent of calls: a player in the
## hall AND on the phone is heard by both.
##
## Radio line ("L'imitateur", 2026-12-29): one open line everybody listens to,
## without the phone and wherever they stand. A mini-game opens it on every
## peer (open_radio()), the host says who is on the air (`radio_gate`), each
## client opens its own mic when it's its turn (set_radio_on_air()). The host
## relays to everyone else, under the id the gate chose: 0 = "somebody" (the
## judge mustn't know who). Bus "VoiceHall": no phone filter.
##
## Test mode (scripts/dev/test_call.sh): --voice-test-tone=HZ replaces the
## microphone with a sine wave, and --voice-test-rate=RATE pretends the local
## mix rate is RATE, so headless instances (no mic, dummy audio driver) can
## prove the whole path end to end, resampling included — see get_stats().
## While disguised, the test tone is PLAYED on the VoiceCapture bus (at the
## real mix rate) and captured like a microphone, so it goes through the
## pitch shift: the frequency measured on the other side moves with it.

## The microphone (2026-12-29): in a real match a 10 s call carried 494
## packets one way and none the other, and nothing told either player. Now
##   - a capture that gives nothing for MIC_STALL_SECONDS is started again
##     (up to MIC_RESTARTS times), then `mic_problem` says so;
##   - a capture that gives only digital zeros for MIC_SILENT_SECONDS (muted
##     in Windows, wrong device, access refused) says so too;
##   - the call strip shows when nothing is heard from the other end
##     (voice_trouble()).
signal mic_problem(message: String)
signal muted_changed(on: bool)
signal voice_connected(peer_id: int)  # first audio packet from the partner arrived
signal voice_disconnected  # only after a voice_connected

const WIRE_RATE := 16000
const PACKET_SAMPLES := 320  # 20 ms at WIRE_RATE
const CAPTURE_BUFFER_SECONDS := 0.5
const PLAYBACK_BUFFER_SECONDS := 0.3
## A seq this far BELOW the last one is a new stream (e.g. a fresh call with
## the same partner), not a late packet — accept it instead of dropping
## everything until the counter catches up.
const MAX_REORDER_GAP := 50
const DEBUG := true  # call start/stop lines + a once-per-second packet summary
## Hall voice: a packet quieter than this (RMS, 0..1) isn't sent, unless
## the voice was heard less than HALL_GATE_HANG packets ago (word ends).
const HALL_GATE_RMS := 0.015
const HALL_GATE_HANG := 15  # 300 ms
const HALL_BUS := "VoiceHall"
## The other players' voices, louder (owner 2026-10-24: "augmente bcp le
## son des joueurs"): on the phone and in the hall, before the buses.
const VOICE_BOOST_DB := 12.0
## Each player's voice, my own mix (owner 2026-10-25, the Tab panel):
## a factor 0..PEER_VOLUME_MAX per player (1 = normal, 0 = muted), saved
## by player NAME (peer ids change every session) in user://settings.cfg
## [voice_volumes]. Applied on the phone and in the hall. In La radio's
## anonymous mode the phone's other end has no name: no per-player
## volume there (it would tell who it is).
const PEER_VOLUME_MAX := 2.0
const PEER_VOLUME_SECTION := "voice_volumes"
signal peer_volumes_changed
## "Who is speaking" (2026-11-16): a received packet louder than SPEAK_RMS
## marks its sender as speaking for SPEAK_HOLD_MS — is_speaking(id). The id
## is the one the packet came with: a real peer id, or an anonymous one
## during La radio (never translated here: nothing leaks). Read by the call
## strip (voice_meter.gd) and the rats ("<))" above the name).
const SPEAK_RMS := 0.02
const SPEAK_HOLD_MS := 350
const HALL_UNIT_SIZE := 4.0  # full volume within ~4 m, then fading
const HALL_MAX_DISTANCE := 24.0  # the hall is 20.8 m long: heard from end to end
const HALL_VOICE_HEIGHT := 1.5  # the rat's mouth
const STATS_INTERVAL_MS := 1000
const MIC_STALL_SECONDS := 2.0
const MIC_RESTARTS := 3
const MIC_RESTART_SECONDS := 0.4
const MIC_SILENT_SECONDS := 6.0
const MIC_ZERO := 0.00002  # below the quietest real microphone's noise
const REMOTE_QUIET_SECONDS := 3.0

var _remote_peer_id := -1
var _local_rate: float = 44100.0
var _connected := false

var _mic_player: AudioStreamPlayer
var _capture_effect: AudioEffectCapture
var _pitch_effect: AudioEffectPitchShift
var _disguise := 1.0  # pitch_scale of my own voice; 1.0 = off
var _tone_player: AudioStreamPlayer  # the test tone through the bus (disguised)
var _tone_playback: AudioStreamGeneratorPlayback
var _playback_player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _resampler: Resampler
var _outgoing := PackedFloat32Array()  # resampled to WIRE_RATE, waiting for a full packet
var _tx_seq := 0
var _rx_last_seq := -1
var _capturing := false  # the mic (or test tone) is running: a call and/or the hall
## Opening the microphone blocks ~125 ms (WASAPI): the house keeps it open
## for the whole scene (opened while the scene loads) so walking into the
## hall never hitches. Nothing is sent unless _capturing.
var _keep_mic := false
## In a room (see _on_session_changed).
var _session_mic := false

## My microphone cut by me (M): packets still leave, all zeros, so the other
## end knows the line works.
var muted := false
## 0..1, my microphone's level now (the options' meter, "you're on air").
var mic_level := 0.0
var _mic_testing := false
var _mic_quiet := 0.0  # seconds without a single captured frame
var _mic_zero := 0.0  # seconds of nothing but zeros
var _mic_restarts := 0
var _mic_restart_left := 0.0  # > 0: closed, opens again when it runs out
var _mic_heard := false  # this microphone has sent real sound
var _mic_warned := false
var _call_since_ms := 0
var _rx_last_ms := 0
var _rx_sound_ms := 0

var _speaking_ms: Dictionary = {}  # id -> ticks_msec of the last loud packet

var _hall_active := false
var _hall_seq := 0
var _hall_hang := 0
## Receiving hall voice: peer -> {"player", "playback", "last_seq"}.
var _hall_rx: Dictionary = {}
## Hall counters (tests): tx / relayed / rejected, and per speaker
## peer -> {"rx", "samples", "zc", "prev"}.
var _hall_stats := {"tx": 0, "relayed": 0, "rejected": 0, "peers": {}}

var _test_tone_hz := 0.0
var _test_phase := 0.0
var _test_last_usec := 0

# Diagnostics. Per-call counters reset in _start(); relay counters are
# host-side and cumulative. Read them with get_stats().
var _stats := {}
var _stats_logged_at_ms := 0
var _stats_at_last_log := {}
var _rx_prev_sample := 0.0


func _ready() -> void:
	_parse_test_args()
	_setup_audio_io()
	_stats["relayed"] = 0
	_stats["relay_rejected"] = 0
	_reset_stats()
	CallManager.local_state_changed.connect(_on_call_state_changed)
	CallManager.call_relabeled.connect(_on_call_relabeled)


func _parse_test_args() -> void:
	var test_rate := 0.0
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg.begins_with("--voice-test-tone="):
			_test_tone_hz = arg.get_slice("=", 1).to_float()
		elif arg.begins_with("--voice-test-rate="):
			test_rate = arg.get_slice("=", 1).to_float()
	_local_rate = test_rate if test_rate > 0.0 else AudioServer.get_mix_rate()
	if _test_tone_hz > 0.0:
		_log("mode test : tonalite %d Hz a la place du micro, mix rate simule %d Hz" % [_test_tone_hz, _local_rate])


func _setup_audio_io() -> void:
	# Dedicated, muted bus for the microphone, so we don't rely on the user
	# having hand-configured one, and so you don't hear your own mic.
	# AudioEffectCapture still taps the signal on a muted bus.
	var bus_index := AudioServer.get_bus_index("VoiceCapture")
	if bus_index == -1:
		AudioServer.add_bus()
		bus_index = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(bus_index, "VoiceCapture")
	AudioServer.set_bus_mute(bus_index, true)

	# The hall voices' bus (normally in default_bus_layout.tres, unfiltered).
	if AudioServer.get_bus_index(HALL_BUS) == -1:
		AudioServer.add_bus(bus_index)
		AudioServer.set_bus_name(bus_index, HALL_BUS)
		AudioServer.set_bus_send(bus_index, "Master")
		bus_index = AudioServer.get_bus_index("VoiceCapture")

	# The disguise first (disabled until set_disguise), then the capture.
	_pitch_effect = AudioEffectPitchShift.new()
	AudioServer.add_bus_effect(bus_index, _pitch_effect)
	AudioServer.set_bus_effect_enabled(bus_index, AudioServer.get_bus_effect_count(bus_index) - 1, false)
	_capture_effect = AudioEffectCapture.new()
	_capture_effect.buffer_length = CAPTURE_BUFFER_SECONDS
	AudioServer.add_bus_effect(bus_index, _capture_effect)

	NetworkManager.player_list_changed.connect(_on_session_changed)

	# Not played here: the mic opens on entering a room.
	_mic_player = AudioStreamPlayer.new()
	_mic_player.stream = AudioStreamMicrophone.new()
	_mic_player.bus = "VoiceCapture"
	add_child(_mic_player)

	var generator := AudioStreamGenerator.new()
	generator.mix_rate_mode = AudioStreamGenerator.MIX_RATE_CUSTOM
	generator.mix_rate = WIRE_RATE
	generator.buffer_length = PLAYBACK_BUFFER_SECONDS
	_playback_player = AudioStreamPlayer.new()
	_playback_player.stream = generator
	_playback_player.bus = "Voice"  # volume slider + "phone line" filter (AudioManager)
	_playback_player.volume_db = VOICE_BOOST_DB
	add_child(_playback_player)

	var tone := AudioStreamGenerator.new()
	tone.mix_rate_mode = AudioStreamGenerator.MIX_RATE_OUTPUT
	tone.buffer_length = 0.1
	_tone_player = AudioStreamPlayer.new()
	_tone_player.stream = tone
	_tone_player.bus = "VoiceCapture"
	add_child(_tone_player)


# =======================================================================
# Disguise
# =======================================================================

## My own voice's pitch for everyone who hears me (1.0 = my real voice).
## Takes effect at once, even mid-call.
func set_disguise(pitch_scale: float) -> void:
	var value := pitch_scale if pitch_scale > 0.0 else 1.0
	if is_equal_approx(value, _disguise):
		return
	_disguise = value
	_pitch_effect.pitch_scale = value
	var bus := AudioServer.get_bus_index("VoiceCapture")
	for i in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, i) == _pitch_effect:
			AudioServer.set_bus_effect_enabled(bus, i, is_disguised())
	_log("voix deguisee x%.2f" % value if is_disguised() else "voix normale")
	if _capturing:
		_restart_capture()


func is_disguised() -> bool:
	return not is_equal_approx(_disguise, 1.0)


func get_disguise() -> float:
	return _disguise


## The test tone goes through the bus (and the pitch shift) only while
## disguised; otherwise it's generated straight at the simulated rate.
func _tone_through_bus() -> bool:
	return _test_tone_hz > 0.0 and is_disguised()


## house.gd: keep the microphone device open (nothing sent) while true.
func keep_mic_open(on: bool) -> void:
	_keep_mic = on
	_sync_mic()


## The mic stays open for the whole session (room, match), closed on leaving:
## opening it blocks the game ~320 ms (WASAPI), which froze every pick-up
## of the phone and every house mini-game. Still nothing is sent unless
## _capturing.
func _on_session_changed() -> void:
	var on := NetworkManager.in_session()
	if on != _session_mic:
		_session_mic = on
		_sync_mic()


func _sync_mic() -> void:
	var want := (_capturing or _keep_mic or _session_mic or _mic_testing) and _test_tone_hz <= 0.0
	if want and not _mic_player.playing:
		if _mic_restart_left <= 0.0:
			_mic_player.play()
	elif not want and _mic_player.playing:
		_mic_player.stop()


func set_muted(on: bool) -> void:
	if on == muted:
		return
	muted = on
	AudioManager.play("ui_back" if on else "ui_confirm")
	muted_changed.emit(on)


## The options' microphone meter: opens the mic (nothing is sent), mic_level
## follows it.
func set_mic_test(on: bool) -> void:
	_mic_testing = on
	if on:
		_capture_effect.clear_buffer()
	else:
		mic_level = 0.0
	_sync_mic()


## What's wrong with the other end of my call, "" = nothing.
func voice_trouble() -> String:
	if _remote_peer_id == -1:
		return ""
	var now := Time.get_ticks_msec()
	if now - _call_since_ms < REMOTE_QUIET_SECONDS * 1000.0:
		return ""
	if now - _rx_last_ms > REMOTE_QUIET_SECONDS * 1000.0:
		return "aucun son reçu"
	if now - _rx_sound_ms > REMOTE_QUIET_SECONDS * 1000.0:
		return "silence de son côté"
	return ""


## Real microphone only: see the header of `mic_problem`.
func _watch_mic(got_frames: int, peak: float, delta: float) -> void:
	if _test_tone_hz > 0.0 or DisplayServer.get_name() == "headless":
		return
	_mic_quiet = 0.0 if got_frames > 0 else _mic_quiet + delta
	if got_frames > 0:
		_mic_zero = 0.0 if peak > MIC_ZERO else _mic_zero + delta
		if peak > MIC_ZERO:
			_mic_restarts = 0
			_mic_heard = true
	if _mic_quiet >= MIC_STALL_SECONDS:
		_mic_quiet = 0.0
		if _mic_restarts < MIC_RESTARTS:
			_mic_restarts += 1
			_log("micro sans donnees : relance %d / %d" % [_mic_restarts, MIC_RESTARTS])
			# Not play() at once: the old playback is still closing, and would
			# switch the input off under the new one.
			_mic_player.stop()
			_mic_restart_left = MIC_RESTART_SECONDS
		else:
			_warn_mic("Votre micro ne répond pas : choisissez-en un autre dans Options > Son.")
	elif _mic_zero >= MIC_SILENT_SECONDS and not _mic_heard:
		# Never for a microphone that did send sound: a noise gate sends pure
		# zeros while its owner just listens.
		_warn_mic("Votre micro n'envoie que du silence : vérifiez Options > Son et l'accès au micro dans Windows.")


func _warn_mic(message: String) -> void:
	if _mic_warned:
		return
	_mic_warned = true
	_log("PROBLEME MICRO : " + message)
	mic_problem.emit(message)


## Another microphone was chosen (AudioManager): start over.
func mic_changed() -> void:
	_mic_quiet = 0.0
	_mic_zero = 0.0
	_mic_restarts = 0
	_mic_warned = false
	_mic_heard = false


## Sending while someone can hear it: a call, or the hall.
func _update_capture() -> void:
	var need := _remote_peer_id != -1 or _hall_active or _radio_on_air
	if need == _capturing:
		return
	_capturing = need
	if need:
		_restart_capture()
	else:
		_tone_player.stop()
		_tone_playback = null
		_outgoing.clear()
		_sync_mic()


## (Re)starts the outgoing side for the current source: mic, bus tone or
## direct tone, and the resampler at that source's rate.
func _restart_capture() -> void:
	var through_bus := _tone_through_bus()
	_resampler = Resampler.new(AudioServer.get_mix_rate() if through_bus else _local_rate, WIRE_RATE)
	_outgoing.clear()
	_capture_effect.clear_buffer()  # what an open mic heard before: not sent
	_mic_quiet = 0.0
	_mic_zero = 0.0
	_tone_player.stop()
	_tone_playback = null
	if through_bus:
		_test_phase = 0.0
		_tone_player.play()
		_tone_playback = _tone_player.get_stream_playback()
	elif _test_tone_hz > 0.0:
		_test_phase = 0.0
		_test_last_usec = Time.get_ticks_usec()
	_sync_mic()


# =======================================================================
# Call lifecycle
# =======================================================================

func _on_call_state_changed(state: CallManager.State, other_peer_id: int) -> void:
	if state == CallManager.State.IN_CALL:
		_start(other_peer_id)
	else:
		_stop()


func _start(other_peer_id: int) -> void:
	if _remote_peer_id == other_peer_id:
		return
	_stop()
	_remote_peer_id = other_peer_id
	_connected = false
	_call_since_ms = Time.get_ticks_msec()
	_rx_last_ms = _call_since_ms
	_rx_sound_ms = _call_since_ms
	_mic_warned = false
	_tx_seq = 0
	_rx_last_seq = -1
	_reset_stats()
	_update_capture()
	# play() restarts the generator, so nothing from a previous call lingers.
	_playback_player.play()
	_playback = _playback_player.get_stream_playback()
	_apply_peer_volumes()
	_log("voix demarree avec %d (capture %d Hz -> fil %d Hz)" % [other_peer_id, _local_rate, WIRE_RATE])


func _stop() -> void:
	if _remote_peer_id == -1:
		return
	_log("voix arretee avec %d — %s" % [_remote_peer_id, _format_stats(_stats)])
	_playback_player.stop()
	_playback = null
	_remote_peer_id = -1
	_update_capture()
	if _connected:
		_connected = false
		voice_disconnected.emit()


## Same call, new id for the other end (anonymous mode on / off): keep
## streaming, just address it differently.
func _on_call_relabeled(other_id: int) -> void:
	if _remote_peer_id == -1:
		return
	_log("correspondant renomme (%d)" % other_id)
	_remote_peer_id = other_id
	_apply_peer_volumes()


func is_voice_connected() -> bool:
	return _connected


## True while `id`'s voice is arriving here (phone or hall), see SPEAK_RMS.
func is_speaking(id: int) -> bool:
	return _speaking_ms.has(id) and Time.get_ticks_msec() - int(_speaking_ms[id]) < SPEAK_HOLD_MS


func _mark_speaking(id: int, square_sum: float, count: int) -> void:
	if count > 0 and sqrt(square_sum / count) >= SPEAK_RMS:
		_speaking_ms[id] = Time.get_ticks_msec()


## Counters for the current (or last) call, plus host-side relay totals.
## tone_hz is only meaningful in test mode: the frequency measured on the
## received audio, which should equal the partner's --voice-test-tone.
func get_stats() -> Dictionary:
	var s := _stats.duplicate()
	s["tone_hz"] = _measured_tone_hz()
	return s


# =======================================================================
# Sending: capture -> mono -> resample -> 20 ms packets -> host
# =======================================================================

func _process(delta: float) -> void:
	if _capturing:
		_pump_outgoing_audio()
	elif _mic_testing:
		_read_local_audio()
	else:
		mic_level = 0.0
	if _mic_restart_left > 0.0:
		_mic_restart_left -= delta
		if _mic_restart_left <= 0.0:
			_sync_mic()
	elif _capturing or _mic_testing:
		_watch_mic(_read_count, _read_peak, delta)
	_read_count = 0
	_read_peak = 0.0
	_log_stats_if_due()


## Drains EVERYTHING captured since last frame and sends every full packet,
## so a low frame rate means bigger batches, never a growing backlog.
func _pump_outgoing_audio() -> void:
	var mono := _read_local_audio()
	if not mono.is_empty():
		_outgoing.append_array(_resampler.process(mono))
	while _outgoing.size() >= PACKET_SAMPLES:
		var chunk := _outgoing.slice(0, PACKET_SAMPLES)
		_outgoing = _outgoing.slice(PACKET_SAMPLES)
		var pcm := _encode_pcm(chunk)
		if _remote_peer_id != -1:
			_rpc_voice_up.rpc_id(1, _remote_peer_id, _tx_seq, pcm)
			_tx_seq += 1
			_stats["tx_packets"] += 1
			if _stats["tx_packets"] == 1:
				_log("premier paquet audio envoye vers %d" % _remote_peer_id)
		if _hall_active and _hall_gate(chunk):
			_rpc_hall_up.rpc_id(1, _hall_seq, pcm)
			_hall_seq += 1
			_hall_stats["tx"] += 1
		if _radio_on_air and (not _radio_gated or _hall_gate(chunk)):
			_rpc_radio_up.rpc_id(1, _radio_seq, pcm)
			_radio_seq += 1
			_radio_stats["tx"] += 1


var _read_count := 0
var _read_peak := 0.0


func _read_local_audio() -> PackedFloat32Array:
	if _test_tone_hz > 0.0 and not _tone_through_bus():
		return _generate_test_tone()
	if _tone_playback != null:
		_feed_tone_player()
	var mono := PackedFloat32Array()
	var available := _capture_effect.get_frames_available()
	if available == 0:
		return mono
	var frames := _capture_effect.get_buffer(available)
	mono.resize(frames.size())
	var peak := 0.0
	for i in frames.size():
		mono[i] = (frames[i].x + frames[i].y) * 0.5
		peak = maxf(peak, absf(mono[i]))
	_read_count += frames.size()
	_read_peak = maxf(_read_peak, peak)
	mic_level = maxf(peak, mic_level * 0.86)
	if muted:
		mono.fill(0.0)
	return mono


## Exactly as many samples as real time elapsed at _local_rate, so the test
## source behaves like a real capture buffer (including at low FPS).
func _generate_test_tone() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var count := int((Time.get_ticks_usec() - _test_last_usec) * _local_rate / 1_000_000.0)
	if count <= 0:
		return out
	_test_last_usec += int(count * 1_000_000.0 / _local_rate)
	out.resize(count)
	var step := _test_tone_hz / _local_rate
	for i in count:
		out[i] = 0.5 * sin(TAU * _test_phase)
		_test_phase = fmod(_test_phase + step, 1.0)
	return out


## The disguised test tone: keeps the bus generator full (real mix rate);
## the mix plays it through the pitch shift into the capture.
func _feed_tone_player() -> void:
	var count := _tone_playback.get_frames_available()
	if count <= 0:
		return
	var rate := AudioServer.get_mix_rate()
	var frames := PackedVector2Array()
	frames.resize(count)
	for i in count:
		var s := 0.5 * sin(TAU * _test_phase)
		frames[i] = Vector2(s, s)
		_test_phase = fmod(_test_phase + _test_tone_hz / rate, 1.0)
	_tone_playback.push_buffer(frames)


static func _encode_pcm(samples: PackedFloat32Array) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	return bytes


# =======================================================================
# Relay (host) and receiving
# =======================================================================

## Runs on the host only. call_local so the host's own outgoing audio takes
## the same path (see CLAUDE.md §5 on the call_local gotcha).
@rpc("any_peer", "call_local", "unreliable")
func _rpc_voice_up(target_peer_id: int, seq: int, pcm: PackedByteArray) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	# Anonymous mode: the sender only knows the anonymous id of its partner,
	# and the partner must only learn the sender's.
	var target := CallManager.peer_of(target_peer_id)
	if pcm.size() > PACKET_SAMPLES * 2 or not CallManager.is_in_call_with(sender, target):
		_stats["relay_rejected"] += 1
		return
	_stats["relayed"] += 1
	_rpc_voice_down.rpc_id(target, CallManager.wire_id(sender), seq, pcm)


@rpc("authority", "call_local", "unreliable")
func _rpc_voice_down(from_peer_id: int, seq: int, pcm: PackedByteArray) -> void:
	if from_peer_id != _remote_peer_id or _playback == null:
		return
	# Unreliable = unordered: drop late packets rather than play them out of
	# order, but treat a big backwards jump as a new stream (MAX_REORDER_GAP).
	if seq <= _rx_last_seq and _rx_last_seq - seq < MAX_REORDER_GAP:
		_stats["rx_late"] += 1
		return
	_rx_last_seq = seq
	_rx_last_ms = Time.get_ticks_msec()
	_stats["rx_packets"] += 1
	if not _connected:
		_connected = true
		_log("premier paquet audio recu de %d — voix connectee" % from_peer_id)
		voice_connected.emit(from_peer_id)

	var count := pcm.size() / 2
	var frames := PackedVector2Array()
	frames.resize(count)
	var square_sum := 0.0
	for i in count:
		var s := pcm.decode_s16(i * 2) / 32767.0
		frames[i] = Vector2(s, s)
		square_sum += s * s
		if (s >= 0.0) != (_rx_prev_sample >= 0.0):
			_stats["rx_zero_crossings"] += 1
		_rx_prev_sample = s
	_stats["rx_samples"] += count
	if square_sum > 0.0:
		_rx_sound_ms = _rx_last_ms
	_mark_speaking(from_peer_id, square_sum, count)

	if _playback.get_frames_available() >= count:
		_playback.push_buffer(frames)
	else:
		_stats["rx_playback_full"] += 1


# =======================================================================
# Hall voice (see the header)
# =======================================================================

## house.gd: true while the local player stands in the hall.
func set_hall_active(on: bool) -> void:
	if on == _hall_active:
		return
	_hall_active = on
	_hall_hang = 0
	_log("voix du hall %s" % ("ouverte" if on else "fermee"))
	if not on:
		for entry in _hall_rx.values():
			if is_instance_valid(entry["player"]):
				entry["player"].queue_free()
		_hall_rx.clear()
	_update_capture()


func is_hall_active() -> bool:
	return _hall_active


## Hall counters (tests); each speaker's "tone_hz" is only meaningful in
## test mode (their --voice-test-tone, as heard here).
func get_hall_stats() -> Dictionary:
	var out := {"tx": _hall_stats["tx"], "relayed": _hall_stats["relayed"], "rejected": _hall_stats["rejected"], "peers": {}}
	for peer_id in _hall_stats["peers"]:
		var p: Dictionary = _hall_stats["peers"][peer_id]
		var hz: float = 0.0 if p["samples"] == 0 else p["zc"] / 2.0 / (p["samples"] / float(WIRE_RATE))
		out["peers"][peer_id] = {"rx": p["rx"], "tone_hz": hz}
	return out


## Some sound in this packet (or just after some): send it.
func _hall_gate(chunk: PackedFloat32Array) -> bool:
	var sum := 0.0
	for v in chunk:
		sum += v * v
	if sqrt(sum / maxf(chunk.size(), 1.0)) >= HALL_GATE_RMS:
		_hall_hang = HALL_GATE_HANG
		return true
	if _hall_hang > 0:
		_hall_hang -= 1
		return true
	return false


func _house() -> Node:
	return get_tree().get_first_node_in_group("house")


## Host: from a player in the hall, to every other player in the hall.
@rpc("any_peer", "call_local", "unreliable")
func _rpc_hall_up(seq: int, pcm: PackedByteArray) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var house := _house()
	if house == null or pcm.size() > PACKET_SAMPLES * 2 or house.peer_zone(sender) != house.HALL_ZONE:
		_hall_stats["rejected"] += 1
		return
	var peers := multiplayer.get_peers()
	for peer_id in NetworkManager.players:
		if peer_id == sender or house.peer_zone(peer_id) != house.HALL_ZONE:
			continue
		if peer_id != 1 and not peers.has(peer_id):
			continue
		_rpc_hall_down.rpc_id(peer_id, sender, seq, pcm)
		_hall_stats["relayed"] += 1


@rpc("authority", "call_local", "unreliable")
func _rpc_hall_down(from_peer_id: int, seq: int, pcm: PackedByteArray) -> void:
	if not _hall_active:
		return
	var entry := _hall_entry(from_peer_id)
	if entry.is_empty():
		return
	_receive(entry, _hall_stats["peers"], from_peer_id, seq, pcm)


## One packet of a line with several speakers (the hall, the radio): played,
## counted, its level returned.
func _receive(entry: Dictionary, stats: Dictionary, from_peer_id: int, seq: int, pcm: PackedByteArray) -> float:
	if seq <= entry["last_seq"] and entry["last_seq"] - seq < MAX_REORDER_GAP:
		return 0.0
	entry["last_seq"] = seq
	if not stats.has(from_peer_id):
		stats[from_peer_id] = {"rx": 0, "samples": 0, "zc": 0, "prev": 0.0}
	var st: Dictionary = stats[from_peer_id]
	st["rx"] += 1
	var count := pcm.size() / 2
	var frames := PackedVector2Array()
	frames.resize(count)
	var square_sum := 0.0
	for i in count:
		var v := pcm.decode_s16(i * 2) / 32767.0
		frames[i] = Vector2(v, v)
		square_sum += v * v
		if (v >= 0.0) != (st["prev"] >= 0.0):
			st["zc"] += 1
		st["prev"] = v
	st["samples"] += count
	_mark_speaking(from_peer_id, square_sum, count)
	var playback: AudioStreamGeneratorPlayback = entry["playback"]
	if playback and playback.get_frames_available() >= count:
		playback.push_buffer(frames)
	return sqrt(square_sum / maxf(count, 1.0))


## The speaker's positional player, on their rat ({} if they have none).
func _hall_entry(peer_id: int) -> Dictionary:
	var entry: Dictionary = _hall_rx.get(peer_id, {})
	if not entry.is_empty() and is_instance_valid(entry["player"]):
		return entry
	var house := _house()
	if house == null or house.avatars == null:
		return {}
	var rat: Node3D = house.avatars.avatars.get(peer_id)
	if rat == null:
		return {}
	var generator := AudioStreamGenerator.new()
	generator.mix_rate_mode = AudioStreamGenerator.MIX_RATE_CUSTOM
	generator.mix_rate = WIRE_RATE
	generator.buffer_length = PLAYBACK_BUFFER_SECONDS
	var player := AudioStreamPlayer3D.new()
	player.name = "HallVoice"
	player.stream = generator
	player.bus = HALL_BUS
	player.volume_db = VOICE_BOOST_DB
	player.max_db = VOICE_BOOST_DB + 9.0  # the 3D player caps at +3 dB by default; room for a player turned up to 200 %
	player.unit_size = HALL_UNIT_SIZE
	player.max_distance = HALL_MAX_DISTANCE
	player.position = Vector3(0, HALL_VOICE_HEIGHT, 0)
	rat.add_child(player)
	player.play()
	entry = {"player": player, "playback": player.get_stream_playback(), "last_seq": -1}
	_hall_rx[peer_id] = entry
	player.volume_db = VOICE_BOOST_DB + _peer_db(peer_id)
	return entry


# =======================================================================
# Radio line (see the header)
# =======================================================================

## Host: sender -> the id the others hear them under (0 = "somebody"), or -1:
## not on the air. Set by the mini-game, cleared by close_radio().
var radio_gate: Callable
## The level of what comes out of the radio now, 0..1 (level_meter.gd).
var radio_level := 0.0

var _radio_open := false
var _radio_on_air := false
var _radio_gated := false
var _radio_seq := 0
var _radio_rx: Dictionary = {}  # id -> {"player", "playback", "last_seq"}
var _radio_stats := {"tx": 0, "relayed": 0, "rejected": 0, "peers": {}}


func open_radio() -> void:
	_radio_open = true
	_radio_stats = {"tx": 0, "relayed": 0, "rejected": 0, "peers": {}}


func close_radio() -> void:
	_radio_open = false
	radio_gate = Callable()
	radio_level = 0.0
	set_radio_on_air(false)
	for entry in _radio_rx.values():
		entry["player"].queue_free()
	_radio_rx.clear()


## `gated`: only what is loud enough leaves (several microphones open).
func set_radio_on_air(on: bool, gated := false) -> void:
	_radio_gated = gated
	if on == _radio_on_air:
		return
	_radio_on_air = on
	_log("radio : micro %s" % ("ouvert" if on else "ferme"))
	_update_capture()


func is_on_air() -> bool:
	return _radio_on_air


## Counters (tests), like get_hall_stats().
func get_radio_stats() -> Dictionary:
	var out := {"tx": _radio_stats["tx"], "relayed": _radio_stats["relayed"], "rejected": _radio_stats["rejected"], "peers": {}}
	for id in _radio_stats["peers"]:
		var p: Dictionary = _radio_stats["peers"][id]
		out["peers"][id] = {"rx": p["rx"], "tone_hz": 0.0 if p["samples"] == 0 else p["zc"] / 2.0 / (p["samples"] / float(WIRE_RATE))}
	return out


@rpc("any_peer", "call_local", "unreliable")
func _rpc_radio_up(seq: int, pcm: PackedByteArray) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender == 0:
		sender = 1
	var heard_as: int = radio_gate.call(sender) if radio_gate.is_valid() else -1
	if heard_as == -1 or pcm.size() > PACKET_SAMPLES * 2 or not NetworkManager.players.has(sender):
		_radio_stats["rejected"] += 1
		return
	var peers := multiplayer.get_peers()
	for peer_id in NetworkManager.players:
		if peer_id != sender and (peer_id == 1 or peers.has(peer_id)):
			_rpc_radio_down.rpc_id(peer_id, heard_as, seq, pcm)
			_radio_stats["relayed"] += 1


@rpc("authority", "call_local", "unreliable")
func _rpc_radio_down(id: int, seq: int, pcm: PackedByteArray) -> void:
	if not _radio_open:
		return
	if not _radio_rx.has(id):
		var generator := AudioStreamGenerator.new()
		generator.mix_rate_mode = AudioStreamGenerator.MIX_RATE_CUSTOM
		generator.mix_rate = WIRE_RATE
		generator.buffer_length = PLAYBACK_BUFFER_SECONDS
		var player := AudioStreamPlayer.new()
		player.stream = generator
		player.bus = HALL_BUS
		player.volume_db = VOICE_BOOST_DB + (_peer_db(id) if id > 0 else 0.0)
		add_child(player)
		player.play()
		_radio_rx[id] = {"player": player, "playback": player.get_stream_playback(), "last_seq": -1}
	radio_level = maxf(_receive(_radio_rx[id], _radio_stats["peers"], id, seq, pcm), radio_level * 0.7)


# =======================================================================
# Per-player volume (my own mix)
# =======================================================================

var _peer_volumes: Dictionary = {}  # name -> factor
var _peer_volumes_loaded := false
## Tests point this elsewhere.
var peer_volumes_path := "user://settings.cfg"


func _volume_key(peer_id: int) -> String:
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	var player_name := str(info.get("name", ""))
	return player_name.to_utf8_buffer().hex_encode() if not player_name.is_empty() else ""


func _load_peer_volumes() -> void:
	if _peer_volumes_loaded:
		return
	_peer_volumes_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(peer_volumes_path) == OK and cfg.has_section(PEER_VOLUME_SECTION):
		for key in cfg.get_section_keys(PEER_VOLUME_SECTION):
			_peer_volumes[key] = clampf(float(cfg.get_value(PEER_VOLUME_SECTION, key, 1.0)), 0.0, PEER_VOLUME_MAX)


## `peer_id`'s voice volume for me (1.0 = normal).
func get_peer_volume(peer_id: int) -> float:
	_load_peer_volumes()
	return float(_peer_volumes.get(_volume_key(peer_id), 1.0))


func set_peer_volume(peer_id: int, factor: float) -> void:
	var key := _volume_key(peer_id)
	if key.is_empty():
		return
	_load_peer_volumes()
	_peer_volumes[key] = clampf(factor, 0.0, PEER_VOLUME_MAX)
	var cfg := ConfigFile.new()
	cfg.load(peer_volumes_path)  # keep the other sections
	cfg.set_value(PEER_VOLUME_SECTION, key, _peer_volumes[key])
	cfg.save(peer_volumes_path)
	_apply_peer_volumes()
	peer_volumes_changed.emit()


func _peer_db(peer_id: int) -> float:
	if CallManager.is_anon_id(peer_id):
		return 0.0
	var f := get_peer_volume(peer_id)
	return linear_to_db(f) if f > 0.001 else -80.0


## Current volumes on the phone line and the hall voices.
func _apply_peer_volumes() -> void:
	if _playback_player:
		_playback_player.volume_db = VOICE_BOOST_DB + (_peer_db(_remote_peer_id) if _remote_peer_id != -1 else 0.0)
	for peer_id in _hall_rx:
		var p: AudioStreamPlayer3D = _hall_rx[peer_id]["player"]
		if is_instance_valid(p):
			p.volume_db = VOICE_BOOST_DB + _peer_db(peer_id)


## The player's volume_db as applied now (tests): phone or hall.
func applied_db(peer_id: int, hall := false) -> float:
	if hall:
		return _hall_rx[peer_id]["player"].volume_db if _hall_rx.has(peer_id) else NAN
	return _playback_player.volume_db if _remote_peer_id == peer_id else NAN


# =======================================================================
# Diagnostics (DEBUG)
# =======================================================================

func _reset_stats() -> void:
	for key in ["tx_packets", "rx_packets", "rx_late", "rx_playback_full", "rx_samples", "rx_zero_crossings"]:
		_stats[key] = 0
	_rx_prev_sample = 0.0
	_stats_at_last_log = _stats.duplicate()
	_stats_logged_at_ms = Time.get_ticks_msec()


func _measured_tone_hz() -> float:
	if _stats["rx_samples"] == 0:
		return 0.0
	return _stats["rx_zero_crossings"] / 2.0 / (_stats["rx_samples"] / float(WIRE_RATE))


func _log_stats_if_due() -> void:
	var now := Time.get_ticks_msec()
	if now - _stats_logged_at_ms < STATS_INTERVAL_MS:
		return
	_stats_logged_at_ms = now
	if _stats == _stats_at_last_log:
		return  # nothing moved this second
	var delta := {}
	for key in ["tx_packets", "rx_packets", "relayed"]:
		delta[key] = _stats[key] - _stats_at_last_log.get(key, 0)
	_log("audio (avec %d) : +%d tx, +%d rx, +%d relayes/s — %s" % [
		_remote_peer_id, delta["tx_packets"], delta["rx_packets"], delta["relayed"], _format_stats(_stats)])
	_stats_at_last_log = _stats.duplicate()


func _format_stats(s: Dictionary) -> String:
	var text := "total tx %d, rx %d, en retard %d, lecture pleine %d, relayes %d, rejetes %d" % [
		s["tx_packets"], s["rx_packets"], s["rx_late"], s["rx_playback_full"], s["relayed"], s["relay_rejected"]]
	if _test_tone_hz > 0.0:
		text += ", tonalite recue %.1f Hz" % _measured_tone_hz()
	return text


func _log(msg: String) -> void:
	if DEBUG:
		print("[VoiceChannel %d] %s" % [multiplayer.get_unique_id(), msg])


# =======================================================================
# Streaming resampler: linear interpolation, with a one-pole low-pass in
# front when downsampling to limit aliasing. Keeps its fractional position
# and last sample between calls, so chunk boundaries don't click.
# =======================================================================

class Resampler:
	var _step: float  # input samples per output sample
	var _pos := 0.0  # next output position in input samples; [-1, 0) means "between _prev and input[0]"
	var _prev := 0.0
	var _lp := 0.0
	var _lp_a := 1.0  # 1.0 = filter disabled

	func _init(in_rate: float, out_rate: float) -> void:
		_step = in_rate / out_rate
		if in_rate > out_rate:
			_lp_a = 1.0 - exp(-TAU * 0.45 * out_rate / in_rate)

	func process(input: PackedFloat32Array) -> PackedFloat32Array:
		var out := PackedFloat32Array()
		var n := input.size()
		if n == 0:
			return out
		var filtered := PackedFloat32Array()
		filtered.resize(n)
		for i in n:
			_lp += _lp_a * (input[i] - _lp)
			filtered[i] = _lp
		while _pos < n - 1:
			var idx := floori(_pos)
			var s0: float = _prev if idx < 0 else filtered[idx]
			out.append(lerpf(s0, filtered[idx + 1], _pos - idx))
			_pos += _step
		_pos -= n
		_prev = filtered[n - 1]
		return out
