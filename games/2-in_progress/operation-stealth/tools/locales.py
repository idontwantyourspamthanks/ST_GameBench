#!/usr/bin/env python3
"""Localization tables and source definitions for Operation Stealth STe Enhanced v1.1 (EN/FR/ES/IT)."""

from __future__ import annotations

import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
AMIGA_DIR = ROOT / "alt/amiga"
FR_VHD = "/home/ryan/Code/AtariST/hdd/Atari3gb.vhd@@1840700928"
FR_CACHE_DIR = ROOT / "build/cache/fr_st"
FR_FILES = ("PROCS0", "PROCS1", "PROCS2", "SINTRO2", "SD03", "ERRMESS.DAT")

# Order of the 21 user-facing DATA string pea sites in EN DELPHINE.PRG
DATA_PEA_SITES: list[tuple[str, int, int]] = [
    ("credits",      0x09A1A, 0x108),
    ("drv_set",      0x09B62, 0x17A),  # byte index 6 is mutated to drive letter ('A'..'D')
    ("no_changes",   0x09B98, 0x19C),
    ("ins_load",     0x09BF0, 0x1AC),  # byte index 39 is mutated to drive letter ('A'..'D')
    ("loading",      0x09CEC, 0x1DE),
    ("load_canc1",   0x09D32, 0x1E8),
    ("load_canc2",   0x09D6A, 0x1FE),
    ("no_backup",    0x09DA2, 0x214),
    ("ins_save",     0x09E1E, 0x22E),  # byte index 39 is mutated to drive letter ('A'..'D')
    ("enter_name",   0x09EB2, 0x258),
    ("backup_of",    0x09F56, 0x27E),
    ("save_canc1",   0x09FAE, 0x28A),
    ("save_canc2",   0x09FCC, 0x2A0),
    ("no_room",      0x14BFC, 0x46C),
    ("save_canc3",   0x14C10, 0x496),
    ("unprot_disk",  0x14C6C, 0x4AC),
    ("disk_probs",   0x14CB2, 0x4E6),
    ("no_exist",     0x1580A, 0x534),
    ("ins_disk_1",   0x16E04, 0x59C),
    ("ins_disk_2",   0x16E20, 0x5E0),
    ("ins_disk_3",   0x16E3C, 0x5EC),
]

EN_AMIGA_ADFS = (
    AMIGA_DIR / "Operation Stealth v3.7 (1990)(Delphine - U.S. Gold)(Disk 1 of 3)[cr PDX].adf",
    AMIGA_DIR / "Operation Stealth v3.7 (1990)(Delphine - U.S. Gold)(Disk 2 of 3)[cr PDX].adf",
    AMIGA_DIR / "Operation Stealth v3.7 (1990)(Delphine - U.S. Gold)(Disk 3 of 3)[cr PDX].adf",
)

