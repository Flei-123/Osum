# themewalls

Renders the colour themes of the built-in background (`assets/wallpapers/{polar,dusk,violet,slate,deep}.jpg`) from
`lake.jpg`. Run `python3 tools/themewalls/render.py` after the lake changes and commit the pictures.

Used by the theme cards of Settings > Personalization (`kernel/user/settings/setpicture.fi`). The pictures reach
installed devices through `tools/ota/overlay-assets.txt` (gate `otaextras`).
