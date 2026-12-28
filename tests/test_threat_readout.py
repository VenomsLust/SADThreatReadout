"""Runs the mod's Lua in a copy of the game's mod sandbox (engine.lua)."""

from pathlib import Path

import pytest

lupa = pytest.importorskip("lupa.lua54")

ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "mod" / "ThreatReadout" / "Code" / "ThreatReadout.lua"
DAY = 960000


@pytest.fixture
def load():
    def _load(scene=""):
        rt = lupa.LuaRuntime(unpack_returned_tuples=True)
        rt.execute((ROOT / "tests" / "engine.lua").read_text(encoding="utf-8"))
        rt.execute(scene)
        env = rt.eval("MakeModEnv()")
        run = rt.eval("function(code, env) assert(load(code, 'ThreatReadout', 't', env))() end")
        run(CODE.read_text(encoding="utf-8"), env)
        return rt, env.ThreatReadout

    return _load


def rows(tr):
    """The tooltip as plain 'name|amount' lines, details indented with two spaces."""
    text = tr.tooltip()
    for tag in ("<color HUDAmount>", "</color>", "<em>", "</em>", "<left>"):
        text = text.replace(tag, "")
    return text.replace("<right>", "|").replace("\t", "  ").split("\n")


def test_tooltip_hard_concordia(load):
    _, tr = load(f"cooldowns.Attack = {3 * DAY}")
    assert rows(tr) == [
        "Next wave in about 3-4 days.",
        "",
        "Difficulty|Hard",
        "  All sources|x1.25",
        "Moon|Concordia",
        "Survivors|150",
        "  6 survivors x 25|150",
        "Buildings|170",
        "  Construction materials|57",
        "  Turrets|63",
        "  Other special items|45",
        "  Traps and lures|5",
        "Resources|92",
        "  Equipped gear|15",
        "  Medicines|25",
        "  Cooked meals|15",
        "  Building materials|3",
        "  Fabrics and leather|3",
        "  Raw food|1",
        "  Everything else|30",
    ]


def test_row_format_matches_the_game(load):
    _, tr = load()
    text = tr.tooltip()
    assert "<color HUDAmount>Survivors</color><right>150<left>" in text
    assert "\t<color HUDAmount>Medicines</color><right><em>25</em><left>" in text


def test_details_never_exceed_the_header(load):
    # A turret built since the last hourly update: the header doesn't include it yet.
    _, tr = load("EventProgressBuildings = 50")
    r = rows(tr)
    assert "  Turrets|50" in r and not any("Traps" in x for x in r)
    assert "  Construction materials|0" in r


def test_nothing_stored_leaves_only_equipment(load):
    _, tr = load("Players[1].displayed_amounts = false; EventProgressResources = 15")
    r = rows(tr)
    assert r[r.index("Resources|15") + 1 :] == ["  Equipped gear|15"]


def test_every_surcharged_building_has_a_kind():
    """Against the installed game: a building we don't list would show as "Other"."""
    src = Path("C:/Program Files (x86)/Steam/steamapps/common/Stranded Alien Dawn/ModTools/Src")
    if not src.exists():
        pytest.skip("game source not installed")
    code = CODE.read_text(encoding="utf-8")
    files = [*src.glob("Lua/BuildingCompositeDef/*.lua"), *src.glob("DLC/*/Code/BuildingCompositeDef/*.lua")]
    names = [f.name.split(".")[0] for f in files if "\n\tprogress = " in f.read_text(encoding="utf-8")]
    assert len(names) >= 20
    assert [n for n in names if f"{n} = " not in code] == []


def test_difficulty_rows_differ_per_source(load):
    _, tr = load('Game.game_difficulty = "VeryHard"; MoonInstance.ProgressYear = 50; MoonInstance.modifications.ProgressYear = {}; EventProgressTime = 25')
    r = rows(tr)
    i = r.index("Difficulty|Very Hard")
    assert r[i + 1 : i + 4] == ["  Survivors|x1.5", "  Buildings|x1.75", "  Resources|x1.75"]
    assert r[r.index("Time|25") + 1] == "  0.5 years x 50|25"


def test_hard_on_a_moon_with_time_is_not_all_sources(load):
    _, tr = load('Game.moon = "Chaos"; MoonInstance.ProgressYear = 100')
    r = rows(tr)
    assert "  All sources|x1.25" not in r
    assert "  Survivors|x1.25" in r


