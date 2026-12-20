//
//  ContentView.swift
//

import SwiftUI

struct ContentView: View {

    @State private var tab: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("Nguồn giả").tag(0)
                Text("Test hook").tag(1)
            }
            .pickerStyle(SegmentedPickerStyle())
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            if tab == 0 {
                SourceView()
            } else {
                CameraTestView()
            }
        }
    }
}
