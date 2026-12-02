extends RefCounted
## Inventory: the rules for one slot container (a backpack or a cell stash).
## Pure functions on plain dictionaries, used only by the server; no networking,
## no files. inventory_service.gd decides *who* may do what and saves the result.
##
## A container:  {"size": 12, "slots": [null, {"uid": "it-...", "def": "fabric", "qty": 4}, null, ...]}
##   - "slots" has exactly "size" entries. A stack sits in one slot (its anchor).
##   - An item whose definition takes k slots (ItemDB "slots") also fills the k-1
##     slots after its anchor; those hold null in the data and are worked out by
##     occupancy(). It must fit inside the container.
##   - No weight. Identical items stack up to their max_stack; different items never
##     share a stack.
##
## Every change is made on a copy and returned with what happened, so the caller
## can check it (audit) and save it before it becomes real. Item quantities are
## conserved by every operation except add() (the server giving items) and
## take() (the server removing them); a move never creates or destroys anything.

const ItemDB := preload("res://scripts/items/item_db.gd")


static func make(size: int) -> Dictionary:
	var slots: Array = []
	slots.resize(size)
	return {"size": size, "slots": slots}


static func stack(c: Dictionary, slot: int) -> Dictionary:
	if slot < 0 or slot >= int(c.size):
		return {}
	var s: Variant = c.slots[slot]
	return s if s is Dictionary else {}


static func slots_of(def_id: String) -> int:
	var d := ItemDB.def(def_id)
	return int(d.get("slots", 1))


static func max_of(def_id: String) -> int:
	var d := ItemDB.def(def_id)
	return int(d.get("max_stack", 1))


## For each slot: the anchor slot of the stack covering it, or -1 if empty.
## `skip` = an anchor to leave out (as if that stack had been lifted).
static func occupancy(c: Dictionary, skip := -1) -> Array:
	var occ: Array = []
	occ.resize(int(c.size))
	occ.fill(-1)
	for i in int(c.size):
		var s: Variant = c.slots[i]
		if s is Dictionary and i != skip:
			for k in slots_of(s.def):
				if i + k < int(c.size):
					occ[i + k] = i
	return occ


## True if a k-slot item could be anchored at `slot` given the occupancy.
static func _fits(occ: Array, slot: int, k: int) -> bool:
	if slot < 0 or slot + k > occ.size():
		return false
	for j in k:
		if occ[slot + j] != -1:
			return false
	return true


## The first slot a k-slot item fits in, or -1.
static func _first_free(occ: Array, k: int) -> int:
	for i in occ.size():
		if _fits(occ, i, k):
			return i
	return -1


static func used_slots(c: Dictionary) -> int:
	return occupancy(c).filter(func(a: int) -> bool: return a != -1).size()


## Total quantity of each item id.
static func totals(containers: Array) -> Dictionary:
	var out := {}
	for c: Dictionary in containers:
		for s: Variant in c.slots:
			if s is Dictionary:
				out[s.def] = int(out.get(s.def, 0)) + int(s.qty)
	return out


## Every uid in the containers, in order (duplicates included).
static func uids(containers: Array) -> Array:
	var out: Array = []
	for c: Dictionary in containers:
		for s: Variant in c.slots:
			if s is Dictionary:
				out.append(s.uid)
	return out


## Checks a container read from a save (or about to be saved). Returns "" or the problem.
## `strict` also checks that stacks are within their item's limits (true for anything
## the server just changed; false for old data, which may be kept as it is).
static func check(c: Variant, strict := true) -> String:
	if not (c is Dictionary) or not (c.get("slots") is Array) or typeof(c.get("size")) not in [TYPE_INT, TYPE_FLOAT]:
		return "not a container"
	if int(c.size) != c.slots.size() or int(c.size) < 1:
		return "size %s doesn't match its %d slots" % [str(c.size), c.slots.size()]
	var occ: Array = []
	occ.resize(int(c.size))
	occ.fill(-1)
	for i in int(c.size):
		var s: Variant = c.slots[i]
		if s == null:
			continue
		if not (s is Dictionary) or not ItemDB.is_uid(s.get("uid")) or typeof(s.get("def")) != TYPE_STRING or typeof(s.get("qty")) not in [TYPE_INT, TYPE_FLOAT]:
			return "slot %d holds something that isn't an item stack" % i
		if int(s.qty) < 1 or float(s.qty) != floorf(float(s.qty)):
			return "slot %d has a quantity of %s" % [i, str(s.qty)]
		if strict and not ItemDB.has(s.def):
			return "slot %d holds an unknown item '%s'" % [i, s.def]
		if strict and int(s.qty) > max_of(s.def):
			return "slot %d has %d %s (most is %d)" % [i, int(s.qty), s.def, max_of(s.def)]
		var k := slots_of(s.def)
		for j in k:
			if i + j >= int(c.size):
				return "slot %d's item runs past the end" % i
			if occ[i + j] != -1:
				return "slot %d's item overlaps another" % i
			occ[i + j] = i
	return ""


