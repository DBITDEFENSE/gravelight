#!/usr/bin/env python3
"""T-354: writes the `brass` and `move_sound` sections of data/gravelight/gunfeel.json (text splice: no other
section is touched) and the slider rows of data/gravelight/feel/brass.json. Run from the repo root after editing
the dicts below:  python tools/u25_brass_data.py"""
import json
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GF = os.path.join(ROOT, "data", "gravelight", "gunfeel.json")
FB = os.path.join(ROOT, "data", "gravelight", "feel", "brass.json")

BRASS_METAL = {"albedo": [0.90, 0.69, 0.28], "metallic": 0.55, "roughness": 0.38}
STEEL = {"albedo": [0.30, 0.34, 0.28], "metallic": 0.45, "roughness": 0.55}
HULL_RED = {"albedo": [0.72, 0.10, 0.08], "metallic": 0.0, "roughness": 0.7}
HULL_GREEN = {"albedo": [0.10, 0.42, 0.18], "metallic": 0.0, "roughness": 0.7}


def fam(name, length, body_r, rim_r, neck_r, mat=BRASS_METAL, shoulder=0.62, speed_k=1.0, spin_k=1.0, pitch=(0.95, 1.1), kind="brass", **extra):
    d = {"name": name, "shape": "case", "kind": kind, "length_m": length, "body_r_m": body_r, "rim_r_m": rim_r, "neck_r_m": neck_r,
         "shoulder_at": shoulder, "material": mat, "speed_k": speed_k, "spin_k": spin_k, "tink_pitch": list(pitch)}
    d.update(extra)
    return d


FAMILIES = {
    "9mm": fam("9 mm", 0.0195, 0.0050, 0.0050, 0.0047, shoulder=0.95, speed_k=1.0, spin_k=1.2, pitch=(1.12, 1.3)),
    "45": fam(".45 ACP", 0.0228, 0.0060, 0.0060, 0.0058, shoulder=0.97, speed_k=0.95, spin_k=1.1, pitch=(0.98, 1.12)),
    "30carbine": fam(".30 Carbine", 0.0328, 0.0048, 0.0049, 0.0042, shoulder=0.85, pitch=(1.0, 1.15)),
    "3006": fam(".30-06", 0.0633, 0.0060, 0.0060, 0.0039, shoulder=0.68, speed_k=1.05, spin_k=0.9, pitch=(0.8, 0.95)),
    "792": fam("7.92 mm", 0.0570, 0.0060, 0.0060, 0.0042, shoulder=0.7, speed_k=1.05, spin_k=0.9, pitch=(0.82, 0.97)),
    "792short": fam("7.92 mm short", 0.0330, 0.0060, 0.0060, 0.0042, shoulder=0.6, pitch=(0.95, 1.1)),
    "762x25": fam("7.62 x 25", 0.0250, 0.0050, 0.0050, 0.0042, mat=STEEL, shoulder=0.78, spin_k=1.15, pitch=(1.05, 1.2)),
    "762x54r": fam("7.62 x 54 R", 0.0537, 0.0062, 0.0072, 0.0045, mat=STEEL, shoulder=0.68, speed_k=1.05, spin_k=0.9, pitch=(0.8, 0.95)),
    "303": fam(".303", 0.0564, 0.0058, 0.0069, 0.0043, shoulder=0.66, speed_k=1.05, spin_k=0.9, pitch=(0.82, 0.97)),
    "455": fam(".455 Webley", 0.0193, 0.0060, 0.0069, 0.0058, shoulder=0.97, pitch=(0.95, 1.1)),
    "145": fam("14.5 mm", 0.1140, 0.0134, 0.0138, 0.0090, shoulder=0.72, speed_k=0.7, spin_k=0.4, pitch=(0.6, 0.75)),
    "12ga_red": fam("12 gauge (red hull)", 0.0700, 0.0103, 0.0108, 0.0100, mat=BRASS_METAL, kind="hull", base_h_m=0.0160,
                    hull_material=HULL_RED, shoulder=1.0, speed_k=0.8, spin_k=0.6, pitch=(0.9, 1.05)),
    "12ga_green": fam("12 gauge (green hull)", 0.0700, 0.0103, 0.0108, 0.0100, mat=BRASS_METAL, kind="hull", base_h_m=0.0160,
                      hull_material=HULL_GREEN, shoulder=1.0, speed_k=0.8, spin_k=0.6, pitch=(0.9, 1.05)),
    "clip_enbloc": {"name": "M1 en-bloc clip", "shape": "clip", "kind": "clip", "length_m": 0.0830, "width_m": 0.0240,
                    "height_m": 0.0150, "wall_m": 0.0012, "material": {"albedo": [0.42, 0.43, 0.42], "metallic": 0.8, "roughness": 0.42},
                    "speed_k": 1.0, "spin_k": 1.0, "tink_pitch": [0.9, 1.1]},
}

