# SAD Threat Readout

A *Stranded: Alien Dawn* mod that shows enemy wave strength at the end of the season
strip (top left). Hovering over it shows where the number comes from and roughly when
the next wave is due. Display only: it reads the game's own values.

How the game works these out, and the design: [NOTES.md](NOTES.md).

## Install

Subscribe on the [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3865077106), or copy `mod/ThreatReadout` into the game's Mods folder, then enable **Threat Readout** in
the in-game Mod Manager:

```powershell
Copy-Item -Recurse -Force "mod\ThreatReadout" "$env:APPDATA\Stranded - Alien Dawn\Mods\"
```

## Tests

The tests run the mod's Lua outside the game, against stand-ins for the engine:

```powershell
pip install -e ".[dev]"
pytest
```

## Preview image

The Workshop preview is `mod/ThreatReadout/Images/Preview.jpg` (1024×1024, under Steam's
1 MB limit). Its full-size source is `art/preview-source.png`, which is not shipped.