# NOTE: For IT Disk 1, ALWAYS use [cr PDX][h OVS].adf — [cr PDX].adf has a truncated 126 KB SD03!
LOCALES: dict[str, dict] = {
    "en": {
        "id": 0,
        "code": "en",
        "suffix": "",
        "vhd_slug": "operation-stealth",
        "source": "st_en",
        "adfs": EN_AMIGA_ADFS,
        "preps": ["", "", "", " on", " to"],
        "verbs": ["EXAMINE", "TAKE", "INVENTORY", "USE", "OPERATE", "SPEAK", "NOACTION"],
        "sysmenu": ["Version 3.7", "Restart Game", "Backup Drive is A:", "Load game", "Save game"],
        "confirm": ["Ok , go ahead ...", "Absolutely Not!"],
        "drives": ["Drive   A:", "Drive   B:", "Drive   C:", "Drive   D:"],
        "data_strings": {
            "credits": b"P.Cuisset, P.Chastel, J.Martinez, D.Morais|M.Bacqu\x82, Imagex, E.Lecoz||and JOHN GLAMES...||wish you a great time.",
            "drv_set": b"Drive A: is now the Backup Unit.",
            "no_changes": b"No changes ...",
            "ins_load": b"Insert your backup diskette|into drive A:",
            "loading": b"Loading |",
            "load_canc1": b"Loading cancelled ...",
            "load_canc2": b"Loading cancelled ...",
            "no_backup": b"No backup in the drive...",
            "ins_save": b"Insert your backup diskette|into drive A:",
            "enter_name": b"Please enter the backup name.",
            "backup_of": b"Backup of |",
            "save_canc1": b"Backup cancelled ...",
            "save_canc2": b"Backup cancelled ...",
            "no_room": b"There isn't enough room|to make a backup.",
            "save_canc3": b"Backup cancelled ...",
            "unprot_disk": b"Check the drive and insert an UNprotected|diskette in it.",
            "disk_probs": b"More disk problems.|Backup cancelled ...",
            "no_exist": b"This backup doesn't exist ...",
            "ins_disk_1": b"Agent Glames ask for|Top Secret informations.||PLEASE INSERT DISK ",
            "ins_disk_2": b" IN DRIVE ",
            "ins_disk_3": b".||STOP.",
        },
        "patch_ui": {
            "sm_on_str": "Story Mode: ON",
            "sm_off_str": "Story Mode: OFF",
            "sm_msg_on": "Story Mode enabled.",
            "sm_msg_off": "Normal Mode enabled.",
            "aud_dma": "Audio: STe DMA",
            "aud_midi": "Audio: MT-32 MIDI",
            "aud_ym": "Audio: YM2149",
            "aud_sfx": "Audio: SFX Only",
            "aud_mute": "Audio: Mute",
            "skip_msg": "SKIP INTRO? (Y/N)",
            "loading_msg": "   LOADING...    ",
        },
        "errmess": None,  # Use originals/OPSTEALE/FILES/ERRMESS.DAT directly
    },
    "fr": {
        "id": 1,
        "code": "fr",
        "suffix": "_FR",
        "vhd_slug": "operation-stealth-fr",
        "source": "st_fr",
        "adfs": EN_AMIGA_ADFS,
        "preps": ["", "", "", " sur", " a"],
        "verbs": ["EXAMINER", "PRENDRE", "INVENTAIRE", "UTILISER", "ACTIONNER", "PARLER", "NOACTION"],
        "sysmenu": ["Version 3.7", "Nouvelle partie", "Lecteur de Svg. A:", "Charger une partie", "Sauver la partie"],
        "confirm": ["Ok! C'est parti...", "Surtout Pas !"],
        "drives": ["Lecteur A:", "Lecteur B:", "Lecteur C:", "Lecteur D:"],
        "data_strings": {
            "credits": b"P.Cuisset, P.Chastel, J.Martinez, D.Morais|M.Bacqu\x82, Imagex, E.Lecoz||et JOHN GLAMES...||vous souhaitent un bon amusement.",
            "drv_set": b"Unite A: est l'unit\x82 de Svg.",
            "no_changes": b"Pas de changements ...",
            "ins_load": b"Ins\x82rez la disquette Svg.|dans lecteur A:",
            "loading": b"Chargement de |",
            "load_canc1": b"Chargement Annul\x82 ...",
            "load_canc2": b"Chargement Annul\x82 ...",
            "no_backup": b"Aucune sauvegarde dans le lecteur ...",
            "ins_save": b"Ins\x82rez la disquette Svg.|dans lecteur A:",
            "enter_name": b"Veuillez entrer le Nom de la Sauvegarde .",
            "backup_of": b"Sauvegarde de |",
            "save_canc1": b"Sauvegarde Annul\x82e ...",
            "save_canc2": b"Sauvegarde Annul\x82e ...",
            "no_room": b"Il n'y a plus assez de place|pour la Sauvegarde .",
            "save_canc3": b"Sauvegarde Annul\x82e ...",
            "unprot_disk": b"V\x82rifiez le lecteur et ins\x82rez une|disquette NON prot\x8ag\x82e.",
            "disk_probs": b"Encore des Probl\x8ames sur le disque.|Sauvegarde annul\x82e ...",
            "no_exist": b"Cette sauvegarde n'existe pas ...",
            "ins_disk_1": b"Agent Glames demande|informations confidentielles||INSEREZ DISQUE ",
            "ins_disk_2": b" EN ",
            "ins_disk_3": b".||STOP.",
        },
        "patch_ui": {
            "sm_on_str": "Mode Histoire: OUI",
            "sm_off_str": "Mode Histoire: NON",
            "sm_msg_on": "Mode Histoire active.",
            "sm_msg_off": "Mode Normal active.",
            "aud_dma": "Audio: STe DMA",
            "aud_midi": "Audio: MT-32 MIDI",
            "aud_ym": "Audio: YM2149",
            "aud_sfx": "Audio: SFX seul",
            "aud_mute": "Audio: Muet",
            "skip_msg": "PASSER INTRO? O/N",
            "loading_msg": "  CHARGEMENT...  ",
        },
        "errmess": None,  # Use native ST OPSTEALF/FILES/ERRMESS.DAT
    },
    "es": {
        "id": 2,
        "code": "es",
        "suffix": "_ES",
        "vhd_slug": "operation-stealth-es",
        "source": "amiga_es",
        "adfs": (
            AMIGA_DIR / "Operation Stealth v3.7 (1990)(Delphine - U.S. Gold)(ES)(Disk 1 of 3)[cr PDX][h Beagle].adf",
            AMIGA_DIR / "Operation Stealth v3.7 (1990)(Delphine - U.S. Gold)(ES)(Disk 2 of 3)[cr PDX].adf",
            AMIGA_DIR / "Operation Stealth v3.7 (1990)(Delphine - U.S. Gold)(ES)(Disk 3 of 3)[cr PDX].adf",
        ),
        "preps": ["", "", "", " en", " a"],
        "verbs": ["EXAMINAR", "COGER", "INVENTARIO", "USAR", "ACCIONAR", "HABLAR", "NOACTION"],
        "sysmenu": ["Version 3.7", "Nueva partida", "Unidad de grab. A:", "Cargar partida", "Grabar partida"],
        "confirm": ["Si, adelante...", "De ningun modo!"],
        "drives": ["Unidad  A:", "Unidad  B:", "Unidad  C:", "Unidad  D:"],
        "data_strings": {
            "credits": b"P.Cuisset, P.Chastel, J.Martinez, D.Morais|M.Bacqu\x82, Imagex, E.Lecoz||y JOHN GLAMES...||os desean un buen juego.",
            "drv_set": b"Unid. A: es la unidad de grab.",
            "no_changes": b"Sin cambios ...",
            "ins_load": b"Inserte disco de grabacion|en la unid. A:",
            "loading": b"Cargando |",
            "load_canc1": b"Carga cancelada ...",
            "load_canc2": b"Carga cancelada ...",
            "no_backup": b"No hay grabacion en unidad...",
            "ins_save": b"Inserte disco de grabacion|en la unid. A:",
            "enter_name": b"Introduzca el nombre de la partida.",
            "backup_of": b"Grabando |",
            "save_canc1": b"Grabacion cancelada",
            "save_canc2": b"Grabacion cancelada",
            "no_room": b"No hay suficiente espacio|para grabar.",
            "save_canc3": b"Grabacion cancelada",
            "unprot_disk": b"Compruebe la unidad e inserte un|disco SIN proteger.",
            "disk_probs": b"Problemas con el disco.|Grabacion cancelada ...",
            "no_exist": b"Esta partida no existe ...",
            "ins_disk_1": b"El agente Glames pide|informacion secreta.||INSERTE EL DISCO ",
            "ins_disk_2": b" EN UNID. ",
            "ins_disk_3": b".||STOP.",
        },
        "patch_ui": {
            "sm_on_str": "Modo Historia: SI",
            "sm_off_str": "Modo Historia: NO",
            "sm_msg_on": "Modo Historia activado.",
            "sm_msg_off": "Modo Normal activado.",
            "aud_dma": "Audio: STe DMA",
            "aud_midi": "Audio: MT-32 MIDI",
            "aud_ym": "Audio: YM2149",
            "aud_sfx": "Audio: Solo SFX",
            "aud_mute": "Audio: Silencio",
            "skip_msg": "SALTAR INTRO? S/N",
            "loading_msg": "   CARGANDO...   ",
        },
        "errmess": [
            "No notas nada especial.",
            "Nada interesante.",
            "Nada que decir sobre eso.",
            "No encuentras nada.",
            "Olvidemoslo.",
            "Podria si quisiera, pero no quiero.",
            "Con tantas cosas para coger y quieres esta!",
            "No hace falta.",
            "",
            "",
            "",
            "",
            "Eso no hara nada.",
            "No pasa nada.",
            "Si tienes algo mejor que hacer, adelante.",
            "Es como si no hubieras hecho nada.",
            "Lo haces, pero no ocurre nada.",
            "Por que no lo pruebas y no hablamos mas?",
            "No pasa nada.",
            "Sin resultado.",
            "Hablas con el. No hay respuesta.",
            "Mas accion y menos charla.",
            "Me llamo GLAMES... JOHN GLAMES.",
            "Un muro de silencio...",
        ],
    },
    "it": {
        "id": 3,
        "code": "it",
        "suffix": "_IT",
        "vhd_slug": "operation-stealth-it",
        "source": "amiga_it",
        "adfs": (
            AMIGA_DIR / "Operation Stealth v3.7 (1990)(Delphine - U.S. Gold)(IT)(Disk 1 of 3)[cr PDX][h OVS].adf",
            AMIGA_DIR / "Operation Stealth v3.7 (1990)(Delphine - U.S. Gold)(IT)(Disk 2 of 3)[cr PDX].adf",
            AMIGA_DIR / "Operation Stealth v3.7 (1990)(Delphine - U.S. Gold)(IT)(Disk 3 of 3)[cr PDX].adf",
        ),
        "preps": ["", "", "", " su", " a"],
        "verbs": ["ESAMINA", "PRENDI", "INVENTARIO", "USA", "AZIONA", "PARLA", "NOACTION"],
        "sysmenu": ["Version 3.7", "Nuova partita", "Unita' salvat.  A:", "Carica partita", "Salva partita"],
        "confirm": ["Si, procedi...", "Assolutamente no!"],
        "drives": ["Unita'  A:", "Unita'  B:", "Unita'  C:", "Unita'  D:"],
        "data_strings": {
            "credits": b"P.Cuisset, P.Chastel, J.Martinez, D.Morais|M.Bacqu\x82, Imagex, E.Lecoz||e JOHN GLAMES...||vi augurano buon divertimento.",
            "drv_set": b"Unita A: e' l'unita di salvat.",
            "no_changes": b"Nessun cambio ...",
            "ins_load": b"Inserisci disco salvataggio|nell'unita A:",
            "loading": b"Caricamento |",
            "load_canc1": b"Caricamento annullato",
            "load_canc2": b"Caricamento annullato",
            "no_backup": b"Nessun salvataggio trovato..",
            "ins_save": b"Inserisci disco salvataggio|nell'unita A:",
            "enter_name": b"Inserisci il nome del salvataggio.",
            "backup_of": b"Salvataggio |",
            "save_canc1": b"Salvataggio annullato",
            "save_canc2": b"Salvataggio annullato",
            "no_room": b"Spazio insufficiente|per salvare.",
            "save_canc3": b"Salvataggio annullato",
            "unprot_disk": b"Controlla il drive e inserisci un|disco NON protetto.",
            "disk_probs": b"Problemi sul disco.|Salvataggio annullato ...",
            "no_exist": b"Salvataggio inesistente ...",
            "ins_disk_1": b"L'agente Glames chiede|informazioni segrete.||INSERIRE IL DISCO ",
            "ins_disk_2": b" IN DRIVE ",
            "ins_disk_3": b".||STOP.",
        },
        "patch_ui": {
            "sm_on_str": "Modo Storia: SI",
            "sm_off_str": "Modo Storia: NO",
            "sm_msg_on": "Modo Storia attivato.",
            "sm_msg_off": "Modo Normale attivato.",
            "aud_dma": "Audio: STe DMA",
            "aud_midi": "Audio: MT-32 MIDI",
            "aud_ym": "Audio: YM2149",
            "aud_sfx": "Audio: Solo SFX",
            "aud_mute": "Audio: Muto",
            "skip_msg": "SALTA INTRO? S/N ",
            "loading_msg": " CARICAMENTO...  ",
        },
        "errmess": [
            "Non noti niente di speciale.",
            "Niente di interessante.",
            "Niente da dire a riguardo.",
            "Non trovi nulla.",
            "Lasciamo perdere.",
            "Potrei se volessi, ma non voglio.",
            "Con tante cose da prendere vuoi proprio questa!",
            "Non serve.",
            "",
            "",
            "",
            "",
            "Questo non servira' a nulla.",
            "Non succede niente.",
            "Se hai altro di simile, fallo pure.",
            "E' come se non avessi fatto nulla.",
            "Lo fai, ma non succede niente.",
            "Perche' non provi e non ne parliamo piu'?",
            "Non succede niente.",
            "Nessun risultato.",
            "Gli parli. Nessuna risposta.",
            "Piu' azione e meno chiacchiere.",
            "Mi chiamo GLAMES... JOHN GLAMES.",
            "Un muro di silenzio...",
        ],
    },
}


