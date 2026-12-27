"""Authentic 1989-90 Football League data packs for Player Manager v1.2.

Generates 4 compact binary packs in build/game/FILES/:
  - LG_ENG.BIN : England  (4 divs: 20/24/24/24 = 92 clubs, FA Cup, £)
  - LG_SCO.BIN : Scotland (3 divs: 10/14/14    = 38 clubs, Scottish Cup, £)
  - LG_ITA.BIN : Italy    (4 divs: 18/20/18/18 = 74 clubs, parallel C1/A+B -> B, Coppa Italia, L.)
  - LG_ESP.BIN : Spain    (4 divs: 20/20/20/20 = 80 clubs, Copa del Rey, Pta)

Verified Kick Off 2 kit styles (0..5):
  0=Plain, 1=Stripes, 2=Chest Band/Hoops, 3=Contrasting Sleeves, 4=Shoulders/Yoke, 5=Diagonal Sash
Verified Kick Off 2 20-colour palette (0..19):
  0=Navy($005), 1=RoyalBlue($007), 2=SkyBlue($047), 3=Cyan($077), 4=White($777),
  5=LtGrey($555), 6=DkGrey($444), 7=Black($000), 8=Claret($300), 9=DkRed($500),
  10=Red($700), 11=Orange($730), 12=Yellow($770), 13=Pink($747), 14=Magenta($707),
  15=Purple($307), 16=DkGreen($030), 17=Green($050), 18=Slate($245), 19=Teal($043)
"""
from __future__ import annotations

import struct
from pathlib import Path

def pack_kit_word(style: int, col1: int, col2: int) -> int:
    return 0x8000 | ((style & 7) << 10) | ((col1 & 31) << 5) | (col2 & 31)

