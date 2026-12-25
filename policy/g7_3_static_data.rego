# G7.3 — Static data generators enforce domain invariants: positive copper <= 2^53 - 1,
# unique item IDs, valid factions, sell < npcBuy arbitrage sanity, up-to-date VendorData.lua,
# and THIRD_PARTY.md attribution.
package guardrails.g7_3

max_lua_copper := 9007199254740991

valid_factions := {"both", "alliance", "horde"}

valid_root if {
	is_object(input)
	is_object(object.get(input, "g7_3", null))
}

sec := input.g7_3 if valid_root

deny contains "G7.3: missing or non-object input.g7_3 section" if {
	not valid_root
}

valid_lists if {
	valid_root
	sp := object.get(sec, "sell_prices", null)
	ls := object.get(sec, "limited_stock", null)
	is_array(sp)
	count(sp) > 0
	is_array(ls)
	count(ls) > 0
}

deny contains "G7.3: sell_prices and limited_stock must be non-empty arrays" if {
	valid_root
	not valid_lists
}

valid_copper_int(v) if {
	is_number(v)
	v > 0
	v <= max_lua_copper
	round(v) == v
}

valid_sell_row(row) if {
	is_object(row)
	valid_copper_int(object.get(row, "item_id", null))
	valid_copper_int(object.get(row, "sell", null))
}

deny contains msg if {
	valid_root
	sp := object.get(sec, "sell_prices", null)
	is_array(sp)
	some idx, row in sp
	not valid_sell_row(row)
	msg := sprintf("G7.3: invalid sell_prices[%v] entry (%v); requires integer item_id > 0 and copper in [1, 2^53 - 1]", [idx, row])
}

deny contains msg if {
	valid_root
	sp := object.get(sec, "sell_prices", null)
	is_array(sp)
	some i, a in sp
	some j, b in sp
	i < j
	valid_sell_row(a)
	valid_sell_row(b)
	a.item_id == b.item_id
	msg := sprintf("G7.3: duplicate item_id %v in vendor_inputs.json sellPrices", [a.item_id])
}

valid_limited_row(row) if {
	is_object(row)
	valid_copper_int(object.get(row, "item_id", null))
	valid_copper_int(object.get(row, "npc_buy", null))
	fac := object.get(row, "faction", null)
	is_string(fac)
	fac in valid_factions
	nm := object.get(row, "name", null)
	is_string(nm)
	trim_space(nm) != ""
}

deny contains msg if {
	valid_root
	ls := object.get(sec, "limited_stock", null)
	is_array(ls)
	some idx, row in ls
	not valid_limited_row(row)
	msg := sprintf("G7.3: invalid limited_stock[%v] entry (%v); requires valid item_id, npc_buy, faction, and non-empty name", [idx, row])
}

deny contains msg if {
	valid_root
	ls := object.get(sec, "limited_stock", null)
	is_array(ls)
	some i, a in ls
	some j, b in ls
	i < j
	valid_limited_row(a)
	valid_limited_row(b)
	a.item_id == b.item_id
	msg := sprintf("G7.3: duplicate item_id %v in vendor_inputs.json limitedStock", [a.item_id])
}

deny contains msg if {
	valid_lists
	some s in sec.sell_prices
	valid_sell_row(s)
	some l in sec.limited_stock
	valid_limited_row(l)
	s.item_id == l.item_id
	s.sell >= l.npc_buy
	msg := sprintf("G7.3: item %v (%v) has vendor sellPrice (%v) >= npcBuy (%v) in vendor_inputs.json", [l.item_id, l.name, s.sell, l.npc_buy])
}

deny contains "G7.3: SellThat/Data/VendorData.lua is missing" if {
	valid_root
	object.get(sec, "vendor_data_exists", null) != true
}

deny contains "G7.3: SellThat/Data/VendorData.lua differs from tools/gen_vendor_data.py output; regenerate instead of editing by hand" if {
	valid_root
	object.get(sec, "vendor_data_exists", null) == true
	object.get(sec, "vendor_data_matches_generator", null) != true
}

deny contains "G7.3: THIRD_PARTY.md attribution file is missing or empty" if {
	valid_root
	object.get(sec, "third_party_credits_present", null) != true
}
