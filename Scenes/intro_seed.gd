extends ColorRect


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		_abrir_menu()


func _abrir_menu() -> void:
	if is_inside_tree():
		get_tree().change_scene_to_file("res://Scenes/UI.tscn")
