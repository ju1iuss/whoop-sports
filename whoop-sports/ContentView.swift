//
//  ContentView.swift
//  whoop-sports
//
//  Created by Julius Kopp on 1/31/26.
//

import SwiftUI

struct ContentView: View {
    @StateObject private var hrManager = HeartRateManager()
    @State private var animateHeart = false
    
    var body: some View {
        VStack(spacing: 30) {
            headerView
            
            Spacer()
            
            mainDisplayView
            
            Spacer()
            
            statusFooter
        }
        .padding(40)
        .frame(minWidth: 400, minHeight: 500)
        .background(Color(.windowBackgroundColor))
    }
    
    private var headerView: some View {
        HStack {
            VStack(alignment: .leading) {
                Text("WHOOP Live")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Text(hrManager.isConnected ? "Live-Daten" : "Nicht verbunden")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            if hrManager.isConnected {
                if let battery = hrManager.batteryLevel {
                    HStack(spacing: 4) {
                        Image(systemName: batteryIconName(for: battery))
                        Text("\(battery)%")
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                
                Button(action: { hrManager.disconnect() }) {
                    Text("Trennen")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
            } else {
                Button(action: { hrManager.startScanning() }) {
                    HStack {
                        if hrManager.isScanning {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(hrManager.isScanning ? "Suche..." : "Suchen")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(hrManager.isScanning)
            }
        }
    }
    
    private var mainDisplayView: some View {
        VStack(spacing: 15) {
            ZStack {
                // Background Glow
                Circle()
                    .fill(Color.red.opacity(0.1))
                    .frame(width: 250, height: 250)
                    .scaleEffect(animateHeart ? 1.1 : 1.0)
                    .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: animateHeart)
                
                VStack {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 60))
                        .foregroundColor(.red)
                        .scaleEffect(animateHeart ? 1.15 : 1.0)
                        .animation(.spring(response: 0.3, dampingFraction: 0.6).repeatForever(autoreverses: true), value: animateHeart)
                    
                    if let bpm = hrManager.bpm {
                        Text("\(bpm)")
                            .font(.system(size: 80, weight: .black, design: .rounded))
                            .transition(.scale.combined(with: .opacity))
                        
                        Text("BPM")
                            .font(.title3)
                            .fontWeight(.medium)
                            .foregroundColor(.secondary)
                    } else {
                        Text("--")
                            .font(.system(size: 80, weight: .black, design: .rounded))
                            .foregroundColor(.secondary)
                        
                        Text("Suche Signal...")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .onAppear {
                animateHeart = true
            }
        }
    }
    
    private var statusFooter: some View {
        VStack {
            Divider()
            Text(hrManager.statusMessage)
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.top, 10)
        }
    }
    
    private func batteryIconName(for level: Int) -> String {
        switch level {
        case 0..<25: return "battery.25"
        case 25..<50: return "battery.50"
        case 50..<75: return "battery.75"
        default: return "battery.100"
        }
    }
}

#Preview {
    ContentView()
}
