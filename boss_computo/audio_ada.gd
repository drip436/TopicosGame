extends Node3D
## Tres voces de impacto y una reservada para los avisos de suelo.

const BANCO := {
	&"apagado": preload("res://boss_computo/sonidos/apagado.wav"),
	&"aviso": preload("res://boss_computo/sonidos/aviso.wav"),
	&"blindaje": preload("res://boss_computo/sonidos/blindaje.wav"),
	&"corte": preload("res://boss_computo/sonidos/corte.wav"),
	&"fractura": preload("res://boss_computo/sonidos/fractura.wav"),
	&"fuego": preload("res://boss_computo/sonidos/fuego.wav"),
	&"latigo": preload("res://boss_computo/sonidos/latigo.wav"),
	&"pisoton": preload("res://boss_computo/sonidos/pisoton.wav"),
	&"pulso": preload("res://boss_computo/sonidos/pulso.wav"),
	&"servo": preload("res://boss_computo/sonidos/servo.wav"),
	&"trueno": preload("res://boss_computo/sonidos/trueno.wav"),
}

var _voces: Array[AudioStreamPlayer3D] = []
var _siguiente := 0


func _ready() -> void:
	for i in 4:
		var voz := AudioStreamPlayer3D.new()
		voz.unit_size = 22.0
		voz.max_distance = 85.0
		voz.top_level = true
		add_child(voz)
		_voces.append(voz)


func silenciar() -> void:
	for voz in _voces:
		voz.stop()


func tocar(tipo: StringName, punto: Vector3) -> void:
	var muestra: AudioStream = BANCO[tipo]
	if tipo in [&"fractura", &"apagado"]:
		silenciar()
	# Una tormenta puede crear ocho círculos o cables en el mismo fotograma.
	for previa in _voces:
		if previa.playing and previa.stream == muestra and previa.get_playback_position() < 0.18:
			return
	var voz := _voces[3]
	if tipo != &"aviso":
		voz = _voces[_siguiente]
		for i in 3:
			var libre := _voces[(_siguiente + i) % 3]
			if not libre.playing:
				voz = libre
				break
		_siguiente = (_voces.find(voz) + 1) % 3
	voz.stop()
	voz.stream = muestra
	voz.global_position = punto
	voz.volume_db = -12.0 if tipo in [&"blindaje", &"aviso", &"servo"] else -8.0
	voz.max_db = voz.volume_db
	voz.pitch_scale = 1.0 if tipo == &"aviso" else randf_range(0.95, 1.05)
	voz.play()
