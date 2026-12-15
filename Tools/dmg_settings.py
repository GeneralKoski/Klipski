# Layout della finestra del DMG, letto da dmgbuild (vedi release.yml).
files = ["Klipski.app"]
symlinks = {"Applications": "/Applications"}
icon = "Resources/Klipski.icns"
background = "Resources/dmg/background.png"
format = "UDZO"

window_rect = ((200, 200), (660, 400))
default_view = "icon-view"
icon_size = 128
text_size = 13
icon_locations = {"Klipski.app": (170, 165), "Applications": (490, 165)}
