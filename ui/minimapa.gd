extends Control
## Norte arriba. El radar sigue al jugador y el plano de pausa muestra todo el campus.

const TERRENO := preload("res://ui/cartografia_campus.gd")
const ICONOS := preload("res://ui/iconos_mapa.gd")
const COLORES := {
	"Lugares": Color("#d9e5d6"), "Jefes": Color("#ff9580"), "Pasos": Color("#d9c4ff"),
	"Hogueras": Color("#ffc15e"), "Comercio": Color("#9be5ac"), "Objetos": Color("#a6d9ef"),
	"Fragmentos": Color("#ffe185")
}
const ESQUINAS := ["Superior derecha", "Superior izquierda", "Inferior derecha", "Inferior izquierda"]
const ARCHIVO := "user://minimapa.cfg"
const BORDE := Color("#293330")
const ORO := Color("#e4ab51")

var player: Node3D
var ampliado := false
var esquina := 0
var _world: Node
var _lugares: Array = []
var _objetos: Array = []
var _limites := Rect2()
var _origen := Vector2.ZERO
var _escala := 1.0
var _reloj := 0.0
var _plano: Texture2D
var _mascara := Control.new()
var _contenido := Control.new()


func _ready() -> void:
	clip_contents = true
	process_priority = 10
	mouse_filter = MOUSE_FILTER_STOP if ampliado else MOUSE_FILTER_IGNORE
	if not ampliado:
		add_to_group("radar_del_campus")
		var cfg := ConfigFile.new()
		if cfg.load(ARCHIVO) == OK:
			esquina = clampi(int(cfg.get_value("hud", "esquina", 0)), 0, 3)
	_mascara.mouse_filter = MOUSE_FILTER_IGNORE
	_mascara.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	add_child(_mascara)
	_mascara.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_mascara.draw.connect(_dibujar_mascara)
	_contenido.mouse_filter = MOUSE_FILTER_IGNORE
	_contenido.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_mascara.add_child(_contenido)
	_contenido.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_contenido.draw.connect(_dibujar_plano)
	resized.connect(_mascara.queue_redraw)


func cambiar_esquina(indice: int) -> void:
	esquina = indice
	var cfg := ConfigFile.new()
	cfg.set_value("hud", "esquina", indice)
	cfg.save(ARCHIVO)


func _process(delta: float) -> void:
	if not is_instance_valid(player) or (not ampliado and (get_tree().paused or get_tree().has_meta("intro_activa") or player.get("is_dead"))):
		hide()
		return
	if not is_instance_valid(_world):
		_world = get_tree().get_first_node_in_group("campus_world")
		if not _world:
			hide()
			return
		_lugares = _world.map_landmarks()
		_limites = _world.BOUNDS
		_plano = TERRENO.textura(_world)
	show()
	if not ampliado:
		_colocar()
	_reloj -= delta
	if _reloj <= 0:
		_reloj = 0.4
		var vida := _world.get_parent().get_node_or_null("VidaDelCampus")
		_objetos = vida.map_landmarks() if vida else []
	_contenido.queue_redraw()


func _colocar() -> void:
	var pantalla := get_viewport_rect().size
	var lado := clampf(minf(pantalla.x,pantalla.y) * 0.26, 100, 212)
	size = Vector2(lado,lado)
	var x := pantalla.x - lado - 16 if esquina % 2 == 0 else 16.0
	# Reservas fijas para llave, barras, créditos y cruz de equipo.
	var margenes := [64.0, 158.0, 94.0, 190.0]
	var y := float(margenes[esquina])
	if esquina >= 2:
		y = pantalla.y - lado - y
	position = Vector2(x, clampf(y, 0, maxf(0, pantalla.y - lado)))


func _proyectar(p: Vector2) -> Vector2:
	return size * 0.5 + (p - _origen) * _escala


func _dibujar_mascara() -> void:
	if ampliado:
		_mascara.draw_rect(Rect2(Vector2.ZERO,size), BORDE)
	else:
		_mascara.draw_circle(size * 0.5, size.x * 0.5 - 8, BORDE, true, -1, true)


func _draw() -> void:
	if ampliado:
		return
	var centro := size * 0.5
	var radio := centro.x - 5
	draw_circle(centro, radio, BORDE, true, -1, true)
	for i in 5:
		var a := deg_to_rad(91.0 + i * 34)
		draw_arc(centro, radio + 1, a, a + deg_to_rad(31), 20, ORO, 4, true)


