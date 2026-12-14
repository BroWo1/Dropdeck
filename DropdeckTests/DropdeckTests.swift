//
//  DropdeckTests.swift
//  DropdeckTests
//
//  Created by Will Li on 12/9/26.
//

import AppKit
import Testing
@testable import Dropdeck

@MainActor
struct DropdeckTests {
    private let suite = "DropdeckTests.\(UUID().uuidString)"

    @Test func dockIsHiddenUnlessEnabled() {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(DockPolicy.activationPolicy(defaults: defaults) == .accessory)
        defaults.set(true, forKey: DockPolicy.defaultsKey)
        #expect(DockPolicy.activationPolicy(defaults: defaults) == .regular)
        defaults.set(false, forKey: DockPolicy.defaultsKey)
        #expect(DockPolicy.activationPolicy(defaults: defaults) == .accessory)
    }

    @Test func panelOpensOnlyOnFirstLaunch() {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(AppDelegate.recordFirstLaunch(defaults: defaults))
        #expect(!AppDelegate.recordFirstLaunch(defaults: defaults))
    }
}
