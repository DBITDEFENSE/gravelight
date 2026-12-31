class_name BankLedger
extends Node
## T-136: the savings account's interest, on every map: at each round start the balance grows by 1%
## (BankAccount.accrue). The match's last round counts once; round 1 counts too (the round you start in).

var map: MapRoot
var last_interest: int = 0
## T-586: what the bank put into new accounts as this match began (BankAccount.open_account), and into how many (T-627:
## Kaltenbrunn's and Totenhafen's are accounts of their own); 0 in every later one.
var opened: int = 0
var opened_n: int = 0
var _paid_round: int = -1


func setup(m: MapRoot) -> void:
	map = m
	BankAccount._asked.clear()
	for acct: String in BankAccount.accounts():
		var n: int = BankAccount.open_account(acct)
		opened += n
		opened_n += int(n > 0)
	GLBus.round_started.connect(_on_round)


func _on_round(r: int, _special: bool) -> void:
	if r == _paid_round or GameState.phase != GameState.Phase.PLAYING:
		return
	_paid_round = r
	var saver: int = map.player.player_id if map != null and map.player != null else -1
	if opened > 0 and saver >= 0 and BankAccount.closed_reason() == "":
		# (said before the round's interest: the slip shows what the bank put in, the next one what it earned)
		GLBus.bonus_awarded.emit(saver, &"bank_interest", 0, ("ACCOUNT OPENED  \u00b7  %d IN ALL YOUR BANKS" % BankAccount.total()) if opened_n == 1 else "%d BANK ACCOUNTS OPENED  \u00b7  %d IN ALL" % [opened_n, BankAccount.total()])
		opened = 0
	last_interest = BankAccount.accrue_all(saver)   # (T-141: Ledger Lager II adds 2% for the saver who holds it)
	BankAccount.accrue_bots()   # T-177: the squad's and the companions' own savings
	if last_interest > 0 and map != null and map.player != null:
		# a typed slip by the Scrip (amount 0: it is not in your pocket, it is in the bank)
		GLBus.bonus_awarded.emit(map.player.player_id, &"bank_interest", 0, "SAVINGS +%d  ·  %d IN ALL YOUR BANKS" % [last_interest, BankAccount.total()])
