class_name BankAccount
extends RefCounted
## T-136: the savings account (data/gravelight/bank.json). The balance lives in the profile (ProfileSave.profile
## "bank": {"balance", "deposited", "withdrawn", "interest"}), so it is there in every later match. Deposits and
## withdrawals move Scrip with Economy.bank_move (never counted as earnings); interest is added by BankLedger at
## each round start.
## T-627 (the owner: the banks in Totenhafen and Kaltenbrunn "will hold different amounts"): every function that touches
## a balance takes the account it is about: "" the main one, or a key of bank.json "accounts", whose record lies in
## "bank"."accounts" and has the same shape.


static func cfg() -> Dictionary:
	return GLData.table("bank")


# ---------------------------------------------------------------- the bots' and companions' savings (T-177)
## A squad bot or a companion saves at the same counter, in an account of its own for this match only (never the
## human's profile: a bot's Scrip must not grow the owner's savings). Interest as the profile's (BankLedger, round
## start); a campaign hop pays it out into the Scrip it carries (Campaign.serialize_player); Economy.reset clears it.
static var _bots: Dictionary = {}   # pid -> balance


static func bot_balance(pid: int) -> int:
	return int(_bots.get(pid, 0))


static func reset_bots() -> void:
	_bots.clear()


## Pays `amount` (or as much as `pid` holds) into the bot's account; the amount moved (host / offline only).
static func bot_deposit(pid: int, amount: int) -> int:
	if closed_reason() != "" or not Net.is_authority():
		return 0
	var room: int = int(cfg().get("max_balance", 1000000)) - bot_balance(pid)
	var n: int = mini(mini(amount, Economy.get_scrip(pid)), room)
	if n <= 0:
		return 0
	Economy.bank_move(pid, -n)
	_bots[pid] = bot_balance(pid) + n
	return n


## Takes `amount` (or the whole balance if less) out to the bot's Scrip; the amount moved.
static func bot_withdraw(pid: int, amount: int) -> int:
	if closed_reason() != "" or not Net.is_authority():
		return 0
	var n: int = mini(amount, bot_balance(pid))
	if n <= 0:
		return 0
	Economy.bank_move(pid, n)
	_bots[pid] = bot_balance(pid) - n
	return n


## A round's interest on every bot account (BankLedger); the total added.
static func accrue_bots() -> int:
	if closed_reason() != "":
		return 0
	var c: Dictionary = cfg()
	var total: int = 0
	for pid: Variant in _bots.keys():
		var i: int = interest_for(bot_balance(int(pid)), rate_for(int(pid)), int(c.get("min_interest", 1)), int(c.get("max_balance", 1000000)))
		if i > 0:
			_bots[pid] = bot_balance(int(pid)) + i
			total += i
	return total


## Pure (T-177): what a bot does at the counter: > 0 deposits that much, < 0 withdraws that much, 0 nothing.
## `want` is the price of the next thing it wants (0 none), `keep` its reserve. It keeps keep + want in its pocket
## and banks the rest (at least `min_move`); it takes money out only when that makes `want` affordable.
static func bot_plan(pocket: int, saved: int, want: int, keep: int, min_move: int) -> int:
	var target: int = keep + maxi(0, want)
	if pocket < target:
		if want > 0 and saved > 0 and pocket + saved >= target:
			return -(target - pocket)
		return 0
	if pocket - target >= min_move:
		return pocket - target
	return 0


## The accounts there are, the main one first.
static func accounts() -> Array[String]:
	var out: Array[String] = [""]
	for k: String in (cfg().get("accounts", {}) as Dictionary).keys():
		if k != "" and not k.begins_with("_"):
			out.append(k)
	return out


static func account_name(acct: String) -> String:
	return str(((cfg().get("accounts", {}) as Dictionary).get(acct, {}) as Dictionary).get("name", "Main account"))


## A number an account may have of its own (bank.json accounts.<key>), else the bank's.
static func _num(acct: String, key: String, fallback: int) -> int:
	return int(((cfg().get("accounts", {}) as Dictionary).get(acct, {}) as Dictionary).get(key, cfg().get(key, fallback)))


static func _new_rec() -> Dictionary:
	return {"balance": 0, "deposited": 0, "withdrawn": 0, "interest": 0}


