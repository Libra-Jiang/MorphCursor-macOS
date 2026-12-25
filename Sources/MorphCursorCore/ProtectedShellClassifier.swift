import Foundation

public enum ProtectedShellClassifier {
    private static let taskbarRootClasses: Set<String> = [
        "Shell_TrayWnd",
        "Shell_SecondaryTrayWnd"
    ]

    private static let taskbarPreviewClasses: Set<String> = [
        "TaskListThumbnailWnd",
        "MultitaskingViewFrame",
        "TaskSwitcherWnd",
        explorerIsland,
        "Windows.UI.Composition.DesktopWindowContentBridge"
    ]

    private static let shellProcessNames: Set<String> = [
        "explorer",
        "ShellExperienceHost",
        "ShellHost"
    ]

    private static let searchHosts: Set<String> = [
        "SearchHost",
        "SearchApp",
        "SearchUI"
    ]

    private static let shellFlyoutProcessNames: Set<String> = [
        "ShellExperienceHost",
        "ShellHost"
    ]

    private static let textInputHosts: Set<String> = [
        "TextInputHost",
        "WindowsInternal.ComposableShell.Experiences.TextInput.InputApp",
        "ChsIME",
        "ChtIME"
    ]

    private static let openWithProcessNames: Set<String> = [
        "OpenWith",
        "OpenWithHost",
        "Taskmgr"
    ]

    public static let explorerIsland = "XamlExplorerHostIslandWindow"

    public static func isGameBar(_ processName: String?) -> Bool {
        guard let processName else {
            return false
        }
        return equalsInsensitive(processName, "GameBar")
            || equalsInsensitive(processName, "XboxGameBar")
    }

    public static func isSystemOverlay(
        processName: String?,
        windowClass: String,
        coversMonitor: Bool = false
    ) -> Bool {
        isGameBar(processName)
            || windowClass == "MultitaskingViewFrame"
            || windowClass == "TaskSwitcherWnd"
            || (
                windowClass == explorerIsland
                    && coversMonitor
                    && processName.map { containsInsensitive(shellProcessNames, $0) } == true
            )
    }

    public static func isStartHost(_ processName: String?) -> Bool {
        guard let processName else {
            return false
        }
        return equalsInsensitive(processName, "StartMenuExperienceHost")
    }

    public static func isTaskbarRoot(_ windowClass: String) -> Bool {
        taskbarRootClasses.contains(windowClass)
    }

    public static func isExplorerMenu(
        processName: String?,
        windowClass: String
    ) -> Bool {
        isExplorerMenuWindow(
            processName: processName,
            windowClass: windowClass,
            menuClass: "#32768"
        )
    }

    public static func isExplorerPopup(
        processName: String?,
        windowClass: String,
        rootWindowClass: String,
        rootProcessName: String? = nil
    ) -> Bool {
        isExplorerClassicPopup(
            processName: processName,
            windowClass: windowClass,
            rootWindowClass: rootWindowClass,
            rootProcessName: rootProcessName
        )
            || isExplorerXamlPopup(
                processName: processName,
                windowClass: windowClass,
                rootWindowClass: rootWindowClass,
                rootProcessName: rootProcessName
            )
    }

