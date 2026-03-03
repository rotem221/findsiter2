// SitterAvailabilityGrid.swift
// Findsiter
//
// A reusable component that displays a sitter's weekly availability
// across different time slots (Morning, Afternoon, Evening, Night).

import SwiftUI

struct SitterAvailabilityGrid: View {

    @Environment(\.colorScheme) private var colorScheme

    let sitter: AppUser
    var bookings: [Booking] = []

    @State private var weekOffset: Int = 0

    /// Ordered day keys matching the DB schema.
    private static let dayKeys = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    /// Hebrew short labels.
    private static let dayLabels = ["א׳", "ב׳", "ג׳", "ד׳", "ה׳", "ו׳", "ש׳"]
    /// Time-slot keys.
    private static let slotKeys = ["morning", "afternoon", "evening", "night"]
    /// Hebrew slot labels.
    private static let slotLabels = ["בוקר", "צהריים", "ערב", "לילה"]
    /// Icons for each slot.
    private static let slotIcons = ["sunrise.fill", "sun.max.fill", "sunset.fill", "moon.fill"]

    // MARK: - Date Calculations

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

    // MARK: - Availability Logic

    private func availabilityInfo(dayIndex: Int, dayKey: String, slot: String) -> (isAvailable: Bool, timeText: String?) {
        let date = getDayDate(for: dayIndex)
        let dateStr = formatDateForKey(date)

        // 1. Check if booked
        if isBooked(dateStr: dateStr, slotKey: slot) {
            return (false, nil) // Slot is taken
        }

        // 2. Check week-specific key (e.g. "week0-sunday_morning": true)
        let weekKey = "week\(weekOffset)-\(dayKey)_\(slot)"
        if let value = sitter.availability?[weekKey], value {
            return (true, nil)
        }

        // 3. Check general key (backward compatibility / permanent schedule)
        let generalKey = "\(dayKey)_\(slot)"
        if let value = sitter.availability?[generalKey], value {
            return (true, nil)
        }
        
        // 4. Check availabilityHours dict
        // Check week-specific hours first
        if let weekHours = sitter.availabilityHours?["week\(weekOffset)-\(dayKey)"] {
            let res = evaluateHours(weekHours, slot: slot)
            if res.isAvailable { return res }
        }

        // Then general hours
        if let hours = sitter.availabilityHours?[dayKey] {
            return evaluateHours(hours, slot: slot)
        }
        
        return (false, nil)
    }

    private func isBooked(dateStr: String, slotKey: String) -> Bool {
        let slotRange = getSlotRange(slotKey)
        return bookings.contains { booking in
            guard booking.bookingDate == dateStr,
                  booking.status == .confirmed || booking.status == .inProgress || booking.status == .pending,
                  booking.finishTime == nil else { return false }

            let bStart = parseTime(booking.startTime)
            let bEnd = parseTime(booking.endTime)

            // Overlap check: booking starts before slot ends AND booking ends after slot starts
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

    private func formatDateForKey(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }

    private func parseTime(_ time: String) -> Date {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df.date(from: time) ?? Date()
    }

    private func evaluateHours(_ hours: [String], slot: String) -> (isAvailable: Bool, timeText: String?) {
        if hours.contains(slot) {
            return (true, nil)
        }
        
        let timesInSlot = hours.filter { isTime($0, inSlot: slot) }
        if !timesInSlot.isEmpty {
            let sorted = timesInSlot.sorted()
            if let first = sorted.first, let last = sorted.last, first != last {
                let start = first.prefix(2)
                let end = last.prefix(2)
                return (true, "\(start)-\(end)")
            } else if let first = sorted.first {
                return (true, String(first.prefix(2)))
            }
            return (true, nil)
        }
        return (false, nil)
    }

    private func isTime(_ time: String, inSlot slot: String) -> Bool {
        guard time.contains(":"), let hour = Int(time.prefix(while: { $0 != ":" })) else {
            return false
        }
        
        switch slot {
        case "morning":   return hour >= 6 && hour < 12
        case "afternoon": return hour >= 12 && hour < 18
        case "evening":   return hour >= 18 && hour < 22
        case "night":     return hour >= 22 || hour < 6
        default:          return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            HStack {
                Label("זמינות", systemImage: "calendar")
                    .font(.fsHeadline)
                    .foregroundStyle(Color.fsLabel)
                
                Spacer()
                
                // Week Switcher (Simplified)
                HStack(spacing: FSSpacing.xs) {
                    Button {
                        if weekOffset > 0 { weekOffset -= 1 }
                    } label: {
                        Image(systemName: "chevron.right") // Hebrew is RTL, so right is back in time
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
                        Image(systemName: "chevron.left") // Left is forward in time
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(weekOffset < 4 ? Color.fsTint : Color.fsTertiaryLabel)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.fsTint.opacity(0.1), in: Capsule())
            }

            // Grid: rows = time slots, columns = days
            Grid(horizontalSpacing: FSSpacing.xxs, verticalSpacing: FSSpacing.xxs) {
                // Header row — day labels + dates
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

                // Time-slot rows
                ForEach(Array(zip(Self.slotKeys, Self.slotLabels).enumerated()), id: \.offset) { idx, pair in
                    let (slotKey, slotLabel) = pair
                    GridRow {
                        // Slot label
                        HStack(spacing: 2) {
                            Image(systemName: Self.slotIcons[idx])
                                .font(.system(size: 9))
                            Text(slotLabel)
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .frame(width: 52, alignment: .trailing)

                        // Day cells
                        ForEach(Array(Self.dayKeys.enumerated()), id: \.offset) { dayIdx, dayKey in
                            let info = availabilityInfo(dayIndex: dayIdx, dayKey: dayKey, slot: slotKey)
                            let activeSlotColor = colorScheme == .light
                                ? Color(red: 49/255, green: 47/255, blue: 55/255)
                                : Color.fsTint.opacity(0.85)
                            let checkmarkColor = Color.white
                            RoundedRectangle(cornerRadius: 4)
                                .fill(info.isAvailable ? activeSlotColor : Color.fsTertiaryFill)
                                .frame(height: 32)
                                .overlay {
                                    if let timeText = info.timeText {
                                        Text(timeText)
                                            .font(.system(size: 8, weight: .bold))
                                            .foregroundStyle(checkmarkColor)
                                    } else if info.isAvailable {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(checkmarkColor)
                                    }
                                }
                        }
                    }
                }
            }
            .padding(FSSpacing.sm)
            .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))
            
            if sitter.availability == nil && (sitter.availabilityHours == nil || sitter.availabilityHours?.isEmpty == true) {
                Text("לא הוגדרה זמינות קבועה")
                    .font(.fsCaption)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .padding(.horizontal, FSSpacing.xs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
