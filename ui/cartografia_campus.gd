extends RefCounted
## Plano estático en coordenadas X/Z. Ambas vistas reutilizan la misma textura.

static func textura(campus: Node) -> Texture2D:
	if campus.has_meta("plano_del_campus"):
		return campus.get_meta("plano_del_campus")
	var limites: Rect2 = campus.BOUNDS
	var svg := PackedStringArray()
	svg.append('<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="1024" viewBox="%s %s %s %s">' % [limites.position.x, limites.position.y, limites.size.x, limites.size.y])
	svg.append('<rect x="%s" y="%s" width="%s" height="%s" fill="#bac1a8"/>' % [limites.position.x, limites.position.y, limites.size.x, limites.size.y])
	for zona in campus.get_prefabs_of_kind("ZONA_RECREATIVA"):
		svg.append(_poligono(zona.global_transform, zona.footprint() * 0.5, "#a3b39a"))
	var caminos: Array = campus.map_paths().duplicate()
	caminos.append([Vector2(limites.position.x, campus.AVENUE_Z), Vector2(limites.end.x, campus.AVENUE_Z), 14.0])
	for color in ["#a09f8c", "#ece4c9"]:
		for camino in caminos:
			var a: Vector2 = camino[0]
			var b: Vector2 = camino[1]
			var ancho := float(camino[2]) + (1.3 if color == "#a09f8c" else 0.0)
			svg.append('<path d="M%.2f %.2f L%.2f %.2f" stroke="%s" stroke-width="%.2f"/>' % [a.x,a.y,b.x,b.y,color,ancho])
	for lago in campus.get_lakes():
		var nodo: Node3D = lago.node
		var t := nodo.global_transform
		var radios: Vector2 = lago.radii
		svg.append('<g transform="matrix(%s %s %s %s %s %s)">' % [t.basis.x.x, t.basis.x.z, t.basis.z.x, t.basis.z.z, t.origin.x, t.origin.z])
		svg.append('<ellipse rx="%s" ry="%s" fill="#80adb7" stroke="#54878e" stroke-width="1.5"/>' % [radios.x, radios.y])
		var isla := Vector2(-radios.x * 0.36, -radios.y * 0.39)
		var radio := minf(radios.x, radios.y) * 0.19
		var orilla := -radios.y * sqrt(1.0 - pow(isla.x / radios.x, 2))
		svg.append('<path d="M%s %s V%s" stroke="#c3b395" stroke-width="3"/><circle cx="%s" cy="%s" r="%s" fill="#a2b08b"/></g>' % [isla.x, orilla, isla.y, isla.x, isla.y, radio])
	# Las huellas de prefabs vienen de la escena aunque su modelo aún esté descargado.
	for tipo in ["FACULTAD", "ALA_DE_SALONES", "EDIFICIO_EN_RUINAS"]:
		for edificio in campus.get_prefabs_of_kind(tipo):
			svg.append(_poligono(edificio.global_transform, edificio.footprint() * 0.5, "#929587"))
			if tipo == "FACULTAD":
				svg.append(_poligono(edificio.global_transform, Vector2(20, 16), "#b6bc9e"))
	for edificio in campus.get_tree().get_nodes_in_group("edificios_del_plano"):
		if campus.get_parent().is_ancestor_of(edificio):
			svg.append(_poligono(edificio.global_transform, edificio.get_meta("semiejes_planta"), "#929587"))
	for paso in campus.get_connector_halls():
		var transformacion := Transform3D(paso.basis, paso.origin)
		svg.append(_poligono(transformacion, Vector2(paso.length * 0.5, 4.2), "#b6afa0"))
	# Proyectar losas y muros reales, incluidas las ruinas de la plaza inicial.
	var muros := PackedStringArray()
	for col: CollisionShape3D in campus.get_parent().find_children("*", "CollisionShape3D", true, false):
		if not col.shape is BoxShape3D or not col.get_parent() is StaticBody3D:
			continue
		var s: Vector3 = col.shape.size
		var t := col.global_transform
		if t.origin.y > 5.5 or maxf(s.x,s.z) > 110 or maxf(s.x,s.z) < 3:
			continue
		if col.get_parent().name == &"ArenaBounds":
			continue
		if s.y < 1.1 and s.x * s.z >= 18:
			svg.append(_poligono(t, Vector2(s.x,s.z)*0.5, "#cfcab7"))
		elif s.y >= 1.1:
			muros.append(_poligono(t, Vector2(s.x,s.z)*0.5, "#767b72"))
	svg.append_array(muros)
	svg.append("</svg>")
	var imagen := Image.new()
	if imagen.load_svg_from_string("".join(svg)) != OK:
		return null
	imagen.generate_mipmaps()
	var plano := ImageTexture.create_from_image(imagen)
	campus.set_meta("plano_del_campus", plano)
	return plano


static func _poligono(t: Transform3D, mitad: Vector2, color: String) -> String:
	var puntos := PackedStringArray()
	for signo in [Vector2(-1,-1), Vector2(1,-1), Vector2(1,1), Vector2(-1,1)]:
		var p := t * Vector3(signo.x * mitad.x, 0, signo.y * mitad.y)
		puntos.append("%.2f,%.2f" % [p.x,p.z])
	return '<polygon points="%s" fill="%s"/>' % [" ".join(puntos),color]