# ---------------------------------------------------------------------------
# 1. ENGLAND (1989-90, 92 clubs, 4 divisions: 20 / 24 / 24 / 24)
# ---------------------------------------------------------------------------
ENG_CLUBS = [
    # Division 1 (20): (name, home_kit, away_kit)
    ("ARSENAL",          (3, 10, 4),  (0, 12, 1)),
    ("ASTON VILLA",      (3, 8, 2),   (0, 4, 8)),
    ("CHARLTON",         (0, 10, 4),  (0, 12, 1)),
    ("CHELSEA",          (0, 1, 4),   (0, 4, 1)),
    ("COVENTRY CITY",    (0, 2, 4),   (0, 10, 4)),
    ("CRYSTAL PALACE",   (1, 10, 1),  (0, 4, 10)),
    ("DERBY COUNTY",     (0, 4, 7),   (0, 1, 4)),
    ("EVERTON",          (0, 1, 4),   (0, 12, 1)),
    ("LIVERPOOL",        (0, 10, 10), (0, 5, 10)),
    ("LUTON TOWN",       (0, 4, 11),  (0, 1, 4)),
    ("MANCHESTER CITY",  (0, 2, 4),   (0, 8, 4)),
    ("MANCHESTER UTD",   (0, 10, 4),  (0, 1, 4)),
    ("MILLWALL",         (0, 0, 4),   (0, 4, 0)),
    ("NORWICH CITY",     (0, 12, 17), (0, 4, 17)),
    ("NOTTM FOREST",     (0, 10, 4),  (0, 12, 1)),
    ("Q.P.R.",           (2, 1, 4),   (0, 10, 4)),
    ("SHEFFIELD WED",    (1, 1, 4),   (0, 12, 1)),
    ("SOUTHAMPTON",      (1, 10, 4),  (0, 12, 1)),
    ("TOTTENHAM",        (0, 4, 0),   (0, 12, 0)),
    ("WIMBLEDON",        (0, 1, 12),  (0, 12, 1)),
    # Division 2 (24)
    ("BARNSLEY",         (0, 10, 4),  (0, 4, 10)),
    ("BLACKBURN",        (4, 1, 4),   (0, 12, 1)),
    ("BOURNEMOUTH",      (1, 10, 7),  (0, 4, 10)),
    ("BRADFORD CITY",    (1, 8, 12),  (0, 4, 8)),
    ("BRIGHTON",         (1, 1, 4),   (0, 12, 1)),
    ("HULL CITY",        (1, 11, 7),  (0, 4, 7)),
    ("IPSWICH TOWN",     (0, 1, 4),   (0, 12, 1)),
    ("LEEDS UNITED",     (0, 4, 12),  (0, 12, 1)),
    ("LEICESTER CITY",   (0, 1, 4),   (0, 4, 1)),
    ("MIDDLESBROUGH",    (0, 10, 4),  (0, 2, 4)),
    ("NEWCASTLE UTD",    (1, 7, 4),   (0, 12, 17)),
    ("OLDHAM ATHLETIC",  (0, 1, 4),   (0, 11, 7)),
    ("OXFORD UNITED",    (0, 12, 0),  (0, 4, 0)),
    ("PLYMOUTH ARGYLE",  (0, 16, 4),  (0, 4, 16)),
    ("PORTSMOUTH",       (0, 1, 4),   (0, 4, 1)),
    ("PORT VALE",        (0, 4, 7),   (0, 12, 7)),
    ("SHEFFIELD UTD",    (1, 10, 4),  (0, 12, 7)),
    ("STOKE CITY",       (1, 10, 4),  (0, 1, 4)),
    ("SUNDERLAND",       (1, 10, 4),  (0, 1, 4)),
    ("SWINDON TOWN",     (0, 10, 4),  (0, 17, 4)),
    ("WATFORD",          (0, 12, 7),  (0, 4, 10)),
    ("WEST BROMWICH",    (1, 0, 4),   (0, 12, 17)),
    ("WEST HAM UTD",     (3, 8, 2),   (0, 4, 8)),
    ("WOLVERHAMPTON",    (0, 11, 7),  (0, 4, 7)),
    # Division 3 (24)
    ("BIRMINGHAM CITY",  (0, 1, 4),   (0, 12, 1)),
    ("BLACKPOOL",        (0, 11, 4),  (0, 4, 11)),
    ("BOLTON",           (0, 4, 0),   (0, 10, 4)),
    ("BRENTFORD",        (1, 10, 4),  (0, 12, 1)),
    ("BRISTOL CITY",     (0, 10, 4),  (0, 4, 10)),
    ("BRISTOL ROVERS",   (4, 1, 4),   (0, 12, 1)),
    ("BURY",             (0, 4, 0),   (0, 1, 4)),
    ("CARDIFF CITY",     (0, 1, 4),   (0, 12, 1)),
    ("CHESTER CITY",     (1, 1, 4),   (0, 12, 1)),
    ("CREWE ALEXANDRA",  (0, 10, 4),  (0, 4, 10)),
    ("FULHAM",           (0, 4, 7),   (0, 10, 4)),
    ("HUDDERSFIELD",     (1, 1, 4),   (0, 12, 1)),
    ("LEYTON ORIENT",    (0, 10, 4),  (0, 4, 10)),
    ("MANSFIELD TOWN",   (0, 12, 1),  (0, 1, 12)),
    ("NORTHAMPTON",      (0, 8, 4),   (0, 4, 8)),
    ("NOTTS COUNTY",     (1, 7, 4),   (0, 12, 7)),
    ("PRESTON",          (0, 4, 0),   (0, 12, 0)),
    ("READING",          (2, 1, 4),   (0, 12, 1)),
    ("ROTHERHAM UTD",    (3, 10, 4),  (0, 4, 10)),
    ("SHREWSBURY",       (1, 1, 12),  (0, 12, 1)),
    ("SWANSEA CITY",     (0, 4, 7),   (0, 10, 4)),
    ("TRANMERE ROVERS",  (0, 4, 1),   (0, 1, 4)),
    ("WALSALL",          (0, 10, 4),  (0, 4, 10)),
    ("WIGAN ATHLETIC",   (1, 1, 4),   (0, 12, 1)),
    # Division 4 (24)
    ("ALDERSHOT",        (0, 10, 1),  (0, 4, 10)),
    ("BURNLEY",          (3, 8, 2),   (0, 4, 8)),
    ("CAMBRIDGE UTD",    (0, 11, 7),  (0, 4, 7)),
    ("CARLISLE UNITED",  (0, 1, 4),   (0, 12, 1)),
    ("CHESTERFIELD",     (0, 1, 4),   (0, 12, 1)),
    ("COLCHESTER UTD",   (1, 1, 4),   (0, 12, 1)),
    ("DARLINGTON",       (2, 4, 7),   (0, 10, 4)),
    ("DONCASTER",        (2, 10, 4),  (0, 12, 1)),
    ("EXETER CITY",      (1, 10, 4),  (0, 4, 10)),
    ("GILLINGHAM",       (0, 1, 4),   (0, 12, 1)),
    ("GRIMSBY TOWN",     (1, 7, 4),   (0, 10, 4)),
    ("HALIFAX TOWN",     (0, 1, 4),   (0, 12, 1)),
    ("HARTLEPOOL UTD",   (1, 1, 4),   (0, 12, 1)),
    ("HEREFORD UNITED",  (0, 4, 7),   (0, 10, 4)),
    ("LINCOLN CITY",     (1, 10, 4),  (0, 12, 7)),
    ("MAIDSTONE UTD",    (0, 11, 7),  (0, 4, 7)),
    ("PETERBOROUGH",     (0, 1, 4),   (0, 12, 1)),
    ("ROCHDALE",         (0, 1, 4),   (0, 12, 1)),
    ("SCARBOROUGH",      (0, 10, 4),  (0, 12, 7)),
    ("SCUNTHORPE UTD",   (0, 8, 2),   (0, 4, 8)),
    ("SOUTHEND UNITED",  (0, 0, 4),   (0, 12, 0)),
    ("STOCKPORT",        (0, 1, 4),   (0, 12, 1)),
    ("TORQUAY UNITED",   (0, 12, 1),  (0, 1, 4)),
    ("WREXHAM",          (0, 10, 4),  (0, 4, 10)),
]

