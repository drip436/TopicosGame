extends RefCounted
## Siluetas del mapa y de su leyenda, en una cuadrícula de 24 unidades.
const FORMAS := {
	"Fragmentos": '<path fill-rule="evenodd" d="M9 2a6 6 0 1 0 0 12c1 0 2 0 3-1l7 8 3-3-2-2-2 1-1-2 1-2-4-3A6 6 0 0 0 9 2zm0 3a3 3 0 1 1 0 6 3 3 0 1 1 0-6z"/>',
	"Hogueras": '<path d="M11 16C5 15 7 10 10 7c0 2 1 2 2 3 2-3 1-5 2-7 5 6 7 12 1 14l-2-2z"/><path d="m5 17 14 4m0-4L5 21" fill="none"/>',
	"Comercio": '<path d="M4 10l2-6h12l2 6-2 2-2-1-2 1-2-1-2 1-2-1-2 1zM6 13h3v5h6v-5h3v7H6z"/>',
	"Pasos": '<path fill-rule="evenodd" d="M4 21V10a8 8 0 0116 0v11h-4V10a4 4 0 00-8 0v11z"/><path d="M9 18h6m-3-3 3 3-3 3" fill="none"/>',
	"Jefes": '<path d="m3 6 6 4 3-7 3 7 6-4-3 13H6z"/>',
	"profesor": '<path d="m7 3 10 6-3 5-3-2-5 9-3-2 5-9-4-2z"/>',
	"biblioteca": '<path d="M2 5q5-2 10 1 5-3 10-1v13q-6-2-10 1-5-3-10-1z"/><path d="M12 7v10" fill="none" stroke="#302d29"/>',
	"computo": '<rect x="5" y="5" width="14" height="14" rx="2"/><path d="M8 2v3m4-3v3m4-3v3M8 19v3m4-3v3m4-3v3M2 8h3m-3 4h3m-3 4h3M19 8h3m-3 4h3m-3 4h3"/><rect x="9" y="9" width="6" height="6" fill="#302d29"/>',
	"laboratorio": '<path d="M8 3h8v2h-2v5l6 9q1 2-2 2H6q-3 0-2-2l6-9V5H8z"/><path d="M8 15h8" stroke="#302d29"/>',
	"final": '<path d="m2 6 6 4 4-7 4 7 6-4-3 11H5zM6 20h12"/>',
	"Objetos": '<path d="m12 4 7 8-7 8-7-8z"/>',
	"Lugares": '<path d="m3 10 9-6 9 6zM5 18h14v3H5zM7 11h3v6H7zm7 0h3v6h-3z"/>',
}
static var cache := {}

static func textura(tipo: String, color: Color) -> Texture2D:
	if not cache.has(tipo):
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="72" height="72" viewBox="0 0 28 28"><circle cx="14" cy="14" r="13" fill="#242c2a" stroke="#eee8d7"/><g transform="translate(2 2)" fill="#%s" stroke="#%s" stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round">%s</g></svg>' % [color.to_html(false), color.to_html(false), FORMAS[tipo]]
		var imagen := Image.new()
		imagen.load_svg_from_string(svg)
		imagen.generate_mipmaps()
		cache[tipo] = ImageTexture.create_from_image(imagen)
	return cache[tipo]
