// SettingsRow.swift
// Findsiter
//
// A reusable row component for settings, mimicking the iOS Settings app style.
// Displays an icon in a colored rounded square, a title, and an optional chevron.

import SwiftUI

struct SettingsRow: View {
    let title: String
    let icon: String
    let color: Color
    
    var body: some View {
        HStack(spacing: FSSpacing.md) {
            Image(systemName: icon)
                .font(.system(size: 20)) // Slightly larger icon since no background
                .foregroundStyle(Color.fsLabel) // Use label color instead of white
                .frame(width: 28, height: 28) // Keep alignment frame
            
            Text(title)
                .font(.fsBody)
                .foregroundStyle(Color.fsLabel)
            
            Spacer()
        }
    }
}

#Preview {
    List {
        SettingsRow(title: "ממתין לאישור", icon: "hourglass", color: .orange)
        SettingsRow(title: "הודעות", icon: "message.fill", color: .green)
        SettingsRow(title: "פרטיות", icon: "hand.raised.fill", color: .blue)
    }
}