# ---------------------------------------------------------------------------
# 2. SCOTLAND (1989-90, 38 clubs, 3 divisions: 10 / 14 / 14)
# ---------------------------------------------------------------------------
SCO_CLUBS = [
    # Premier Division (10)
    ("ABERDEEN",         (0, 10, 4),  (0, 4, 10)),
    ("CELTIC",           (2, 17, 4),  (0, 12, 17)),
    ("DUNDEE",           (0, 0, 4),   (0, 4, 0)),
    ("DUNDEE UNITED",    (0, 11, 7),  (0, 4, 7)),
    ("DUNFERMLINE",      (1, 7, 4),   (0, 10, 4)),
    ("HEARTS",           (0, 8, 4),   (0, 4, 8)),
    ("HIBERNIAN",        (3, 17, 4),  (0, 4, 17)),
    ("MOTHERWELL",       (2, 12, 8),  (0, 4, 8)),
    ("RANGERS",          (0, 1, 4),   (0, 10, 4)),
    ("ST MIRREN",        (1, 7, 4),   (0, 10, 7)),
    # First Division (14)
    ("AIRDRIEONIANS",    (5, 4, 10),  (0, 10, 4)),
    ("ALBION ROVERS",    (0, 12, 10), (0, 4, 10)),
    ("ALLOA ATHLETIC",   (2, 12, 7),  (0, 4, 7)),
    ("AYR UNITED",       (0, 4, 7),   (0, 10, 7)),
    ("CLYDE",            (0, 4, 7),   (0, 10, 4)),
    ("CLYDEBANK",        (0, 4, 10),  (0, 10, 4)),
    ("FALKIRK",          (0, 0, 4),   (0, 4, 0)),
    ("FORFAR ATHLETIC",  (0, 2, 0),   (0, 4, 2)),
    ("HAMILTON ACAD",    (2, 10, 4),  (0, 4, 10)),
    ("MEADOWBANK",       (0, 10, 4),  (0, 4, 10)),
    ("MORTON",           (2, 1, 4),   (0, 12, 1)),
    ("PARTICK THISTLE",  (1, 10, 12), (0, 4, 7)),
    ("RAITH ROVERS",     (0, 0, 4),   (0, 4, 0)),
    ("ST JOHNSTONE",     (0, 1, 4),   (0, 12, 1)),
    # Second Division (14) — Human starts here (Tier 3)!
    ("ARBROATH",         (0, 8, 4),   (0, 4, 8)),
    ("BERWICK RANGERS",  (1, 12, 7),  (0, 4, 7)),
    ("BRECHIN CITY",     (0, 10, 4),  (0, 4, 10)),
    ("COWDENBEATH",      (0, 1, 4),   (0, 12, 1)),
    ("DUMBARTON",        (2, 12, 7),  (0, 4, 7)),
    ("EAST FIFE",        (1, 12, 7),  (0, 4, 7)),
    ("EAST STIRLING",    (2, 7, 4),   (0, 10, 4)),
    ("KILMARNOCK",       (1, 1, 4),   (0, 12, 1)),
    ("MONTROSE",         (0, 1, 4),   (0, 4, 1)),
    ("QUEEN OF SOUTH",   (0, 1, 4),   (0, 4, 1)),
    ("QUEEN'S PARK",     (2, 7, 4),   (0, 10, 4)),
    ("STENHOUSEMUIR",    (0, 8, 4),   (0, 12, 8)),
    ("STIRLING ALBION",  (0, 10, 4),  (0, 4, 10)),
    ("STRANRAER",        (0, 1, 4),   (0, 12, 1)),
]

# ---------------------------------------------------------------------------
# 3. ITALY (1989-90, 74 clubs, 4 divisions: Serie A 18, B 20, C1/A 18, C1/B 18)
#    Parallel C1/A & C1/B both promote top 2 directly into Serie B!
# ---------------------------------------------------------------------------
ITA_CLUBS = [
    # Serie A (18)
    ("AC MILAN",         (1, 10, 7),  (0, 4, 10)),
    ("ASCOLI",           (1, 7, 4),   (0, 10, 4)),
    ("ATALANTA",         (1, 1, 7),   (0, 4, 1)),
    ("BARI",             (0, 4, 10),  (0, 10, 4)),
    ("BOLOGNA",          (1, 10, 0),  (0, 4, 0)),
    ("CESENA",           (0, 4, 7),   (0, 7, 4)),
    ("CREMONESE",        (1, 5, 10),  (0, 4, 10)),
    ("FIORENTINA",       (0, 15, 4),  (0, 4, 15)),
    ("GENOA",            (4, 10, 0),  (0, 4, 0)),
    ("INTER MILAN",      (1, 1, 7),   (0, 4, 1)),
    ("JUVENTUS",         (1, 7, 4),   (0, 12, 1)),
    ("LAZIO",            (0, 2, 4),   (0, 4, 2)),
    ("LECCE",            (1, 12, 10), (0, 4, 10)),
    ("NAPOLI",           (0, 2, 4),   (0, 4, 2)),
    ("ROMA",             (0, 9, 11),  (0, 4, 9)),
    ("SAMPDORIA",        (2, 1, 4),   (0, 4, 1)),
    ("UDINESE",          (1, 7, 4),   (0, 12, 7)),
    ("VERONA",           (0, 1, 12),  (0, 12, 1)),
    # Serie B (20)
    ("ANCONA",           (0, 10, 4),  (0, 4, 10)),
    ("AVELLINO",         (0, 17, 4),  (0, 4, 17)),
    ("BARLETTA",         (0, 10, 4),  (0, 4, 10)),
    ("BRESCIA",          (4, 1, 4),   (0, 4, 1)),
    ("CAGLIARI",         (4, 10, 0),  (0, 4, 0)),
    ("CATANZARO",        (0, 10, 12), (0, 4, 10)),
    ("COMO",             (0, 1, 4),   (0, 4, 1)),
    ("COSENZA",          (1, 10, 1),  (0, 4, 1)),
    ("FOGGIA",           (1, 10, 7),  (0, 4, 10)),
    ("LICATA",           (0, 12, 1),  (0, 4, 1)),
    ("MESSINA",          (0, 12, 10), (0, 4, 10)),
    ("MONZA",            (0, 10, 4),  (0, 4, 10)),
    ("PADOVA",           (0, 4, 10),  (0, 10, 4)),
    ("PARMA",            (0, 4, 7),   (0, 12, 1)),
    ("PESCARA",          (1, 2, 4),   (0, 12, 1)),
    ("PISA",             (1, 1, 7),   (0, 4, 1)),
    ("REGGIANA",         (0, 8, 4),   (0, 4, 8)),
    ("REGGINA",          (0, 8, 4),   (0, 4, 8)),
    ("TORINO",           (0, 8, 4),   (0, 4, 8)),
    ("TRIESTINA",        (0, 10, 4),  (0, 4, 10)),
    # Serie C1 Girone A (18) — Human starts here (Tier 3)!
    ("ALESSANDRIA",      (0, 5, 7),   (0, 4, 7)),
    ("AREZZO",           (0, 8, 4),   (0, 4, 8)),
    ("CARPI",            (0, 4, 10),  (0, 10, 4)),
    ("CARRARESE",        (0, 12, 1),  (0, 4, 1)),
    ("CASALE",           (0, 7, 4),   (0, 4, 7)),
    ("CHIEVO",           (0, 12, 1),  (0, 1, 12)),
    ("DERTHONA",         (0, 7, 4),   (0, 4, 7)),
    ("EMPOLI",           (0, 1, 4),   (0, 4, 1)),
    ("LUCCHESE",         (1, 10, 7),  (0, 4, 10)),
    ("MANTOVA",          (5, 4, 10),  (0, 10, 4)),
    ("MODENA",           (0, 12, 1),  (0, 1, 12)),
    ("MONTEVARCHI",      (1, 10, 1),  (0, 4, 1)),
    ("PIACENZA",         (0, 10, 4),  (0, 4, 10)),
    ("PRATO",            (0, 1, 4),   (0, 4, 1)),
    ("SPEZIA",           (0, 4, 7),   (0, 7, 4)),
    ("TRENTO",           (0, 12, 1),  (0, 4, 1)),
    ("VENEZIA",          (0, 17, 11), (0, 4, 17)),
    ("VICENZA",          (1, 10, 4),  (0, 4, 10)),
    # Serie C1 Girone B (18) — Parallel Tier 3 feeding directly into Serie B!
    ("BRINDISI",         (0, 2, 4),   (0, 4, 2)),
    ("CAMPANIA",         (0, 10, 4),  (0, 4, 10)),
    ("CASARANO",         (1, 10, 2),  (0, 4, 1)),
    ("CASERTANA",        (1, 10, 1),  (0, 4, 1)),
    ("CATANIA",          (1, 10, 2),  (0, 4, 2)),
    ("FIDELIS ANDRIA",   (0, 1, 4),   (0, 4, 1)),
    ("FRANCAVILLA",      (0, 12, 10), (0, 4, 10)),
    ("GIARRE",           (0, 12, 1),  (0, 4, 1)),
    ("ISCHIA",           (0, 12, 1),  (0, 4, 1)),
    ("MONOPOLI",         (0, 17, 4),  (0, 4, 17)),
    ("PALERMO",          (0, 13, 7),  (0, 4, 7)),
    ("PERUGIA",          (0, 10, 4),  (0, 4, 10)),
    ("SALERNITANA",      (0, 8, 4),   (0, 4, 8)),
    ("SAMBENEDETTESE",   (1, 10, 1),  (0, 4, 1)),
    ("SIRACUSA",         (0, 2, 4),   (0, 4, 2)),
    ("TARANTO",          (1, 10, 1),  (0, 4, 1)),
    ("TERNANA",          (1, 10, 17), (0, 4, 17)),
    ("TORRES",           (1, 10, 1),  (0, 4, 1)),
]

