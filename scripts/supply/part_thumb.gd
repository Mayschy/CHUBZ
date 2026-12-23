extends RefCounted
## Pictures of the parts: cells of assets/order_sheet.png in the order of Workshop.SHOP_ORDER.

const SHEET := preload("res://assets/order_sheet.png")
const CELL := Vector2(320,200)
static var _tiles := {}


static func region(id: String) -> Rect2:
	var n := Workshop.SHOP_ORDER.find(id)
	return Rect2(Vector2(n%6,floori(n/6.))*CELL,CELL)


## null while the sheet has no cell for a new part yet (tools/build_order_sheet.gd).
static func of(id: String) -> AtlasTexture:
	if not _tiles.has(id):
		var tile := AtlasTexture.new()
		tile.atlas = SHEET
		tile.region = region(id)
		_tiles[id] = tile if Rect2(Vector2.ZERO,SHEET.get_size()).encloses(tile.region) else null
	return _tiles[id]
