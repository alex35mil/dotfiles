// Showing the UI ("Show UI" / "Hide UI") always shows the panel too, along with
// the address bar and the tab bar.
//
// Vivaldi hides the panel with the UI, and remembers that it was visible only in
// memory: after a restart with the UI hidden, showing the UI leaves it hidden.

(() => {
    const { findObject } = window.modsVivaldi;

    const parts = {
        windowActions: findObject("toggleMinimalUI"),
        windows: findObject("isMinimalUI"),
        panelActions: findObject("togglePanel"),
        panels: findObject("getIsBarVisible"),
    };
    const missing = Object.keys(parts).filter((name) => parts[name] === undefined);
    if (missing.length > 0) {
        console.warn("[panel] not found in Vivaldi, so the mod is off:", missing);
        return;
    }
    const { windowActions, windows, panelActions, panels } = parts;

    const toggleMinimalUI = windowActions.toggleMinimalUI;
    windowActions.toggleMinimalUI = function (windowId, ...args) {
        const result = toggleMinimalUI.call(this, windowId, ...args);
        try {
            // "Minimal UI" is the hidden state.
            if (!windows.isMinimalUI(windowId) && !panels.getIsBarVisible(windowId)) {
                panelActions.togglePanel(windowId);
            }
        } catch (error) {
            console.error("[panel] showing the panel failed:", error);
        }
        return result;
    };
})();
