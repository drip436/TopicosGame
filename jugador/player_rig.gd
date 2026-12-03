extends Node3D
## Esqueleto y animaciones del jugador.
## El modelo (Modelo/modelo.glb) es una sola malla estática en pose T. Aquí:
##   1. Se crea un Skeleton3D con 17 huesos (cadera, columna, pecho, cuello, cabeza,
##      brazos, antebrazos, manos, muslos, espinillas y pies).
##   2. Se "pesa" cada vértice a sus huesos según la zona del cuerpo donde está
##      (con mezcla suave en codos, rodillas, hombros, cadera y cuello) y se arma
##      una malla con piel (skin) que se deforma con el esqueleto.
##   3. Cada cuadro se calcula la pose por capas: locomoción (quieto, caminar,
##      correr), acción (ataques y combos por arma, curar, hechizos, bloqueo,
##      disparar…) y cuerpo completo (rodada, aturdido, atrapado, muerte).
## Las armas y la armadura se pegan a los huesos con BoneAttachment3D.
##
## Convención de ángulos (grados), con el modelo mirando a -Z:
##   brazos  Vector3(adelante, giro, bajar)   bajar 0 = pose T, 80 = pegado al cuerpo
##   codo    flexión (+ dobla hacia adelante)
##   piernas x + adelante; rodilla y tobillo x
##   columna/pecho/cabeza x − se inclina hacia adelante; y gira; z ladea

const BONES := [
	["hips", "", Vector3(0, 0.92, 0)],
	["spine", "hips", Vector3(0, 1.04, 0)],
	["chest", "spine", Vector3(0, 1.2, 0)],
	["neck", "chest", Vector3(0, 1.39, 0)],
	["head", "neck", Vector3(0, 1.47, 0)],
	["arm_l", "chest", Vector3(-0.19, 1.3, 0)],
	["fore_l", "arm_l", Vector3(-0.47, 1.28, 0)],
	["hand_l", "fore_l", Vector3(-0.72, 1.27, 0)],
	["arm_r", "chest", Vector3(0.19, 1.3, 0)],
	["fore_r", "arm_r", Vector3(0.47, 1.28, 0)],
	["hand_r", "fore_r", Vector3(0.72, 1.27, 0)],
	["thigh_l", "hips", Vector3(-0.1, 0.88, 0)],
	["shin_l", "thigh_l", Vector3(-0.1, 0.48, 0)],
	["foot_l", "shin_l", Vector3(-0.1, 0.08, 0)],
	["thigh_r", "hips", Vector3(0.1, 0.88, 0)],
	["shin_r", "thigh_r", Vector3(0.1, 0.48, 0)],
	["foot_r", "shin_r", Vector3(0.1, 0.08, 0)],
]

## Modelo de Blender por clase (arte/blender/jugador.py): cuerpo realista con la ropa de
## la skin original y la armadura de la clase, ya pesado a estos mismos huesos.
const CLASS_MODEL := "res://modelos/jugador/jugador_%s.glb"

var skeleton: Skeleton3D
## true si se usa el modelo de Blender de la clase (la armadura ya viene puesta).
var has_outfit := false
var mesh_instance: MeshInstance3D
var roll_pivot: Node3D
var _idx := {}
var _cur := {}           # hueso -> Vector3 (grados) actual
var _hips_y := 0.0
var _hips_off := Vector3.ZERO
var _phase := 0.0
var _t := 0.0
var _attach := {}
var _held := {}          # objetos temporales en la mano (taza, lata)


# ======================================================================
#  Construcción
# ======================================================================

## Reemplaza el modelo estático por uno con esqueleto. `visual` es el nodo Visual
## del jugador y `model` la instancia del glb.
func build(visual: Node3D, model: Node3D, class_id := "", outfit_path := "") -> MeshInstance3D:
	name = "Rig"
	var src: MeshInstance3D = model.find_children("*", "MeshInstance3D", true, false)[0]
	# Transformación de la malla hasta el espacio de Visual
	var xf := Transform3D.IDENTITY
	var n: Node = src
	while n != visual and n != null:
		xf = (n as Node3D).transform * xf
		n = n.get_parent()
	roll_pivot = Node3D.new()
	roll_pivot.name = "PivoteRodada"
	roll_pivot.position = Vector3(0, 0.55, 0)
	visual.add_child(roll_pivot)
	skeleton = Skeleton3D.new()
	skeleton.name = "Esqueleto"
	skeleton.position = Vector3(0, -0.55, 0)
	roll_pivot.add_child(skeleton)
	for b in BONES:
		var i := skeleton.add_bone(b[0])
		_idx[b[0]] = i
		var parent_pos := Vector3.ZERO
		if b[1] != "":
			skeleton.set_bone_parent(i, _idx[b[1]])
			parent_pos = _bone_pos(b[1])
		skeleton.set_bone_rest(i, Transform3D(Basis.IDENTITY, (b[2] as Vector3) - parent_pos))
		_cur[b[0]] = Vector3.ZERO
	skeleton.reset_bone_poses()
	var outfit := outfit_path if outfit_path != "" else CLASS_MODEL % class_id
	if (class_id != "" or outfit_path != "") and ResourceLoader.exists(outfit):
		mesh_instance = _outfit_mesh(outfit)
		has_outfit = true
		_outfit_path = outfit
	else:
		mesh_instance = MeshInstance3D.new()
		mesh_instance.name = "CuerpoConPiel"
		mesh_instance.mesh = _skinned_mesh(src, xf)
		skeleton.add_child(mesh_instance)
		var skin := Skin.new()
		for b in BONES:
			skin.add_named_bind(b[0], Transform3D(Basis.IDENTITY, b[2]).affine_inverse())
		mesh_instance.skin = skin
		mesh_instance.skeleton = NodePath("..")
	model.queue_free()
	for b in BONES:
		var at := BoneAttachment3D.new()
		at.name = "En_" + b[0]
		at.bone_name = b[0]
		skeleton.add_child(at)
		_attach[b[0]] = at
	_apply_helmet()
	return mesh_instance


## Malla del modelo de Blender pasada a este esqueleto: los pesos van por nombre de
## hueso y las poses de enlace se rehacen con los reposos de BONES.
func _outfit_mesh(path: String) -> MeshInstance3D:
	var scene: Node3D = (load(path) as PackedScene).instantiate()
	var src: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
	var src_sk: Skeleton3D = scene.find_children("*", "Skeleton3D", true, false)[0]
	var mi := MeshInstance3D.new()
	mi.name = "CuerpoConArmadura"
	mi.mesh = src.mesh
	var old: Skin = src.skin
	var skin := Skin.new()
	for i in old.get_bind_count():
		var bn := String(old.get_bind_name(i))
		if bn == "" or not _idx.has(bn):
			var bi := old.get_bind_bone(i)
			bn = src_sk.get_bone_name(bi) if bi >= 0 and bi < src_sk.get_bone_count() else ""
		if not _idx.has(bn):
			bn = "hips"
		skin.add_named_bind(bn, Transform3D(Basis.IDENTITY, _bone_pos(bn)).affine_inverse())
	skeleton.add_child(mi)
	mi.skin = skin
	mi.skeleton = NodePath("..")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	scene.free()
	return mi


## Cambia el modelo (cuerpo + armadura) por otro glb con los mismos huesos: las
## armaduras del mercader. Las armas y objetos pegados a los huesos se quedan.
var _outfit_path := ""


func set_outfit(path: String) -> void:
	if path == _outfit_path or not ResourceLoader.exists(path) or skeleton == null:
		return
	var old := mesh_instance
	mesh_instance = _outfit_mesh(path)
	has_outfit = true
	_outfit_path = path
	if old and is_instance_valid(old):
		old.queue_free()
	_apply_helmet()
	_regrip()


# ======================================================================
#  Cascos (modelos/jugador/cascos/, arte/blender/cascos.py)
# ======================================================================

## Casco de cada modelo (nombre del glb sin extensión). Los modelos de clase
## ("jugador_<clase>") usan CLASS_HELMET; pon "" para dejarle su cabeza original.
const HELMETS := {
	"armadura_ignifuga": "corintio",
	"armadura_aislante": "celada",
	"armadura_antiveneno": "hazmat",
	"armadura_anclaje": "gran_yelmo",
	"armadura_rector": "rector",
}
const CLASS_HELMET := "caballero"
## Clases que NO llevan casco nuevo con la ropa de su clase (p. ej. si su modelo tiene
## capucha o pelo que quieres conservar).
const CLASS_NO_HELMET: Array[String] = []
const HELMET_PATH := "res://modelos/jugador/cascos/casco_%s.glb"
## Semiejes del casco alrededor del centro de la cabeza (x ancho, y alto, z fondo), los
## mismos de cascos.py (CAB): sirve para escalarlo a la cabeza del modelo.
const HELMET_HEAD := Vector3(0.096, 0.104, 0.11)
## Holgura del casco sobre la cabeza medida (1.0 = justo).
const HELMET_FIT := 1.0

var helmet: Node3D


