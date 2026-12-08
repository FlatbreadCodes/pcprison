extends RefCounted
## RaidLoot: one instance's loot (Milestone 9). Pure data, server only; raid_sessions.gd
## owns one per instance and changes it, nothing here touches the network or disk.
##
## generate() fills every loot spot of a map from its loot table (loot_tables.gd) with a
## seeded random generator: the same seed always gives the same items and quantities
## (only the stack uids differ: those are always new, ItemDB.new_uid()).
##
##   {"seed": int,
##    "containers": {spot: {"kind", "pos": Vector3, "c": container (inventory.gd), "opened": bool}},
##    "floor":      {spot: {"pos": Vector3, "c": container sized to its one stack}},
##    "floor_all":  [every floor spot that was given an item]}
##
## A floor item is kept as a tiny container of its own (as many slots as the item takes),
## so picking it up is an ordinary Inventory.quick_move: same checks, uid kept, totals
## conserved. Loot is never saved: when the instance closes, it's gone.

const Inventory := preload("res://scripts/items/inventory.gd")
const ItemDB := preload("res://scripts/items/item_db.gd")
const LootTables := preload("res://scripts/raid/loot_tables.gd")


## spots: raid_instance.loot_spots(). Returns the loot dictionary above.
static func generate(spots: Array, seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var loot := {"seed": seed, "containers": {}, "floor": {}, "floor_all": []}
	for spot: Dictionary in spots:
		var items := LootTables.roll(spot.table, rng)
		if spot.kind == "container":
			var c := Inventory.make(int(LootTables.container(spot.container).get("slots", 4)))
			for entry: Array in items:
				var r := Inventory.add(c, entry[0], int(entry[1]))
				if r.ok:
					c = r.c
			loot.containers[spot.name] = {"kind": spot.container, "pos": spot.pos, "c": c, "opened": false}
		elif spot.kind == "floor" and not items.is_empty():
			var def_id: String = items[0][0]
			var c := Inventory.make(Inventory.slots_of(def_id))
			var r := Inventory.add(c, def_id, mini(int(items[0][1]), Inventory.max_of(def_id)))
			if r.ok:
				loot.floor[spot.name] = {"pos": spot.pos, "c": r.c}
				loot.floor_all.append(spot.name)
	return loot


## Every container in the loot (containers and floor items), for audits and totals.
static func all_containers(loot: Dictionary) -> Array:
	var out: Array = []
	for name: String in loot.containers:
		out.append(loot.containers[name].c)
	for name: String in loot.floor:
		out.append(loot.floor[name].c)
	return out


## What one floor spot shows: [item id, qty, item name, colour] or null if nothing's there.
static func floor_item(loot: Dictionary, spot: String) -> Variant:
	var f: Dictionary = loot.floor.get(spot, {})
	if f.is_empty():
		return null
	var s := Inventory.stack(f.c, 0)
	if s.is_empty():
		return null
	var d := ItemDB.def(s.def)
	return [s.def, int(s.qty), str(d.get("name", s.def)), d.get("icon_color", Color(0.6, 0.6, 0.6))]


static func is_empty(c: Dictionary) -> bool:
	for s: Variant in c.slots:
		if s is Dictionary:
			return false
	return true
