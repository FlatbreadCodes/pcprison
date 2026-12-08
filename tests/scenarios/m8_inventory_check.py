"""Checks the logs of tests/scenarios/m8_inventory.sh (REAL clients). Exit 1 on any failure."""
import json, os, re, sys

out = os.environ['OUT']
userdir = os.environ.get('USERDIR', '')
ITEMS = {i['id']: i for i in json.load(open('data/items/items.json'))['items']}
fails = 0


def check(ok, what):
    global fails
    print(("PASS " if ok else "FAIL ") + what)
    fails += 0 if ok else 1


def log(name):
    return open(f'{out}/m8i_{name}.log', errors='replace').read()


L = {n: log(n) for n in ['S1', 'A1', 'C1', 'B1', 'S2', 'A2', 'C2']}


def states(name):
    return [json.loads(m) for m in re.findall(r'INV (\{.*\})', L[name])]


def server_inv(name, who):
    return [json.loads(m) for m in re.findall(r'SERVER_INV %s (\{.*\})' % who, L[name])]


def stacks(c):
    return [s for s in (c or {}).get('slots', []) if s]


def totals(*conts):
    t = {}
    for c in conts:
        for s in stacks(c):
            t[s['def']] = t.get(s['def'], 0) + s['qty']
    return t


def uids(*conts):
    return [s['uid'] for c in conts for s in stacks(c)]


def used(c):
    n = 0
    for i, s in enumerate(c.get('slots', [])):
        if s:
            n += ITEMS.get(s['def'], {}).get('slots', 1)
    return n


def short(c):
    return ' '.join(f"{i}:{s['def']}x{s['qty']}" for i, s in enumerate((c or {}).get('slots', [])) if s)


A, C, B = states('A1'), states('C1'), states('B1')
A2, C2 = states('A2'), states('C2')
S1, S2 = L['S1'], L['S2']
# Cells go to inmates in the order they register. Ann and Cal start at the same moment,
# so either may be first: read which cell each got rather than assuming.
cell_in = lambda log, who: (re.search(r'\[Duty\] %s is in cell (W\d+)' % who, log) or [None, ''])[1]
ANN, CAL = cell_in(S1, 'Ann'), cell_in(S1, 'Cal')
results = lambda name: re.findall(r'\[Inventory\] (OK|Refused) #(\-?\d+): (.*)', L[name])
RA, RC, RB = results('A1'), results('C1'), results('B1')
said = lambda R, text: any(text in r[2] for r in R)

for name in ['S1', 'A1', 'C1', 'B1', 'S2', 'A2', 'C2']:
    check('SCRIPT ERROR' not in L[name], f"no script errors in {name}")

# 1. A new player's inventory.
check(A[0]['view'].get('bp', {}).get('size') == 12 and stacks(A[0]['view']['bp']) == [], "1. Ann starts with an empty 12-slot backpack")
check({ANN, CAL} == {'W1', 'W2'}, "Ann and Cal each get their own cell in the player wing (Ann %s, Cal %s)" % (ANN, CAL))
check(A[0]['view'].get('cell') == ANN and f'Open your stash at the footlocker in your cell ({ANN})' in A[0]['view'].get('st_why', ''), f"Ann has her own cell ({ANN}) in the player wing; the stash only opens at its footlocker")
# 2. Adding items.
took = re.findall(r'\[Inventory\] Ann: test supplies: \+(.*) \(backpack save', S1)
check(len(took) == 3, "2. Ann took 3 test bundles at the supply shelf (%d)" % len(took))
given = {}
for line in took:
    for part in line.split(', '):
        n, item = part.split(' ', 1)
        did = [k for k, v in ITEMS.items() if v['name'] == item][0]
        given[did] = given.get(did, 0) + int(n)
# 3/4. Filling slots and stack limits.
last_c = C[0]['view']['bp']
check(used(last_c) == 12, "3. Cal fills all 12 backpack slots (the basic tools take 2 each): %s" % short(last_c))
check(said(RC, 'Your backpack is full.'), "8. Cal's next bundle is refused: 'Your backpack is full.'")
over = [(s['def'], s['qty']) for st in A + C + B + A2 + C2 for c in [st['view'].get('bp'), st['view'].get('st')] for s in stacks(c) if s['qty'] > ITEMS[s['def']]['max_stack']]
check(over == [], "4. no stack ever goes over its item's stack limit (in any state any client saw)")
check(any(s['qty'] == 20 for s in stacks(last_c) if s['def'] == 'metal_scrap') and sum(1 for s in stacks(last_c) if s['def'] == 'metal_scrap') == 2,
      "4. Cal's metal scraps stack to 20 and then start a new stack")
