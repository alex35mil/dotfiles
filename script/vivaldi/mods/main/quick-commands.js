// Quick Commands:
// - Open tabs are listed by recent use, most recent first, without the active
//   tab: it's the one you're switching from, so the first entry is the
//   previous tab. Opening a tab in the background counts as using it, so it
//   comes first. Vivaldi still puts the current workspace's tabs first, then the
//   current window's.
// - No "Open All Bookmarks in Folder" section: bookmarks stay searchable, their
//   folders don't show up.
//
// Runs in main.html, which holds Vivaldi's UI code for all windows. Quick
// Commands gets its results from Vivaldi's stores, which the mod wraps: they
// change only while Quick Commands is open in a window, since other features
// use them too. Any failure falls back to Vivaldi's own results.

(() => {
    const { chrome, findObject, views, hasQuickCommands } = window.modsVivaldi;

    // Replaces store[name] with `change(result, windowId)` while Quick Commands
    // is open in window `windowId`.
    function whileOpen(store, name, change) {
        const original = store[name];
        store[name] = function (...args) {
            const result = original.apply(this, args);
            try {
                const windowId = views().find(hasQuickCommands)?.vivaldiWindowId;
                return windowId === undefined ? result : change(result, windowId, args);
            } catch (error) {
                console.error(`[quick-commands] ${name} failed, keeping Vivaldi's result:`, error);
                return result;
            }
        };
    }

    // Tabs by recent use ------------------------------------------------------

    // When each tab was last active, or opened if it never was, by tab ID
    // (Vivaldi's page IDs are tab IDs).
    const lastActive = new Map();

    function trackTabs() {
        chrome.tabs.query({}, (tabs) => {
            for (const tab of tabs) {
                if (!lastActive.has(tab.id)) lastActive.set(tab.id, tab.lastAccessed ?? 0);
            }
        });
        // Tabs of a restored session are created too, with their old times.
        chrome.tabs.onCreated.addListener((tab) => {
            if (!lastActive.has(tab.id)) lastActive.set(tab.id, tab.lastAccessed || Date.now());
        });
        chrome.tabs.onActivated.addListener(({ tabId }) => lastActive.set(tabId, Date.now()));
        chrome.windows.onFocusChanged.addListener((windowId) => {
            if (windowId === chrome.windows.WINDOW_ID_NONE) return;
            chrome.tabs.query({ active: true, windowId }, ([tab]) => {
                if (tab !== undefined) lastActive.set(tab.id, Date.now());
            });
        });
        chrome.tabs.onRemoved.addListener((tabId) => lastActive.delete(tabId));
    }

    function sortTabs() {
        const tabs = findObject("filterPagesInAllWindows");
        if (tabs === undefined) {
            console.warn("[quick-commands] tab store not found: tabs keep Vivaldi's order");
            return;
        }
        trackTabs();
        whileOpen(tabs, "filterPagesInAllWindows", (pages, windowId) => {
            const activeId = tabs.getActivePage(windowId)?.id;
            return pages
                .filter((page) => page.id !== activeId)
                .sortBy((page) => -(lastActive.get(page.id) ?? 0));
        });
    }

    // No bookmark folders -----------------------------------------------------

    // Quick Commands lists bookmark folders by asking the bookmark store for
    // folders only; for bookmarks, it asks for bookmarks only.
    function hideBookmarkFolders() {
        const bookmarks = findObject("getFilteredFlat", /getFilteredFlat\(\w+,\w+\)\{\w+=\w+\.toLowerCase\(\)/);
        if (bookmarks === undefined) {
            console.warn("[quick-commands] bookmark store not found: bookmark folders stay listed");
            return;
        }
        whileOpen(bookmarks, "getFilteredFlat", (nodes, _windowId, [, options]) =>
            options?.folders && !options?.bookmarks ? [] : nodes,
        );
    }

    sortTabs();
    hideBookmarkFolders();
})();
