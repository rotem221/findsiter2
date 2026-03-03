// SitterAvailabilityEditor.swift
// Findsiter
//
// Interactive version of SitterAvailabilityGrid that lets sitters
// toggle availability cells on/off by tapping.

import SwiftUI

struct SitterAvailabilityEditor: View {

    @Binding var availability: [String: Bool]
    var bookings: [Booking] = []

    @State private var weekOffset: Int = 0

    private static let dayKeys = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    private static let dayLabels = ["א׳", "ב׳", "ג׳", "ד׳", "ה׳", "ו׳", "ש׳"]
    private static let slotKeys = ["morning", "afternoon", "evening", "night"]
    private static let slotLabels = ["בוקר", "צהריים", "ערב", "לילה"]
    private static let slotIcons = ["sunrise.fill", "sun.max.fill", "sunset.fill", "moon.fill"]

    private var calendar: Calendar { Calendar.current }

    private func getWeekStart(offset: Int) -> Date {
        let today = Date()
        let weekday = calendar.component(.weekday, from: today)
        let distanceToSunday = 1 - weekday
        let sunday = calendar.date(byAdding: .day, value: distanceToSunday + (offset * 7), to: today)!
        return calendar.startOfDay(for: sunday)
    }

    private func getDayDate(for index: Int) -> Date {
        calendar.date(byAdding: .day, value: index, to: getWeekStart(offset: weekOffset))!
    }

    private func formatDayAndDate(_ index: Int) -> String {
        let date = getDayDate(for: index)
        let df = DateFormatter()
        df.locale = Locale(identifier: "he_IL")
        df.dateFormat = "d/M"
        return "\(Self.dayLabels[index])\n\(df.string(from: date))"
    }

    private func weekRangeLabel(offset: Int) -> String {
        let start = getWeekStart(offset: offset)
        let end = calendar.date(byAdding: .day, value: 6, to: start)!
        let df = DateFormatter()
        df.locale = Locale(identifier: "he_IL")
        df.dateFormat = "d/M"
        if offset == 0 { return "השבוע" }
        return "\(df.string(from: start)) - \(df.string(from: end))"
    }

    private func slotKey(dayKey: String, slot: String) -> String {
        "\(dayKey)_\(slot)"
    }

    private func isSlotActive(dayKey: String, slot: String) -> Bool {
        let key = slotKey(dayKey: dayKey, slot: slot)
        return availability[key] == true
    }

    private func toggleSlot(dayKey: String, slot: String) {
        let key = slotKey(dayKey: dayKey, slot: slot)
        availability[key] = !(availability[key] ?? false)
    }

    private func formatDateForKey(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }

    private func isBooked(dayIndex: Int, slotKey slot: String) -> Bool {
        let date = getDayDate(for: dayIndex)
        let dateStr = formatDateForKey(date)
        let slotRange = getSlotRange(slot)
        return bookings.contains { booking in
            guard booking.bookingDate == dateStr && (booking.status == .confirmed || booking.status == .inProgress || booking.status == .pending) else { return false }
            let bStart = parseTime(booking.startTime)
            let bEnd = parseTime(booking.endTime)
            return bStart < slotRange.end && bEnd > slotRange.start
        }
    }

    private func getSlotRange(_ slot: String) -> (start: Date, end: Date) {
        let base = calendar.startOfDay(for: Date())
        switch slot {
        case "morning":
            return (calendar.date(bySettingHour: 6, minute: 0, second: 0, of: base)!,
                    calendar.date(bySettingHour: 12, minute: 0, second: 0, of: base)!)
        case "afternoon":
            return (calendar.date(bySettingHour: 12, minute: 0, second: 0, of: base)!,
                    calendar.date(bySettingHour: 18, minute: 0, second: 0, of: base)!)
        case "evening":
            return (calendar.date(bySettingHour: 18, minute: 0, second: 0, of: base)!,
                    calendar.date(bySettingHour: 22, minute: 0, second: 0, of: base)!)
        case "night":
            return (calendar.date(bySettingHour: 22, minute: 0, second: 0, of: base)!,
                    calendar.date(bySettingHour: 23, minute: 59, second: 59, of: base)!)
        default:
            return (base, base)
        }
    }

    private func parseTime(_ time: String) -> Date {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df.date(from: time) ?? Date()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            // Header with week switcher
            HStack {
                Label("ניהול זמינות", systemImage: "calendar.badge.plus")
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)

                Spacer()

                HStack(spacing: FSSpacing.xs) {
                    Button {
                        if weekOffset > 0 { weekOffset -= 1 }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(weekOffset > 0 ? Color.fsTint : Color.fsTertiaryLabel)
                    }

                    Text(weekRangeLabel(offset: weekOffset))
                        .font(.fsCaption)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.fsTint)
                        .frame(width: 90)

                    Button {
                        if weekOffset < 4 { weekOffset += 1 }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(weekOffset < 4 ? Color.fsTint : Color.fsTertiaryLabel)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.fsTint.opacity(0.1), in: Capsule())
            }

            Text("הקש על תא כדי להפעיל/לכבות זמינות")
                .font(.fsCaption)
                .foregroundStyle(Color.fsTertiaryLabel)

            // Grid
            Grid(horizontalSpacing: FSSpacing.xxs, verticalSpacing: FSSpacing.xxs) {
                // Header row
                GridRow {
                    Color.clear
                        .gridCellUnsizedAxes([.horizontal, .vertical])

                    ForEach(0..<7, id: \.self) { index in
                        Text(formatDayAndDate(index))
                            .font(.system(size: 9, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Color.fsSecondaryLabel)
                            .frame(maxWidth: .infinity)
                    }
                }

                // Slot rows
                ForEach(Array(zip(Self.slotKeys, Self.slotLabels).enumerated()), id: \.offset) { idx, pair in
                    let (slotKey, slotLabel) = pair
                    GridRow {
                        HStack(spacing: 2) {
                            Image(systemName: Self.slotIcons[idx])
                                .font(.system(size: 9))
                            Text(slotLabel)
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .frame(width: 52, alignment: .trailing)

                        ForEach(Array(Self.dayKeys.enumerated()), id: \.offset) { dayIdx, dayKey in
                            let active = isSlotActive(dayKey: dayKey, slot: slotKey)
                            let booked = isBooked(dayIndex: dayIdx, slotKey: slotKey)

                            Button {
                                if !booked {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        toggleSlot(dayKey: dayKey, slot: slotKey)
                                    }
                                }
                            } label: {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(booked ? Color.fsWarning.opacity(0.6) : (active ? Color.fsTint.opacity(0.85) : Color.fsTertiaryFill))
                                    .frame(height: 36)
                                    .overlay {
                                        if booked {
                                            Image(systemName: "lock.fill")
                                                .font(.system(size: 10))
                                                .foregroundStyle(.white)
                                        } else if active {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(FSSpacing.sm)
            .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))

            // Legend
            HStack(spacing: FSSpacing.md) {
                legendItem(color: Color.fsTint.opacity(0.85), label: "זמין")
                legendItem(color: Color.fsTertiaryFill, label: "לא זמין")
                legendItem(color: Color.fsWarning.opacity(0.6), label: "תפוס")
            }
            .font(.system(size: 11))
            .foregroundStyle(Color.fsSecondaryLabel)
            .padding(.horizontal, FSSpacing.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: 14, height: 14)
            Text(label)
        }
    }
}