WEAPONS = {
    "m1911": "45", "walther_p38": "9mm", "webley": "455", "luger_p08": "9mm", "kar98k": "792", "m1_garand": "3006",
    "gewehr43": "792", "m1_carbine": "30carbine", "mp40": "9mm", "thompson": "45", "stg44": "792short",
    "trench_gun": "12ga_red", "bar": "3006", "ppsh41": "762x25", "mg42": "792", "m1919": "3006",
    "sawed_off": "12ga_green", "type100": "9mm", "fg42": "792", "mosin_nagant": "762x54r", "bren": "303",
    "sten": "9mm", "ptrs41": "145", "springfield": "3006", "panzerschreck": "none", "flamethrower": "none",
    "ashlight": "none", "totenglocke": "none", "elmsfeuer": "none", "lodestone": "none", "undertow": "none",
    # T-628
    "schnellfeuer": "762x25", "auto5": "12ga_red", "drilling": "12ga_green", "owen": "9mm", "grease_gun": "45", "svt40": "762x54r", "dp28": "762x54r", "bazooka": "none",
}

BRASS = {
    "_doc": "T-354 (UPDATE 25 section 5): the ejected brass. `cap` = most casings alive at once, by quality (the web / Compatibility profile takes the smaller of its row and the quality row); the OLDEST is recycled when full. `life_s` / `fade_s`: how long a case lies and how long it takes to shrink away. The simulation is a fixed `step_hz` grid per casing (gravity, exact drag, a swept ray per step so nothing tunnels, bounce by surface, roll, settle flat), so 30, 60 and 144 fps give the same landing. `eject`: the speed ranges in the gun's frame (right / up / back, m/s) plus spin (rad/s per axis); `ports[weapon]` overrides a range for a gun whose port is elsewhere (the Bren and the M1919 throw down). `families`: one row per cartridge (metres; `shape` case or clip, `kind` brass / hull / clip picks the landing sound); `weapons`: the family of every weapon (`none` = nothing leaves the gun; the one place and the one reader, CasingPool.family_for); `kind_default`: the family of a holder's old pistol / rifle / shell kind for an unknown id; `reload_eject`: cases dropped by a break-open reload. Classic keeps vfx.json casings as it was, now unread (life 2.4 and the 16 per kind were replaced by this section in both presets: the order asks for ~10 s and 64 for the Garand scene, not only for Heavy).",
    "cap": {"high": 64, "medium": 48, "low": 24, "web": 16},
    "remote_cap": 12,
    "remote_max_dist_m": 30.0,
    "remote_cycle": {"bolt": {"k": 0.9, "min": 0.35, "max": 1.1, "at": 0.45, "rpm_default": 50.0, "per_minute": 60.0}, "pump": {"k": 0.8, "min": 0.3, "max": 0.8, "at": 0.4, "rpm_default": 60.0, "per_minute": 60.0}},
    "slots": 96,
    "classify_cache_max": 512,
    "mesh": {"segments": 8, "rim_h_k": 0.06, "rim_h_min_m": 0.0009, "rim_h_max_m": 0.002, "groove_k": 0.88, "crimp_k": 0.04,
             "crimp_r_k": 0.9, "mouth_k": 0.82, "mouth_depth_k": 0.08, "straight_at": 0.9, "shoulder_len_k": 0.14, "lip_k": 0.45},
    "life_s": 10.0,
    "fade_s": 1.0,
    "size_k": 1.3,
    "gravity": 9.8,
    "drag": 0.6,
    "step_hz": 60.0,
    "max_steps": 12,
    "mask": 257,
    "cast_k": 0.35,
    "skin_k": 1.25,
    "bounce": 0.4,
    "eject": {"right": [1.6, 2.6], "up": [1.3, 2.2], "back": [-0.2, 0.5], "spin": [18.0, 6.0, 25.0], "speed_k": 1.0, "spin_k": 1.0},
    "ports": {
        "m1_garand": {"right": [1.2, 2.0], "up": [2.2, 3.0], "back": [-0.1, 0.3]},
        "bren": {"right": [0.2, 0.8], "up": [-1.4, -0.6], "back": [-0.2, 0.3]},
        "m1919": {"right": [0.3, 1.0], "up": [-1.0, -0.2], "back": [-0.2, 0.3]},
        "mg42": {"right": [0.8, 1.6], "up": [-0.5, 0.6], "back": [-0.2, 0.4]},
        "trench_gun": {"right": [1.2, 2.0], "up": [0.8, 1.5], "back": [-0.1, 0.4]},
        "ppsh41": {"right": [2.0, 3.2], "up": [1.0, 1.8], "back": [-0.2, 0.5]},
        "ptrs41": {"right": [1.4, 2.2], "up": [0.6, 1.2], "back": [-0.1, 0.3]},
    },
    "contact": {"rest_speed": 0.9, "sleep_speed": 0.06, "settle_rate": 14.0, "spin_loss": 0.5, "tangent_loss": 0.35,
                "flat_min_y": 0.7, "sleep_tilt": 0.05, "spin_decay": 8.0, "wake_check_s": 0.5, "wake_probe_m": 0.03, "axis_skid": 18.0},
    "surfaces": {
        "stone": {"bounce": 1.0, "roll": 2.5},
        "metal": {"bounce": 1.15, "roll": 2.0},
        "wood": {"bounce": 0.8, "roll": 3.5},
        "snow": {"bounce": 0.15, "roll": 14.0},
        "hay": {"bounce": 0.1, "roll": 16.0},
        "earth": {"bounce": 0.3, "roll": 9.0},
        "water": {"bounce": 0.0, "roll": 22.0},
    },
    "tink": {"max_dist_m": 22.0, "per_second": 10, "min_gap_s": 0.04, "min_speed": 1.0, "per_casing": 2, "db": 0.0,
             "vel_ref": 3.0, "vel_db": [-12.0, 3.0], "jitter": 0.12, "second_db": -6.0},
    "families": FAMILIES,
    "weapons": WEAPONS,
    "kind_default": {"pistol": "9mm", "rifle": "792", "shell": "12ga_red"},
    "reload_eject": {"sawed_off": 2, "webley": 6, "default": 2},
    "clip": {"vel": [0.6, 2.4, 0.3], "spin": [9.0, 14.0, 7.0], "family": "clip_enbloc"},
}