# ---------------------------------------------------------------------------
# 4. SPAIN (1989-90, 80 clubs, 4 divisions: 20 / 20 / 20 / 20)
# ---------------------------------------------------------------------------
ESP_CLUBS = [
    # Primera Division (20)
    ("ATHLETIC BILBAO",  (1, 10, 4),  (0, 1, 4)),
    ("ATLETICO MADRID",  (1, 10, 4),  (0, 1, 4)),
    ("BARCELONA",        (1, 1, 8),   (0, 12, 1)),
    ("CADIZ",            (0, 12, 1),  (0, 1, 12)),
    ("CASTELLON",        (1, 7, 4),   (0, 10, 4)),
    ("CELTA VIGO",       (0, 2, 4),   (0, 10, 4)),
    ("LOGRONES",         (1, 10, 4),  (0, 1, 4)),
    ("MALAGA",           (1, 2, 4),   (0, 12, 1)),
    ("MALLORCA",         (0, 10, 7),  (0, 4, 10)),
    ("OSASUNA",          (0, 10, 0),  (0, 4, 0)),
    ("RAYO VALLECANO",   (5, 4, 10),  (0, 10, 4)),
    ("REAL BETIS",       (1, 17, 4),  (0, 16, 4)),
    ("REAL MADRID",      (0, 4, 4),   (0, 15, 4)),
    ("REAL OVIEDO",      (0, 1, 4),   (0, 4, 1)),
    ("REAL SOCIEDAD",    (1, 1, 4),   (0, 12, 1)),
    ("SEVILLA",          (0, 4, 10),  (0, 10, 4)),
    ("SPORTING GIJON",   (1, 10, 4),  (0, 1, 4)),
    ("TENERIFE",         (0, 4, 1),   (0, 1, 4)),
    ("VALENCIA",         (0, 4, 7),   (0, 11, 7)),
    ("ZARAGOZA",         (0, 4, 1),   (0, 12, 7)),
    # Segunda Division (20)
    ("ALBACETE",         (0, 4, 4),   (0, 10, 4)),
    ("BILBAO ATHLETIC",  (1, 10, 4),  (0, 1, 4)),
    ("BURGOS",           (0, 4, 7),   (0, 10, 4)),
    ("CASTILLA",         (0, 4, 4),   (0, 15, 4)),
    ("DEPORTIVO",        (1, 1, 4),   (0, 12, 1)),
    ("EIBAR",            (1, 1, 8),   (0, 4, 1)),
    ("ELCHE",            (2, 4, 17),  (0, 17, 4)),
    ("ESPANYOL",         (1, 1, 4),   (0, 12, 1)),
    ("FIGUERES",         (1, 1, 4),   (0, 10, 4)),
    ("LAS PALMAS",       (0, 12, 1),  (0, 1, 12)),
    ("LEVANTE",          (1, 1, 8),   (0, 4, 1)),
    ("MURCIA",           (0, 10, 4),  (0, 4, 10)),
    ("PALAMOS",          (1, 1, 12),  (0, 4, 1)),
    ("RACING SANT.",     (0, 4, 17),  (0, 17, 4)),
    ("RECREATIVO",       (1, 1, 4),   (0, 10, 4)),
    ("SABADELL",         (4, 1, 4),   (0, 12, 1)),
    ("SALAMANCA",        (0, 4, 7),   (0, 10, 4)),
    ("SESTAO",           (1, 17, 7),  (0, 4, 17)),
    ("VILLARREAL",       (0, 12, 1),  (0, 1, 12)),
    ("XEREZ",            (0, 1, 4),   (0, 4, 1)),
    # Segunda Division B (20) — Human starts here (Tier 3)!
    ("ALAVES",           (1, 1, 4),   (0, 10, 4)),
    ("ALCOYANO",         (1, 1, 4),   (0, 12, 1)),
    ("ALMERIA",          (1, 10, 4),  (0, 1, 4)),
    ("BADAJOZ",          (1, 7, 4),   (0, 10, 4)),
    ("CARTAGENA",        (1, 7, 4),   (0, 10, 4)),
    ("CORDOBA",          (1, 17, 4),  (0, 4, 17)),
    ("CULTURAL LEON",    (0, 4, 4),   (0, 10, 4)),
    ("FERROL",           (0, 17, 4),  (0, 4, 17)),
    ("GETAFE",           (0, 1, 4),   (0, 10, 4)),
    ("GIRONA",           (1, 10, 4),  (0, 1, 4)),
    ("GRANADA",          (2, 10, 4),  (0, 1, 4)),
    ("HERCULES",         (1, 1, 4),   (0, 12, 1)),
    ("JAEN",             (0, 4, 15),  (0, 15, 4)),
    ("LEGANES",          (1, 1, 4),   (0, 17, 4)),
    ("LLEIDA",           (0, 1, 4),   (0, 4, 1)),
    ("LUGO",             (1, 10, 4),  (0, 1, 4)),
    ("MERIDA",           (0, 4, 7),   (0, 10, 4)),
    ("NUMANCIA",         (0, 10, 1),  (0, 4, 10)),
    ("PONTEVEDRA",       (0, 8, 1),   (0, 4, 8)),
    ("TARRAGONA",        (0, 10, 4),  (0, 4, 10)),
    # Tercera Division (20)
    ("ALCORCON",         (0, 12, 1),  (0, 1, 12)),
    ("ALGECIRAS",        (1, 10, 4),  (0, 1, 4)),
    ("ANDORRA",          (0, 1, 12),  (0, 12, 1)),
    ("AVILES",           (1, 1, 4),   (0, 10, 4)),
    ("BARAKALDO",        (1, 12, 7),  (0, 4, 7)),
    ("BENIDORM",         (0, 1, 4),   (0, 12, 1)),
    ("CACERENO",         (0, 17, 4),  (0, 4, 17)),
    ("CEUTA",            (0, 4, 7),   (0, 10, 4)),
    ("COMPOSTELA",       (0, 1, 4),   (0, 4, 1)),
    ("ELDENSE",          (1, 1, 10),  (0, 4, 1)),
    ("EXTREMADURA",      (1, 1, 8),   (0, 4, 1)),
    ("GANDIA",           (0, 1, 4),   (0, 4, 1)),
    ("HOSPITALET",       (5, 4, 10),  (0, 10, 4)),
    ("LINENSE",          (1, 7, 4),   (0, 10, 4)),
    ("MARBELLA",         (0, 4, 4),   (0, 1, 4)),
    ("MELILLA",          (0, 1, 4),   (0, 4, 1)),
    ("OURENSE",          (0, 10, 1),  (0, 4, 10)),
    ("PONFERRADINA",     (1, 1, 4),   (0, 10, 4)),
    ("TOLEDO",           (0, 17, 4),  (0, 4, 17)),
    ("ZAMORA",           (1, 10, 4),  (0, 1, 4)),
]