def build_errmess_bytes(lang: str) -> bytes:
    """Return 1440-byte ERRMESS.DAT (24 x 60-byte null-padded records) for ES/IT."""
    slots = LOCALES[lang]["errmess"]
    assert slots is not None and len(slots) == 24
    out = bytearray()
    for s in slots:
        b = s.encode("latin1")
        assert len(b) < 60, f"{lang} ERRMESS slot too long ({len(b)}): {s!r}"
        out.extend(b.ljust(60, b"\x00"))
    assert len(out) == 1440
    return bytes(out)


def ensure_fr_st_cache() -> Path:
    """Extract French OPSTEALF/FILES/* from Atari3gb.vhd into build/cache/fr_st/ if missing."""
    FR_CACHE_DIR.mkdir(parents=True, exist_ok=True)
    for fname in FR_FILES:
        dst = FR_CACHE_DIR / fname
        if not dst.exists():
            subprocess.run(
                ["mcopy", "-i", FR_VHD, f"::/O/OPSTEALF/FILES/{fname}", str(dst)],
                check=True,
            )
    return FR_CACHE_DIR


def _pack_slots(items: list[str], count: int, width: int) -> bytes:
    assert len(items) == count
    out = bytearray()
    for s in items:
        b = s.encode("latin1")
        assert len(b) < width, f"Slot too long ({len(b)} >= {width}): {s!r}"
        out.extend(b.ljust(width, b"\x00"))
    return bytes(out)


