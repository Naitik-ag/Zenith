# dmgbuild settings for Zenith's disk image (used by make_dmg.sh).
# defines: app (path to Zenith.app), bg (background TIFF), volname
app = defines["app"]
files = [app]
symlinks = {"Applications": "/Applications"}
icon_locations = {"Zenith.app": (170, 175), "Applications": (470, 175)}
background = defines["bg"]
window_rect = ((200, 160), (640, 400))
default_view = "icon-view"
icon_size = 112
text_size = 13
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
include_icon_view_settings = True
filesystem = "HFS+"
format = "UDZO"
