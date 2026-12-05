//
//  OpenWxApp.swift
//  OpenWx
//
//  Created by Jacob Seastrunk on 3/16/26.
//

import SwiftUI

@main
struct OpenWxApp: App {
    init() {
        WatchBridge.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
