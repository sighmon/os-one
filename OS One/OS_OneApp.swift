//
//  OS_OneApp.swift
//  OS One
//
//  Created by Simon Loffler on 2/4/2023.
//

import SwiftUI

@main
struct OS_OneApp: App {
    var body: some Scene {
        WindowGroup {
            PhoneRootView()
                .environment(\.managedObjectContext, PersistenceController.shared.container.viewContext)
        }
    }
}

private struct PhoneRootView: View {
    @ObservedObject private var carPlay = CarPlayConnection.shared
    @StateObject private var history = ChatHistory()

    var body: some View {
        if carPlay.isConnected {
            CarPlayPhoneView()
        } else {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--settings-preview") {
                SettingsView()
            } else {
                HomeView(chatHistory: history)
            }
            #else
            HomeView(chatHistory: history)
            #endif
        }
    }
}