func _dibujar_plano() -> void:
	if not is_instance_valid(player) or not _plano:
		return
	var pos := Vector2(player.global_position.x, player.global_position.z)
	_origen = _limites.get_center() if ampliado else pos
	_escala = minf((size.x-14)/_limites.size.x,(size.y-14)/_limites.size.y) if ampliado else (size.x-16)/138.0
	_contenido.draw_texture_rect(_plano, Rect2(_proyectar(_limites.position),_limites.size*_escala), false)
	# Los símbolos interactivos quedan encima de los objetos menores.
	var fragmento_cercano := Vector2.INF
	for grupo in [_lugares, _objetos]:
		for punto in grupo:
			if punto[2] == "Lugares" or punto[2] == "Objetos":
				_marcador(punto, true)
	for grupo in [_lugares, _objetos]:
		for punto in grupo:
			if punto[2] == "Fragmentos" and not ampliado:
				var lugar: Vector2 = punto[0]
				if fragmento_cercano == Vector2.INF or lugar.distance_squared_to(pos) < fragmento_cercano.distance_squared_to(pos):
					fragmento_cercano = lugar
			elif punto[2] != "Lugares" and punto[2] != "Objetos":
				_marcador(punto, false)
	if fragmento_cercano.is_finite():
		_guiar_a_fragmento(fragmento_cercano - pos)
	var cara: Vector3 = player.get("_face_dir")
	var dir := Vector2(cara.x,cara.z).normalized()
	if dir == Vector2.ZERO:
		dir = Vector2.UP
	var p := _proyectar(pos)
	_contenido.draw_circle(p, 7, BORDE, true, -1, true)
	var flecha := PackedVector2Array([p+dir*11, p-dir*6+dir.orthogonal()*6, p-dir*3, p-dir*6-dir.orthogonal()*6])
	_contenido.draw_colored_polygon(flecha, Color.WHITE)
	flecha.append(flecha[0])
	_contenido.draw_polyline(flecha, BORDE, 1.5, true)
	var norte := Vector2(13,19) if ampliado else Vector2(size.x*0.5-5,24)
	_contenido.draw_string_outline(ThemeDB.fallback_font,norte,"N",HORIZONTAL_ALIGNMENT_LEFT,-1,13,3,BORDE)
	_contenido.draw_string(ThemeDB.fallback_font,norte,"N",HORIZONTAL_ALIGNMENT_LEFT,-1,13,Color.WHITE)


func _guiar_a_fragmento(desplazamiento: Vector2) -> void:
	var centro := size * 0.5
	var rumbo := desplazamiento.normalized()
	var distancia := desplazamiento.length()
	var punto := centro + rumbo * minf(distancia * _escala, centro.x - 27.0)
	if distancia >= 24.0:
		var punta := punto + rumbo * 17.0
		var base := punto + rumbo * 8.0
		var lado := rumbo.orthogonal() * 5.0
		var flecha := PackedVector2Array([punta, base + lado, base - lado])
		_contenido.draw_colored_polygon(flecha, COLORES["Fragmentos"])
		flecha.append(punta)
		_contenido.draw_polyline(flecha, BORDE, 1.5, true)
	var icono := ICONOS.textura("Fragmentos", COLORES["Fragmentos"])
	_contenido.draw_texture_rect(icono, Rect2(punto - Vector2(9, 9), Vector2(18, 18)), false)


func _marcador(punto: Array, menor: bool) -> void:
	var p := _proyectar(punto[0])
	var lado := 16.0 if ampliado else 20.0
	if menor:
		lado = 8 if ampliado else 11
	if not Rect2(Vector2.ZERO,size).grow(lado).has_point(p):
		return
	if not ampliado and p.distance_to(size*0.5) > size.x*0.5 - 8:
		return
	var tipo := String(punto[3] if punto.size() > 3 else punto[2])
	var icono := ICONOS.textura(tipo,COLORES[punto[2]])
	_contenido.draw_texture_rect(icono,Rect2(p-Vector2.ONE*lado*0.5,Vector2.ONE*lado),false)


func _get_tooltip(at_position: Vector2) -> String:
	if not ampliado:
		return ""
	var nombres := PackedStringArray()
	for puntos in [_lugares, _objetos]:
		for punto in puntos:
			if _proyectar(punto[0]).distance_squared_to(at_position) <= 81:
				var nombre := "%s · %s" % [punto[2], punto[1]]
				if not nombres.has(nombre):
					nombres.append(nombre)
	return "\n".join(nombres)
