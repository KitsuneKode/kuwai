from pathlib import Path

SHELL = Path(__file__).resolve().parents[2] / "shell"


def read(path):
    return (SHELL / path).read_text()


def test_video_backend_and_clock_sleep_when_they_are_not_needed():
    wall = read("modules/wallpaper/LiveWallpaper.qml")
    theme = read("modules/island/ThemePanel.qml")
    bar = read("modules/island/IslandBar.qml").split("id: clockTick", 1)[1]
    assert "import QtMultimedia" not in wall + theme
    assert "source: \"VideoPlayback.qml\"" in wall
    assert "!Saver.locked && !Saver.screensOff" in bar.split("function next", 1)[0]
    assert wall.count("sourceSize:") >= wall.count("Image {")


def test_hot_models_keep_their_delegates():
    wifi = read("modules/notifications/WifiList.qml")
    overview = read("modules/overview/Overview.qml")
    meeting = read("modules/island/MeetingPanel.qml")
    assert "model: SettledObjectModel" in wifi
    assert overview.count("model: SettledObjectModel") == 3
    assert 'model: ["You", "Call"]' in meeting
    assert "model: [{ name: \"You\", level:" not in meeting
