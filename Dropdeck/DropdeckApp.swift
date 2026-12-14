//
//  DropdeckApp.swift
//  Dropdeck
//
//  Created by Will Li on 12/9/26.
//

import Sparkle
import SwiftUI

@main
struct DropdeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // The panel itself is an AppKit popover owned by `PanelController`.
        // The only SwiftUI scene is Settings, which also gives us the standard
        // app menu (⌘, and the Edit menu's key equivalents for text fields).
        Settings {
            SettingsView(updater: appDelegate.updaterController.updater)
        }
    }
}
