// Private windows open with the UI hidden, as after "Hide UI", whether they're
// opened in Vivaldi or by another app. Showing it works as in any other window.
//
// Vivaldi reads a new window's state from its vivExtData, where it saves the
// state of open windows: a private window without a saved state gets the state
// of a window with a hidden UI, so it's hidden from the start.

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

    const windowActions = findObject("_setWindowState", /\b_setWindowState\(\w+,\w+\)\{/);
    if (windowActions === undefined) {
        console.warn("[private-windows] not found in Vivaldi, so the mod is off");
        return;
    }

    // The browser window (from chrome.windows) with the UI hidden, if it's a
    // private one. Popups and Vivaldi's own windows (settings, ...) stay as is.
    function hideUI(browserWindow) {
        if (!browserWindow.incognito || browserWindow.type !== "normal") return browserWindow;
        const extData = browserWindow.vivExtData ? JSON.parse(browserWindow.vivExtData) : {};
        if (extData.windowType) return browserWindow;
        return { ...browserWindow, vivExtData: JSON.stringify({ ...HIDDEN_UI, ...extData }) };
    }

    // Vivaldi calls this for every window: new ones, and those already open when
    // its UI starts. Guest windows are private too, but aren't changed.
    const setWindowState = windowActions._setWindowState;
    windowActions._setWindowState = function (browserWindow, isGuest, ...args) {
        let changed = browserWindow;
        try {
            if (!isGuest) changed = hideUI(browserWindow);
        } catch (error) {
            console.error("[private-windows] hiding the UI failed:", error);
        }
        return setWindowState.call(this, changed, isGuest, ...args);
    };
})();
