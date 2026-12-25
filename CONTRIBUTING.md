# Contributing to Fjord

## Set up

1. Install **Godot 4.8 stable**, the standard build (not .NET), from <https://godotengine.org/download/archive/>. Use exactly this version: another one rewrites scene and import files for everybody.
2. Clone the repository:
   ```
   git clone https://github.com/MichaelAddison/wagontrail.git
   ```
3. In Godot's Project Manager choose **Import**, pick `project.godot`, then **Import & Edit**. The first import takes a minute.
4. Press **F5** to play.

You only need Blender 4.5 if you change the models.

## Make a change

`main` is protected, so all work arrives through pull requests.

1. Branch from an up-to-date `main`: `git switch -c short-description`
2. Make the change, and play it.
3. Run the smoke test (about 15 seconds):
   ```
   godot --headless --fixed-fps 60 res://tests/smoke_test.tscn
   ```
4. Commit, push the branch, and open a pull request. The template lists what to include.
5. CI runs the smoke test and exports the Windows and Web builds. All three checks must pass before merging.

When it is merged, the new builds appear under **Actions → the latest CI run on main → Artifacts**.

## Avoid broken assets and merge conflicts

- **Commit `.import` and `.uid` files** next to the file they belong to. Without them, references break on other machines. CI checks for this.
- **Never commit `.godot/`.** It is a local cache.
- **Move or rename files inside Godot**, not in your file manager, so references are updated.
- **Say so before editing `scenes/main.tscn`.** Scene files merge badly. Prefer a new scene, instanced in one place.
- Line endings are handled by `.gitattributes`. Nothing to configure.

## Where things are

| Folder | Contents |
| --- | --- |
| `scenes/` | Main scene, wagon, player |
| `scripts/` | Game code. `trail.gd` and `game.gd` are autoloads |
| `assets/` | Models (generated) and shaders |
| `resources/trail/` | The baked route and USGS terrain (generated) |
| `art_source/` | The Blender file with every model |
| `tests/` | Smoke test and screenshot tool |
| `tools/` | Scripts that generate the models and the trail |

[docs/DESIGN.md](docs/DESIGN.md) explains how the 2,170-mile world works. Read it before touching `world.gd`, `trail.gd` or `terrain_builder.gd`.

## Everyday tools

Screenshot any place, time and weather:
```
godot res://tests/capture.tscn -- --mile=634.3 --hour=18 --look=chimney_rock --out=shot.png
```

Rebuild the models after editing `tools/blender/build_assets.py`:
```
blender -b -P tools/blender/build_assets.py
```
This overwrites `assets/models/` and `art_source/fjord_assets.blend`. To model something by hand instead, export it as a new `.glb` and leave it out of the script.

Rebake the trail after editing `tools/trail/build_trail.py` (needs Python 3.9+ with numpy; downloads about 90 MB from USGS the first time):
```
python tools/trail/build_trail.py
```

## Changing the Godot version

Do it in its own pull request: update `config/features` in `project.godot`, `GODOT_VERSION` and both image tags in `.github/workflows/ci.yml`, and the version in this file.