## Checks containers together: each is valid and no uid appears twice. "" or the problem.
static func audit(containers: Array, strict := true) -> String:
	for c in containers:
		var problem := check(c, strict)
		if problem != "":
			return problem
	var seen := {}
	for uid in uids(containers):
		if seen.has(uid):
			return "item %s appears twice" % uid
		seen[uid] = true
	return ""


## Normalises numbers read from JSON (floats) into ints, in place.
static func normalise(c: Dictionary) -> void:
	c.size = int(c.size)
	for s: Variant in c.slots:
		if s is Dictionary:
			s.qty = int(s.qty)


## A container grown to at least `size` slots (never shrunk: nothing is ever dropped).
static func ensure_size(c: Dictionary, size: int) -> void:
	while int(c.size) < size:
		c.slots.append(null)
		c.size = int(c.size) + 1


# --- Changes. Each returns {"ok": bool, "error": String, ...}; containers are copies. ---

## Moves `qty` of the stack `uid` at src[src_slot] to dst[dst_slot] (dst may be src).
## Empty target: places it (a split if qty is less than the stack, with a new uid).
## Same item: combines up to the max stack (a partial move leaves the rest behind).
## Different item: swaps the two stacks, only when moving the whole stack.
## Returns {"ok", "error", "src", "dst", "moved"}; for a move inside one container "src" and "dst" are the same dictionary.
static func move(src: Dictionary, src_slot: int, dst: Dictionary, dst_slot: int, qty: int, uid: String, src_is_stash := false, dst_is_stash := false) -> Dictionary:
	var same := is_same(src, dst)
	var a := src.duplicate(true)
	var b := a if same else dst.duplicate(true)
	var s := stack(a, src_slot)
	if s.is_empty() or s.uid != uid:
		return _err("that item isn't in that slot any more")
	if qty < 1 or qty > int(s.qty):
		return _err("invalid quantity")
	if dst_slot < 0 or dst_slot >= int(b.size):
		return _err("no such slot")
	if dst_is_stash and not bool(ItemDB.def(s.def).get("stashable", true)):
		return _err("%s can't be kept in a stash" % ItemDB.def(s.def).get("name", s.def))
	var whole := qty == int(s.qty)
	var d := stack(b, dst_slot)
	if same and dst_slot == src_slot:
		return _err("that's the same slot")
	if not d.is_empty():
		if d.def == s.def and max_of(s.def) > 1:
			var room := max_of(s.def) - int(d.qty)
			if room <= 0:
				return _err("that stack is full (%d)" % max_of(s.def))
			var n := mini(room, qty)
			d.qty = int(d.qty) + n
			s.qty = int(s.qty) - n
			if int(s.qty) == 0:
				a.slots[src_slot] = null
			return _done(a, b, n, "")
		if not whole:
			return _err("a split part can only go in an empty slot or onto the same item")
		# Swap: each must fit where the other was.
		a.slots[src_slot] = null
		b.slots[dst_slot] = null
		var occ_a := occupancy(a)
		var occ_b := occ_a if same else occupancy(b)
		if not _fits(occ_b, dst_slot, slots_of(s.def)):
			return _err("not enough room to swap")
		b.slots[dst_slot] = s
		occ_a = occupancy(a)
		if not _fits(occ_a, src_slot, slots_of(d.def)):
			return _err("not enough room to swap")
		if src_is_stash and not bool(ItemDB.def(d.def).get("stashable", true)):
			return _err("%s can't be kept in a stash" % ItemDB.def(d.def).get("name", d.def))
		a.slots[src_slot] = d
		return _done(a, b, qty, "swapped")
	# Empty target slot (it may still be covered by another stack's extra slots).
	var occ := occupancy(b, src_slot if same and whole else -1)
	if not _fits(occ, dst_slot, slots_of(s.def)):
		return _err("not enough room there (%s takes %d slots)" % [ItemDB.def(s.def).get("name", s.def), slots_of(s.def)] if slots_of(s.def) > 1 else "that slot is taken")
	if whole:
		a.slots[src_slot] = null
		b.slots[dst_slot] = s
	else:
		s.qty = int(s.qty) - qty
		b.slots[dst_slot] = {"uid": ItemDB.new_uid(), "def": s.def, "qty": qty}
	return _done(a, b, qty, "" if whole else "split")


