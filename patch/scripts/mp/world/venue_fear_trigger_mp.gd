extends "res://scripts/triggers/trigger_area.gd"
## Fear's phase snapshot owns these six working triggers; FS keeps the original
## save_vars/load_vars. Do not let delayed NWS one-shot deltas undo cancellation.
func mp_syncs_itself() -> bool: return true