static func _rec(acct: String = "") -> Dictionary:
	var pr: Dictionary = ProfileSave.profile
	if not pr.has("bank") or not (pr["bank"] is Dictionary):
		pr["bank"] = _new_rec()
	if acct == "":
		return pr["bank"]
	var bank: Dictionary = pr["bank"]
	if not bank.get("accounts") is Dictionary:
		bank["accounts"] = {}
	var own: Dictionary = bank["accounts"]
	if not own.get(acct) is Dictionary:
		own[acct] = _new_rec()
	return own[acct]


static func balance(acct: String = "") -> int:
	return int(_rec(acct).get("balance", 0))


## What is in all of them together.
static func total() -> int:
	var n: int = 0
	for acct: String in accounts():
		n += balance(acct)
	return n


static func interest_earned(acct: String = "") -> int:
	return int(_rec(acct).get("interest", 0))


## T-586 (the owner: "every new player to start with at least 5,000 ... in there"): the bank opens the account with
## `starting_balance`. A profile that was never given it is brought up to it once: a new one from nothing, an older
## one from whatever it holds (one that holds more gets nothing). What was added is kept in the record ("opening"),
## so taking the money out does not bring it back. BankLedger calls this at the start of every match. The amount added.
static func open_account(acct: String = "") -> int:
	var r: Dictionary = _rec(acct)
	if r.has("opening"):
		return 0
	var add: int = maxi(0, mini(_num(acct, "starting_balance", 0), _num(acct, "max_balance", 1000000)) - balance(acct))
	r["opening"] = add
	r["balance"] = balance(acct) + add
	ProfileSave.save_profile()
	return add


## T-141: the teller of the branch on `map_id` (bank.json "tellers", matched by map id prefix; the default `teller`
## when the map has no row): {id (people.json), speaker (VO), display, name, construct (bool)}.
static func teller_for(map_id: String) -> Dictionary:
	var all: Dictionary = cfg().get("tellers", {})
	for k: Variant in all.keys():
		if map_id.begins_with(str(k)):
			return all[k]
	return cfg().get("teller", {})


## "" when the bank is open for business; else why not ("classic"). Online it is open (T-138): every player's
## balance is in their own profile; a client's Scrip moves on the host through Net._rpc_bank_req / _rpc_bank_state.
static func closed_reason() -> String:
	if bool(GLSettings.values.get("classic_rules", false)):
		return "classic"
	if EggMode.on():
		return "practice"   # T-181: the savings live in the profile; a practice match's fast rounds would farm interest
	return ""


## The interest on `bal` for one round (pure): rounded down, at least `min_i` on any balance, never past `cap`.
static func interest_for(bal: int, rate: float, min_i: int, cap: int) -> int:
	if bal <= 0 or bal >= cap:
		return 0
	return mini(maxi(min_i, int(floor(float(bal) * rate + 0.000001))), cap - bal)


## T-141: the rate a round pays `pid`: the base rate plus Ledger Lager II's `bank_interest_bonus` (pid < 0: base only).
static func rate_for(pid: int) -> float:
	var base: float = float(cfg().get("interest_per_round", 0.01))
	if pid < 0:
		return base
	return base + maxf(0.0, float(PerkManager.stat(pid, "bank_interest_bonus", 0.0)))


## T-141: Ledger Lager IV's severance (pure): what a down pays out of a balance of `bal`.
static func severance_for(bal: int, pct: float, cap: int) -> int:
	if bal <= 0 or pct <= 0.0:
		return 0
	return mini(cap, maxi(1, int(floor(float(bal) * pct + 0.000001))))


## Pays `amount` (or as much as `pid` has) into the account; the amount moved.
static func deposit(pid: int, amount: int, acct: String = "") -> int:
	if closed_reason() != "":
		return 0
	var room: int = _num(acct, "max_balance", 1000000) - balance(acct)
	var n: int = mini(mini(amount, Economy.get_scrip(pid)), room)
	if n <= 0:
		return 0
	if Net.is_client():
		_asked.append(acct)
		Net._rpc_bank_req.rpc_id(1, "deposit", n)   # the balance grows when the host confirms the Scrip left (on_host_reply)
		return n
	Economy.bank_move(pid, -n)
	var r: Dictionary = _rec(acct)
	r["balance"] = balance(acct) + n
	r["deposited"] = int(r.get("deposited", 0)) + n
	ProfileSave.save_profile()
	return n