    public static func isProtectedSurface(
        processName: String?,
        windowClass: String,
        rootWindowClass: String,
        startMenuVisible: Bool = false,
        rootProcessName: String? = nil,
        popupOutsideDesktop: Bool = false,
        taskbarMenu: Bool = false
    ) -> Bool {
        let rootName = rootProcessName
        if isTextInputHost(processName)
            || rootName.map(isTextInputHost) == true
            || isCandidateClass(windowClass)
            || isCandidateClass(rootWindowClass) {
            return true
        }

        if isStartHost(processName)
            || rootName.map(isStartHost) == true
            || isOpenWith(processName)
            || isGameBar(processName)
            || isGameBar(rootName)
            || isSearchHost(processName)
            || isSearchHost(rootName) {
            return true
        }

        let protectedMenu =
            (taskbarMenu && isExplorerClassicPopup(
                processName: processName,
                windowClass: windowClass,
                rootWindowClass: rootWindowClass,
                rootProcessName: rootName
            ))
            || (startMenuVisible && isExplorerPopup(
                processName: processName,
                windowClass: windowClass,
                rootWindowClass: rootWindowClass,
                rootProcessName: rootName
            ))
            || (popupOutsideDesktop && isExplorerXamlPopup(
                processName: processName,
                windowClass: windowClass,
                rootWindowClass: rootWindowClass,
                rootProcessName: rootName
            ))
        let shellHostedOpenWith = processName.map { containsInsensitive(shellProcessNames, $0) } == true
            && (
                windowClass.range(of: "OpenWith", options: .caseInsensitive) != nil
                    || rootWindowClass.range(of: "OpenWith", options: .caseInsensitive) != nil
            )
        return protectedMenu
            || shellHostedOpenWith
            || (
                rootName.map {
                    isTaskbarSurface(
                        processName: $0,
                        windowClass: rootWindowClass,
                        rootWindowClass: rootWindowClass
                    )
                } == true
            )
            || isTaskbarSurface(
                processName: processName,
                windowClass: windowClass,
                rootWindowClass: rootWindowClass
            )
    }

    public static func isTaskbarSurface(
        processName: String?,
        windowClass: String,
        rootWindowClass: String
    ) -> Bool {
        if isTaskbarRoot(rootWindowClass) {
            return true
        }
        if processName.map({ containsInsensitive(shellFlyoutProcessNames, $0) }) == true
            || isSearchHost(processName) {
            return true
        }
        guard let processName, containsInsensitive(shellProcessNames, processName) else {
            return false
        }
        return taskbarPreviewClasses.contains(windowClass)
            || taskbarPreviewClasses.contains(rootWindowClass)
            || windowClass.range(of: "TaskList", options: .caseInsensitive) != nil
            || rootWindowClass.range(of: "TaskList", options: .caseInsensitive) != nil
    }

    private static func isExplorerClassicPopup(
        processName: String?,
        windowClass: String,
        rootWindowClass: String,
        rootProcessName: String?
    ) -> Bool {
        isExplorerMenu(processName: processName, windowClass: windowClass)
            || isExplorerMenu(
                processName: rootProcessName ?? processName,
                windowClass: rootWindowClass
            )
    }

    private static func isExplorerXamlPopup(
        processName: String?,
        windowClass: String,
        rootWindowClass: String,
        rootProcessName: String?
    ) -> Bool {
        isExplorerMenuWindow(
            processName: processName,
            windowClass: windowClass,
            menuClass: "Xaml_WindowedPopupClass"
        )
            || isExplorerMenuWindow(
                processName: rootProcessName ?? processName,
                windowClass: rootWindowClass,
                menuClass: "Xaml_WindowedPopupClass"
            )
    }

    private static func isExplorerMenuWindow(
        processName: String?,
        windowClass: String,
        menuClass: String
    ) -> Bool {
        guard let processName else {
            return false
        }
        return windowClass == menuClass && equalsInsensitive(processName, "explorer")
    }

    private static func isTextInputHost(_ processName: String?) -> Bool {
        processName.map { containsInsensitive(textInputHosts, $0) } == true
    }

    private static func isSearchHost(_ processName: String?) -> Bool {
        processName.map { containsInsensitive(searchHosts, $0) } == true
    }

    private static func isOpenWith(_ processName: String?) -> Bool {
        processName.map { containsInsensitive(openWithProcessNames, $0) } == true
    }

    private static func isCandidateClass(_ name: String) -> Bool {
        name == "Microsoft.IME.CandidateWindow.View"
            || name == "Microsoft.IME.UIManager.CandidateWindow.Host"
            || name.lowercased().hasPrefix("mscandui")
    }

    private static func containsInsensitive(_ values: Set<String>, _ candidate: String) -> Bool {
        values.contains { equalsInsensitive(candidate, $0) }
    }

    private static func equalsInsensitive(_ lhs: String, _ rhs: String) -> Bool {
        lhs.caseInsensitiveCompare(rhs) == .orderedSame
    }
}
