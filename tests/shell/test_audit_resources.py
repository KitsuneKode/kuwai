from pathlib import Path

from surfaces import surface

SHELL = Path(__file__).resolve().parents[2] / "shell"


def read(path):
    return (SHELL / path).read_text()


def test_video_backend_and_clock_sleep_when_they_are_not_needed():
    wall = read("modules/wallpaper/LiveWallpaper.qml")
    theme = surface("modules/island/ThemePanel.qml")
    bar = read("modules/island/IslandBar.qml").split("id: clockTick", 1)[1]
    assert "import QtMultimedia" not in wall + theme
    assert "source: \"VideoPlayback.qml\"" in wall
    assert "!Saver.locked && !Saver.screensOff" in bar.split("function next", 1)[0]
    assert wall.count("sourceSize:") >= wall.count("Image {")


def test_hot_models_keep_their_delegates():
    wifi = read("modules/notifications/WifiList.qml")
    overview = read("modules/overview/Overview.qml")
    meeting = read("modules/island/MeetingPanel.qml")
    assert "model: SettledModel" in wifi
    assert overview.count("model: SettledModel") == 3
    assert "model: SettledModel" in read("modules/overview/OverviewSpace.qml")
    assert 'model: ["You", "Call"]' in meeting
    assert "model: [{ name: \"You\", level:" not in meeting


def test_session_state_has_one_watcher_and_panels_do_not_block_file_reads():
    consumers = [
        "services/PowerMode.qml", "services/Island.qml", "services/Notifs.qml", "services/Display.qml",
        "modules/island/IslandStatus.qml", "modules/island/SettingsPanel.qml",
    ]
    for consumer in consumers:
        source = surface(consumer)
        assert "/kuwai/state" not in source
        assert "SessionState" in source
    for panel in ("PowerPanel", "SystemPanel", "ThemePanel"):
        assert "blockLoading: true" not in surface(f"modules/island/{panel}.qml")
