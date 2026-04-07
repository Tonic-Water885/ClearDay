//
//  ClearDay_2App.swift
//  ClearDay 2
//
//  Created by John Garrett on 05/02/2026.
//

import SwiftUI

@main
struct ClearDay_2App: App {
    @StateObject private var watchSyncManager = WatchSyncManager()
    @StateObject private var premiumManager = PremiumManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(premiumManager)
                .environmentObject(watchSyncManager)
        }
    }
}