def build_bss_overrides(lang: str) -> dict[str, bytes]:
    """Build exact fixed-size BSS string override blobs for ste_init."""
    loc = LOCALES[lang]
    return {
        "preps": _pack_slots(loc["preps"], 5, 7),
        "verbs": _pack_slots(loc["verbs"], 7, 20),
        "sysmenu": _pack_slots(loc["sysmenu"], 5, 20),
        "confirm": _pack_slots(loc["confirm"], 2, 20),
        "drives": _pack_slots(loc["drives"], 4, 20),
    }


def validate_locales() -> None:
    """Validate all slot lengths and hard-coded drive-letter mutation offsets."""
    for code, loc in LOCALES.items():
        bss = build_bss_overrides(code)
        assert bss["sysmenu"][2 * 20 + 16] == ord("A"), (
            f"{code}: sysmenu[2][16] must be 'A', got {bss['sysmenu'][40:60]!r}"
        )
        ds = loc["data_strings"]
        assert ds["drv_set"][6] == ord("A"), (
            f"{code}: drv_set[6] must be 'A', got {ds['drv_set']!r}"
        )
        for key in ("ins_load", "ins_save"):
            assert len(ds[key]) > 39 and ds[key][39] == ord("A"), (
                f"{code}: {key}[39] must be 'A' (len={len(ds[key])}), got {ds[key]!r}"
            )
        ui = loc["patch_ui"]
        for k in ("sm_on_str", "sm_off_str", "aud_dma", "aud_midi", "aud_ym", "aud_sfx", "aud_mute"):
            assert len(ui[k].encode("latin1")) < 20, f"{code}: patch_ui[{k}] >= 20B: {ui[k]!r}"
        for k in ("skip_msg", "loading_msg"):
            assert len(ui[k].encode("latin1")) == 17, f"{code}: patch_ui[{k}] must be 17B: {ui[k]!r}"
        if loc["errmess"] is not None:
            build_errmess_bytes(code)


