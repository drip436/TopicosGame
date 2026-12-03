extends Node
## Sonido de fondo del campus: viento y un zumbido grave constantes, la lluvia que sigue a la
## tormenta del clima (scripts/weather.gd) y truenos lejanos un momento después de cada relámpago.
## Bajo techo la lluvia y el viento se apagan un poco. Lo crea weather.gd al arrancar.

const VIENTO := preload("res://mundo/sonidos/viento.wav")
const LLUVIA := preload("res://mundo/sonidos/lluvia.wav")
const ZUMBIDO := preload("res://mundo/sonidos/zumbido.wav")
const TRUENOS := [preload("res://mundo/sonidos/trueno_lejano_1.wav"), preload("res://mundo/sonidos/trueno_lejano_2.wav")]
const RAYO := preload("res://mundo/sonidos/rayo.wav")

const VOL_VIENTO := -17.0
const VOL_ZUMBIDO := -24.0
const VOL_LLUVIA := -12.0
const SILENCIO := -60.0

var clima: Node3D

var _viento := AudioStreamPlayer.new()
var _zumbido := AudioStreamPlayer.new()
var _lluvia := AudioStreamPlayer.new()
var _trueno := AudioStreamPlayer.new()
var _azar := RandomNumberGenerator.new()


func _ready() -> void:
	_azar.randomize()
	for canal in [_viento, _zumbido, _lluvia, _trueno]:
		add_child(canal)
	_bucle(_viento, VIENTO, VOL_VIENTO)
	_bucle(_zumbido, ZUMBIDO, VOL_ZUMBIDO)
	_bucle(_lluvia, LLUVIA, SILENCIO)
	if clima and clima.has_signal("lightning_struck"):
		clima.connect("lightning_struck", _relampago)


func _bucle(canal: AudioStreamPlayer, sonido: AudioStream, volumen: float) -> void:
	canal.stream = sonido
	canal.volume_db = volumen
	canal.play(_azar.randf_range(0.0, sonido.get_length() * 0.9))


func _process(delta: float) -> void:
	var cubierto := clima != null and bool(clima.get("_covered"))
	var lluvia := 0.0
	var gotas: GPUParticles3D = clima.get("rain") as GPUParticles3D if clima else null
	if gotas:
		lluvia = clampf(gotas.amount_ratio, 0.0, 1.0)
	# Llovizna casi muda; la tormenta fuerte llega al volumen completo.
	var objetivo := SILENCIO if lluvia < 0.02 else VOL_LLUVIA + linear_to_db(clampf(lluvia, 0.05, 1.0)) * 0.7
	if cubierto:
		objetivo -= 14.0
	var k := clampf(delta * 1.5, 0.0, 1.0)
	_lluvia.volume_db = lerpf(_lluvia.volume_db, objetivo, k)
	_viento.volume_db = lerpf(_viento.volume_db, VOL_VIENTO - (10.0 if cubierto else 0.0), k)


func _relampago(_direccion: Vector2) -> void:
	# El trueno llega después del destello, como si el rayo cayera lejos.
	await get_tree().create_timer(_azar.randf_range(0.4, 2.2)).timeout
	if not is_inside_tree():
		return
	var cerca := _azar.randf() < 0.3
	_trueno.stream = RAYO if cerca else TRUENOS[_azar.randi() % TRUENOS.size()]
	_trueno.volume_db = (-12.0 if cerca else -10.0) - (8.0 if clima and bool(clima.get("_covered")) else 0.0)
	_trueno.pitch_scale = _azar.randf_range(0.7, 0.95)
	_trueno.play()