## Pone el casco nuevo sobre la cabeza del modelo actual: mide la cabeza (vértices del
## hueso "head", sin contar cuernos ni adornos sueltos), ajusta el tamaño del casco y mete
## el casco viejo del modelo por dentro para que no atraviese el nuevo.
func _apply_helmet() -> void:
	if helmet and is_instance_valid(helmet):
		helmet.queue_free()
	helmet = null
	if mesh_instance == null or not _attach.has("head"):
		return
	var key := _outfit_path.get_file().get_basename()
	var id := String(HELMETS.get(key, ""))
	if id == "" and key.begins_with("jugador_"):
		id = "" if CLASS_NO_HELMET.has(key.trim_prefix("jugador_")) else CLASS_HELMET
	if id == "" or not ResourceLoader.exists(HELMET_PATH % id):
		return
	var head := _measure_head()
	if head.is_empty():
		return
	var c: Vector3 = head["center"]
	var half: Vector3 = head["half"]
	var sc := Vector3(half.x / HELMET_HEAD.x, half.y / HELMET_HEAD.y, half.z / HELMET_HEAD.z) * HELMET_FIT
	# Escala casi uniforme (que no se deforme el casco)
	var avg := (sc.x + sc.y + sc.z) / 3.0
	sc = Vector3(clampf(sc.x, avg * 0.9, avg * 1.1), clampf(sc.y, avg * 0.9, avg * 1.1), clampf(sc.z, avg * 0.9, avg * 1.1))
	_tuck_head(c, Vector3(HELMET_HEAD.x * sc.x, HELMET_HEAD.y * sc.y, HELMET_HEAD.z * sc.z) * 0.9)
	helmet = (load(HELMET_PATH % id) as PackedScene).instantiate()
	helmet.name = "Casco"
	_attach["head"].add_child(helmet)
	helmet.transform = Transform3D(Basis.from_scale(sc), c - _bone_pos("head"))
	for mi in helmet.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	print("Rig: casco '%s' en %s (escala %.2f)" % [id, key, avg])


## Centro y semiejes de la cabeza del modelo (percentiles 6–94 %, así los cuernos o las
## plumas del casco viejo no la agrandan).
func _measure_head() -> Dictionary:
	var idx := _head_indices()
	var xs: Array[float] = []
	var ys: Array[float] = []
	var zs: Array[float] = []
	for si: int in idx.keys():
		var verts: PackedVector3Array = mesh_instance.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
		for vi: int in idx[si]:
			xs.append(verts[vi].x)
			ys.append(verts[vi].y)
			zs.append(verts[vi].z)
	if xs.size() < 30:
		return {}
	xs.sort()
	ys.sort()
	zs.sort()
	var a := int(xs.size() * 0.06)
	var b := int(xs.size() * 0.94)
	var mn := Vector3(xs[a], ys[a], zs[a])
	var mx := Vector3(xs[b], ys[b], zs[b])
	return {"center": (mn + mx) * 0.5, "half": (mx - mn) * 0.5}


## Mete los vértices de la cabeza que sobresalgan dentro del elipsoide (centro, semiejes):
## el casco viejo (y sus cuernos) queda escondido dentro del nuevo.
func _tuck_head(center: Vector3, half: Vector3) -> void:
	var mesh := mesh_instance.mesh as ArrayMesh
	if mesh == null:
		return
	var idx := _head_indices()
	var out := ArrayMesh.new()
	for si in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(si)
		if idx.has(si):
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for vi: int in idx[si]:
				var d := (verts[vi] - center) / half
				if d.length() > 1.0:
					verts[vi] = center + d.normalized() * half
			arr[Mesh.ARRAY_VERTEX] = verts
		var flags: int = mesh.surface_get_format(si) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(si), arr, [], {}, flags)
		out.surface_set_material(si, mesh.surface_get_material(si))
		out.surface_set_name(si, mesh.surface_get_name(si))
	mesh_instance.mesh = out


## Índices de los vértices pesados al hueso "head" (peso > 0.5): superficie -> índices.
func _head_indices() -> Dictionary:
	var res := {}
	var mesh := mesh_instance.mesh
	var skin: Skin = mesh_instance.skin
	if mesh == null or skin == null:
		return res
	var ids := {}
	for i in skin.get_bind_count():
		if String(skin.get_bind_name(i)) == "head":
			ids[i] = true
	for si in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(si)
		if arr[Mesh.ARRAY_BONES] == null or arr[Mesh.ARRAY_WEIGHTS] == null:
			continue
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var wts: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var per := bones.size() / maxi(verts.size(), 1)
		if per < 1:
			continue
		var lista := PackedInt32Array()
		for vi in verts.size():
			var w := 0.0
			for k in per:
				if ids.has(bones[vi * per + k]):
					w += wts[vi * per + k]
			if w > 0.5:
				lista.append(vi)
		if not lista.is_empty():
			res[si] = lista
	return res


## Cambia un material del modelo de Blender por nombre (p. ej. "ribete" toma el color
## de la armadura de resistencia equipada).
func override_material(mat_name: String, mat: Material) -> void:
	if not has_outfit or mesh_instance == null:
		return
	for si in mesh_instance.mesh.get_surface_count():
		var m := mesh_instance.mesh.surface_get_material(si)
		if m and m.resource_name == mat_name:
			mesh_instance.set_surface_override_material(si, mat)


func _bone_pos(n: String) -> Vector3:
	for b in BONES:
		if b[0] == n:
			return b[2]
	return Vector3.ZERO


## Copia la malla horneando su transformación y agrega huesos y pesos por vértice.
func _skinned_mesh(src: MeshInstance3D, xf: Transform3D) -> ArrayMesh:
	var out := ArrayMesh.new()
	var mesh := src.mesh
	for s in mesh.get_surface_count():
		var arr: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var bones := PackedInt32Array()
		var weights := PackedFloat32Array()
		bones.resize(verts.size() * 4)
		weights.resize(verts.size() * 4)
		var nb := xf.basis.inverse().transposed()
		for i in verts.size():
			var p := xf * verts[i]
			verts[i] = p
			if norms.size() > i:
				norms[i] = (nb * norms[i]).normalized()
			var w := _weights_for(p)
			var k := 0
			for bn in w.keys():
				if k >= 4:
					break
				bones[i * 4 + k] = _idx[bn]
				weights[i * 4 + k] = w[bn]
				k += 1
		arr[Mesh.ARRAY_VERTEX] = verts
		if norms.size() > 0:
			arr[Mesh.ARRAY_NORMAL] = norms
		arr[Mesh.ARRAY_TANGENT] = null
		arr[Mesh.ARRAY_BONES] = bones
		arr[Mesh.ARRAY_WEIGHTS] = weights
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(s, mesh.surface_get_material(s) if mesh.surface_get_material(s) else src.get_active_material(s))
	return out


