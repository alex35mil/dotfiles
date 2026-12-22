// Split commands. Their shortcuts are set in Settings > Keyboard > Tab.
//
// "Open in Split" shows Quick Commands, then puts the picked tab (an open one,
// or a new one for a URL or a search) to the right of the current tab. In a
// split, the picked tab becomes one more pane, right of the current one. The
// split is made after the pick, so closing Quick Commands without picking
// changes nothing. Tabs picked from another window or workspace are only
// switched to, as usual.
//
// "Focus Next/Previous Split Pane" move between the panes, wrapping around.
//
// "Toggle Split Direction" switches between panes side by side and stacked. A
// grid becomes side by side. Panes get equal sizes again.

(() => {
    // How long Vivaldi may take to open Quick Commands or the picked tab.
    const TIMEOUT_MS = 3000;
    const POLL_MS = 25;

    const { chrome, findObject, findDispatcher, addCommands, views, hasQuickCommands } = window.modsVivaldi;

    const parts = {
        tabs: findObject("filterPagesInAllWindows"),
        dialogs: findObject("showQuickCommand"),
        // (pages, layout): tiles the pages, in order.
        tilePages: findDispatcher("PAGE_TILE_PAGES"),
        // (tilingId, pages, nextTo, side): adds the pages to a split.
        addToTiling: findDispatcher("PAGE_TILE_ADD_PAGES"),
        // (windowId, pages): takes the pages out of their split.
        removeFromTiling: findDispatcher("PAGE_TILE_REMOVE_PAGES"),
    };
    const missing = Object.keys(parts).filter((name) => parts[name] === undefined);
    if (missing.length > 0) {
        console.warn("[split] not found in Vivaldi, so the mod is off:", missing);
        return;
    }
    const { tabs, dialogs, tilePages, addToTiling, removeFromTiling } = parts;

    // Opens Quick Commands. Resolves to the ID of the tab it switches to, or
    // undefined when it's closed without switching to a tab of this window.
    function pickTab(view, sourceId) {
        const windowId = view.vivaldiWindowId;
        return new Promise((resolve) => {
            let open = false;
            // Whether the last key or click in Quick Commands picked an entry.
            let picked = false;
            let timer = setTimeout(finish, TIMEOUT_MS);
            const observer = new view.MutationObserver(onChange);

            function finish(tabId) {
                clearTimeout(timer);
                stopWatching();
                chrome.tabs.onActivated.removeListener(onActivated);
                resolve(tabId);
            }
            function stopWatching() {
                observer.disconnect();
                view.document.removeEventListener("keydown", onInput, true);
                view.document.removeEventListener("click", onInput, true);
            }
            function onInput(event) {
                picked =
                    event.type === "click" ? event.target.closest?.(".quick-command") != null : event.key === "Enter";
            }
            function onChange() {
                const wasOpen = open;
                open = hasQuickCommands(view);
                if (open && !wasOpen) clearTimeout(timer);
                if (open || !wasOpen) return;
                // Closed. The picked tab may still be on its way.
                if (!picked) return finish();
                stopWatching();
                timer = setTimeout(finish, TIMEOUT_MS);
            }
            function onActivated(tab) {
                if (picked && tab.windowId === windowId && tab.tabId !== sourceId) finish(tab.tabId);
            }

            view.document.addEventListener("keydown", onInput, true);
            view.document.addEventListener("click", onInput, true);
            observer.observe(view.document.body, { childList: true, subtree: true });
            chrome.tabs.onActivated.addListener(onActivated);
            dialogs.showQuickCommand(windowId);
        });
    }

    // The tab's page in the store, which gets new tabs a bit later than Chrome.
    async function waitForPage(windowId, tabId) {
        for (const deadline = Date.now() + TIMEOUT_MS; Date.now() < deadline; ) {
            const page = tabs.getPageInWindow(windowId, tabId);
            if (page !== undefined) return page;
            await new Promise((resolve) => setTimeout(resolve, POLL_MS));
        }
        return undefined;
    }

    const tilingId = (page) => page.vivExtData?.tiling?.id;
    const workspaceId = (page) => page.vivExtData?.workspaceId;
    // Vivaldi's functions take its own (Immutable.js) lists.
    const list = (windowId, pages) => tabs.getPages(windowId).clear().push(...pages);

    // The panes of the active tab's split, in order; empty outside a split.
    function activePanes(windowId) {
        const active = tabs.getActivePage(windowId);
        const id = active && tilingId(active);
        if (id === undefined) return [];
        return [...tabs.getPages(windowId)]
            .filter((page) => tilingId(page) === id)
            .sort((a, b) => a.vivExtData.tiling.index - b.vivExtData.tiling.index);
    }

    async function split(view) {
        const windowId = view.vivaldiWindowId;
        const sourceId = tabs.getActivePage(windowId)?.id;
        if (sourceId === undefined) return;

        const pickedId = await pickTab(view, sourceId);
        if (pickedId === undefined) return;
        let picked = await waitForPage(windowId, pickedId);
        const source = tabs.getPageInWindow(windowId, sourceId);
        if (picked === undefined || source === undefined) return;
        if (workspaceId(picked) !== workspaceId(source)) return;

        const target = tilingId(source);
        if (tilingId(picked) !== undefined) {
            // Already a pane of this split: switching to it was enough.
            if (tilingId(picked) === target) return;
            await removeFromTiling(windowId, list(windowId, [picked]));
            picked = tabs.getPageInWindow(windowId, pickedId);
            if (picked === undefined) return;
        }
        if (target === undefined) await tilePages(list(windowId, [source, picked]), "row");
        else await addToTiling(target, list(windowId, [picked]), source, "right");
    }

    // The windows with a split in progress.
    const splitting = new Set();

    function openInSplit(windowId) {
        if (splitting.has(windowId)) return;
        const view = views().find((v) => v.vivaldiWindowId === windowId);
        if (view === undefined || hasQuickCommands(view)) return;
        splitting.add(windowId);
        split(view)
            .catch((error) => console.error("[split] failed:", error))
            .finally(() => splitting.delete(windowId));
    }

    // Activates the pane `step` panes after the active one.
    function focusPane(windowId, step) {
        const panes = activePanes(windowId);
        if (panes.length < 2) return;
        const activeId = tabs.getActivePage(windowId).id;
        const index = panes.findIndex((page) => page.id === activeId);
        const next = panes[(index + step + panes.length) % panes.length];
        chrome.tabs.update(next.id, { active: true });
    }

    // The direction is read from the screen: the layout saved in the tabs is
    // wrong once a pane was added or dragged.
    function toggleDirection(windowId) {
        const panes = activePanes(windowId);
        const view = views().find((v) => v.vivaldiWindowId === windowId);
        if (panes.length < 2 || view === undefined) return;
        const tops = [...view.document.querySelectorAll("#webpage-stack .webpageview.tiled.visible")].map(
            (pane) => pane.getBoundingClientRect().top,
        );
        if (tops.length < 2) {
            console.warn("[split] panes not found on the page: direction not changed");
            return;
        }
        const sideBySide = tops.every((top) => Math.abs(top - tops[0]) < 2);
        tilePages(list(windowId, panes), sideBySide ? "column" : "row").catch((error) =>
            console.error("[split] changing direction failed:", error),
        );
    }

    addCommands([
        {
            name: "COMMAND_MODS_OPEN_IN_SPLIT",
            guid: "58c45a5d-c295-4a14-82c6-7ac3437cd017",
            label: "Open in Split",
            run: openInSplit,
        },
        {
            name: "COMMAND_MODS_FOCUS_NEXT_PANE",
            guid: "45dfaa18-f6dd-4ca6-a908-1a3e42b42b28",
            label: "Focus Next Split Pane",
            run: (windowId) => focusPane(windowId, 1),
        },
        {
            name: "COMMAND_MODS_FOCUS_PREVIOUS_PANE",
            guid: "d8d97532-9ba5-472e-8829-6529e1ec4f7a",
            label: "Focus Previous Split Pane",
            run: (windowId) => focusPane(windowId, -1),
        },
        {
            name: "COMMAND_MODS_TOGGLE_SPLIT_DIRECTION",
            guid: "7b0c6c1e-3f0e-4d53-9a55-2c1f8e6d9b47",
            label: "Toggle Split Direction",
            run: toggleDirection,
        },
    ]);
})();