## Takes `amount` (or the whole balance if less) out to `pid`'s Scrip; the amount moved.
static func withdraw(pid: int, amount: int, acct: String = "") -> int:
	if closed_reason() != "":
		return 0
	var n: int = mini(amount, balance(acct))
	if n <= 0:
		return 0
	if Net.is_client():
		var rc: Dictionary = _rec(acct)
		rc["balance"] = balance(acct) - n   # taken out now (no double spend while the request travels); refunded if refused
		ProfileSave.save_profile()
		_asked.append(acct)
		Net._rpc_bank_req.rpc_id(1, "withdraw", n)
		return n
	Economy.bank_move(pid, n)
	var r: Dictionary = _rec(acct)
	r["balance"] = balance(acct) - n
	r["withdrawn"] = int(r.get("withdrawn", 0)) + n
	ProfileSave.save_profile()
	return n


## A round's interest on every account (BankLedger); the total added.
static func accrue_all(pid: int = -1) -> int:
	var n: int = 0
	for acct: String in accounts():
		n += accrue(pid, acct, false)
	if n > 0:
		ProfileSave.save_in_play()   # T-638: once for all of them, and not in the round's first frame (it took 14 ms)
	return n


## A round's interest on one account; the amount added. `pid` is the saver whose tonics raise the rate (Ledger Lager
## II adds 2%); -1 pays the base rate.
static func accrue(pid: int = -1, acct: String = "", save: bool = true) -> int:
	if closed_reason() != "":
		return 0
	var i: int = interest_for(balance(acct), rate_for(pid), int(cfg().get("min_interest", 1)), _num(acct, "max_balance", 1000000))
	if i <= 0:
		return 0
	var r: Dictionary = _rec(acct)
	r["balance"] = balance(acct) + i
	r["interest"] = int(r.get("interest", 0)) + i
	if save:
		ProfileSave.save_profile()
	return i


## Host (T-138): a client's deposit / withdrawal, the Scrip side only (its balance lives in its own profile).
## A deposit moves at most the Scrip the client has; a withdrawal can't be checked against a balance the host
## never sees, so it is capped at max_balance per request (the client already took it from its balance).
## Returns the amount moved.
static func host_move_for(pid: int, op: String, amount: int) -> int:
	if closed_reason() != "" or not Net.is_host() or GameState.phase != GameState.Phase.PLAYING:
		return 0
	var n: int = clampi(amount, 0, int(cfg().get("max_balance", 1000000)))
	match op:
		"deposit":
			n = mini(n, Economy.get_scrip(pid))
			if n > 0:
				Economy.bank_move(pid, -n)
			return maxi(0, n)
		"withdraw":
			if n > 0:
				Economy.bank_move(pid, n)
			return n
	return 0


## Client (T-627): the accounts its requests on their way to the host are about, oldest first. The host only moves the
## Scrip and answers every request in turn, so it need not know of them. BankLedger empties it as a match begins.
static var _asked: Array[String] = []


## Client (T-138): the host's answer. A deposit lands in the balance; a refused (part of a) withdrawal goes back.
static func on_host_reply(op: String, asked: int, moved: int) -> void:
	var acct: String = _asked.pop_front() if not _asked.is_empty() else ""
	var r: Dictionary = _rec(acct)
	match op:
		"deposit":
			r["balance"] = balance(acct) + maxi(0, moved)
			r["deposited"] = int(r.get("deposited", 0)) + maxi(0, moved)
		"withdraw":
			r["balance"] = balance(acct) + maxi(0, asked - moved)
			r["withdrawn"] = int(r.get("withdrawn", 0)) + maxi(0, moved)
	ProfileSave.save_profile()


## T-141: Ledger Lager IV's severance: when `pid` goes down the bank pays `severance_pct` of the balance (capped at
## `severance_cap`) into their pocket on the spot, out of the account with the most in it. Nothing is taken from the player. The amount paid.
static func pay_severance(pid: int) -> int:
	if closed_reason() != "" or not Net.is_authority() or Net.is_online():
		return 0   # (online a client keeps its balance in its own profile: no severance there yet)
	var pct: float = float(PerkManager.stat(pid, "severance_pct", 0.0))
	var acct: String = ""
	for a: String in accounts():
		if balance(a) > balance(acct):
			acct = a
	var n: int = severance_for(balance(acct), pct, int(PerkManager.stat(pid, "severance_cap", 0)))
	if n <= 0:
		return 0
	var r: Dictionary = _rec(acct)
	r["balance"] = balance(acct) - n
	r["withdrawn"] = int(r.get("withdrawn", 0)) + n
	r["severance"] = int(r.get("severance", 0)) + n
	Economy.bank_move(pid, n)
	ProfileSave.save_profile()
	return n
