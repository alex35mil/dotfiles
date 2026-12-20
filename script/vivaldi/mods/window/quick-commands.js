// ⌘W closes Quick Commands when it's open, like Arc's command bar, instead of
// closing the active tab.
//
// Quick Commands is open when the focus is inside it: its search field takes
// the focus when it opens, and gives it back when it closes. This also leaves
// out the tab bar's tab search popup, which uses the same list.
//
// Quick Commands' own Escape handler first clears the typed text and closes on
// the next Escape, so Escape is sent until the focus leaves it.

(() => {
    const MAX_ESCAPES = 2;

    // The open Quick Commands, or null.
    function quickCommands() {
        return document.activeElement?.closest(".quick-command-container") ?? null;
    }

    function close(escapesLeft) {
        if (escapesLeft === 0 || quickCommands() === null) return;
        document.activeElement.dispatchEvent(
            new KeyboardEvent("keydown", { key: "Escape", code: "Escape", bubbles: true, cancelable: true }),
        );
        // React applies the cleared text on a later frame.
        requestAnimationFrame(() => close(escapesLeft - 1));
    }

    document.addEventListener(
        "keydown",
        (event) => {
            const isCloseTab =
                event.metaKey && !event.shiftKey && !event.altKey && !event.ctrlKey && event.code === "KeyW";
            if (!isCloseTab || quickCommands() === null) return;
            event.preventDefault();
            event.stopImmediatePropagation();
            close(MAX_ESCAPES);
        },
        true,
    );
})();
