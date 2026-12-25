# Vivaldi

## Profile settings

`profile-settings.sh` syncs settings (appearance, shortcuts, toolbars, panels, …) between profiles. Quit Vivaldi first.

```sh
script/vivaldi/profile-settings.sh sync --dry-run
script/vivaldi/profile-settings.sh sync
```

A setting changed in one profile is copied to the others. Lists in the script:

- `SETTINGS`: what is synced.
- `IGNORED`: values each profile keeps for itself (whether the panel is open, layout timestamps, counters).

## CSS

CSS for Vivaldi's UI, loaded by Vivaldi itself from `css/`, so updates don't affect it.

- `theme.css`: an Arc-like gradient as the window and Quick Commands background, translucent tabs and address field, roomier tabs.

Setup:

1. `vivaldi://experiments` → enable "Allow CSS modifications", restart.
2. Settings → Appearance → Custom UI Modifications → select `script/vivaldi/css`. `profile-settings.sh sync` copies the folder to the other profiles.
3. Restart Vivaldi after changing a file.

## Mods

JS mods for Vivaldi's UI, loaded by its pages inside the app. Each folder in `mods/` is named after its page:

- `window/` (`window.html`, one per window): the window's UI and keys.
  - `quick-commands.js`: ⌘W closes Quick Commands when it's open.
  - `profiles.js`: ⌘1…⌘9 switch to a profile, mapped in `mods/window/profiles.local.json` (not committed):

    ```json
    { "1": "Personal", "2": "Work" }
    ```

- `main/` (`main.html`, one for the browser): Vivaldi's UI code and stores.
  - `quick-commands.js`: Quick Commands lists open tabs by recent use (new background tabs first), without the active tab, and no bookmark folders.
  - `split.js`: ⌃↵ in Quick Commands opens the picked tab in a split, right of the current one. Adds commands, with shortcuts set in Settings → Keyboard → Tab:
    - "Open in Split" shows Quick Commands and does the same with a plain ↵.
    - "Focus Next Split Pane" and "Focus Previous Split Pane".
    - "Toggle Split Direction" switches between panes side by side and stacked.
  - `panel.js`: showing the UI always shows the panel too.
  - `private-windows.js`: private windows open with the UI hidden.
  - `quit.js`: adds the "Quit with Confirmation" command (Settings → Keyboard → Window), which asks in a dialog. To use it for ⌘Q, unassign ⌘Q from Vivaldi's own quit command.
  - `_vivaldi.js`: access to Vivaldi's internals, shared by the mods above. Loads first, by its name.

```sh
script/vivaldi/mods.sh install   # then restart Vivaldi
script/vivaldi/mods.sh status
script/vivaldi/mods.sh uninstall
```

Run `install` again after changing a mod or its `.local.json`.

### After Vivaldi updates

Updates replace the pages. A Keyboard Maestro macro puts the mods back:

- Triggers: folder `/Applications/Vivaldi.app/Contents/Frameworks/Vivaldi Framework.framework/Versions` adds an item; at engine launch.
- Action: Execute Shell Script `/bin/bash ~/Projects/personal/configs/dotfiles/script/vivaldi/mods.sh ensure`.
- Allow Keyboard Maestro Engine in Privacy & Security → App Management.

`ensure` reinstalls only when needed and then asks to restart Vivaldi.

### Debugging

`vivaldi://inspect/#apps` → inspect `window.html` or `main.html`. Mods log warnings prefixed with their name, such as `[profiles]`.