def test_moon_factors_show_only_when_the_game_uses_them(load):
    # No difficulty modifier on these settings: the moon's own values apply.
    _, tr = load("""MoonInstance.modifications = {}
        MoonInstance.ProgressBuildingsFactor = 80; MoonInstance.ProgressResourcesFactor = 40""")
    r = rows(tr)
    i = r.index("Moon|Concordia")
    assert r[i + 1 : i + 3] == ["  Buildings|x0.8", "  Resources|x0.4"]


def test_jason_includes_its_multiplier(load):
    _, tr = load("""Game.moon = "Jason"; EventProgress = 618
        MoonInstance.ProgressVariationMin = 150; MoonInstance.ProgressVariationMax = 150""")
    assert tr.total() == 618
    assert "  Total|x1.5" in rows(tr)


def test_chaos_shows_the_steady_value_and_range(load):
    _, tr = load("""Game.moon = "Chaos"; EventProgress = 250
        MoonInstance.ProgressVariationMin = 50; MoonInstance.ProgressVariationMax = 150""")
    assert tr.total() == 412
    assert "  Total, changes hourly|x0.5 to x1.5" in rows(tr)


@pytest.mark.parametrize(
    "scene, text",
    [
        ("", "Next wave could come at any time."),
        ('Game.moon = "Nyx"', "Next wave could come any night."),
        (f"cooldowns.Attack = {DAY // 2}", "Next wave within about 2 days."),
        (f"cooldowns.Attack = {DAY}", "Next wave in about 1-2 days."),
        (f"cooldowns.Attack = {5 * DAY}", "Next wave in about 5-6 days."),
        # the longer cooldown counts
        (f"cooldowns.Attack = {DAY}; cooldowns.MinTimeBetweenAttacks = {2 * DAY}", "Next wave in about 2-3 days."),
        ("cooldowns.Attack = true", None),
    ],
)
def test_next_wave(load, scene, text):
    _, tr = load(scene)
    assert tr.next_wave() == text


@pytest.mark.parametrize("pct, text", [(100, "x1"), (150, "x1.5"), (125, "x1.25"), (105, "x1.05"), (40, "x0.4")])
def test_times(load, pct, text):
    _, tr = load()
    assert tr.times(pct) == text


def test_attaches_at_the_end_of_the_strip(load):
    rt, tr = load()
    rt.execute("handlers.InGameInterfaceCreated(make_hud())")
    g = rt.globals()
    assert len(g.strip_row) == 4
    assert g.strip_row[4].Id == "idThreatReadout"
    assert tr.ui.text.text == "412"
    # the angled-end margin moves from the label to the readout
    assert g.strip_row[3].Margins[3] == 8 and g.strip_row[4].Margins[3] == 20
    assert "Survivors" in g.strip_row[4].GetRolloverText(g.strip_row[4])[1]
    assert len(g.printed) == 0


def test_attaches_to_a_running_game_only_once(load):
    rt, _ = load("make_hud()")
    rt.execute("handlers.PostLoadGame()")
    assert len(rt.globals().strip_row) == 4


def test_updates_when_the_game_recalculates(load):
    rt, tr = load("make_hud()")
    rt.execute("EventProgress = 500; handlers.EventProgressChanged()")
    assert tr.ui.text.text == "500"


def test_new_hud_gets_a_new_readout(load):
    rt, _ = load("make_hud()")
    rt.execute("handlers.InGameInterfaceCreated(make_hud())")
    assert len(rt.globals().strip_row) == 4


@pytest.mark.parametrize("scene", ["rules.PeacefulMode = true", "GameState.Tutorial = true", "MoonInstance = false"])
def test_hidden_when_there_are_no_waves(load, scene):
    rt, tr = load("make_hud(); " + scene)
    assert tr.ui.button.visible is False
    assert rt.globals().strip_row[3].Margins[3] == 20  # vanilla spacing restored
    assert len(rt.globals().printed) == 0


def test_no_hud_is_fine(load):
    rt, tr = load()
    rt.execute("handlers.EventProgressChanged(); handlers.NewHour(); handlers.PostLoadGame()")
    assert tr.ui is None and len(rt.globals().printed) == 0