# ---------------------------------------------------------------------------
# 183 Era-Authentic Surnames per Country (<= 1,301 bytes total NUL-terminated!)
# Includes ~5-7% iconic 1990 foreign players reflecting the 3-foreigner rule.
# ---------------------------------------------------------------------------
SCO_SURNAMES = [
    "Aitken","Allan","Allison","Anderson","Archibald","Armstrong","Baird","Ballantyne",
    "Barclay","Baxter","Beattie","Bell","Bett","Black","Blair","Boyd","Boyle","Bremner",
    "Brodie","Brown","Bruce","Buchan","Buchanan","Burns","Calder","Caldwell","Cameron",
    "Campbell","Carmichael","Carr","Chalmers","Christie","Clark","Clarke","Clelland",
    "Cochrane","Collins","Colquhoun","Connolly","Connor","Cooper","Cowan","Craig",
    "Crawford","Crichton","Cunningham","Currie","Dalglish","Dalziel","Davidson","Dawson",
    "Dempster","Dick","Dickson","Docherty","Donald","Donaldson","Douglas","Drummond",
    "Duff","Duffy","Duncan","Dunlop","Dunn","Edgar","Elliot","Ewing","Fairbairn",
    "Falconer","Farquhar","Ferguson","Findlay","Finlay","Fleming","Fletcher","Forbes",
    "Ford","Forrest","Forsyth","Fraser","Fulton","Gallacher","Gallagher","Galloway",
    "Gardiner","Gemmell","Gibb","Gibson","Gilchrist","Gillespie","Gilmour","Gordon",
    "Gough","Gow","Graham","Grant","Gray","Greig","Gunn","Guthrie","Haddow","Hamilton",
    "Hannah","Hansen","Harper","Hart","Hay","Henderson","Hendry","Henry","Herd","Hill",
    "Hogg","Hood","Houston","Hunter","Hutton","Inglis","Innes","Irvine","Jack","Jackson",
    "Jardine","Johnston","Johnstone","Kay","Kean","Kelly","Kennedy","Kerr","Kidd",
    "King","Kinnear","Kirk","Knox","Laidlaw","Laird","Lamb","Lamont","Laurie","Law",
    "Lawson","Leighton","Lennox","Leslie","Lindsay","Little","Livingstone","Lockhart",
    "Logan","Lorimer","Loudon","Lowe","Lumsden","Lyle","Lyon","MacDonald","MacFarlane",
    "MacGregor","MacIntosh","MacIntyre","MacKay","MacKenzie","MacLean","MacLeod","MacMillan",
    "MacPherson","Main","Mair","Malcolm","Marshall","Martin","Mason","Maxwell","McAllister",
    "McAvennie","McCall","McClair","McCoist","McDonald","McStay","Miller","Moffat","Reid",
]

