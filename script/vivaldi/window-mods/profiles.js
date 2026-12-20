// ⌘<digit> switches to a profile: focuses its window, or opens the profile when
// it has none. Each window runs this mod for its own profile.
//
// Configured by profiles.local.json (not committed), which maps digits to
// profile display names: { "1": "Personal", "2": "Work" }. Without it, the mod
// does nothing.
//
// Keys reach this page in two ways: as keydown events while the focus is in
// Vivaldi's UI (address bar, panels), and through tabsPrivate.onKeyboardShortcut
// (as "Meta+2") while the focus is in a web page, whose keys never reach this
// document.

(() => {
    const keys = window.windowModsConfig?.profiles ?? {};
    // Vivaldi removes the `vivaldi` global after the UI loads: keep references.
    const api = window.vivaldi;
    const lastError = () => window.chrome?.runtime?.lastError?.message;
    if (Object.keys(keys).length === 0) return;
    if (api?.runtimePrivate === undefined || api?.tabsPrivate?.onKeyboardShortcut === undefined) {
        console.warn("[profiles] Vivaldi's runtimePrivate or tabsPrivate API is missing: the mod is off");
        return;
    }
    const { runtimePrivate, tabsPrivate } = api;

    // One key press can arrive both ways: ignore the second.
    const REPEAT_MS = 300;
    let last = { digit: undefined, at: 0 };

    // Whether the digit is mapped to a profile; switches to it unless this key
    // press was already handled.
    function handle(digit) {
        const name = keys[digit];
        if (name === undefined) return false;
        const now = Date.now();
        if (last.digit === digit && now - last.at < REPEAT_MS) return true;
        last = { digit, at: now };
        switchTo(name);
        return true;
    }

    function switchTo(name) {
        runtimePrivate.getUserProfiles((profiles) => {
            if (profiles === undefined) {
                console.warn("[profiles] getUserProfiles failed:", lastError());
                return;
            }
            const profile = profiles.find((p) => p.name === name);
            if (profile === undefined) {
                console.warn(`[profiles] no profile named "${name}" in`, profiles.map((p) => p.name));
                return;
            }
            if (profile.active) return;
            runtimePrivate.openNamedProfile(profile.path, (opened) => {
                if (!opened) console.warn(`[profiles] couldn't open "${name}":`, lastError());
            });
        });
    }

    document.addEventListener(
        "keydown",
        (event) => {
            if (!event.metaKey || event.shiftKey || event.altKey || event.ctrlKey) return;
            const digit = event.code.match(/^Digit(\d)$/)?.[1];
            if (digit === undefined || !handle(digit)) return;
            event.preventDefault();
            event.stopImmediatePropagation();
        },
        true,
    );

    tabsPrivate.onKeyboardShortcut.addListener((windowId, shortcut) => {
        if (windowId !== window.vivaldiWindowId) return;
        const digit = shortcut.match(/^Meta\+(\d)$/)?.[1];
        if (digit !== undefined) handle(digit);
    });
})();
