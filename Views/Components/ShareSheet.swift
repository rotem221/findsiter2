// ShareSheet.swift
// Findsiter
//
// UIViewControllerRepresentable wrapper for UIActivityViewController.
// Used for sharing exported PDF/CSV files.

import SwiftUI

struct ShareSheet: UIViewControllerRepresentable {

    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