## Moves a whole stack to another container: first onto stacks of the same item
## there, then into the first free place. Whatever doesn't fit stays where it was
## (a partial transfer). Returns {"ok", "error", "src", "dst", "moved"}.
static func quick_move(src: Dictionary, src_slot: int, dst: Dictionary, uid: String, dst_is_stash := false) -> Dictionary:
	if is_same(src, dst):
		return _err("same container")
	var a := src.duplicate(true)
	var b := dst.duplicate(true)
	var s := stack(a, src_slot)
	if s.is_empty() or s.uid != uid:
		return _err("that item isn't in that slot any more")
	if dst_is_stash and not bool(ItemDB.def(s.def).get("stashable", true)):
		return _err("%s can't be kept in a stash" % ItemDB.def(s.def).get("name", s.def))
	var moved := 0
	var cap := max_of(s.def)
	if cap > 1:
		for i in int(b.size):
			var d := stack(b, i)
			if not d.is_empty() and d.def == s.def and int(d.qty) < cap:
				var n := mini(cap - int(d.qty), int(s.qty))
				d.qty = int(d.qty) + n
				s.qty = int(s.qty) - n
				moved += n
				if int(s.qty) == 0:
					break
	if int(s.qty) > 0:
		var at := _first_free(occupancy(b), slots_of(s.def))
		if at != -1:
			moved += int(s.qty)
			b.slots[at] = s.duplicate()   # the rest keeps its uid: it's the same stack
			s.qty = 0
	if moved == 0:
		return _err("no room")
	if int(s.qty) == 0:
		a.slots[src_slot] = null
	return _done(a, b, moved, "" if int(s.qty) == 0 else "partial")


## Server gives items: fills stacks of the same item, then free slots (new uids).
## Returns {"ok", "error", "c", "added"}; ok if at least one fitted.
static func add(c: Dictionary, def_id: String, qty: int) -> Dictionary:
	if not ItemDB.has(def_id) or qty < 1:
		return _err("unknown item")
	var a := c.duplicate(true)
	var left := qty
	var cap := max_of(def_id)
	if cap > 1:
		for i in int(a.size):
			var d := stack(a, i)
			if not d.is_empty() and d.def == def_id and int(d.qty) < cap:
				var n := mini(cap - int(d.qty), left)
				d.qty = int(d.qty) + n
				left -= n
				if left == 0:
					break
	while left > 0:
		var at := _first_free(occupancy(a), slots_of(def_id))
		if at == -1:
			break
		var n := mini(cap, left)
		a.slots[at] = {"uid": ItemDB.new_uid(), "def": def_id, "qty": n}
		left -= n
	if left == qty:
		return _err("no room")
	return {"ok": true, "error": "", "c": a, "added": qty - left}


## Server removes a whole stack (handing it back at the supply shelf).
static func take(c: Dictionary, slot: int, uid: String) -> Dictionary:
	var a := c.duplicate(true)
	var s := stack(a, slot)
	if s.is_empty() or s.uid != uid:
		return _err("that item isn't in that slot any more")
	a.slots[slot] = null
	return {"ok": true, "error": "", "c": a, "taken": s}


static func _err(text: String) -> Dictionary:
	return {"ok": false, "error": text}


static func _done(a: Dictionary, b: Dictionary, moved: int, note: String) -> Dictionary:
	return {"ok": true, "error": "", "src": a, "dst": b, "moved": moved, "note": note}