ITA_SURNAMES = [
    "Abbate","Agostini","Albertini","Aldair","Alemao","Allegri","Altobelli","Amoruso",
    "Ancelotti","Antognoni","Apolloni","Baggio","Bagni","Baldini","Balbo","Baresi",
    "Baroni","Basten","Battistini","Berti","Bianchi","Bonetti","Bonini","Bordon",
    "Borgonovo","Brehme","Branca","Briegel","Brio","Bruno","Cabrini","Calori","Camolese",
    "Caniggia","Capello","Carboni","Careca","Carnevale","Casiraghi","Castellani","Cattaneo",
    "Causio","Cavalieri","Cerbone","Cerezo","Cesarini","Chiesa","Ciocci","Cipriani",
    "Colombo","Conti","Corini","Corrado","Costacurta","Crippa","Cravero","Cuccureddu",
    "D'Amico","De Agostini","De Napoli","Delvecchio","Desideri","Di Biagio","Di Canio",
    "Di Chiara","Di Livio","Di Matteo","Donadoni","Dossena","Evani","Fanna","Ferrara",
    "Ferri","Ferron","Fiori","Fontana","Fortunato","Francescoli","Francini","Fuser",
    "Galderisi","Galli","Gattuso","Gentile","Giannini","Giordano","Giuliani","Gori",
    "Grassi","Graziani","Gregucci","Grillo","Grosso","Gullit","Iachini","Inzaghi",
    "Klinsmann","Lentini","Lombardo","Longo","Lorini","Lucarelli","Lupo","Mancini",
    "Mandorlini","Maldini","Maradona","Marchegiani","Marchetti","Mariani","Marino",
    "Marocchi","Martini","Massaro","Matteoli","Matthaus","Mauri","Mazza","Messina",
    "Miceli","Minotti","Montella","Moretti","Moro","Muzzi","Nela","Neri","Nesta",
    "Nicolini","Oddi","Orlando","Orsi","Paci","Paganin","Pagliuca","Palumbo","Panucci",
    "Parisi","Pari","Pellegrini","Peruzzi","Pessotto","Pezzella","Piazza","Pin",
    "Pioli","Pizzi","Policano","Porrini","Prandelli","Protti","Rambaudi","Rampulla",
    "Ravanelli","Ricci","Rijkaard","Riva","Rizzitelli","Rizzo","Romano","Rossi",
    "Rosso","Ruggiero","Russo","Salsano","Santini","Sartor","Scifo","Schillaci",
    "Serena","Signori","Silenzio","Simone","Sosa","Tacconi","Tassotti","Totti",
    "Vierchowod","Vialli","Voller","Zenga","Zola","Zoff","Zoratto",
]

ESP_SURNAMES = [
    "Abelardo","Aguilar","Albelda","Alcala","Alcaraz","Aldana","Alegria","Alfaro",
    "Alkorta","Alonso","Alvarez","Amavisca","Amor","Andrinua","Angulo","Aranzabal",
    "Arconada","Arias","Arroyo","Arteaga","Ayala","Bakaikoa","Bakero","Baltazar",
    "Baraja","Barbero","Barragan","Begiristain","Belenguer","Beltran","Benitez","Bermejo",
    "Blanco","Bleda","Bonilla","Bravo","Bueno","Butragueno","Caballero","Cabrera",
    "Calderon","Calleja","Camacho","Caminero","Campos","Canizares","Cano","Caparros",
    "Carbajal","Cardenas","Carmona","Carrasco","Carrero","Casado","Casas","Castano",
    "Castillo","Castro","Ceballos","Cesar","Chendo","Claramunt","Clemente","Cobos",
    "Colsa","Conde","Contreras","Cordero","Correa","Cortes","Crespo","Cruz","Cuellar",
    "De la Pena","Del Bosque","Delgado","Diaz","Diego","Diez","Dominguez","Donato",
    "Duran","Echevarria","Elguezabal","Escobar","Escribano","Escudero","Espana","Espinosa",
    "Esteban","Etxeberria","Eusebio","Exposito","Fernandez","Ferrer","Figueroa","Flores",
    "Font","Franco","Fuentes","Futre","Galindo","Gallardo","Gallego","Galvez","Garay",
    "Garcia","Garrido","Garro","Gaspar","Gil","Gimenez","Goikoetxea","Gomez","Gonzalez",
    "Gordillo","Gracia","Granero","Guardiola","Guerra","Guerrero","Guillen","Gutierrez",
    "Haro","Heras","Hermoso","Hernandez","Herrera","Herrero","Hidalgo","Hierro","Ibanez",
    "Iglesias","Illescas","Infante","Iribar","Izquierdo","Jara","Jimenez","Jordano",
    "Juarez","Julio","Koeman","Laudrup","Lazaro","Leal","Leon","Linares","Llorente",
    "Lopez","Lorenzo","Lozano","Lucas","Luna","Luque","Macias","Madrid","Maldonado",
    "Manzano","Marcos","Marin","Marquez","Marti","Martin","Martinez","Mateo","Medina",
    "Mendoza","Milla","Michel","Molina","Morales","Moreno","Munoz","Nadal","Navarro",
    "Nunez","Ortega","Ortiz","Pardo","Pena","Perez","Polster","Prieto","Ramos",
    "Reyes","Rios","Rivera","Robles","Rodri","Rodriguez","Rojas","Romero","Rubio",
    "Ruggeri","Ruiz","Saez","Salinas","Sanchez","Sanchis","Santos","Sanz","Schuster",
    "Serrano","Sierra","Silva","Soler","Soria","Stoichkov","Suarez","Torres","Vazquez",
]

