// Access to Vivaldi's internals for the other mods in main.html, as
// window.modsVivaldi. main.html holds Vivaldi's UI code for all windows of a
// profile, as a webpack bundle with minified names, so its parts are found by
// code that minifying keeps: method names and dispatched event names.

(() => {
    // Vivaldi removes this global after its UI loads: keep a reference.
    const chrome = window.chrome;

    // Pushing a chunk to a webpack bundle hands back its require.
    let require;
    self.webpackChunkgapp_browser_react?.push([[Symbol("mods")], {}, (r) => (require = r)]);

    // The first export matching `matches`, of the modules whose code matches
    // `definition`; undefined when there's none.
    function findExport(definition, matches) {
        if (require === undefined) return undefined;
        for (const id of Object.keys(require.m)) {
            if (!definition.test(require.m[id].toString())) continue;
            const found = Object.values(require(id)).find(matches);
            if (found !== undefined) return found;
        }
        return undefined;
    }

    function findObject(name, definition = new RegExp(`\\b${name}\\(\\w+\\)\\{`)) {
        return findExport(definition, (e) => typeof e?.[name] === "function");
    }

    // Sections of Settings > Keyboard, by the name shown there.
    const COMMAND_CATEGORIES = {
        Tab: "CATEGORY_COMMAND_TAB_ACTION",
        Window: "CATEGORY_COMMAND_APPLICATION",
    };

    window.modsVivaldi = {
        chrome,

        // The exported object defining method `name`. `definition` tells it
        // apart when several modules define a method with that name.
        findObject,

        // The exported function dispatching the `actionType` event.
        findDispatcher(actionType) {
            const dispatch = new RegExp(`actionType:"${actionType}"`);
            return findExport(dispatch, (e) => typeof e === "function" && dispatch.test(e.toString()));
        },

        // Adds commands to Vivaldi's own, so they get their shortcuts in
        // Settings > Keyboard, under `section` (a key of COMMAND_CATEGORIES), and
        // can be used in command chains. Each is {name, guid, label,
        // run(windowId)}. Shortcuts are saved by `name`, and chains refer to
        // `guid`: don't change them.
        addCommands(section, commands) {
            const known = "COMMAND_DISBAND_TILE_GROUP";
            const list = findExport(
                new RegExp(`name:"${known}",action:`),
                (e) => Array.isArray(e) && e.some((command) => command?.name === known),
            );
            if (list === undefined) {
                console.warn("[mods] Vivaldi's command list not found: commands not added");
                return;
            }
            for (const { name, guid, label, run } of commands) {
                list.push({
                    name,
                    guid,
                    label,
                    labelEnglish: label,
                    category: COMMAND_CATEGORIES[section],
                    action: ({ windowId }) => run(windowId),
                    isEnabled: () => true,
                    isVisible: () => true,
                    showInQC: false,
                });
            }
            // Vivaldi reads the saved shortcuts of the listed commands once.
            if (findObject("getAllCommands")?.getIsInitialized?.()) {
                console.warn("[mods] commands added too late: their shortcuts may not work");
            }
        },

        // The window.html views, one per window.
        views() {
            return chrome.extension.getViews().filter((view) => view.vivaldiWindowId !== undefined);
        },

        // Whether Quick Commands is open in a view.
        hasQuickCommands(view) {
            return view.document.querySelector(".quick-command-search") !== null;
        },
    };
})();
