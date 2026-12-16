import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.FileBrowser

QtObject {
    id: manager

    required property var panes
    required property var activePane
    required property int activePaneIndex
    required property bool primary

    property var tabs: []
    // ListModel rows let the tab strip animate inserts, removals and moves.
    readonly property ListModel tabModel: ListModel {}
    property int nextTabId: 0
    property int currentTab: 0
    property var closedTabs: []
    property bool applyingTab: false

    readonly property var primaryPane: panes[0]
    readonly property var secondPane: panes[1] ?? null

    signal activePaneRequested(int index)
    signal dropRequested(var paths, string dest, string action)

    // Structural edits sync tabModel first, so this only rebuilds on a wholesale assignment.
    onTabsChanged: {
        if (tabModel.count === tabs.length)
            return;
        tabModel.clear();
        for (let i = 0; i < tabs.length; i++)
            tabModel.append(modelRow());
    }

    function modelRow() {
        return {
            "tabId": nextTabId++
        };
    }

    function tabState(index) {
        return tabs[index] ?? null;
    }

    function paneStates() {
        const stored = tabState(currentTab)?.panes ?? [];
        return [primaryPane.saveState(), secondPane ? secondPane.saveState() : (stored[1] ?? null)];
    }

    function captureTabs() {
        if (applyingTab || tabs.length === 0)
            return;
        const next = tabs.slice();
        next[currentTab] = {
            "panes": paneStates(),
            "active": activePaneIndex
        };
        tabs = next;
        persistTabs();
    }

    function applyTab(index) {
        const state = tabState(index);
        if (!state)
            return;
        applyingTab = true;
        primaryPane.restoreState(state.panes?.[0] ?? {
            "path": Paths.strip(Paths.home)
        });
        leaveMissingFolder(primaryPane);
        if (secondPane) {
            secondPane.restoreState(state.panes?.[1] ?? {
                "path": primaryPane.path
            });
            leaveMissingFolder(secondPane);
        }
        activePaneRequested(secondPane ? (state.active ?? 0) : 0);
        applyingTab = false;
    }

    function selectTab(index) {
        if (index === currentTab || index < 0 || index >= tabs.length)
            return;
        captureTabs();
        currentTab = index;
        applyTab(index);
        persistTabs();
    }

    function newTab(path, background) {
        captureTabs();
        const next = tabs.slice();
        next.push({
            "panes": [
                {
                    "path": path === "" ? SettingsData.folderFor(SettingsData.newTabFolder, activePane.path) : path
                },
                null],
            "active": 0
        });
        tabModel.append(modelRow());
        tabs = next;
        if (background) {
            persistTabs();
            return;
        }
        currentTab = next.length - 1;
        applyTab(currentTab);
        persistTabs();
        if (path !== "")
            FolderHistory.visit(primaryPane.path);
    }

    function closeTab(index) {
        closeTabsAt([index], index);
    }

    function cycleTab(step) {
        if (tabs.length < 2)
            return;
        selectTab((currentTab + step + tabs.length) % tabs.length);
    }

    function reopenTab() {
        if (closedTabs.length === 0)
            return;
        const stack = closedTabs.slice();
        const closed = stack.pop();
        closedTabs = stack;
        captureTabs();
        const next = tabs.slice();
        const index = Math.min(closed.index, next.length);
        next.splice(index, 0, closed.state);
        tabModel.insert(index, modelRow());
        tabs = next;
        currentTab = index;
        applyTab(index);
        persistTabs();
    }

    function moveTab(from, to) {
        if (from === to || from < 0 || to < 0 || from >= tabs.length || to >= tabs.length)
            return;
        captureTabs();
        const current = tabs[currentTab];
        const next = tabs.slice();
        const moved = next.splice(from, 1)[0];
        next.splice(to, 0, moved);
        tabModel.move(from, to, 1);
        tabs = next;
        currentTab = next.indexOf(current);
        persistTabs();
    }

    function closeTabsAt(indices, fallback) {
        const closing = indices.filter(index => index >= 0 && index < tabs.length);
        if (closing.length === 0 || closing.length >= tabs.length)
            return;
        captureTabs();
        const current = tabs[currentTab];
        closedTabs = closedTabs.concat(closing.slice().sort((a, b) => b - a).map(index => ({
                    "index": index,
                    "state": tabs[index]
                }))).slice(-FilesMetrics.closedTabHistory);
        for (const index of closing.slice().sort((a, b) => b - a))
            tabModel.remove(index);
        const kept = tabs.filter((_, index) => !closing.includes(index));
        tabs = kept;
        const index = kept.indexOf(current);
        if (index >= 0) {
            currentTab = index;
            persistTabs();
            return;
        }
        currentTab = Math.max(0, Math.min(fallback, kept.length - 1));
        applyTab(currentTab);
        persistTabs();
    }

    function closeOtherTabs(index) {
        closeTabsAt(tabs.map((_, other) => other).filter(other => other !== index), 0);
    }

    function closeTabsToRight(index) {
        closeTabsAt(tabs.map((_, other) => other).filter(other => other > index), index);
    }

    function pathInMount(path, mountPoint) {
        const cleanPath = FilePaths.normalize(path);
        const cleanMount = FilePaths.normalize(mountPoint);
        if (cleanPath === "" || cleanMount === "")
            return false;
        if (cleanMount === "/")
            return cleanPath.startsWith("/");
        return cleanPath === cleanMount || cleanPath.startsWith(cleanMount + "/");
    }

    function tabFullyInMount(index, inAnyMount) {
        const state = tabState(index);
        const p0 = state?.panes?.[0]?.path ?? "";
        const p1 = state?.panes?.[1]?.path ?? "";
        if (secondPane && p1 !== "")
            return inAnyMount(p0) && inAnyMount(p1);
        return inAnyMount(p0);
    }

    function reloadMounts(mountPoints) {
        for (const pane of panes) {
            if (pane && mountPoints.some(mount => pathInMount(pane.path, mount)))
                pane.reloadListing();
        }
    }

    function closeMounts(mountPoints) {
        if (!Array.isArray(mountPoints) || mountPoints.length === 0 || tabs.length === 0)
            return;
        captureTabs();
        const inAnyMount = path => mountPoints.some(mount => pathInMount(path, mount));
        const matching = [];
        for (let i = 0; i < tabs.length; i++) {
            if (tabFullyInMount(i, inAnyMount))
                matching.push(i);
        }
        if (matching.length > 0) {
            if (matching.length < tabs.length) {
                closeTabsAt(matching, currentTab);
            } else {
                const keep = currentTab >= 0 && currentTab < tabs.length ? currentTab : 0;
                const toClose = matching.filter(index => index !== keep);
                if (toClose.length > 0)
                    closeTabsAt(toClose, keep);
            }
        }
        const fallback = Paths.strip(Paths.home);
        let changed = false;
        const next = tabs.slice();
        for (let i = 0; i < next.length; i++) {
            if (i === currentTab) {
                if (inAnyMount(primaryPane.path)) {
                    primaryPane.restoreState({
                        "path": fallback
                    });
                    changed = true;
                }
                if (secondPane && inAnyMount(secondPane.path)) {
                    secondPane.restoreState({
                        "path": fallback
                    });
                    changed = true;
                }
            }
            const state = next[i];
            const paneList = state?.panes;
            if (!paneList)
                continue;
            const p0 = paneList[0];
            const p1 = paneList[1];
            const reset0 = p0?.path && inAnyMount(p0.path);
            const reset1 = p1?.path && inAnyMount(p1.path);
            if (reset0 || reset1) {
                next[i] = Object.assign({}, state, {
                    "panes": [reset0 ? {
                            "path": fallback
                        } : p0, reset1 ? {
                            "path": fallback
                        } : p1]
                });
                changed = true;
            }
        }
        if (changed) {
            tabs = next;
            captureTabs();
            persistTabs();
        }
    }

    function duplicateTab(index) {
        if (!tabState(index))
            return;
        captureTabs();
        const next = tabs.slice();
        next.splice(index + 1, 0, Object.assign({}, tabs[index]));
        tabModel.insert(index + 1, modelRow());
        tabs = next;
        currentTab = index + 1;
        applyTab(currentTab);
        persistTabs();
    }

    function tabPath(index) {
        const state = tabState(index);
        return index === currentTab ? activePane.path : (state?.panes?.[state.active ?? 0]?.path || state?.panes?.[0]?.path || "");
    }

    function dropOnTab(index, drop) {
        const dest = tabPath(index);
        if (dest === "")
            return;
        if (DragService.extractArkDrop(drop, dest))
            return;
        const paths = DragService.pathsFrom(drop);
        if (dest === RecentService.path || paths.length === 0 || paths.includes(dest))
            return;
        dropRequested(paths, dest, DragService.overrideFor(drop.proposedAction));
    }

    function folderLabel(path) {
        if (!path) { return { title: "", icon: "folder" }; }
        switch (true) {
            case path === "/":
                return { title: "/", icon: "hard_drive" };
            case path === Paths.strip(Paths.home):
                return { title: I18n.tr("Home", "sidebar entry for the user's home folder"), icon: "home" };
            case path === RecentService.path:
                return { title: I18n.tr("Recent", "recent files view header and sidebar entry"), icon: "history" };
            case path === TrashService.path:
            case path === TrashService.filesPath:
                return { title: I18n.tr("Trash", "trash view header and sidebar entry"), icon: "delete" };
            case ArchiveService.rootByName(path) !== "":
                return { title: FilePaths.baseName(path), icon: "folder_zip" };
            case path.startsWith(Paths.strip(Paths.runtimeDir) + "/gvfs/"):
                return gvfsLabel(path);
            default: {
                const icon = Paths.glyphIcon(FolderAppearances.lookup(path)?.icon || DirectoryService.userDirs.find(dir => dir.path === path)?.iconName);
                return { title: FilePaths.baseName(path), icon: icon || "folder", path };
            }
        }
    }

    function gvfsLabel(path) {
        let type = "", data = {}, subpath = "";
        let title = "", icon = "folder";
        path.replace(Paths.strip(Paths.runtimeDir) + "/gvfs/", "").split(/[:\/]/).map((s, i) => {
            if (i === 0) type = s;
            else if (i === 1) s.split(",").map((d) => { let [k, v] = d.split("="); data[k] = v; });
            else subpath += "/" + s;
        });

        if (type === "smb-share") {
            title = (subpath ? FilePaths.baseName(subpath) : data.share) + " on " + data.server;
            icon = "lan";
        } else if (data.host) {
            title = (subpath ? FilePaths.baseName(subpath) + " on " : "") + (data.user ? data.user + "@" : "") + data.host;
            icon = type === "mtp" ? "mobile" : "lan";
        } else {
            title = subpath ? FilePaths.baseName(subpath) : type + "://" + path.replace(Paths.strip(Paths.runtimeDir) + "/gvfs/" + type + ":", "");
        }

        return { title, icon: Paths.glyphIcon(FolderAppearances.lookup(path)?.icon) || icon, path };
    }

    function tabLabel(state) {
        const path = state?.panes?.[0]?.path ?? "";
        const pane1 = folderLabel(path);
        if (secondPane && state?.panes?.[1]?.path !== state?.panes?.[0]?.path) {
            const pane2 = folderLabel(state?.panes?.[1]?.path);
            if (pane2 && pane1.title !== pane2.title)
                return { title: pane1.title + "  |  " + pane2.title };
        }
        return pane1;
    }

    function persistTabs() {
        if (!primary)
            return;
        SessionData.tabs = tabs;
        SessionData.currentTab = currentTab;
    }

    function tabsAt(path) {
        return [
            {
                "panes": [
                    {
                        "path": path
                    },
                    null],
                "active": 0
            }
        ];
    }

    function restoreSession() {
        const stored = SessionData.tabs;
        const folder = SettingsData.folderFor(SettingsData.startupFolder, "");
        if (folder !== "")
            tabs = tabsAt(folder);
        else
            tabs = Array.isArray(stored) && stored.length > 0 ? stored : tabsAt(Paths.strip(Paths.home));
        currentTab = Math.max(0, Math.min(SessionData.currentTab, tabs.length - 1));
        applyTab(currentTab);
    }

    function leaveMissingFolder(pane) {
        const path = pane.path;
        if (!path.startsWith("/"))
            return;
        DirectoryService.stat(path, result => {
            if (result.code === "ENOENT" && pane.path === path)
                pane.restoreState({
                    "path": Paths.strip(Paths.home)
                });
        });
    }

    function startFresh() {
        tabs = tabsAt(SettingsData.folderFor(SettingsData.newWindowFolder, Paths.strip(Paths.home)));
        currentTab = 0;
        applyTab(0);
    }
}
