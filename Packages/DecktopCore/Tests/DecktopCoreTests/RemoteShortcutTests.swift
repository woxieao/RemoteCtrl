import Testing
@testable import DecktopCore

@Suite("RemoteShortcut")
struct RemoteShortcutTests {
    @Test("Clipboard and edit shortcuts map Ctrl on Windows/Linux and Command on macOS")
    func editShortcutsPerOS() {
        #expect(RemoteShortcut.copy.inputs(for: .windows) == [
            .key(.leftControl, down: true),
            .key(.c, down: true),
            .key(.c, down: false),
            .key(.leftControl, down: false)
        ])
        #expect(RemoteShortcut.paste.inputs(for: .macOS) == [
            .key(.leftCommand, down: true),
            .key(.v, down: true),
            .key(.v, down: false),
            .key(.leftCommand, down: false)
        ])
        #expect(RemoteShortcut.undo.inputs(for: .linux) == [
            .key(.leftControl, down: true),
            .key(.z, down: true),
            .key(.z, down: false),
            .key(.leftControl, down: false)
        ])
    }

    @Test("Interactive window switch holds Alt on Windows/Linux and Command on macOS")
    func interactiveWindowSwitchLifecycle() {
        #expect(RemoteShortcut.windowSwitchBegin(forward: true).inputs(for: .windows) == [
            .key(.leftAlt, down: true),
            .key(.tab, down: true),
            .key(.tab, down: false)
        ])
        #expect(RemoteShortcut.windowSwitchStep(forward: false).inputs(for: .windows) == [
            .key(.leftShift, down: true),
            .key(.tab, down: true),
            .key(.tab, down: false),
            .key(.leftShift, down: false)
        ])
        #expect(RemoteShortcut.windowSwitchEnd.inputs(for: .windows) == [
            .key(.leftAlt, down: false)
        ])

        #expect(RemoteShortcut.windowSwitchBegin(forward: true).inputs(for: .macOS) == [
            .key(.leftCommand, down: true),
            .key(.tab, down: true),
            .key(.tab, down: false)
        ])
        #expect(RemoteShortcut.windowSwitchEnd.inputs(for: .macOS) == [
            .key(.leftCommand, down: false)
        ])
        #expect(RemoteShortcut.windowSwitchBegin(forward: true).inputs(for: .terminal).isEmpty)
    }

    @Test("Task View, Show Desktop, and Spotlight map per desktop environment")
    func desktopEnvironmentShortcuts() {
        #expect(RemoteShortcut.taskView.inputs(for: .windows) == [
            .key(.leftSuper, down: true),
            .key(.tab, down: true),
            .key(.tab, down: false),
            .key(.leftSuper, down: false)
        ])
        #expect(RemoteShortcut.taskView.inputs(for: .macOS) == [
            .key(.leftControl, down: true),
            .key(.up, down: true),
            .key(.up, down: false),
            .key(.leftControl, down: false)
        ])
        #expect(RemoteShortcut.taskView.inputs(for: .linux) == [
            .key(.leftSuper, down: true),
            .key(.leftSuper, down: false)
        ])

        #expect(RemoteShortcut.showDesktop.inputs(for: .windows) == [
            .key(.leftSuper, down: true),
            .key(.d, down: true),
            .key(.d, down: false),
            .key(.leftSuper, down: false)
        ])
        #expect(RemoteShortcut.showDesktop.inputs(for: .macOS) == [
            .key(.leftControl, down: true),
            .key(.down, down: true),
            .key(.down, down: false),
            .key(.leftControl, down: false)
        ])
        #expect(RemoteShortcut.spotlight.inputs(for: .macOS) == [
            .key(.leftCommand, down: true),
            .key(.space, down: true),
            .key(.space, down: false),
            .key(.leftCommand, down: false)
        ])
        #expect(RemoteShortcut.showDesktop.inputs(for: .terminal).isEmpty)
    }

    @Test("Already wire-held modifiers are not re-pressed or prematurely released")
    func heldModifiersArePreserved() {
        let held: Set<LogicalKey> = [.leftControl]
        #expect(RemoteShortcut.copy.inputs(for: .windows, heldModifiers: held) == [
            .key(.c, down: true),
            .key(.c, down: false)
        ])

        let heldAlt: Set<LogicalKey> = [.leftAlt]
        #expect(RemoteShortcut.windowSwitchBegin(forward: true).inputs(for: .windows, heldModifiers: heldAlt) == [
            .key(.tab, down: true),
            .key(.tab, down: false)
        ])
        #expect(RemoteShortcut.windowSwitchEnd.inputs(for: .windows, heldModifiers: heldAlt).isEmpty)
    }

    @Test("Terminal control shortcuts emit Ctrl+letter chords")
    func terminalShortcuts() {
        #expect(RemoteShortcut.terminalInterrupt.inputs(for: .terminal) == [
            .key(.leftControl, down: true),
            .key(.c, down: true),
            .key(.c, down: false),
            .key(.leftControl, down: false)
        ])
        #expect(RemoteShortcut.terminalClear.inputs(for: .terminal) == [
            .key(.leftControl, down: true),
            .key(.l, down: true),
            .key(.l, down: false),
            .key(.leftControl, down: false)
        ])
        #expect(RemoteShortcut.terminalEOF.inputs(for: .terminal) == [
            .key(.leftControl, down: true),
            .key(.d, down: true),
            .key(.d, down: false),
            .key(.leftControl, down: false)
        ])
        #expect(RemoteShortcut.terminalSuspend.inputs(for: .terminal) == [
            .key(.leftControl, down: true),
            .key(.z, down: true),
            .key(.z, down: false),
            .key(.leftControl, down: false)
        ])
    }
}
