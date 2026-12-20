# Vivaldi

## Profile settings

`profile-settings.sh` syncs settings (appearance, shortcuts, toolbars, panels, …) between profiles. Quit Vivaldi first.

```sh
script/vivaldi/profile-settings.sh sync --dry-run
script/vivaldi/profile-settings.sh sync
```

A setting changed in one profile is copied to the others. Lists in the script:

- `SETTINGS`: what is synced.
- `PINNED`: values every profile always gets (`barVisible: false`).
- `IGNORED`: values each profile keeps for itself (layout timestamps, counters).

## Window mods

JS mods for Vivaldi's UI, loaded by `window.html` inside the app.

- `quick-commands.js`: ⌘W closes Quick Commands when it's open.
- `profiles.js`: ⌘1…⌘9 switch to a profile, mapped in `window-mods/profiles.local.json` (not committed):

  ```json
  { "1": "Personal", "2": "Work" }
  ```

```sh
script/vivaldi/window-mods.sh install   # then restart Vivaldi
script/vivaldi/window-mods.sh status
script/vivaldi/window-mods.sh uninstall
```

Run `install` again after changing a mod or its `.local.json`.

### After Vivaldi updates

Updates replace `window.html`. A Keyboard Maestro macro puts the mods back:

- Triggers: folder `/Applications/Vivaldi.app/Contents/Frameworks/Vivaldi Framework.framework/Versions` adds an item; at engine launch.
- Action: Execute Shell Script `/bin/bash ~/Projects/personal/configs/dotfiles/script/vivaldi/window-mods.sh ensure`.
- Allow Keyboard Maestro Engine in Privacy & Security → App Management.

`ensure` reinstalls only when needed and then asks to restart Vivaldi.

### Debugging

`vivaldi://inspect/#apps` → inspect `window.html`. Mods log warnings prefixed with their name, such as `[profiles]`.