check('No room for 1 Food supplies, 1 Basic tool' in ''.join(r[2] for r in RA), "7/8. a bundle that doesn't all fit: what fits is added, the rest is refused ('No room for 1 Food supplies, 1 Basic tool')")
# 5. Combining (and combining onto a full stack is refused).
check(said(RA, 'That stack is full (20)'), "5. putting scraps onto a full stack of 20 is refused")
check(re.search(r'Ann: moved bp\[1\] -> bp\[10\] x5 metal_scrap', S1) and 'meta' and any(s['def'] == 'metal_scrap' and s['qty'] == 9 for s in stacks(A[2]['view']['bp'])),
      "5. combining 5 scraps onto a stack of 4 makes 9")
# 6. Splitting.
check(re.search(r'Ann: split off bp\[10\] -> bp\[2\] x4 metal_scrap', S1) is not None, "6. splitting 4 scraps off into an empty slot")
a3 = A[3]['view']['bp']
check(len(set(uids(a3, A[3]['view'].get('st')))) == len(uids(a3, A[3]['view'].get('st'))), "6. after splits every stack has its own uid")
# 7. Partial transfer.
check(said(RA, 'Moved 8 of 12 Metal scraps (that stack is full)'), "7. moving 12 scraps onto a stash stack of 12: 8 go, 4 stay (partial transfer)")
# 9/10. Stash in and out.
check(re.search(r'Ann: transfer bp\[2\] -> st x9 electronics', S1) and said(RA, 'Put 9 Electronic components in your stash.'), "9. Ann moves 9 electronic components into her cell stash")
check(said(RA, 'Put 1 Basic tool in your stash.'), "9. the 2-slot basic tool goes into the stash too")
check(said(RA, 'Put 5 Bandages in your backpack.'), "10. and 5 bandages back from the stash into her backpack")
check(said(RA, 'A split part can only go in an empty slot or onto the same item.'), "a split onto a different item is refused")
# Conservation for Ann: everything she was given is still somewhere, exactly once.
final = [st for st in A if st['view'].get('st')][-1]['view']
check(totals(final['bp'], final['st']) == given, "Ann's backpack + stash hold exactly what she was given: %s vs %s" % (totals(final['bp'], final['st']), given))
check(len(uids(final['bp'], final['st'])) == len(set(uids(final['bp'], final['st']))), "no uid appears twice across Ann's backpack and stash")
srv = server_inv('S1', 'Ann')
check(all(totals(x['bp'], x['st']) == given or x['st'] == {} for x in srv) and srv[-1]['bp'] == final['bp'] and srv[-1]['st'] == final['st'],
      "the server's own copy matches what Ann's screen shows")
# 11. Privacy.
cal_at_ann = C[1]['view']
check('st' not in cal_at_ann and CAL in cal_at_ann.get('st_why', ''), f"11. Cal standing at Ann's footlocker gets no stash view (his own is in {CAL})")
check(re.search(r'Refused Cal \(#\d+\): Open your stash at the footlocker in your cell \(%s\)' % CAL, S1) is not None, "11. Cal's requests to use a stash there are refused")
check(not any(s['uid'] in uids(final['st']) for st in C + C2 for c in [st['view'].get('bp'), st['view'].get('st')] for s in stacks(c)),
      "11. none of Ann's stash items ever appear in Cal's game")