def write_lang_inc(lang: str, out_path: Path) -> None:
    """Write vasm include file build/lang_<lang>.inc with PC-relative localized strings."""
    loc = LOCALES[lang]
    ui = loc["patch_ui"]
    bss = build_bss_overrides(lang)

    def dc_b(data: bytes) -> str:
        return "        dc.b    " + ",".join(f"${b:02x}" for b in data)

    def dc_cstr20(s: str) -> str:
        return dc_b(s.encode("latin1").ljust(20, b"\x00"))

    def dc_cstr(s: str) -> str:
        return dc_b(s.encode("latin1") + b"\x00")

    lines = [
        f"; Auto-generated localization include for '{lang}' (id={loc['id']})",
        "",
        "lang_bss_preps:",
        dc_b(bss["preps"]),
        "lang_bss_verbs:",
        dc_b(bss["verbs"]),
        "lang_bss_sysmenu:",
        dc_b(bss["sysmenu"]),
        "lang_bss_confirm:",
        dc_b(bss["confirm"]),
        "lang_bss_drives:",
        dc_b(bss["drives"]),
        "        even",
        "",
        "sm_on_str:",
        dc_cstr20(ui["sm_on_str"]),
        "sm_off_str:",
        dc_cstr20(ui["sm_off_str"]),
        "sm_msg_on:",
        dc_cstr(ui["sm_msg_on"]),
        "sm_msg_off:",
        dc_cstr(ui["sm_msg_off"]),
        "        even",
        "aud_menu_strs:",
        dc_cstr20(ui["aud_dma"]),
        dc_cstr20(ui["aud_midi"]),
        dc_cstr20(ui["aud_ym"]),
        dc_cstr20(ui["aud_sfx"]),
        dc_cstr20(ui["aud_mute"]),
        "aud_msg_dma:",
        dc_cstr(ui["aud_dma"]),
        "aud_msg_midi:",
        dc_cstr(ui["aud_midi"]),
        "aud_msg_ym:",
        dc_cstr(ui["aud_ym"]),
        "aud_msg_sfx:",
        dc_cstr(ui["aud_sfx"]),
        "aud_msg_mute:",
        dc_cstr(ui["aud_mute"]),
        "skip_msg_str:",
        dc_cstr(ui["skip_msg"]),
        "loading_msg_str:",
        dc_cstr(ui["loading_msg"]),
        "        even",
        "",
    ]
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text("\n".join(lines))


validate_locales()

if __name__ == "__main__":
    print("All 4 locales validated:", ", ".join(LOCALES.keys()))