SURFACES = {
    "declared": ["snow", "wood", "stone", "metal", "hay", "earth", "water"],
    "alias": {"plaster": "stone", "glass": "stone", "concrete": "stone", "cloth": "hay", "carpet": "hay", "sand": "earth",
              "dirt": "earth", "gravel": "earth", "grass": "earth", "mud": "earth", "ice": "snow"},
    "animatable": "metal",
    "no_floor": "stone",
    "floor_ray": {"up_m": 0.3, "down_m": 0.9, "mask": 257},
    "rules": [
        {"surface": "metal", "contains": ["lift", "cage", "grate", "catwalk", "deck", "boxcar", "locomotive", "fuselage", "turbine"]},
        {"surface": "ground", "begins": ["ground"]},
        {"surface": "hay", "contains": ["bale", "straw", "hayloft", "haypile"]},
        {"surface": "stone", "contains": ["hearth", "chimney", "stone", "altar", "font", "salt", "core", "chapel", "ramp", "corr"]},
        {"surface": "wood", "contains": ["hay", "bed", "table", "bunk", "pew", "stall", "loft", "plank", "board", "trunk", "cart"]},
        # T-354: rules added after the old five, so a name that matched before resolves as before; they catch what used
        # to fall to the map default (the cellar floor on Map 0, the hull of the U-boat, the flooded basin, the pier ...)
        {"surface": "water", "contains": ["basin", "flood", "tidepool"]},
        {"surface": "snow", "contains": ["snow", "drift"]},
        {"surface": "metal", "contains": ["hull", "wing", "bomber", "wreck", "cncol", "truck", "tank_", "conveyor", "diesel", "cradle", "perch", "gangway", "shaft", "kranich", "impeller", "flatcar", "jig", "cutter", "gutline", "pump"]},
        {"surface": "stone", "contains": ["cellar", "slab", "hangar", "runway", "apron", "tarmac", "silo", "pens", "massface", "floor_domes"]},
        {"surface": "wood", "contains": ["pier", "quay", "jetty", "boardwalk", "office", "stage", "shack"]},
        {"surface": "earth", "contains": ["regolith", "rim_", "caliche", "dirt", "gravel", "crater", "berm", "rubble"]},
    ],
    "map_rules": {"map04c_groomlake": [{"surface": "earth", "begins": ["salt_"]}]},
    "ground": {"open": {"default": "snow", "map04a_thalbach": "earth", "map04b_kranich": "metal", "map04c_groomlake": "earth", "map04d_mondlicht": "earth"}, "roofed": {"default": "stone", "map00_crossroads": "wood"},
               "straw_roofs": ["stbroof", "hayloft"], "straw": "hay", "probe": {"from_m": 2.0, "len_m": 10.0}},
    "default": {"default": "stone", "map00_crossroads": "wood", "map04b_kranich": "metal"},
    "brass_keys": {"brass": "brass_tink_", "hull": "hull_tink_", "clip": "clip_land_", "legacy": "casing_tink"},
}