check("Officers don't have a cell stash." in B[-1]['view'].get('st_why', '') and said(RB, "Officers don't have a cell stash."), "11. Bea (officer) has no cell stash, even at Ann's footlocker")
check(stacks(B[-1]['view']['bp']) != [], "Bea (officer) still has a backpack (she took a bundle)")
# 17. Forged, repeated and replayed requests.
forged = [r for r in re.findall(r'\[Inventory\] Refused Cal \(#(-?\d+)\): (.*)', S1)]
texts = [t for _, t in forged]
check(sum('already handled' in t for t in texts) >= 1, "17. a request with an old number is refused as already handled")
check(sum('Invalid quantity' in t for t in texts) == 3, "17. quantities 999, -3 and 0 are refused")
check(sum('No such slot' in t for t in texts) == 2, "17. slots -1 and 99 are refused")
check(sum("isn't in that slot" in t for t in texts) >= 2, "17. made-up or stale item ids are refused")
check(sum('Malformed request' in t for t in texts) == 2, "17. wrong argument types and a made-up container are refused")
check(any('Hand items back at the test supply shelf' in t for t in texts), "17. handing an item back away from the shelf is refused")
check(states('C1')[-1]['view']['bp'] == last_c, "17. after all of Cal's forged requests his backpack is exactly as before")
rep = re.findall(r'\[Inventory\] (OK|Refused) #(\d+): (.*)', L['A1'])
dup = [r for r in rep if 'already handled' in r[2]]
check(re.search(r'Ann: moved bp\[9\] -> bp\[10\] x5 bandage', S1) and len(dup) == 1 and said(RA, "That item isn't in that slot any more."),
      "17. Ann's move sent twice with the same number runs once; sent again with a new number it finds the stack gone")
check(totals(A[-3]['view']['bp'], [st for st in A if st['view'].get('st')][-2]['view']['st']) == given if len(A) > 3 else False, "17. the replays didn't change Ann's totals")
# 12. Reconnect.
before_rejoin = [st for st in A if st['view'].get('st')]
check(re.search(r'Ann: lease released', S1) is not None or 'lease released' in S1, "Ann's lease is released when she leaves")
after_rejoin = A[-1]['view']
check(after_rejoin.get('bp') == final['bp'] and after_rejoin.get('st') == final['st'], "12. after leaving and rejoining, Ann's backpack and stash are the same (at her footlocker)")
check(len(re.findall(r'Loaded player-\w+ profile for Ann', S1)) == 1, "12. her profile is reloaded on rejoining")
# 13. Server restart.
a2 = A2[-1]['view']
check(a2.get('bp') == final['bp'] and a2.get('st') == final['st'], "13. after a server restart, Ann's backpack (profile) and stash (world) are exactly the same")
check(C2[-1]['view'].get('bp') == last_c, "13. so is Cal's full backpack")
check(cell_in(S2, 'Ann') == ANN and cell_in(S2, 'Cal') == CAL, "13. Ann and Cal keep their own cells after the restart (saved with the world)")
w = json.load(open(f'{out}/m8i_world_after_run2.json'))
cells = {v['name']: v['cell'] for v in w.get('player_cells', {}).values()}
check(w.get('save_version') == 3 and cells.get('Ann') == ANN and cells.get('Cal') == CAL, "the world save (version 3) records the player cells: %s" % cells)
check('inventory' not in json.dumps(w) and 'backpack' not in json.dumps(w), "no backpack data in the world save (it belongs to the profile)")
if userdir:
    prof = [p for p in os.listdir(f'{userdir}/player_profiles') if p.endswith('.json')]
    ann_id = re.search(r'Loaded (player-\w+) profile for Ann', S2).group(1)
    p = json.load(open(f'{userdir}/player_profiles/{ann_id}.json'))
    s = json.load(open(f'{userdir}/saves/m8test.stashes/{ann_id}.json'))
    check(p['profile_version'] == 3 and p['inventory']['backpack'] == final['bp'], "Ann's profile file (version 3 since Milestone 9) holds her backpack")
    check(s['identity'] == ann_id and s['world'] == 'm8test' and s['stash'] == final['st'], "her stash file is in the world's own stash folder, named by her identity")
    check(not os.path.exists(f'{userdir}/player_profiles/journal/{ann_id}.json'), "no transfer journal left behind")
    lease = json.load(open(f'{userdir}/player_profiles/leases/{ann_id}.json'))
    check(lease['server'] == '' and lease['epoch'] == 3, "her lease is released (epoch 3 after three sessions)")
print("M8 INVENTORY: %s" % ("PASS" if fails == 0 else "FAIL (%d)" % fails))
sys.exit(1 if fails else 0)
