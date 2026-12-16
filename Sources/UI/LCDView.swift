//
//  LCDView.swift
//  FirebirdNative
//

import SwiftUI

struct LCDView: View {
    @ObservedObject var engine: EmulatorEngine
    var scale: CGFloat = 2.0

    var body: some View {
        Group {
            if let cgImage = engine.lcdImage {
                Image(decorative: cgImage, scale: 1.0)
                    .interpolation(.none)          // keep pixels sharp
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.gray.opacity(0.4), lineWidth: 1)
                    )
            } else {
                ZStack {
                    Color.black
                    VStack(spacing: 8) {
                        Image(systemName: "display")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary)
                        Text(engine.isRunning ? "Waiting for frame…" : "LCD Off")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
        .aspectRatio(320.0/240.0, contentMode: .fit)
    }
}
