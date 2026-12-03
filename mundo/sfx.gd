extends RefCounted
## Efectos de sonido en el espacio para jefes, enemigos, hechizos y estados (rayo, fuego, veneno...).
## Los sonidos salen de mundo/sonidos (generar_sonidos.py) y de las grabaciones de boss_computo/sonidos.
## Uso:  const SFX := preload("res://mundo/sfx.gd")
##       SFX.tocar(self, &"rayo", global_position)
## Cada llamada crea una voz que se libera sola al terminar.

const BANCO := {
	&"rayo": preload("res://mundo/sonidos/rayo.wav"),
	&"chispa": preload("res://mundo/sonidos/chispa.wav"),
	&"trueno": preload("res://boss_computo/sonidos/trueno.wav"),
	&"fuego": preload("res://mundo/sonidos/fuego.wav"),
	&"explosion": preload("res://mundo/sonidos/explosion.wav"),
	&"veneno": preload("res://mundo/sonidos/veneno.wav"),
	&"chapoteo": preload("res://mundo/sonidos/chapoteo.wav"),
	&"golpe": preload("res://mundo/sonidos/golpe.wav"),
	&"pisoton": preload("res://boss_computo/sonidos/pisoton.wav"),
	&"zarpazo": preload("res://mundo/sonidos/zarpazo.wav"),
	&"corte": preload("res://boss_computo/sonidos/corte.wav"),
	&"latigo": preload("res://boss_computo/sonidos/latigo.wav"),
	&"disparo": preload("res://mundo/sonidos/disparo.wav"),
	&"carga": preload("res://mundo/sonidos/carga.wav"),
	&"pulso": preload("res://boss_computo/sonidos/pulso.wav"),
	&"aviso": preload("res://boss_computo/sonidos/aviso.wav"),
	&"rugido": preload("res://mundo/sonidos/rugido.wav"),
	&"grunido": preload("res://mundo/sonidos/grunido.wav"),
	&"muerte": preload("res://mundo/sonidos/muerte.wav"),
	&"papeles": preload("res://mundo/sonidos/papeles.wav"),
}
const VOLUMEN := {
	&"rayo": -3.0, &"trueno": -6.0, &"chispa": -10.0, &"fuego": -6.0, &"explosion": -4.0,
	&"veneno": -8.0, &"chapoteo": -8.0, &"golpe": -6.0, &"pisoton": -6.0, &"zarpazo": -9.0,
	&"corte": -9.0, &"latigo": -9.0, &"disparo": -11.0, &"carga": -10.0, &"pulso": -8.0,
	&"aviso": -14.0, &"rugido": -3.0, &"grunido": -8.0, &"muerte": -7.0, &"papeles": -10.0,
}
const MAX_VOCES := 16
## Una lluvia de rayos o una ráfaga de libros pide el mismo sonido varias veces en un fotograma.
const SEPARACION_MS := 70

static var _ultimo := {}
static var _voces := 0


static func tocar(desde: Node, tipo: StringName, punto: Vector3, volumen := 0.0, tono := 1.0) -> void:
	if desde == null or not is_instance_valid(desde) or not desde.is_inside_tree() or not BANCO.has(tipo):
		return
	var ahora := Time.get_ticks_msec()
	if ahora - int(_ultimo.get(tipo, -100000)) < SEPARACION_MS or _voces >= MAX_VOCES:
		return
	_ultimo[tipo] = ahora
	var tree := desde.get_tree()
	var raiz: Node = tree.current_scene if tree.current_scene else tree.root
	var voz := AudioStreamPlayer3D.new()
	voz.stream = BANCO[tipo]
	voz.unit_size = 16.0
	voz.max_distance = 90.0
	voz.volume_db = float(VOLUMEN.get(tipo, -8.0)) + volumen
	voz.pitch_scale = tono * randf_range(0.94, 1.06)
	voz.process_mode = Node.PROCESS_MODE_PAUSABLE
	raiz.add_child(voz)
	voz.global_position = punto
	_voces += 1
	voz.tree_exiting.connect(_soltar)
	voz.finished.connect(voz.queue_free)
	voz.play()


## Igual que tocar() pero en la posición de un nodo 3D.
static func en(nodo: Node3D, tipo: StringName, volumen := 0.0, tono := 1.0) -> void:
	if nodo and is_instance_valid(nodo) and nodo.is_inside_tree():
		tocar(nodo, tipo, nodo.global_position, volumen, tono)


static func _soltar() -> void:
	_voces = maxi(_voces - 1, 0)
