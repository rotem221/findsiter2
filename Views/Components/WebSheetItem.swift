// WebSheetItem.swift
// Findsiter

import Foundation

struct WebSheetItem: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
}
