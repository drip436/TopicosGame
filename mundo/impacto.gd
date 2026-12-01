extends RefCounted

static func vivo(victima: Node3D) -> bool:
	return is_instance_valid(victima) and not victima.is_queued_for_deletion() and not ("is_dead" in victima and victima.is_dead)


## take_damage puede emitir died y cambiar el objetivo del atacante en esta misma llamada.
static func aplicar(victima: Node3D, cantidad: float, desde: Vector3) -> bool:
	if not vivo(victima) or not victima.has_method("take_damage"):
		return false
	var vida_anterior := float(victima.get("hp")) if "hp" in victima else 0.0
	victima.take_damage(cantidad, desde)
	return is_instance_valid(victima) and "hp" in victima and float(victima.get("hp")) < vida_anterior