## Mezcla suave entre dos huesos alrededor de un corte (ancho `w`).
static func _blend(v: float, cut: float, w: float, a: String, b: String) -> Dictionary:
	var t := clampf((v - (cut - w)) / (2.0 * w), 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	if t <= 0.0:
		return {a: 1.0}
	if t >= 1.0:
		return {b: 1.0}
	return {a: 1.0 - t, b: t}


## Huesos y pesos de un vértice según su posición (pose T, mirando a -Z).
func _weights_for(p: Vector3) -> Dictionary:
	var ax := absf(p.x)
	var side := "r" if p.x > 0.0 else "l"
	# Brazos (horizontales, a la altura de los hombros)
	if ax > 0.17 and p.y > 1.08:
		if ax < 0.24:
			var w := _blend(ax, 0.205, 0.035, "chest", "arm_" + side)
			return w
		if ax < 0.6:
			return _blend(ax, 0.47, 0.05, "arm_" + side, "fore_" + side)
		return _blend(ax, 0.715, 0.03, "fore_" + side, "hand_" + side)
	# Cabeza y cuello
	if p.y > 1.36:
		return _blend(p.y, 1.45, 0.04, "neck", "head") if p.y < 1.5 else {"head": 1.0}
	if p.y > 1.12:
		return _blend(p.y, 1.36, 0.03, "chest", "neck") if p.y > 1.33 else _blend(p.y, 1.12, 0.05, "spine", "chest")
	if p.y > 0.93:
		return _blend(p.y, 0.99, 0.05, "hips", "spine")
	# Piernas
	if p.y > 0.8 and ax < 0.05:
		return {"hips": 1.0}
	if p.y > 0.82:
		return _blend(p.y, 0.86, 0.05, "thigh_" + side, "hips")
	if p.y > 0.12:
		return _blend(p.y, 0.48, 0.05, "shin_" + side, "thigh_" + side)
	return _blend(p.y, 0.1, 0.03, "foot_" + side, "shin_" + side)


## Pega un nodo (arma, pieza de armadura) al hueso más cercano a su posición,
## conservando cómo se ve en la pose de reposo.
func attach_by_position(node: Node3D, bone := "") -> void:
	if bone == "":
		var w := _weights_for(node.position)
		var best := 0.0
		for bn in w.keys():
			if float(w[bn]) > best:
				best = w[bn]
				bone = bn
	var at: BoneAttachment3D = _attach[bone]
	# El espacio del esqueleto coincide con el de Visual (pivote +0.55, esqueleto −0.55)
	var rest := Transform3D(Basis.IDENTITY, _bone_pos(bone))
	var local := rest.affine_inverse() * node.transform
	node.get_parent().remove_child(node)
	at.add_child(node)
	node.transform = local


## Pega un arma a una mano u otro hueso y la orienta para que, en la pose
## `ref_pose`, su eje `axis` (en el espacio del arma) apunte hacia `world_dir`.
## `up_hint` fija hacia dónde mira la cara del arma (filo, cara del escudo…).
func attach_weapon(node: Node3D, bone: String, axis: Vector3, world_dir: Vector3, ref_pose: Dictionary, offset := Vector3.ZERO, face_axis := Vector3.ZERO, face_dir := Vector3.ZERO) -> void:
	var hb := _global_basis(ref_pose, bone)
	# Rotación (en espacio de Visual) que lleva el eje del arma a la dirección pedida
	var q := Quaternion(axis.normalized(), world_dir.normalized())
	var want := Basis(q)
	if face_axis != Vector3.ZERO:
		# Gira alrededor del eje para que la cara apunte lo más posible a face_dir
		var cur_face := want * face_axis.normalized()
		var d := world_dir.normalized()
		var fd := (face_dir - d * face_dir.dot(d)).normalized()
		var cf := (cur_face - d * cur_face.dot(d)).normalized()
		if fd.length() > 0.01 and cf.length() > 0.01:
			var ang := cf.signed_angle_to(fd, d)
			want = Basis(d, ang) * want
	node.get_parent().remove_child(node)
	_attach[bone].add_child(node)
	node.transform = Transform3D(hb.inverse() * want, offset)


## Pone un arma EMPUÑADA: el mango atraviesa el puño como en la vida real (de lado a lado
## de la mano, perpendicular a los dedos) y la hoja sale por el lado del pulgar.
## Se define en el espacio de la mano (en pose T: dedos hacia ±X, pulgar hacia −Z,
## palma hacia −Y), así que el agarre es el mismo en cualquier animación.
##   blade_axis  eje del arma hacia la punta (en el espacio del modelo del arma)
##   flat_axis   normal de la cara plana de la hoja (el filo queda hacia los nudillos)
##   tilt_deg    cuánto se inclina la hoja desde el pulgar hacia los dedos (muñeca)
##   offset      dónde queda el centro del mango respecto a la muñeca. Por defecto se
##               calcula del modelo: el centro del puño (los vértices de esa mano), así el
##               mango pasa por la mano de verdad con cualquier modelo o armadura.
func grip_weapon(node: Node3D, bone: String, blade_axis: Vector3, flat_axis: Vector3, tilt_deg := 30.0, offset := Vector3.INF) -> void:
	var side := -1.0 if bone.ends_with("_l") else 1.0
	var t := deg_to_rad(tilt_deg)
	var blade := Vector3(side * sin(t), 0.0, -cos(t)).normalized()
	var flat := Vector3(0, 1, 0)
	var a := blade_axis.normalized()
	var b := (flat_axis - a * flat_axis.dot(a)).normalized()
	var src := Basis(a, b, a.cross(b))
	var dst := Basis(blade, flat, blade.cross(flat))
	if node.get_parent() != _attach[bone]:
		if node.get_parent():
			node.get_parent().remove_child(node)
		_attach[bone].add_child(node)
	if offset == Vector3.INF:
		offset = hand_center(bone) + GRIP_NUDGE * Vector3(side, 1, 1)
	else:
		offset = Vector3(offset.x * side, offset.y, offset.z)
	node.transform = Transform3D(dst * src.inverse(), offset)
	_grips[node] = [bone, blade_axis, flat_axis, tilt_deg]


## Ajuste fino del agarre (metros, en la mano derecha; la izquierda se refleja):
## x hacia los dedos, y hacia el dorso, z hacia atrás (el pulgar está en −z).
const GRIP_NUDGE := Vector3(0.0, 0.0, 0.0)

var _grips := {}          # arma empuñada -> [hueso, ejes, inclinación] (para rehacerlo)
var _hand_cache := {}


## Centro del puño en el espacio del hueso de la mano: centro de la caja de los vértices
## pesados a esa mano en el modelo actual. Si no se puede medir, la palma por defecto.
func hand_center(bone: String) -> Vector3:
	if _hand_cache.has(bone):
		return _hand_cache[bone]
	var side := -1.0 if bone.ends_with("_l") else 1.0
	var fallback := Vector3(0.075 * side, -0.012, 0.0)
	var res := fallback
	if mesh_instance and mesh_instance.mesh and mesh_instance.skin:
		var skin: Skin = mesh_instance.skin
		var ids := {}
		for i in skin.get_bind_count():
			if String(skin.get_bind_name(i)) == bone:
				ids[i] = true
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		var n := 0
		var bp := _bone_pos(bone)
		for si in mesh_instance.mesh.get_surface_count():
			var arr: Array = mesh_instance.mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			if arr[Mesh.ARRAY_BONES] == null or arr[Mesh.ARRAY_WEIGHTS] == null:
				continue
			var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
			var wts: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
			var per := bones.size() / maxi(verts.size(), 1)
			if per < 1:
				continue
			for vi in verts.size():
				var w := 0.0
				for k in per:
					if ids.has(bones[vi * per + k]):
						w += wts[vi * per + k]
				# Solo la mano (no la muñeca mezclada con el antebrazo)
				if w > 0.6 and (verts[vi].x - bp.x) * side > -0.02:
					lo = lo.min(verts[vi])
					hi = hi.max(verts[vi])
					n += 1
		if n >= 8:
			var c := (lo + hi) * 0.5 - bp
			# Si el puño medido es absurdo (modelo raro), se queda la palma por defecto
			if c.length() < 0.2:
				res = c
	_hand_cache[bone] = res
	print("Rig: centro del puño %s = %s" % [bone, res])
	return res


## Tras cambiar de modelo (armadura), vuelve a centrar las armas en el puño.
func _regrip() -> void:
	_hand_cache.clear()
	for node in _grips.keys():
		if not is_instance_valid(node):
			_grips.erase(node)
			continue
		var g: Array = _grips[node]
		grip_weapon(node, g[0], g[1], g[2], g[3])


## Base global de un hueso en una pose dada (cinemática directa; los reposos no rotan).
func _global_basis(d: Dictionary, bone: String) -> Basis:
	var conv := pose(_merge(_merge({}, RELAX), d))
	var chain: Array = []
	var n := bone
	while n != "":
		chain.push_front(n)
		var parent := ""
		for b in BONES:
			if b[0] == n:
				parent = b[1]
		n = parent
	var basis := Basis.IDENTITY
	for c in chain:
		var e: Vector3 = conv.get(c, Vector3.ZERO)
		basis = basis * Basis.from_euler(Vector3(deg_to_rad(e.x), deg_to_rad(e.y), deg_to_rad(e.z)))
	return basis


func attachment(bone: String) -> BoneAttachment3D:
	return _attach.get(bone)


# ======================================================================
#  Poses
# ======================================================================

## Convierte una pose en grados "intuitivos" a rotaciones por hueso.
static func pose(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d.keys():
		var v: Vector3 = d[k]
		match k:
			"arm_r":
				out[k] = Vector3(v.x, v.y, -v.z)
			"arm_l":
				out[k] = Vector3(v.x, -v.y, v.z)
			"fore_r":
				out[k] = Vector3(0, v.x, 0)
			"fore_l":
				out[k] = Vector3(0, -v.x, 0)
			"hand_r":
				out[k] = Vector3(v.x, v.y, -v.z)
			"hand_l":
				out[k] = Vector3(v.x, -v.y, v.z)
			_:
				out[k] = v
	return out


const RELAX := {"arm_l": Vector3(0, 0, 78), "arm_r": Vector3(0, 0, 78), "fore_l": Vector3(14, 0, 0), "fore_r": Vector3(14, 0, 0)}
## Mano derecha lista con el arma al frente.
const READY := {"arm_r": Vector3(25, 0, 68), "fore_r": Vector3(70, 0, 0), "hand_r": Vector3(0, 0, -10),
	"arm_l": Vector3(10, 0, 74), "fore_l": Vector3(30, 0, 0)}

## Ataques por arma y paso del combo: secuencias de cuadros clave (como una animación).
##   "hit": momento del impacto dentro de la secuencia (0..1); se hace coincidir con el
##          momento de daño del combo (hit_k en class_kit.COMBOS).
##   "keys": [[t, pose], ...]; una pose vacía es la guardia. "_hips" mueve la cadera
##          (x lado, y altura, z adelante = negativo) para los pasos y agacharse.
## Antes del impacto el movimiento acelera y después frena (inercia del arma).
const ATTACKS := {
	# --- Espada (Caballero): diagonal, revés ascendente y tajo vertical con salto
	"espada_1": {"hit": 0.46, "keys": [[0.0, {}],
		[0.24, {"arm_r": Vector3(100, -60, 20), "fore_r": Vector3(100, 0, 0), "hand_r": Vector3(0, 0, -35), "chest": Vector3(4, 42, 0), "spine": Vector3(2, 18, 0), "hips": Vector3(0, 10, 0),
			"arm_l": Vector3(35, 0, 60), "fore_l": Vector3(40, 0, 0), "thigh_r": Vector3(-12, 0, 0), "thigh_l": Vector3(16, 0, 0), "shin_l": Vector3(-22, 0, 0), "_hips": Vector3(0, -0.03, 0.03)}],
		[0.38, {"arm_r": Vector3(105, -62, 18), "fore_r": Vector3(104, 0, 0), "hand_r": Vector3(0, 0, -38), "chest": Vector3(6, 46, 0), "spine": Vector3(2, 20, 0), "hips": Vector3(0, 12, 0),
			"arm_l": Vector3(35, 0, 60), "fore_l": Vector3(40, 0, 0), "thigh_r": Vector3(-12, 0, 0), "thigh_l": Vector3(18, 0, 0), "shin_l": Vector3(-24, 0, 0), "_hips": Vector3(0, -0.035, 0.035)}],
		[0.46, {"arm_r": Vector3(72, 35, 52), "fore_r": Vector3(8, 0, 0), "hand_r": Vector3(0, 0, 18), "chest": Vector3(-10, -32, 0), "spine": Vector3(-6, -14, 0), "hips": Vector3(0, -10, 0),
			"arm_l": Vector3(20, 0, 70), "fore_l": Vector3(30, 0, 0), "thigh_r": Vector3(30, 0, 0), "shin_r": Vector3(-30, 0, 0), "thigh_l": Vector3(-14, 0, 0), "shin_l": Vector3(-8, 0, 0), "_hips": Vector3(0, -0.06, -0.1)}],
		[0.66, {"arm_r": Vector3(52, 58, 66), "fore_r": Vector3(22, 0, 0), "hand_r": Vector3(0, 0, 28), "chest": Vector3(-12, -55, 0), "spine": Vector3(-8, -20, 0), "hips": Vector3(0, -16, 0),
			"arm_l": Vector3(15, 0, 72), "fore_l": Vector3(30, 0, 0), "thigh_r": Vector3(32, 0, 0), "shin_r": Vector3(-34, 0, 0), "thigh_l": Vector3(-14, 0, 0), "shin_l": Vector3(-10, 0, 0), "_hips": Vector3(0, -0.07, -0.12)}],
		[1.0, {}]]},
	"espada_2": {"hit": 0.44, "keys": [[0.0, {}],
		[0.26, {"arm_r": Vector3(75, 62, 72), "fore_r": Vector3(118, 0, 0), "hand_r": Vector3(0, 0, 25), "chest": Vector3(2, -48, 0), "spine": Vector3(0, -18, 0), "hips": Vector3(0, -12, 0),
			"thigh_l": Vector3(-10, 0, 0), "thigh_r": Vector3(14, 0, 0), "shin_r": Vector3(-18, 0, 0), "_hips": Vector3(0, -0.03, 0.02)}],
		[0.44, {"arm_r": Vector3(88, -42, 28), "fore_r": Vector3(6, 0, 0), "hand_r": Vector3(0, 0, -15), "chest": Vector3(-8, 38, 0), "spine": Vector3(-4, 16, 0), "hips": Vector3(0, 12, 0),
			"thigh_l": Vector3(28, 0, 0), "shin_l": Vector3(-30, 0, 0), "thigh_r": Vector3(-12, 0, 0), "_hips": Vector3(0, -0.05, -0.1)}],
		[0.64, {"arm_r": Vector3(112, -60, 12), "fore_r": Vector3(18, 0, 0), "hand_r": Vector3(0, 0, -25), "chest": Vector3(-4, 58, 0), "spine": Vector3(-2, 22, 0), "hips": Vector3(0, 16, 0),
			"thigh_l": Vector3(30, 0, 0), "shin_l": Vector3(-32, 0, 0), "thigh_r": Vector3(-12, 0, 0), "_hips": Vector3(0, -0.055, -0.12)}],
		[1.0, {}]]},
	"espada_3": {"hit": 0.55, "keys": [[0.0, {}],
		[0.22, {"arm_r": Vector3(150, 0, 45), "fore_r": Vector3(60, 0, 0), "arm_l": Vector3(130, 0, 50), "fore_l": Vector3(70, 0, 0), "chest": Vector3(10, 0, 0), "spine": Vector3(4, 0, 0),
			"thigh_l": Vector3(30, 0, 0), "shin_l": Vector3(-55, 0, 0), "thigh_r": Vector3(20, 0, 0), "shin_r": Vector3(-45, 0, 0), "_hips": Vector3(0, -0.12, 0.02)}],
		[0.42, {"arm_r": Vector3(175, 0, 38), "fore_r": Vector3(35, 0, 0), "arm_l": Vector3(160, 0, 45), "fore_l": Vector3(45, 0, 0), "chest": Vector3(16, 0, 0), "spine": Vector3(8, 0, 0), "head": Vector3(8, 0, 0),
			"thigh_l": Vector3(40, 0, 0), "shin_l": Vector3(-30, 0, 0), "thigh_r": Vector3(-10, 0, 0), "shin_r": Vector3(-40, 0, 0), "_hips": Vector3(0, 0.08, -0.08)}],
		[0.55, {"arm_r": Vector3(48, 0, 72), "fore_r": Vector3(0, 0, 0), "arm_l": Vector3(40, 0, 62), "fore_l": Vector3(10, 0, 0), "chest": Vector3(-34, 0, 0), "spine": Vector3(-14, 0, 0), "head": Vector3(-6, 0, 0),
			"thigh_r": Vector3(55, 0, 0), "shin_r": Vector3(-65, 0, 0), "thigh_l": Vector3(-22, 0, 0), "shin_l": Vector3(-12, 0, 0), "_hips": Vector3(0, -0.16, -0.18)}],
		[0.78, {"arm_r": Vector3(44, 0, 74), "fore_r": Vector3(4, 0, 0), "arm_l": Vector3(36, 0, 64), "fore_l": Vector3(14, 0, 0), "chest": Vector3(-36, 0, 0), "spine": Vector3(-16, 0, 0), "head": Vector3(-10, 0, 0),
			"thigh_r": Vector3(56, 0, 0), "shin_r": Vector3(-68, 0, 0), "thigh_l": Vector3(-22, 0, 0), "shin_l": Vector3(-14, 0, 0), "_hips": Vector3(0, -0.17, -0.19)}],
		[1.0, {}]]},
	# --- Estoque (Mago): esgrima, estocadas con zancada y retroceso
	"estoque_1": {"hit": 0.42, "keys": [[0.0, {}],
		[0.3, {"arm_r": Vector3(35, 0, 74), "fore_r": Vector3(125, 0, 0), "hand_r": Vector3(-10, 0, 0), "chest": Vector3(2, 32, 0), "hips": Vector3(0, 14, 0), "thigh_l": Vector3(14, 0, 0), "shin_l": Vector3(-24, 0, 0), "_hips": Vector3(0, -0.04, 0.05)}],
		[0.42, {"arm_r": Vector3(88, 0, 84), "fore_r": Vector3(0, 0, 0), "hand_r": Vector3(0, 0, 0), "chest": Vector3(-6, -22, 0), "hips": Vector3(0, -12, 0), "thigh_r": Vector3(34, 0, 0), "shin_r": Vector3(-30, 0, 0), "thigh_l": Vector3(-22, 0, 0), "_hips": Vector3(0, -0.06, -0.14)}],
		[0.6, {"arm_r": Vector3(86, 0, 84), "fore_r": Vector3(4, 0, 0), "chest": Vector3(-6, -24, 0), "hips": Vector3(0, -12, 0), "thigh_r": Vector3(34, 0, 0), "shin_r": Vector3(-32, 0, 0), "thigh_l": Vector3(-22, 0, 0), "_hips": Vector3(0, -0.065, -0.15)}],
		[1.0, {}]]},
	"estoque_2": {"hit": 0.4, "keys": [[0.0, {}],
		[0.18, {"arm_r": Vector3(60, 10, 70), "fore_r": Vector3(80, 0, 0), "chest": Vector3(0, 15, 0), "_hips": Vector3(0, -0.02, 0.0)}],
		[0.3, {"arm_r": Vector3(45, 0, 62), "fore_r": Vector3(115, 0, 0), "hand_r": Vector3(-15, 0, 0), "chest": Vector3(2, 28, 0), "hips": Vector3(0, 12, 0), "_hips": Vector3(0, -0.04, 0.04)}],
		[0.4, {"arm_r": Vector3(98, 0, 72), "fore_r": Vector3(0, 0, 0), "chest": Vector3(-8, -26, 0), "hips": Vector3(0, -14, 0), "thigh_l": Vector3(32, 0, 0), "shin_l": Vector3(-32, 0, 0), "thigh_r": Vector3(-18, 0, 0), "_hips": Vector3(0, -0.06, -0.14)}],
		[0.62, {"arm_r": Vector3(95, 0, 74), "fore_r": Vector3(6, 0, 0), "chest": Vector3(-8, -28, 0), "hips": Vector3(0, -14, 0), "thigh_l": Vector3(32, 0, 0), "shin_l": Vector3(-34, 0, 0), "thigh_r": Vector3(-18, 0, 0), "_hips": Vector3(0, -0.065, -0.15)}],
		[1.0, {}]]},
	"estoque_3": {"hit": 0.5, "keys": [[0.0, {}],
		[0.32, {"arm_r": Vector3(18, 0, 82), "fore_r": Vector3(135, 0, 0), "hand_r": Vector3(-10, 0, 0), "chest": Vector3(6, 42, 0), "spine": Vector3(2, 14, 0), "hips": Vector3(0, 18, 0),
			"thigh_l": Vector3(34, 0, 0), "shin_l": Vector3(-55, 0, 0), "thigh_r": Vector3(-6, 0, 0), "shin_r": Vector3(-30, 0, 0), "_hips": Vector3(0, -0.1, 0.06)}],
		[0.5, {"arm_r": Vector3(90, 0, 86), "fore_r": Vector3(0, 0, 0), "chest": Vector3(-16, -32, 0), "spine": Vector3(-10, -10, 0), "hips": Vector3(0, -18, 0), "head": Vector3(6, 0, 0),
			"thigh_r": Vector3(62, 0, 0), "shin_r": Vector3(-42, 0, 0), "thigh_l": Vector3(-38, 0, 0), "shin_l": Vector3(-20, 0, 0), "_hips": Vector3(0, -0.15, -0.3)}],
		[0.75, {"arm_r": Vector3(88, 0, 86), "fore_r": Vector3(5, 0, 0), "chest": Vector3(-18, -34, 0), "spine": Vector3(-10, -10, 0), "hips": Vector3(0, -18, 0),
			"thigh_r": Vector3(62, 0, 0), "shin_r": Vector3(-46, 0, 0), "thigh_l": Vector3(-38, 0, 0), "shin_l": Vector3(-22, 0, 0), "_hips": Vector3(0, -0.16, -0.31)}],
		[1.0, {}]]},
	# --- Mazo (Tanque): aplastón a dos manos y barrido de cuerpo entero
	"mazo_1": {"hit": 0.56, "keys": [[0.0, {}],
		[0.2, {"arm_r": Vector3(110, -20, 50), "fore_r": Vector3(70, 0, 0), "arm_l": Vector3(95, 10, 55), "fore_l": Vector3(80, 0, 0), "chest": Vector3(4, 25, 0), "hips": Vector3(0, 10, 0), "_hips": Vector3(0, -0.04, 0.02)}],
		[0.45, {"arm_r": Vector3(172, 0, 30), "fore_r": Vector3(60, 0, 0), "arm_l": Vector3(152, 0, 40), "fore_l": Vector3(70, 0, 0), "chest": Vector3(18, 0, 0), "spine": Vector3(8, 0, 0), "head": Vector3(10, 0, 0),
			"thigh_l": Vector3(22, 0, 0), "shin_l": Vector3(-30, 0, 0), "thigh_r": Vector3(-6, 0, 0), "_hips": Vector3(0, 0.0, 0.05)}],
		[0.56, {"arm_r": Vector3(42, 0, 70), "fore_r": Vector3(4, 0, 0), "arm_l": Vector3(38, 0, 60), "fore_l": Vector3(8, 0, 0), "chest": Vector3(-38, 0, 0), "spine": Vector3(-14, 0, 0), "head": Vector3(-8, 0, 0),
			"thigh_r": Vector3(46, 0, 0), "shin_r": Vector3(-62, 0, 0), "thigh_l": Vector3(-18, 0, 0), "shin_l": Vector3(-20, 0, 0), "_hips": Vector3(0, -0.18, -0.14)}],
		[0.82, {"arm_r": Vector3(40, 0, 72), "fore_r": Vector3(6, 0, 0), "arm_l": Vector3(36, 0, 62), "fore_l": Vector3(10, 0, 0), "chest": Vector3(-40, 0, 0), "spine": Vector3(-16, 0, 0), "head": Vector3(-12, 0, 0),
			"thigh_r": Vector3(48, 0, 0), "shin_r": Vector3(-66, 0, 0), "thigh_l": Vector3(-18, 0, 0), "shin_l": Vector3(-22, 0, 0), "_hips": Vector3(0, -0.19, -0.15)}],
		[1.0, {}]]},
	"mazo_2": {"hit": 0.5, "keys": [[0.0, {}],
		[0.36, {"arm_r": Vector3(62, -65, 10), "fore_r": Vector3(40, 0, 0), "arm_l": Vector3(70, -30, 30), "fore_l": Vector3(60, 0, 0), "chest": Vector3(4, 72, 0), "spine": Vector3(0, 28, 0), "hips": Vector3(0, 22, 0),
			"thigh_r": Vector3(-14, 0, 0), "thigh_l": Vector3(16, 0, 0), "shin_l": Vector3(-26, 0, 0), "_hips": Vector3(0, -0.06, 0.03)}],
		[0.5, {"arm_r": Vector3(80, 45, 28), "fore_r": Vector3(4, 0, 0), "arm_l": Vector3(75, 40, 40), "fore_l": Vector3(20, 0, 0), "chest": Vector3(-10, -60, 0), "spine": Vector3(-4, -25, 0), "hips": Vector3(0, -24, 0),
			"thigh_l": Vector3(30, 0, 0), "shin_l": Vector3(-38, 0, 0), "thigh_r": Vector3(-14, 0, 0), "_hips": Vector3(0, -0.1, -0.12)}],
		[0.72, {"arm_r": Vector3(70, 75, 35), "fore_r": Vector3(16, 0, 0), "arm_l": Vector3(65, 60, 45), "fore_l": Vector3(30, 0, 0), "chest": Vector3(-12, -88, 0), "spine": Vector3(-6, -32, 0), "hips": Vector3(0, -34, 0),
			"thigh_l": Vector3(32, 0, 0), "shin_l": Vector3(-40, 0, 0), "thigh_r": Vector3(-16, 0, 0), "_hips": Vector3(0, -0.11, -0.13)}],
		[1.0, {}]]},
	# --- Lanza (Arquero): estocadas a dos manos y barrido giratorio
	"lanza_1": {"hit": 0.42, "keys": [[0.0, {}],
		[0.3, {"arm_r": Vector3(18, 0, 82), "fore_r": Vector3(115, 0, 0), "arm_l": Vector3(55, 0, 58), "fore_l": Vector3(85, 0, 0), "chest": Vector3(2, 36, 0), "hips": Vector3(0, 14, 0),
			"thigh_l": Vector3(16, 0, 0), "shin_l": Vector3(-26, 0, 0), "_hips": Vector3(0, -0.04, 0.05)}],
		[0.42, {"arm_r": Vector3(86, 0, 86), "fore_r": Vector3(0, 0, 0), "arm_l": Vector3(82, 0, 52), "fore_l": Vector3(18, 0, 0), "chest": Vector3(-10, -12, 0), "hips": Vector3(0, -10, 0),
			"thigh_r": Vector3(34, 0, 0), "shin_r": Vector3(-32, 0, 0), "thigh_l": Vector3(-18, 0, 0), "_hips": Vector3(0, -0.07, -0.16)}],
		[0.62, {"arm_r": Vector3(84, 0, 86), "fore_r": Vector3(4, 0, 0), "arm_l": Vector3(80, 0, 54), "fore_l": Vector3(22, 0, 0), "chest": Vector3(-10, -14, 0), "hips": Vector3(0, -10, 0),
			"thigh_r": Vector3(34, 0, 0), "shin_r": Vector3(-34, 0, 0), "thigh_l": Vector3(-18, 0, 0), "_hips": Vector3(0, -0.075, -0.17)}],
		[1.0, {}]]},
	"lanza_2": {"hit": 0.4, "keys": [[0.0, {}],
		[0.28, {"arm_r": Vector3(30, 0, 70), "fore_r": Vector3(105, 0, 0), "arm_l": Vector3(60, 0, 55), "fore_l": Vector3(80, 0, 0), "chest": Vector3(4, 28, 0), "hips": Vector3(0, 10, 0), "_hips": Vector3(0, -0.05, 0.04)}],
		[0.4, {"arm_r": Vector3(98, 0, 80), "fore_r": Vector3(0, 0, 0), "arm_l": Vector3(90, 0, 50), "fore_l": Vector3(15, 0, 0), "chest": Vector3(-12, -16, 0), "hips": Vector3(0, -12, 0),
			"thigh_l": Vector3(32, 0, 0), "shin_l": Vector3(-32, 0, 0), "thigh_r": Vector3(-18, 0, 0), "_hips": Vector3(0, -0.08, -0.17)}],
		[0.6, {"arm_r": Vector3(95, 0, 80), "fore_r": Vector3(5, 0, 0), "arm_l": Vector3(88, 0, 52), "fore_l": Vector3(20, 0, 0), "chest": Vector3(-12, -18, 0), "hips": Vector3(0, -12, 0),
			"thigh_l": Vector3(32, 0, 0), "shin_l": Vector3(-34, 0, 0), "thigh_r": Vector3(-18, 0, 0), "_hips": Vector3(0, -0.085, -0.18)}],
		[1.0, {}]]},
	"lanza_3": {"hit": 0.52, "keys": [[0.0, {}],
		[0.34, {"arm_r": Vector3(70, -55, 20), "fore_r": Vector3(30, 0, 0), "arm_l": Vector3(65, -20, 30), "fore_l": Vector3(40, 0, 0), "chest": Vector3(2, 82, 0), "spine": Vector3(0, 30, 0), "hips": Vector3(0, 26, 0),
			"thigh_r": Vector3(-10, 0, 0), "thigh_l": Vector3(18, 0, 0), "shin_l": Vector3(-30, 0, 0), "_hips": Vector3(0, -0.08, 0.02)}],
		[0.52, {"arm_r": Vector3(82, 52, 10), "fore_r": Vector3(0, 0, 0), "arm_l": Vector3(40, 30, 55), "fore_l": Vector3(30, 0, 0), "chest": Vector3(-6, -88, 0), "spine": Vector3(-2, -32, 0), "hips": Vector3(0, -32, 0),
			"thigh_l": Vector3(26, 0, 0), "shin_l": Vector3(-34, 0, 0), "thigh_r": Vector3(-12, 0, 0), "_hips": Vector3(0, -0.12, -0.08)}],
		[0.74, {"arm_r": Vector3(80, 68, 14), "fore_r": Vector3(10, 0, 0), "arm_l": Vector3(35, 40, 58), "fore_l": Vector3(35, 0, 0), "chest": Vector3(-8, -110, 0), "spine": Vector3(-4, -40, 0), "hips": Vector3(0, -40, 0),
			"thigh_l": Vector3(28, 0, 0), "shin_l": Vector3(-36, 0, 0), "thigh_r": Vector3(-12, 0, 0), "_hips": Vector3(0, -0.13, -0.09)}],
		[1.0, {}]]},
	# --- AI Dev: señala con el brazo para que la IA ataque
	"brazo_1": {"hit": 0.4, "keys": [[0.0, {}],
		[0.25, {"arm_r": Vector3(40, 0, 66), "fore_r": Vector3(110, 0, 0), "chest": Vector3(2, 25, 0), "hips": Vector3(0, 8, 0)}],
		[0.4, {"arm_r": Vector3(92, 0, 80), "fore_r": Vector3(0, 0, 0), "hand_r": Vector3(0, 0, -22), "chest": Vector3(-6, -20, 0), "hips": Vector3(0, -8, 0), "head": Vector3(-4, -10, 0),
			"thigh_r": Vector3(18, 0, 0), "shin_r": Vector3(-18, 0, 0), "_hips": Vector3(0, -0.03, -0.06)}],
		[0.7, {"arm_r": Vector3(90, 0, 80), "fore_r": Vector3(4, 0, 0), "hand_r": Vector3(0, 0, -22), "chest": Vector3(-6, -22, 0), "hips": Vector3(0, -8, 0), "thigh_r": Vector3(18, 0, 0), "shin_r": Vector3(-18, 0, 0), "_hips": Vector3(0, -0.03, -0.06)}],
		[1.0, {}]]},
}


## Pose del ataque en el momento k (0..1) del golpe, con el impacto en hit_k.
static func attack_pose(atk: Dictionary, k: float, hit_k: float, base: Dictionary) -> Dictionary:
	var keys: Array = atk["keys"]
	var th: float = atk["hit"]
	hit_k = clampf(hit_k, 0.05, 0.95)
	var u := k / hit_k * th if k <= hit_k else th + (k - hit_k) / (1.0 - hit_k) * (1.0 - th)
	u = clampf(u, 0.0, 1.0)
	var i := 0
	while i < keys.size() - 2 and u > float(keys[i + 1][0]):
		i += 1
	var t0: float = keys[i][0]
	var t1: float = keys[i + 1][0]
	var f := clampf((u - t0) / maxf(t1 - t0, 0.0001), 0.0, 1.0)
	if is_equal_approx(t1, th):
		f = f * f * f                              # acelera hacia el impacto
	elif is_equal_approx(t0, th):
		f = 1.0 - pow(1.0 - f, 3.0)                # inercia: frena después del golpe
	else:
		f = f * f * (3.0 - 2.0 * f)
	var a := _merge(base.duplicate(), keys[i][1])
	var b := _merge(base.duplicate(), keys[i + 1][1])
	if not a.has("_hips"):
		a["_hips"] = Vector3.ZERO
	if not b.has("_hips"):
		b["_hips"] = Vector3.ZERO
	return _lerp_pose(a, b, f)


## Otras acciones (pose única que se mezcla con la locomoción).
const ACTIONS := {
	"curar": {"arm_r": Vector3(55, 0, 30), "fore_r": Vector3(150, 0, 0), "hand_r": Vector3(-30, 0, 0), "head": Vector3(20, 0, 0), "neck": Vector3(10, 0, 0)},
	"bloquear": {"arm_l": Vector3(70, -20, 55), "fore_l": Vector3(95, 0, 0), "hand_l": Vector3(0, 0, 0), "chest": Vector3(-6, 15, 0), "arm_r": Vector3(30, 0, 65), "fore_r": Vector3(80, 0, 0)},
	"hechizo": {"arm_l": Vector3(110, 0, 50), "fore_l": Vector3(25, 0, 0), "arm_r": Vector3(80, 20, 45), "fore_r": Vector3(40, 0, 0), "chest": Vector3(6, 0, 0), "head": Vector3(8, 0, 0)},
	"arco": {"arm_l": Vector3(88, 0, 82), "fore_l": Vector3(0, 0, 0), "arm_r": Vector3(88, -10, 75), "fore_r": Vector3(150, 0, 0), "chest": Vector3(0, -25, 0), "head": Vector3(0, 20, 0)},
	"sismico": {"arm_r": Vector3(170, 0, 20), "fore_r": Vector3(30, 0, 0), "arm_l": Vector3(165, 0, 25), "fore_l": Vector3(30, 0, 0), "chest": Vector3(12, 0, 0)},
	"sismico_golpe": {"arm_r": Vector3(40, 0, 60), "fore_r": Vector3(0, 0, 0), "arm_l": Vector3(40, 0, 60), "chest": Vector3(-40, 0, 0), "spine": Vector3(-15, 0, 0), "thigh_r": Vector3(50, 0, 0), "shin_r": Vector3(-70, 0, 0), "thigh_l": Vector3(-10, 0, 0), "shin_l": Vector3(-40, 0, 0)},
	"ordenar": {"arm_r": Vector3(92, 0, 80), "fore_r": Vector3(0, 0, 0), "hand_r": Vector3(0, 0, -25), "chest": Vector3(0, -15, 0), "arm_l": Vector3(20, 0, 70), "fore_l": Vector3(60, 0, 0)},
	# Mercader: la "V" junto a la cara (como en la foto) y la otra mano con el celular
	"saludo_v": {"arm_r": Vector3(75, -15, 0), "fore_r": Vector3(120, 0, 0), "hand_r": Vector3(0, 0, 15), "head": Vector3(4, -12, 10), "chest": Vector3(0, 10, 0),
		"arm_l": Vector3(55, 0, 65), "fore_l": Vector3(85, 0, 0)},
	"celular": {"arm_l": Vector3(55, 0, 65), "fore_l": Vector3(85, 0, 0), "arm_r": Vector3(8, 0, 80), "fore_r": Vector3(12, 0, 0), "head": Vector3(14, 0, 0)},
	"ordenar_especial": {"arm_r": Vector3(160, 0, 30), "fore_r": Vector3(10, 0, 0), "arm_l": Vector3(160, 0, 30), "fore_l": Vector3(10, 0, 0), "chest": Vector3(10, 0, 0), "head": Vector3(15, 0, 0)},
}

const ROLL := {"thigh_l": Vector3(115, 0, 0), "thigh_r": Vector3(115, 0, 0), "shin_l": Vector3(-140, 0, 0), "shin_r": Vector3(-140, 0, 0),
	"spine": Vector3(-35, 0, 0), "chest": Vector3(-35, 0, 0), "head": Vector3(-35, 0, 0), "neck": Vector3(-10, 0, 0),
	"arm_l": Vector3(70, 0, 60), "arm_r": Vector3(70, 0, 60), "fore_l": Vector3(110, 0, 0), "fore_r": Vector3(110, 0, 0)}
## En el aire: rodillas recogidas y brazos algo abiertos para equilibrarse.
const JUMP := {"thigh_l": Vector3(60, 0, 0), "shin_l": Vector3(-85, 0, 0), "thigh_r": Vector3(25, 0, 0), "shin_r": Vector3(-55, 0, 0),
	"foot_l": Vector3(20, 0, 0), "foot_r": Vector3(15, 0, 0), "spine": Vector3(-6, 0, 0), "arm_l": Vector3(25, 0, 55), "fore_l": Vector3(35, 0, 0)}
const STAGGER := {"chest": Vector3(18, 0, 6), "head": Vector3(20, 0, 0), "spine": Vector3(8, 0, 0), "arm_l": Vector3(-20, 0, 50), "arm_r": Vector3(-20, 0, 50), "fore_l": Vector3(40, 0, 0), "fore_r": Vector3(40, 0, 0)}
const SHOCK := {"arm_l": Vector3(0, 0, 25), "arm_r": Vector3(0, 0, 25), "fore_l": Vector3(30, 0, 0), "fore_r": Vector3(30, 0, 0), "head": Vector3(15, 0, 0), "chest": Vector3(10, 0, 0)}
const GRABBED := {"arm_l": Vector3(150, 0, 20), "arm_r": Vector3(150, 0, 20), "fore_l": Vector3(60, 0, 0), "fore_r": Vector3(60, 0, 0), "thigh_l": Vector3(30, 0, 0), "shin_l": Vector3(-40, 0, 0), "thigh_r": Vector3(-10, 0, 0), "shin_r": Vector3(-30, 0, 0), "head": Vector3(10, 0, 0)}
## Animaciones de cuerpo completo por cuadros clave (cinemáticas, derribos):
##   st["cine"] = nombre, st["ck"] = avance 0..1.
## Además de los huesos, cada cuadro puede llevar:
##   "_hips": desplazamiento de la cadera (x lado, y altura, z adelante = negativo)
##   "_piv":  Vector3(inclinación adelante/atrás °, ladeo °, altura del pivote en m)
##            (el pivote de rodada: −90 = boca abajo; la altura negativa lo baja al suelo)
## Una pose vacía es la postura normal (reposo con el arma lista).
const _TENDIDO := {"chest": Vector3(4, 0, 6), "spine": Vector3(2, 0, 3), "neck": Vector3(4, 0, 0), "head": Vector3(14, 45, 0),
	"arm_l": Vector3(150, 0, 28), "fore_l": Vector3(35, 0, 0), "hand_l": Vector3(0, 0, 10),
	"arm_r": Vector3(10, 0, 82), "fore_r": Vector3(25, 0, 0),
	"thigh_l": Vector3(35, 0, -8), "shin_l": Vector3(-55, 0, 0), "foot_l": Vector3(15, 0, 0),
	"thigh_r": Vector3(-3, 0, 6), "shin_r": Vector3(-12, 0, 0), "foot_r": Vector3(25, 0, 0),
	"_hips": Vector3.ZERO, "_piv": Vector3(-88, 12, -0.4)}
const CINE := {
	# Empujón por la espalda: se arquea, tropieza dos pasos, mete las manos y cae de frente
	"caida": [[0.0, {}],
		[0.1, {"chest": Vector3(16, 0, 0), "spine": Vector3(8, 0, 0), "neck": Vector3(4, 0, 0), "head": Vector3(10, 0, 0),
			"arm_l": Vector3(-35, 0, 40), "arm_r": Vector3(-35, 0, 40), "fore_l": Vector3(25, 0, 0), "fore_r": Vector3(25, 0, 0),
			"thigh_l": Vector3(-10, 0, 0), "_hips": Vector3(0, 0, -0.1), "_piv": Vector3(6, 0, 0)}],
		[0.28, {"chest": Vector3(-18, 0, 0), "spine": Vector3(-10, 0, 0), "head": Vector3(12, 0, 0),
			"arm_l": Vector3(55, 0, 40), "arm_r": Vector3(35, 0, 45), "fore_l": Vector3(30, 0, 0), "fore_r": Vector3(40, 0, 0),
			"thigh_r": Vector3(50, 0, 0), "shin_r": Vector3(-25, 0, 0), "thigh_l": Vector3(-30, 0, 0), "shin_l": Vector3(-45, 0, 0), "foot_l": Vector3(20, 0, 0),
			"_hips": Vector3(0, -0.05, 0), "_piv": Vector3(-14, 0, 0)}],
		[0.44, {"chest": Vector3(-22, 0, 0), "spine": Vector3(-12, 0, 0), "head": Vector3(18, 0, 0),
			"arm_l": Vector3(70, 0, 35), "arm_r": Vector3(80, 0, 30), "fore_l": Vector3(20, 0, 0), "fore_r": Vector3(20, 0, 0),
			"thigh_l": Vector3(55, 0, 0), "shin_l": Vector3(-30, 0, 0), "thigh_r": Vector3(-18, 0, 0), "shin_r": Vector3(-75, 0, 0), "foot_r": Vector3(20, 0, 0),
			"_hips": Vector3(0, -0.08, 0), "_piv": Vector3(-30, 0, 0)}],
		[0.6, {"chest": Vector3(-10, 0, 0), "spine": Vector3(-6, 0, 0), "neck": Vector3(10, 0, 0), "head": Vector3(28, 0, 0),
			"arm_l": Vector3(100, 0, 30), "arm_r": Vector3(100, 0, 30), "fore_l": Vector3(8, 0, 0), "fore_r": Vector3(8, 0, 0),
			"thigh_l": Vector3(35, 0, 0), "shin_l": Vector3(-50, 0, 0), "thigh_r": Vector3(10, 0, 0), "shin_r": Vector3(-35, 0, 0),
			"_hips": Vector3(0, -0.12, 0), "_piv": Vector3(-62, 0, -0.12)}],
		[0.72, {"chest": Vector3(14, 0, 0), "head": Vector3(30, 0, 0),
			"arm_l": Vector3(115, 0, 25), "arm_r": Vector3(115, 0, 25), "fore_l": Vector3(75, 0, 0), "fore_r": Vector3(75, 0, 0),
			"thigh_l": Vector3(20, 0, 0), "shin_l": Vector3(-40, 0, 0), "thigh_r": Vector3(5, 0, 0), "shin_r": Vector3(-25, 0, 0),
			"_hips": Vector3(0, -0.05, 0), "_piv": Vector3(-82, 0, -0.33)}],
		[0.84, {"chest": Vector3(2, 0, 4), "head": Vector3(18, 25, 0),
			"arm_l": Vector3(140, 0, 30), "fore_l": Vector3(60, 0, 0), "arm_r": Vector3(60, 0, 70), "fore_r": Vector3(50, 0, 0),
			"thigh_l": Vector3(30, 0, -6), "shin_l": Vector3(-45, 0, 0), "thigh_r": Vector3(-4, 0, 5), "shin_r": Vector3(-15, 0, 0),
			"_hips": Vector3.ZERO, "_piv": Vector3(-91, 6, -0.42)}],
		[1.0, _TENDIDO]],
	# Tendido boca abajo (respira; ver "_tendido_respira" en animate)
	"tendido": [[0.0, _TENDIDO], [1.0, _TENDIDO]],
	# Se levanta: brazos, cuatro puntos, una rodilla, se impulsa y se sacude el pecho
	"levantarse": [[0.0, _TENDIDO],
		[0.15, {"chest": Vector3(20, 0, 0), "spine": Vector3(10, 0, 0), "head": Vector3(20, 0, 0),
			"arm_l": Vector3(80, 0, 62), "fore_l": Vector3(30, 0, 0), "arm_r": Vector3(80, 0, 62), "fore_r": Vector3(30, 0, 0),
			"thigh_l": Vector3(20, 0, 0), "shin_l": Vector3(-40, 0, 0), "thigh_r": Vector3(5, 0, 0), "shin_r": Vector3(-20, 0, 0),
			"_hips": Vector3.ZERO, "_piv": Vector3(-80, 0, -0.37)}],
		[0.3, {"chest": Vector3(24, 0, 0), "spine": Vector3(12, 0, 0), "head": Vector3(16, 0, 0),
			"arm_l": Vector3(82, 0, 70), "fore_l": Vector3(4, 0, 0), "arm_r": Vector3(82, 0, 70), "fore_r": Vector3(4, 0, 0),
			"thigh_l": Vector3(25, 0, 0), "shin_l": Vector3(-50, 0, 0), "thigh_r": Vector3(10, 0, 0), "shin_r": Vector3(-30, 0, 0),
			"_hips": Vector3.ZERO, "_piv": Vector3(-62, 0, -0.3)}],
		[0.46, {"chest": Vector3(6, 0, 0), "head": Vector3(10, 0, 0),
			"arm_l": Vector3(78, 0, 72), "fore_l": Vector3(6, 0, 0), "arm_r": Vector3(78, 0, 72), "fore_r": Vector3(6, 0, 0),
			"thigh_l": Vector3(95, 0, 0), "shin_l": Vector3(-115, 0, 0), "thigh_r": Vector3(95, 0, 0), "shin_r": Vector3(-115, 0, 0),
			"_hips": Vector3(0, -0.05, 0), "_piv": Vector3(-55, 0, -0.32)}],
		[0.62, {"chest": Vector3(-14, 0, 0), "spine": Vector3(-8, 0, 0), "head": Vector3(-4, 0, 0),
			"thigh_r": Vector3(95, 0, 0), "shin_r": Vector3(-95, 0, 0), "foot_r": Vector3(5, 0, 0),
			"thigh_l": Vector3(-5, 0, 0), "shin_l": Vector3(-100, 0, 0), "foot_l": Vector3(40, 0, 0),
			"arm_r": Vector3(55, 0, 72), "fore_r": Vector3(45, 0, 0), "arm_l": Vector3(25, 0, 75), "fore_l": Vector3(30, 0, 0),
			"_hips": Vector3(0, -0.43, 0.05), "_piv": Vector3(-8, 0, 0)}],
		[0.8, {"chest": Vector3(-20, 0, 0), "spine": Vector3(-10, 0, 0), "head": Vector3(-2, 0, 0),
			"thigh_r": Vector3(55, 0, 0), "shin_r": Vector3(-60, 0, 0), "thigh_l": Vector3(5, 0, 0), "shin_l": Vector3(-45, 0, 0), "foot_l": Vector3(15, 0, 0),
			"arm_r": Vector3(40, 0, 74), "fore_r": Vector3(30, 0, 0), "arm_l": Vector3(20, 0, 76), "fore_l": Vector3(20, 0, 0),
			"_hips": Vector3(0, -0.18, 0), "_piv": Vector3(-4, 0, 0)}],
		[0.9, {"chest": Vector3(-6, 10, 0), "head": Vector3(12, 10, 0),
			"arm_l": Vector3(50, 30, 50), "fore_l": Vector3(120, 0, 0), "arm_r": Vector3(20, 0, 75), "fore_r": Vector3(20, 0, 0),
			"_hips": Vector3(0, -0.02, 0), "_piv": Vector3.ZERO}],
		[1.0, {}]],
}


## Pose de una animación de CINE en el avance k (0..1), mezclada sobre `base`.
static func cine_pose(seq: Array, k: float, base: Dictionary) -> Dictionary:
	k = clampf(k, 0.0, 1.0)
	var i := 0
	while i < seq.size() - 2 and k > float(seq[i + 1][0]):
		i += 1
	var t0: float = seq[i][0]
	var t1: float = seq[i + 1][0]
	var f := smoothstep(0.0, 1.0, clampf((k - t0) / maxf(t1 - t0, 0.0001), 0.0, 1.0))
	var a := _merge(base.duplicate(), seq[i][1])
	var b := _merge(base.duplicate(), seq[i + 1][1])
	for d in [a, b]:
		if not d.has("_hips"):
			d["_hips"] = Vector3.ZERO
		if not d.has("_piv"):
			d["_piv"] = Vector3.ZERO
	return _lerp_pose(a, b, f)

const DEAD := {"arm_l": Vector3(-20, 0, 15), "arm_r": Vector3(-30, 0, 20), "fore_l": Vector3(20, 0, 0), "fore_r": Vector3(10, 0, 0), "head": Vector3(15, 30, 0), "thigh_l": Vector3(10, 0, -8), "thigh_r": Vector3(-5, 0, 6), "shin_l": Vector3(-20, 0, 0)}


# ======================================================================
#  Animación por cuadro
# ======================================================================

## st: estado del jugador (ver test_player._rig_state()).
func animate(delta: float, st: Dictionary) -> void:
	_t += delta
	var target := {}
	var speed: float = st.get("speed", 0.0)
	var run: bool = st.get("run", false)
	var hold: bool = st.get("hold", true)
	# --- Locomoción
	var amt := clampf(speed / 5.0, 0.0, 1.6)
	_phase += delta * (4.2 + speed * 1.15) if speed > 0.1 else delta * 1.5
	var s := sin(_phase)
	var c := cos(_phase)
	var leg := 30.0 * amt if not run else 46.0
	var arm := 22.0 * amt if not run else 42.0
	target = _merge(target, RELAX)
	if hold:
		target = _merge(target, READY)
	target["thigh_l"] = Vector3(s * leg, 0, 0)
	target["thigh_r"] = Vector3(-s * leg, 0, 0)
	target["shin_l"] = Vector3(-maxf(0.0, -c) * leg * 1.6 - 4.0 * amt, 0, 0)
	target["shin_r"] = Vector3(-maxf(0.0, c) * leg * 1.6 - 4.0 * amt, 0, 0)
	target["foot_l"] = Vector3(maxf(0.0, s) * 10.0 * amt, 0, 0)
	target["foot_r"] = Vector3(maxf(0.0, -s) * 10.0 * amt, 0, 0)
	var lean := -14.0 if run else -4.0 * amt
	target["spine"] = Vector3(lean, s * 6.0 * amt, 0)
	target["chest"] = Vector3(0, -s * 8.0 * amt, 0)
	target["head"] = Vector3(-lean * 0.6, s * 3.0 * amt, 0)
	_add(target, "arm_l", Vector3(-s * arm, 0, 0))
	if not hold:
		_add(target, "arm_r", Vector3(s * arm, 0, 0))
	if run:
		_add(target, "fore_l", Vector3(60, 0, 0))
		if not hold:
			_add(target, "fore_r", Vector3(60, 0, 0))
	# Respiración en reposo
	if speed < 0.1:
		_add(target, "chest", Vector3(sin(_t * 1.8) * 2.0, 0, 0))
		_add(target, "arm_l", Vector3(0, 0, sin(_t * 1.8) * 1.5))
	var hips_y := -absf(c) * 0.035 * amt - (0.06 if run else 0.0)
	# --- Acción (parte superior del cuerpo)
	var act: String = st.get("action", "")
	var k: float = st.get("k", 0.0)
	var hips_off := Vector3.ZERO
	if ATTACKS.has(act):
		var p := attack_pose(ATTACKS[act], k, float(st.get("hit_k", 0.4)), target)
		hips_off = p.get("_hips", Vector3.ZERO)
		p.erase("_hips")
		target = p
	elif ACTIONS.has(act):
		var w: float = st.get("w", 1.0)
		target = _lerp_pose(target, ACTIONS[act], w)
	# --- Cuerpo completo
	var roll: float = st.get("roll", -1.0)
	var rot_x := 0.0
	var rot_z := 0.0
	var lift := 0.0
	# Animación de cuerpo completo (caída, levantarse…): manda sobre todo lo demás
	var cine: String = st.get("cine", "")
	if CINE.has(cine):
		var cp := cine_pose(CINE[cine], float(st.get("ck", 0.0)), target)
		hips_off = cp["_hips"]
		var piv: Vector3 = cp["_piv"]
		cp.erase("_hips")
		cp.erase("_piv")
		target = cp
		hips_y = 0.0
		rot_x = deg_to_rad(piv.x)
		rot_z = deg_to_rad(piv.y)
		lift = piv.z
		if cine == "tendido":   # respira tirado en el suelo
			_add(target, "chest", Vector3(sin(_t * 2.2) * 2.5, 0, 0))
			_add(target, "head", Vector3(0, 0, sin(_t * 1.1) * 2.0))
		roll = -1.0
	if roll >= 0.0:
		var tuck := sin(clampf(roll, 0.0, 1.0) * PI)
		target = _lerp_pose(target, ROLL, clampf(tuck * 1.6, 0.0, 1.0))
		rot_x = -roll * TAU
		hips_y -= 0.12 * tuck
		lift = 0.3 * tuck
	if st.get("air", false) and roll < 0.0:
		target = _lerp_pose(target, JUMP, 0.85)
		hips_y = 0.0
	if st.get("stagger", false):
		target = _lerp_pose(target, STAGGER, 0.8)
	if st.get("shock", false):
		target = _lerp_pose(target, SHOCK, 1.0)
		for bn in ["arm_l", "arm_r", "fore_l", "fore_r", "head", "chest"]:
			_add(target, bn, Vector3(randf_range(-12, 12), randf_range(-12, 12), randf_range(-12, 12)))
	if st.get("grabbed", false):
		target = _lerp_pose(target, GRABBED, 1.0)
		_add(target, "thigh_l", Vector3(sin(_t * 14.0) * 25.0, 0, 0))
		_add(target, "thigh_r", Vector3(-sin(_t * 14.0) * 25.0, 0, 0))
	if st.get("dead", false):
		target = _merge(_merge({}, RELAX), DEAD)
	# --- Aplicar (más rápido en acciones)
	# Los ataques ya vienen animados por cuadros clave: se siguen casi sin retraso
	var rate := 60.0 if ATTACKS.has(act) else (30.0 if CINE.has(cine) else (26.0 if act != "" or roll >= 0.0 else 14.0))
	var f := 1.0 - exp(-rate * delta)
	for b in BONES:
		var n: String = b[0]
		var want: Vector3 = target.get(n, Vector3.ZERO)
		_cur[n] = (_cur[n] as Vector3).lerp(want, f)
	var conv := pose(_cur)
	for n in conv.keys():
		var e: Vector3 = conv[n]
		skeleton.set_bone_pose_rotation(_idx[n], Quaternion(Basis.from_euler(Vector3(deg_to_rad(e.x), deg_to_rad(e.y), deg_to_rad(e.z)))))
	_hips_y = lerpf(_hips_y, hips_y, 1.0 - exp(-14.0 * delta))
	_hips_off = _hips_off.lerp(hips_off, 1.0 - exp(-(40.0 if ATTACKS.has(act) or CINE.has(cine) else 10.0) * delta))
	skeleton.set_bone_pose_position(_idx["hips"], Vector3(_hips_off.x, 0.92 + _hips_y + _hips_off.y, _hips_off.z))
	roll_pivot.rotation.x = rot_x
	roll_pivot.rotation.z = rot_z
	# Al rodar el centro de giro sube un poco para no atravesar el suelo
	roll_pivot.position.y = 0.55 + lift
	skeleton.position.y = -0.55


static func _merge(a: Dictionary, b: Dictionary) -> Dictionary:
	for k in b.keys():
		a[k] = b[k]
	return a


static func _add(d: Dictionary, k: String, v: Vector3) -> void:
	d[k] = (d.get(k, Vector3.ZERO) as Vector3) + v


static func _lerp_pose(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var out := a.duplicate()
	for k in b.keys():
		out[k] = (a.get(k, Vector3.ZERO) as Vector3).lerp(b[k], t)
	return out


# ======================================================================
#  Objetos en la mano (taza al curar, lata de bebida energética)
# ======================================================================

func show_held(kind: String, time: float) -> void:
	if _held.has(kind) and is_instance_valid(_held[kind]):
		_held[kind].queue_free()
	var n := Node3D.new()
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	var m := StandardMaterial3D.new()
	if kind == "taza":
		cm.top_radius = 0.05
		cm.bottom_radius = 0.045
		cm.height = 0.1
		m.albedo_color = Color(0.93, 0.9, 0.84)
	else:
		cm.top_radius = 0.035
		cm.bottom_radius = 0.035
		cm.height = 0.13
		m.albedo_color = Color(0.15, 0.35, 0.95)
		m.metallic = 0.8
		m.roughness = 0.3
	cm.material = m
	mi.mesh = cm
	n.add_child(mi)
	n.position = Vector3(0.06, 0, -0.05)
	_attach["hand_r"].add_child(n)
	_held[kind] = n
	var tw := n.create_tween()
	tw.tween_interval(time)
	tw.tween_callback(n.queue_free)
