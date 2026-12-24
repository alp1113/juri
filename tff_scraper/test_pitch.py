"""Run with: python -m tff_scraper.test_pitch"""

from .mackolik import lineup_from_pitch


def side(is_home, *, missing=False):
    rows = [[i, f"P{i}", i] for i in range(1, 14)]
    pitch = [{"id": i, "x": 38, "y": 13, "shirt": i} for i in range(1, 12 - missing)]
    pitch.append({"id": 12, "x": 0, "y": 100, "shirt": 12})
    events = [[1, 60, 12, "P12", 4, {"d": 2}], [1, 70, 3, "P3", 3, {}]]
    return lineup_from_pitch(
        rows,
        pitch,
        club_id="c",
        is_home=is_home,
        resolve=lambda name, club: None if name == "P1" else {"id": name},
        raw_events=events,
    )


home = side(True)
assert len(home) == 11
assert home[0]["playerId"] is None and home[0]["name"] == "P1"
assert home[0]["y"] == 13 and side(False)[0]["y"] == 87
# A swap earns the arrow; a sending-off does not.
assert [p["name"] for p in home if p["subbedOff"]] == ["P2"]
assert side(True, missing=True) == []
print("ok")
