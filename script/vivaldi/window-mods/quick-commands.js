// ⌘W closes Quick Commands when it's open, like Arc's command bar, instead of
// closing the active tab.
//
// Quick Commands' own Escape handler first clears the typed text and closes on
// the next Escape, so Escape is sent until Quick Commands is gone.

(() => {
    const MAX_ESCAPES = 2;

    function quickCommands() {
        return document.querySelector(".quick-commands");
    }

    function sendEscape() {
        const target = document.querySelector(".quick-command-search") ?? quickCommands();
        target?.dispatchEvent(
            new KeyboardEvent("keydown", { key: "Escape", code: "Escape", bubbles: true, cancelable: true }),
        );
    }

    function close(escapesLeft) {
        if (quickCommands() === null || escapesLeft === 0) return;
        sendEscape();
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