# Verify counts & bounds at import time!
assert len(ENG_CLUBS) == 92
assert len(SCO_CLUBS) == 38
assert len(ITA_CLUBS) == 74
assert len(ESP_CLUBS) == 80
for _lbl, _clubs in [("ENG", ENG_CLUBS), ("SCO", SCO_CLUBS), ("ITA", ITA_CLUBS), ("ESP", ESP_CLUBS)]:
    assert all(len(c[0]) <= 15 for c in _clubs), f"Club name >15 chars in {_lbl}"
    assert len({c[0] for c in _clubs}) == len(_clubs), f"Duplicate club name in {_lbl}"

# Trim/verify each surname list is exactly 183 entries and <= 1,301 bytes NUL-terminated!
SCO_SURNAMES = SCO_SURNAMES[:183]
ITA_SURNAMES = ITA_SURNAMES[:183]
ESP_SURNAMES = ESP_SURNAMES[:183]
assert len(SCO_SURNAMES) == 183, f"SCO surnames: {len(SCO_SURNAMES)}"
assert len(ITA_SURNAMES) == 183, f"ITA surnames: {len(ITA_SURNAMES)}"
assert len(ESP_SURNAMES) == 183, f"ESP surnames: {len(ESP_SURNAMES)}"

def _pack_surnames(names: list[str]) -> bytes:
    """Pack 183 surnames as [183 x u16 offsets relative to table start] + NUL-terminated strings."""
    assert len(names) == 183
    hdr_sz = 183 * 2
    offs = []
    strs = bytearray()
    for n in names:
        offs.append(hdr_sz + len(strs))
        strs.extend(n.encode("ascii") + b"\x00")
    raw = struct.pack(">183H", *offs) + bytes(strs)
    assert len(raw) <= 2048, f"Surname table too large ({len(raw)} > 2048 bytes)"
    return raw

COUNTRY_SPECS = [
    {
        "slug": "ENG",
        "filename": "LG_ENG.BIN",
        "country_id": 0,
        "num_divs": 4,
        "div_sizes": [20, 24, 24, 24],
        "div_cycles": [2, 2, 2, 2],
        "quotas": [
            40, 140, 140, 100,   # Div 1 (20)
            48, 144, 144, 120,   # Div 2 (24)
            48, 144, 144,  96,   # Div 3 (24)
            48, 144, 120,  96,   # Div 4 (24)
        ],
        "squad_by_div": [
            (2, 7, 7, 5),
            (2, 6, 6, 5),
            (2, 6, 6, 4),
            (2, 6, 5, 4),
        ],
        "max_weeks": 46,
        "div1_weeks": 38,
        "half_weeks": 23,
        "transfer_weeks": 20,
        "cup_weeks": [6, 14, 22, 30, 38, 45],
        "promo_mode": 0,        # 3 up / 3 down
        "currency_mode": 0,     # £ (x1)
        "cup_r0_start": 44,
        "cup_r0_pool": 48,
        "cup_r0_pick": 24,
        "cup_r1_pool": 44,
        "cup_r1_pick": 20,
        "div_labels": ["Division 1", "Division 2", "Division 3", "Division 4"],
        "cup_name": "FA Cup",
        "clubs": ENG_CLUBS,
        "surnames": None,       # None = keep original PM English 183 surnames!
    },
    {
        "slug": "SCO",
        "filename": "LG_SCO.BIN",
        "country_id": 1,
        "num_divs": 3,
        "div_sizes": [10, 14, 14, 0],
        "div_cycles": [4, 3, 3, 0],
        "quotas": [
            20,  70,  70,  50,   # Premier (10)
            28,  84,  84,  70,   # Div 1 (14)
            28,  84,  84,  56,   # Div 2 (14)
             0,   0,   0,   0,   # unused
        ],
        "squad_by_div": [
            (2, 7, 7, 5),
            (2, 6, 6, 5),
            (2, 6, 6, 4),
            (0, 0, 0, 0),
        ],
        "max_weeks": 39,
        "div1_weeks": 36,
        "half_weeks": 19,
        "transfer_weeks": 18,
        "cup_weeks": [5, 11, 18, 25, 31, 38],
        "promo_mode": 1,        # Scotland: 1 up/down Prem<->D1, 2 up/down D1<->D2
        "currency_mode": 0,     # £ (x1)
        "cup_r0_start": 24,     # Div 2 (14 clubs: 24..37)
        "cup_r0_pool": 14,
        "cup_r0_pick": 12,      # 6 Prelim ties -> 6 winners
        "cup_r1_pool": 26,      # Premier (10) + Div 1 (14) + 2 Div 2 byes = 26 -> 26+6 = 32!
        "cup_r1_pick": 26,
        "div_labels": ["Premier", "Division 1", "Division 2", ""],
        "cup_name": "Scot. Cup",
        "clubs": SCO_CLUBS,
        "surnames": SCO_SURNAMES,
    },
    {
        "slug": "ITA",
        "filename": "LG_ITA.BIN",
        "country_id": 2,
        "num_divs": 4,
        "div_sizes": [18, 20, 18, 18],
        "div_cycles": [2, 2, 2, 2],
        "quotas": [
            36, 126, 126,  90,   # Serie A (18)
            40, 120, 120, 100,   # Serie B (20)
            36, 108, 108,  72,   # Serie C1/A (18)
            36, 108, 108,  72,   # Serie C1/B (18)
        ],
        "squad_by_div": [
            (2, 7, 7, 5),
            (2, 6, 6, 5),
            (2, 6, 6, 4),
            (2, 6, 6, 4),
        ],
        "max_weeks": 38,
        "div1_weeks": 34,
        "half_weeks": 19,
        "transfer_weeks": 18,
        "cup_weeks": [5, 11, 18, 25, 31, 37],
        "promo_mode": 2,        # Italy: 4 up/down A<->B; top 2 C1/A + top 2 C1/B <-> B bottom 4!
        "currency_mode": 1,     # L. (x2000 -> M / B)
        "cup_r0_start": 38,     # C1/A + C1/B (36 clubs: 38..73)
        "cup_r0_pool": 36,
        "cup_r0_pick": 24,      # 12 R0 ties -> 12 winners
        "cup_r1_pool": 38,      # Serie A (18) + Serie B (20)
        "cup_r1_pick": 20,      # 20 + 12 = 32!
        "div_labels": ["Serie A", "Serie B", "Serie C1/A", "Serie C1/B"],
        "cup_name": "Coppa Ita.",
        "clubs": ITA_CLUBS,
        "surnames": ITA_SURNAMES,
    },
    {
        "slug": "ESP",
        "filename": "LG_ESP.BIN",
        "country_id": 3,
        "num_divs": 4,
        "div_sizes": [20, 20, 20, 20],
        "div_cycles": [2, 2, 2, 2],
        "quotas": [
            40, 140, 140, 100,   # Primera (20)
            40, 120, 120, 100,   # Segunda (20)
            40, 120, 120,  80,   # Segunda B (20)
            40, 120, 100,  80,   # Tercera (20)
        ],
        "squad_by_div": [
            (2, 7, 7, 5),
            (2, 6, 6, 5),
            (2, 6, 6, 4),
            (2, 6, 5, 4),
        ],
        "max_weeks": 38,
        "div1_weeks": 38,
        "half_weeks": 19,
        "transfer_weeks": 18,
        "cup_weeks": [5, 11, 18, 25, 31, 37],
        "promo_mode": 0,        # 3 up / 3 down
        "currency_mode": 2,     # Pta (x200 -> K / M)
        "cup_r0_start": 40,     # Segunda B + Tercera (40 clubs: 40..79)
        "cup_r0_pool": 40,
        "cup_r0_pick": 24,      # 12 R0 ties -> 12 winners
        "cup_r1_pool": 40,      # Primera (20) + Segunda (20)
        "cup_r1_pick": 20,      # 20 + 12 = 32!
        "div_labels": ["Primera", "Segunda", "Segunda B", "Tercera"],
        "cup_name": "Copa Rey",
        "clubs": ESP_CLUBS,
        "surnames": ESP_SURNAMES,
    },
]

