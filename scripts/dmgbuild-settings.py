# dmgbuild settings — https://dmgbuild.readthedocs.io/
import os, sys, unicodedata

# 환경 변수에서 값 읽기 (Makefile에서 전달)
app_path        = os.environ.get("DMG_APP_PATH",      ".build/release/ieum.app")
bg_path         = os.environ.get("DMG_BG_PATH",       "build/bg@2x.png")
volume_name     = os.environ.get("DMG_VOLUME_NAME",   "이음(ieum)")
display_name    = os.environ.get("DMG_DISPLAY_NAME",  "이음(ieum).app")  # DMG 안에 표시될 이름
window_x        = int(os.environ.get("DMG_WINDOW_X",  "600"))
window_y        = int(os.environ.get("DMG_WINDOW_Y",  "400"))
window_w        = int(os.environ.get("DMG_WINDOW_W",  "540"))
window_h        = int(os.environ.get("DMG_WINDOW_H",  "380"))
icon_size       = int(os.environ.get("DMG_ICON_SIZE", "100"))
app_x           = int(os.environ.get("DMG_APP_X",     "110"))
app_y           = int(os.environ.get("DMG_APP_Y",     "180"))
applications_x  = int(os.environ.get("DMG_APPS_X",   "350"))
applications_y  = int(os.environ.get("DMG_APPS_Y",   "180"))
nfd_display_name = unicodedata.normalize('NFD', display_name)

# ── dmgbuild 설정 ──────────────────────────────────────────
application = defines.get("app", app_path)

# (소스 경로, DMG 안에서 표시될 이름) 튜플로 지정
files       = [(application, nfd_display_name)]
symlinks    = {"Applications": "/Applications"}

icon_locations = {
    nfd_display_name: (app_x,          app_y),
    display_name:     (app_x,          app_y),
    "Applications":   (applications_x, applications_y),
}

background   = bg_path
show_status_bar  = False
show_tab_bar     = False
show_toolbar     = False
show_pathbar     = False
show_sidebar     = False
sidebar_width    = 180

window_rect = ((window_x, window_y), (window_w, window_h))

default_view        = "icon-view"
show_icon_preview   = False
include_icon_view_settings = "auto"
include_list_view_settings = "auto"

icon_size    = icon_size
text_size    = 14
arrange_by   = None
grid_offset  = (0, 0)
grid_spacing = 100
scroll_position = (0, 0)
label_pos    = "bottom"
