extends Node

const PASOS := [
	preload("res://jugador/sonidos/paso_1.wav"),
	preload("res://jugador/sonidos/paso_2.wav"),
	preload("res://jugador/sonidos/paso_3.wav"),
]
const CORTE := preload("res://jugador/sonidos/corte.wav")
const CONTACTO := preload("res://jugador/sonidos/contacto.wav")
const ESQUIVA := preload("res://jugador/sonidos/esquiva.wav")

const ARCO := preload("res://jugador/sonidos/arco.wav")
const GOLPE := preload("res://boss_computo/sonidos/pisoton.wav")
const MAGIA := preload("res://boss_computo/sonidos/pulso.wav")
const EFECTOS := {
	"arco": ARCO, "golpe": GOLPE, "sismico": preload("res://boss_computo/sonidos/trueno.wav"),
	"tajo": CORTE, "escudo": preload("res://boss_computo/sonidos/blindaje.wav"),
	"bola_fuego": preload("res://boss_computo/sonidos/fuego.wav"), "rayos": preload("res://mundo/sonidos/rayo.wav"),
	"flecha_mat": MAGIA, "lluvia": ARCO, "nova": MAGIA, "veneno": preload("res://mundo/sonidos/veneno.wav"),
}
const HERIDA := preload("res://mundo/sonidos/golpe.wav")
## Al caer en un estado alterado y, más bajo, en cada tick de daño continuo.
const ESTADOS := {
	"electrocutado": preload("res://mundo/sonidos/chispa.wav"), "quemadura": preload("res://mundo/sonidos/fuego.wav"),
	"veneno": preload("res://mundo/sonidos/veneno.wav"), "ameba": preload("res://mundo/sonidos/chapoteo.wav"),
	"atrapado": GOLPE,
}

var _habilidad := AudioStreamPlayer.new()
var _botas := AudioStreamPlayer.new()
var _hoja := AudioStreamPlayer.new()
var _impacto := AudioStreamPlayer.new()
var _ropa := AudioStreamPlayer.new()
var _cuerpo := AudioStreamPlayer.new()
var _estado := AudioStreamPlayer.new()
var _azar := RandomNumberGenerator.new()
var _distancia := 0.0
var _ultimo_paso := 0


func _ready() -> void:
	for canal in [_botas, _hoja, _impacto, _ropa, _habilidad, _cuerpo, _estado]:
		add_child(canal)


func pasos(distancia: float, corriendo: bool) -> void:
	if distancia <= 0.001:
		_distancia = 0.0
		return
	var zancada := 2.0 if corriendo else 1.55
	_distancia += distancia
	if _distancia < zancada:
		return
	_distancia = fmod(_distancia, zancada)
	_ultimo_paso = (_ultimo_paso + _azar.randi_range(1, PASOS.size() - 1)) % PASOS.size()
	_tocar(_botas, PASOS[_ultimo_paso], -9.0 if corriendo else -13.0)


func aterrizar() -> void:
	_tocar(_botas, PASOS[_azar.randi_range(0, PASOS.size() - 1)], -4.0, 0.8)


func esquivar() -> void:
	_tocar(_ropa, ESQUIVA, -7.0)


func corte(arma: String) -> void:
	var tono := 0.7 if arma == "mazo" else (1.22 if arma == "lanza" else 1.0)
	_tocar(_hoja, CORTE, -7.0, tono)


func contacto(arma: String) -> void:
	_tocar(_impacto, GOLPE if arma == "mazo" else CONTACTO, -6.0, 1.18 if arma == "lanza" else 1.0)


func habilidad(tipo: String) -> void:
	_tocar(_habilidad, EFECTOS[tipo], -9.0)


func herido(fuerte: bool) -> void:
	_tocar(_cuerpo, HERIDA, -4.0 if fuerte else -8.0, 0.85 if fuerte else 1.0)


func estado(efecto: String, tick := false) -> void:
	if not ESTADOS.has(efecto) or (tick and _estado.playing):
		return
	_tocar(_estado, ESTADOS[efecto], -16.0 if tick else -7.0, 1.15 if tick else 1.0)


func _tocar(canal: AudioStreamPlayer, sonido: AudioStream, volumen: float, tono := 1.0) -> void:
	canal.stream = sonido
	canal.pitch_scale = tono * _azar.randf_range(0.93, 1.07)
	canal.volume_db = volumen
	canal.play()
