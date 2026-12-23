// Private windows open with the UI hidden, as after "Hide UI". Showing it works
// as in any other window.
//
// Vivaldi reads a new window's state from its vivExtData, where it saves the
// state of open windows to restore them later: a new private window gets the
// state of a window with a hidden UI, so it's hidden from the start.

(() => {
    const { findObject } = window.modsVivaldi;

    const HIDDEN_UI = {
        minimalUI: true,
        visibleUI: {
            addressBar: false,
            bookmarksBar: false,
            mailBar: false,
            panelToggle: false,
            // Shown only while hovering a link: Vivaldi's default for a hidden UI.
            statusBar: "overlay",
            tabs: false,
        },
        SHOW_PANEL: false,
        SHOW_PANEL_CONTENT: false,
    };

    const windowActions = findObject("openBrowserWindow", /\bopenBrowserWindow\(\w+,\w+,\w+=\{\}\)\{/);
    if (windowActions === undefined) {
        console.warn("[private-windows] not found in Vivaldi, so the mod is off");
        return;
    }

    // Everything that opens a private window calls this method.
    const openBrowserWindow = windowActions.openBrowserWindow;
    windowActions.openBrowserWindow = function (windowId, url, options, ...args) {
        let changed = options;
        try {
            if (options?.incognito) {
                const extData = options.vivExtData ? JSON.parse(options.vivExtData) : {};
                changed = { ...options, vivExtData: JSON.stringify({ ...HIDDEN_UI, ...extData }) };
            }
        } catch (error) {
            console.error("[private-windows] hiding the UI failed:", error);
        }
        return openBrowserWindow.call(this, windowId, url, changed, ...args);
    };
})();