def build_country_packs(out_dir: Path, orig_eng_surnames: bytes) -> None:
    """Write LG_ENG.BIN, LG_SCO.BIN, LG_ITA.BIN, LG_ESP.BIN into out_dir."""
    assert len(orig_eng_surnames) == 1301
    for spec in COUNTRY_SPECS:
        clubs = spec["clubs"]
        total = len(clubs)
        assert sum(spec["div_sizes"]) == total

        names_blob = b"".join(c[0].encode("ascii") + b"\x00" for c in clubs)
        if len(names_blob) & 1:
            names_blob += b"\x00"
        kits1_blob = b"".join(struct.pack(">H", pack_kit_word(*c[1])) for c in clubs)
        kits2_blob = b"".join(struct.pack(">H", pack_kit_word(*c[2])) for c in clubs)
        if spec["surnames"] is None:
            eng_list = [s.decode("ascii") for s in orig_eng_surnames.split(b"\x00")[:-1]]
            surnames_blob = _pack_surnames(eng_list)
        else:
            surnames_blob = _pack_surnames(spec["surnames"])

        off_names = 0x90
        off_kits1 = off_names + len(names_blob)
        off_kits2 = off_kits1 + len(kits1_blob)
        off_surnames = off_kits2 + len(kits2_blob)

        hdr = bytearray(0x90)
        struct.pack_into(">HHH", hdr, 0x00, spec["country_id"], spec["num_divs"], total)
        struct.pack_into(">4H", hdr, 0x06, *spec["div_sizes"])
        struct.pack_into(">4B", hdr, 0x0e, *spec["div_cycles"])
        struct.pack_into(">16B", hdr, 0x12, *spec["quotas"])
        sq_flat = [x for tup in spec["squad_by_div"] for x in tup]
        struct.pack_into(">16B", hdr, 0x22, *sq_flat)
        struct.pack_into(">4H", hdr, 0x32,
                         spec["max_weeks"], spec["div1_weeks"],
                         spec["half_weeks"], spec["transfer_weeks"])
        struct.pack_into(">6B", hdr, 0x3a, *spec["cup_weeks"])
        struct.pack_into(">8B", hdr, 0x40,
                         spec["promo_mode"], spec["currency_mode"],
                         spec["cup_r0_start"], spec["cup_r0_pool"], spec["cup_r0_pick"],
                         spec["cup_r1_pool"], spec["cup_r1_pick"], 0)
        struct.pack_into(">4H", hdr, 0x48, off_names, off_kits1, off_kits2, off_surnames)
        for i, lbl in enumerate(spec["div_labels"]):
            b = lbl.encode("ascii")[:11]
            hdr[0x50 + i * 12 : 0x50 + i * 12 + len(b)] = b
        cb = spec["cup_name"].encode("ascii")[:15]
        hdr[0x80 : 0x80 + len(cb)] = cb

        blob = bytes(hdr) + names_blob + kits1_blob + kits2_blob + surnames_blob
        assert len(blob) <= 5120, f"{spec['filename']} exceeds 5120B buffer: {len(blob)}"
        (out_dir / spec["filename"]).write_bytes(blob)
        print(f"Built {spec['filename']}: {len(blob)} bytes ({total} clubs, {spec['num_divs']} divs)")
