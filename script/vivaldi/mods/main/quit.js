// "Quit with Confirmation" asks in a dialog before quitting: ↵ quits, Esc
// cancels. Its shortcut is set in Settings > Keyboard > Window.
//
// On macOS, Vivaldi only offers "Warn on Quit", which quits when ⌘Q is held. Its
// exit confirmation dialog is for other systems.

(() => {
    const { findObject, addCommands, views } = window.modsVivaldi;

    const parts = {
        dialogs: findObject("showModal", /\bshowModal\(\w+,\w+\)\{/),
        commands: findObject("executeActions", /\bexecuteActions\(\w+,\w+,\w+,\w+\)\{/),
    };
    const missing = Object.keys(parts).filter((name) => parts[name] === undefined);
    if (missing.length > 0) {
        console.warn("[quit] not found in Vivaldi, so the mod is off:", missing);
        return;
    }
    const { dialogs, commands } = parts;

    async function confirmQuit(windowId) {
        const view = views().find((v) => v.vivaldiWindowId === windowId);
        if (view === undefined) return;
        const { action } = await dialogs.showModal(windowId, {
            modal: {
                title: "Quit Vivaldi?",
                body: "All windows of all profiles will close.",
                actions: [{ title: "Quit", action: "quit", default: true }],
                cancelAction: { title: "Cancel", action: "cancel" },
            },
        });
        if (action === "quit") commands.executeActions("menu", view, "COMMAND_EXIT");
    }

    addCommands("Window", [
        {
            name: "COMMAND_MODS_QUIT",
            guid: "482732ed-0251-4047-bb6a-eff4f283a3e9",
            label: "Quit with Confirmation",
            run: (windowId) => {
                confirmQuit(windowId).catch((error) => console.error("[quit] failed:", error));
            },
        },
    ]);
})();