MOVE_SOUND = {
    "_doc": "T-354 (UPDATE 25 section 5): movement sound. `surfaces`: the ONE floor-surface table of the footsteps and the brass (SurfaceTable): declared surfaces, aliases, ordered name rules, what open and roofed Ground is per map, the map default, the key prefixes of the landing sounds. `rattle`: gear rattle on every footfall of the local player (a one-shot, not a loop), louder with speed, quieter crouched, silent prone, sliding and crouch-walking slowly. `cloth`: the sound of sprint start / stop and of the aim edges (read from Player.sprinting and WeaponHolder.ads_t by MoveSound). `dive`: the dive's whoosh, thud, grunt and the get-up cloth (they play when Player.diving exists and flips; MoveSound.dive_cue(kind) is the explicit call). Levels of the sounds themselves are volume_db in audio.json, measured against the footsteps (-33.0 LUFS momentary) with gravelight/tools_src/u25_sound_levels.py.",
    "surfaces": SURFACES,
    "rattle": {"key": "gear_rattle", "key_sprint": "gear_rattle_sprint", "min_speed": 1.2, "full_speed": 7.0, "db_slow": -10.0,
               "db_full": 0.0, "crouch_db": -8.0, "crouch_silent_below": 3.2, "sprint_extra_db": 2.0, "level_db": 0.0, "jitter": 0.05},
    "cloth": {"min_gap_s": 0.3, "sprint_min_s": 0.4, "sprint_min_speed": 3.0, "aim_in_at": 0.15, "aim_out_at": 0.8,
              "level_db": 0.0, "jitter": 0.05},
    "dive": {"gap_s": 0.3, "getup_delay_s": 0.25, "level_db": 0.0, "jitter": 0.05, "land_ref_speed": 6.0, "land_db_per_mps": 0.5, "land_db_range": [-6.0, 4.0]},
}

SCHEMA = {
    "gunfeel.brass.life_s": {"label": "Brass lies for (s)", "min": 1.0, "max": 30.0, "step": 0.5},
    "gunfeel.brass.cap.high": {"label": "Brass cap (high)", "min": 8, "max": 96, "step": 1},
    "gunfeel.brass.cap.web": {"label": "Brass cap (web)", "min": 4, "max": 64, "step": 1},
    "gunfeel.brass.bounce": {"label": "Brass bounce", "min": 0.0, "max": 0.9, "step": 0.01},
    "gunfeel.brass.size_k": {"label": "Brass size", "min": 0.5, "max": 3.0, "step": 0.05},
    "gunfeel.brass.eject.speed_k": {"label": "Eject speed", "min": 0.3, "max": 2.5, "step": 0.05},
    "gunfeel.brass.eject.spin_k": {"label": "Eject spin", "min": 0.0, "max": 3.0, "step": 0.05},
    "gunfeel.brass.tink.db": {"label": "Brass tink level (dB)", "min": -24.0, "max": 6.0, "step": 0.5},
    "gunfeel.brass.tink.per_second": {"label": "Tinks per second (budget)", "min": 1, "max": 30, "step": 1},
    "gunfeel.move_sound.rattle.level_db": {"label": "Gear rattle level (dB)", "min": -24.0, "max": 6.0, "step": 0.5},
    "gunfeel.move_sound.cloth.level_db": {"label": "Cloth level (dB)", "min": -24.0, "max": 6.0, "step": 0.5},
    "gunfeel.move_sound.dive.level_db": {"label": "Dive sounds level (dB)", "min": -24.0, "max": 6.0, "step": 0.5},
}


def block(name, obj):
    body = json.dumps(obj, indent=2, ensure_ascii=False)
    body = "\n".join(("  " + ln) if i else ln for i, ln in enumerate(body.splitlines()))
    return '"%s": %s' % (name, body)


def main():
    text = open(GF, encoding="utf-8", newline="").read()
    nl = "\r\n" if "\r\n" in text else "\n"
    text = text.replace("\r\n", "\n")
    for sec, obj in (("brass", BRASS), ("move_sound", MOVE_SOUND)):
        rx = re.compile(r'(\n  )"%s": \{.*?\n  \}' % sec, re.S)
        assert rx.search(text), sec
        text = rx.sub(lambda m: m.group(1) + block(sec, obj).replace("\n", "\n  ", 0), text, count=1)
    json.loads(text)
    open(GF, "w", encoding="utf-8", newline="").write(text.replace("\n", nl))
    fb = json.load(open(FB, encoding="utf-8"))
    fb["schema"] = SCHEMA
    fb["presets"] = {"heavy": {}}
    open(FB, "w", encoding="utf-8", newline="\n").write(json.dumps(fb, indent=2, ensure_ascii=False) + "\n")
    print("ok")


if __name__ == "__main__":
    main()
