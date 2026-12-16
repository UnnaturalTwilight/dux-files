pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import QtCore
import qs.DCommon.Common as DC
import qs.Services

Singleton {
    id: root

    readonly property url home: StandardPaths.standardLocations(StandardPaths.HomeLocation)[0]
    readonly property url xdgCache: StandardPaths.standardLocations(StandardPaths.GenericCacheLocation)[0]
    readonly property url cache: `${xdgCache}/dfiles`
    readonly property url imagecache: `${cache}/imagecache`
    readonly property url stateDir: `${StandardPaths.writableLocation(StandardPaths.GenericStateLocation)}/dfiles`
    readonly property string configDir: {
        const xdg = Quickshell.env("XDG_CONFIG_HOME");
        const base = (xdg && xdg !== "") ? xdg : Quickshell.env("HOME") + "/.config";
        return base + "/dfiles";
    }
    readonly property url runtimeDir: StandardPaths.standardLocations(StandardPaths.RuntimeLocation)[0]
    property bool ready: false

    function stringify(path: url): string {
        return path.toString().replace(/%20/g, " ");
    }

    function strip(path: url): string {
        return stringify(path).replace("file://", "");
    }

    function shortenHome(path: string): string {
        const home = strip(root.home);
        if (path === home)
            return "~";
        if (path.startsWith(home + "/"))
            return "~" + path.slice(home.length);
        return path;
    }

    readonly property int iconThemeRevision: Quickshell.iconThemeRevision
    // Emptied in place: reassigning it in the resolver would loop every binding that resolves an icon.
    readonly property var _iconMemo: ({
            "revision": 0,
            "paths": {}
        })

    function resolveIconPath(iconName: string): string {
        if (!iconName)
            return "";
        const revision = iconThemeRevision;
        if (_iconMemo.revision !== revision) {
            _iconMemo.revision = revision;
            _iconMemo.paths = {};
        }
        const cached = _iconMemo.paths[iconName];
        if (cached !== undefined)
            return cached;
        const resolved = literalIconSource(iconName) || themeIconUrl(iconName) || bundledIconPath(iconName);
        if (resolved !== "")
            _iconMemo.paths[iconName] = resolved;
        return resolved;
    }

    // The inline half serves a DCommon that predates themeIconUrl.
    function themeIconUrl(iconName: string): string {
        if (typeof DC.Paths.themeIconUrl === "function")
            return DC.Paths.themeIconUrl(iconName);
        const url = Quickshell.iconPath(iconName, true);
        return url ? url + "?rev=" + iconThemeRevision : url;
    }

    function literalIconSource(source: string): string {
        switch (true) {
        case source.startsWith("/"):
            return "file://" + source;
        case /^https?:\/\//.test(source):
            return source;
        default:
            return "";
        }
    }

    function bundledIconPath(iconName: string): string {
        switch (iconName) {
        case "folder":
        case "folder-documents":
        case "folder-download":
        case "folder-music":
        case "folder-pictures":
        case "folder-publicshare":
        case "folder-remote":
        case "folder-templates":
        case "folder-videos":
            return Qt.resolvedUrl(`../assets/icons/${iconName}.svg`).toString();
        case "folder-projects":
        case "user-home":
        case "user-desktop":
        case "inode-directory":
            return Qt.resolvedUrl("../assets/icons/folder.svg").toString();
        default:
            return "";
        }
    }

    function glyphIcon(iconName) {
        if (!iconName) return "";
        if (iconName.endsWith("-symbolic"))
            iconName = iconName.slice(0, -9);
        switch (true) {
        case iconName.startsWith("user-trash"):
            return "delete";
        case iconName === "user-home":
        case iconName === "folder-home":
            return "home";
        case iconName === "user-desktop":
        case iconName === "folder-desktop":
            return "desktop_windows";
        case iconName === "folder-download":
            return "download";
        case iconName === "folder-documents":
            return "description";
        case iconName === "folder-pictures":
        case iconName === "folder-images":
            return "image";
        case iconName === "folder-videos":
            return "movie";
        case iconName === "folder-music":
            return "music_note";
        case iconName === "folder-templates":
            return "file_copy";
        case iconName === "folder-publicshare":
            return "folder_shared";
        case iconName === "folder-git":
            return "folder_data";
        case iconName === "folder-remote":
            return "lan";
        case iconName === "folder-projects":
            return "settings";
        case iconName === "folder-stack":
            return "note_stack";
        case iconName === "folder-code":
            return "code";
        case iconName === "folder":
        case iconName === "inode-directory":
            return "folder";
        case iconName === "inode-symlink":
            return "link";
        case iconName === "emblem-unreadable":
        case iconName === "lock":
            return "lock";
        case iconName.startsWith("drive-removable"):
            return "usb";
        case iconName.startsWith("drive-"):
            return "hard_drive";
        case iconName.startsWith("media-optical"):
            return "album";
        case iconName.startsWith("media-flash"):
            return "sd_card";
        case iconName.startsWith("network-"):
            return "lan";
        case iconName === "multimedia-player":
        case iconName === "phone":
            return "smartphone";
        case iconName === "camera-photo":
            return "photo_camera";
        case iconName === "application-pdf":
            return "picture_as_pdf";
        case iconName.startsWith("image"):
            return "image";
        case iconName.startsWith("video"):
            return "movie";
        case iconName.startsWith("audio"):
            return "music_note";
        case iconName.startsWith("text"):
            return "description";
        case iconName.startsWith("application-x-executable"):
        case iconName.startsWith("application-x-shellscript"):
            return "terminal";
        case iconName.startsWith("application-zip"):
        case iconName.startsWith("application-gzip"):
        case iconName.startsWith("application-zstd"):
        case iconName.startsWith("application-x-7z"):
        case iconName.startsWith("application-x-tar"):
            return "folder_zip";
        default:
            return "";
        }
    }

    function copyPathToClipboard(path: string): void {
        Quickshell.clipboardText = path;
    }

    Process {
        command: ["mkdir", "-p", root.strip(root.imagecache), root.configDir, root.strip(root.stateDir)]
        running: true
        onExited: code => {
            if (code !== 0)
                Log.warn(`mkdir of the app dirs exited with ${code}`);
            root.ready = true;
        }
    }
}
