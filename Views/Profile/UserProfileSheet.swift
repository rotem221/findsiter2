// UserProfileSheet.swift
// Findsiter
//
// User profile page — pushed via NavigationLink from Settings.
// Apple UI design: field name + value rows without icons.
// Supports read/edit modes with profile image editing.
// Includes favorites and ratings drawer sheets.

import MapKit
import PhotosUI
import SwiftUI
import Supabase

// MARK: - UserProfileView (Full Page)

struct UserProfileView: View {

    @Environment(AuthViewModel.self) private var authViewModel
    @Environment(\.dismiss) private var dismiss

    // MARK: - State

    @State private var isEditing = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var showProfileImage = false
    @State private var showFavorites = false
    @State private var showRatings = false

    // Image editing
    @State private var showImagePicker = false
    @State private var showCamera = false
    @State private var showImageSourcePicker = false
    @State private var selectedImages: [UIImage] = []
    @State private var pendingProfileImage: UIImage?

    // Reviews & Favorites data
    @State private var parentReviews: [Review] = []
    @State private var parentReviewsLoading = false
    @State private var favorites: [Favorite] = []
    @State private var favoritesLoading = false

    // Editable fields
    @State private var editName: String = ""
    @State private var editPhone: String = ""
    @State private var editCity: String = ""
    @State private var editAddress: String = ""
    @State private var editBio: String = ""
    @State private var editExperience: String = ""
    @State private var editMinPrice: String = ""
    @State private var editMaxPrice: String = ""
    @State private var editLatitude: Double?
    @State private var editLongitude: Double?

    // Sitter availability
    @State private var editAvailability: [String: Bool] = [:]
    @State private var bookings: [Booking] = []

    // Kids (parent only)
    @State private var kids: [Kid] = []
    @State private var kidsLoading = false
    @State private var editKids: [KidFormData] = []
    /// Maps KidFormData.id → original Supabase Kid.id (for updates)
    @State private var editKidOriginalIDs: [UUID: String] = [:]
    @State private var deletedKidIDs: [String] = []

    private let repository = AuthRepository()

    /// Live user from AuthViewModel state
    private var user: AppUser? {
        if case .signedIn(let u) = authViewModel.state { return u }
        return nil
    }

    var body: some View {
        Group {
            if let user {
                List {
                    // MARK: - Avatar Header
                    avatarHeaderSection(user: user)

                    // MARK: - Quick Actions (non-edit mode)
                    if !isEditing {
                        quickActionsSection(user: user)
                    }

                    // MARK: - Availability (sitters, always editable, below quick actions)
                    if !isEditing && user.role == .sitter {
                        Section(header: Text("זמינות")) {
                            NavigationLink {
                                SitterAvailabilityView(bookings: bookings)
                            } label: {
                                Label("ניהול זמינות", systemImage: "calendar.badge.plus")
                            }
                        }
                    }

                    // MARK: - Basic Info
                    basicInfoSection(user: user)

                    // MARK: - Location
                    locationSection(user: user)

                    // MARK: - Kids (parent only)
                    if user.role == .parent {
                        kidsSection
                    }

                    // MARK: - Sitter Details
                    if user.role == .sitter {
                        sitterDetailsSection(user: user)
                    }

                    // MARK: - Error
                    if let error = errorMessage {
                        Section {
                            Text(error)
                                .font(.fsCaption)
                                .foregroundStyle(Color.fsDestructive)
                        }
                    }
                }
                #if os(iOS)
                .listStyle(.insetGrouped)
                #endif
            } else {
                ContentUnavailableView("לא מחובר", systemImage: "person.slash")
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .navigationTitle("פרופיל")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isEditing {
                    Button("שמור") {
                        Task { await save() }
                    }
                    .fontWeight(.semibold)
                    .disabled(isSaving)
                } else {
                    Button("עריכה") {
                        startEditing()
                    }
                }
            }
            if isEditing {
                ToolbarItem(placement: .cancellationAction) {
                    Button("ביטול") {
                        cancelEditing()
                    }
                }
            }
        }
        .overlay {
            if isSaving {
                Color.black.opacity(0.15)
                    .ignoresSafeArea()
                    .overlay {
                        ProgressView()
                            .controlSize(.large)
                            .tint(.white)
                    }
            }
        }
        .task {
            if let user, user.role == .sitter {
                do {
                    let repo = BookingRepository()
                    bookings = try await repo.fetchBookings(userID: user.id, userRole: .sitter)
                } catch {
                    print("[UserProfileView] Error fetching bookings: \(error)")
                }
            }
            if let user, user.role == .parent {
                await loadKids(parentID: user.id)
            }
        }
        .fullScreenCover(isPresented: $showProfileImage) {
            if let url = user?.profileImageURL {
                ProfileImageViewer(imageURL: url)
            }
        }
        .sheet(isPresented: $showFavorites) {
            favoritesSheet
        }
        .sheet(isPresented: $showRatings) {
            ratingsSheet
        }
        .confirmationDialog("בחירת תמונה", isPresented: $showImageSourcePicker, titleVisibility: .visible) {
            Button("גלריה") {
                selectedImages = []
                showImagePicker = true
            }
            Button("מצלמה") {
                selectedImages = []
                showCamera = true
            }
            if pendingProfileImage != nil || user?.profileImageURL != nil {
                Button("הסרת תמונה", role: .destructive) {
                    pendingProfileImage = nil
                    // We'll set a special flag to remove the image on save
                    selectedImages = []
                }
            }
            Button("ביטול", role: .cancel) {}
        }
        .sheet(isPresented: $showImagePicker) {
            PhotoPickerView(selectedImages: $selectedImages, selectionLimit: 1)
        }
        .sheet(isPresented: $showCamera) {
            CameraPickerView(selectedImages: $selectedImages)
        }
        .onChange(of: selectedImages) { _, newImages in
            if let image = newImages.first {
                pendingProfileImage = image
            }
        }
    }

    // MARK: - Avatar Header Section

    @ViewBuilder
    private func avatarHeaderSection(user: AppUser) -> some View {
        Section {
            VStack(spacing: FSSpacing.sm) {
                // Profile image
                ZStack(alignment: .bottomTrailing) {
                    profileAvatar(user: user)
                        .onTapGesture {
                            if isEditing {
                                showImageSourcePicker = true
                            } else if user.profileImageURL != nil {
                                showProfileImage = true
                            }
                        }

                    // Edit badge
                    if isEditing {
                        ZStack {
                            Circle()
                                .fill(Color.fsTint)
                                .frame(width: 28, height: 28)
                            Image(systemName: "camera.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .offset(x: -4, y: -4)
                    }

                }

                // Name + verified badge (icon after name / after last name in RTL)
                HStack(spacing: FSSpacing.xs) {
                    Text(isEditing ? editName : user.name)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Color.fsLabel)
                    if !isEditing && user.role == .sitter && user.idVerified == true {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(Color.fsVerified)
                    }
                }

                // City
                if let city = user.cityDisplayName {
                    Text(city)
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }

            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .padding(.vertical, FSSpacing.lg)
        }
    }

    // MARK: - Quick Actions Section (Favorites & Ratings)

    @ViewBuilder
    private func quickActionsSection(user: AppUser) -> some View {
        Section {
            // Stats row — sitters see rating + reviews + favorites; parents see ratings (given) + favorites
            HStack(spacing: 0) {
                if user.role == .sitter {
                    // Ratings (sitter only)
                    Button {
                        showRatings = true
                    } label: {
                        VStack(spacing: FSSpacing.xxs) {
                            Text(user.rating.map { String(format: "%.1f", $0) } ?? "—")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.fsLabel)
                            Text("דירוג")
                                .font(.fsCaption)
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)

                    Divider()
                        .frame(height: 36)

                    // Review count (sitter only)
                    Button {
                        showRatings = true
                    } label: {
                        VStack(spacing: FSSpacing.xxs) {
                            Text("\(user.reviewCount ?? 0)")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.fsLabel)
                            Text("ביקורות")
                                .font(.fsCaption)
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)

                    Divider()
                        .frame(height: 36)
                }

                if user.role == .parent {
                    // Parent reviews they gave
                    Button {
                        showRatings = true
                    } label: {
                        VStack(spacing: FSSpacing.xxs) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(.orange)
                            Text("דירוגים")
                                .font(.fsCaption)
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)

                    Divider()
                        .frame(height: 36)
                }

                // Favorites (both roles)
                Button {
                    showFavorites = true
                } label: {
                    VStack(spacing: FSSpacing.xxs) {
                        if user.role == .sitter, let likes = user.likes, likes > 0 {
                            // Sitter: show likes count
                            ZStack {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 22))
                                    .foregroundStyle(Color.fsDestructive)
                                Text("\(likes)")
                                    .font(.system(size: likes >= 10 ? 9 : 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.4), radius: 1, x: 0, y: 0)
                            }
                        } else {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 20))
                                .foregroundStyle(Color.fsDestructive)
                        }
                        Text(user.role == .sitter ? "אהבו אותי" : "מועדפים")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, FSSpacing.xs)
        }
    }

    // MARK: - Basic Info Section

    @ViewBuilder
    private func basicInfoSection(user: AppUser) -> some View {
        Section(header: Text("פרטים אישיים")) {
            if isEditing {
                editableField(label: "שם מלא", text: $editName)
                editableField(label: "טלפון", text: $editPhone, keyboard: .phonePad)
            } else {
                infoRow(label: "שם", value: user.name)
                if let email = user.email, !email.isEmpty {
                    infoRow(label: "אימייל", value: email)
                }
                if let phone = user.phone, !phone.isEmpty {
                    infoRow(label: "טלפון", value: phone)
                }
            }
        }
    }

    // MARK: - Location Section

    @ViewBuilder
    private func locationSection(user: AppUser) -> some View {
        if isEditing {
            Section(header: Text("מיקום")) {
                LocationPickerView(
                    address: $editAddress,
                    city: $editCity,
                    latitude: $editLatitude,
                    longitude: $editLongitude
                )
            }
        } else {
            let hasAddress = !(user.address ?? "").isEmpty
            let hasCoords = user.latitude != nil && user.longitude != nil
            if hasAddress || hasCoords {
                Section(header: Text("מיקום")) {
                    if hasAddress {
                        infoRow(label: "כתובת", value: user.address ?? "")
                    }
                    if let city = user.cityDisplayName {
                        infoRow(label: "עיר", value: city)
                    }
                    if let lat = user.latitude, let lon = user.longitude {
                        VStack(alignment: .leading, spacing: FSSpacing.xs) {
                            Text("מפה")
                                .font(.fsSubheadline)
                                .foregroundStyle(Color.fsSecondaryLabel)
                                .frame(minWidth: 70, alignment: .leading)
                            Map(position: .constant(.region(MKCoordinateRegion(
                                center: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                                latitudinalMeters: 500,
                                longitudinalMeters: 500
                            )))) {
                                Marker(user.address ?? "", coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
                            }
                            .frame(height: 180)
                            .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                            .overlay(
                                RoundedRectangle(cornerRadius: FSRadius.md)
                                    .stroke(Color.fsTertiaryFill, lineWidth: 1)
                            )
                            .allowsHitTesting(false)
                        }
                        .padding(.vertical, FSSpacing.xs)
                    }
                }
            }
        }
    }

    // MARK: - Sitter Details Section

    @ViewBuilder
    private func sitterDetailsSection(user: AppUser) -> some View {
        Section(header: Text("פרטי בייביסיטר")) {
            if isEditing {
                Picker("ניסיון", selection: $editExperience) {
                    Text("פחות משנה").tag("<1")
                    Text("1-2 שנים").tag("1-2")
                    Text("3-5 שנים").tag("3-5")
                    Text("5+ שנים").tag("5+")
                }
                HStack {
                    Text("מחיר מינימום")
                        .frame(minWidth: 70, alignment: .leading)
                    TextField("₪", text: $editMinPrice)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.leading)
                }
                HStack {
                    Text("מחיר מקסימום")
                        .frame(minWidth: 70, alignment: .leading)
                    TextField("₪", text: $editMaxPrice)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.leading)
                }
                VStack(alignment: .leading, spacing: FSSpacing.xxs) {
                    Text("אודות")
                        .frame(minWidth: 70, alignment: .leading)
                    TextEditor(text: $editBio)
                        .frame(minHeight: 80)
                        .scrollContentBackground(.hidden)
                        .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.sm))
                }
            } else {
                if let exp = user.experienceDisplay {
                    infoRow(label: "ניסיון", value: exp)
                }
                if let price = user.priceRangeDisplay {
                    infoRow(label: "טווח מחירים", value: price)
                }
                if let bio = user.bio, !bio.isEmpty {
                    infoRow(label: "אודות", value: bio)
                }
                if let skills = user.skills, !skills.isEmpty {
                    infoRow(label: "כישורים", value: skills.joined(separator: ", "))
                }
            }
        }
    }

    // MARK: - Kids Section (Parent Only)

    @ViewBuilder
    private var kidsSection: some View {
        if isEditing {
            Section(header: Text("ילדים")) {
                ForEach(Array(editKids.enumerated()), id: \.element.id) { index, _ in
                    profileKidEditCard(index: index)
                }

                Button {
                    withAnimation(.spring(duration: 0.3)) {
                        editKids.append(KidFormData())
                    }
                } label: {
                    Label("הוסף ילד/ה", systemImage: "plus.circle.fill")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsTint)
                }
            }
        } else {
            if kidsLoading {
                Section(header: Text("ילדים")) {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                }
            } else if !kids.isEmpty {
                Section(header: Text("ילדים")) {
                    ForEach(kids) { kid in
                        kidReadRow(kid: kid)
                    }
                }
            }
        }
    }

    /// Read-only kid row matching the profile's infoRow style.
    @ViewBuilder
    private func kidReadRow(kid: Kid) -> some View {
        HStack(spacing: FSSpacing.sm) {
            // Gender icon
            ZStack {
                Circle()
                    .fill(kid.gender == "female" ? Color.pink.opacity(0.15) : Color.blue.opacity(0.15))
                    .frame(width: 36, height: 36)
                Image(systemName: kid.gender == "female" ? "figure.dress.line.vertical.figure" : "figure.stand")
                    .font(.system(size: 15))
                    .foregroundStyle(kid.gender == "female" ? .pink : .blue)
            }

            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                Text(kid.name)
                    .font(.fsBody)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.fsLabel)

                HStack(spacing: FSSpacing.xs) {
                    if let genderDisplay = kid.genderDisplay {
                        Text(genderDisplay)
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                    if let age = kid.age, !age.isEmpty {
                        Text("גיל: \(age)")
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                }

                if let allergies = kid.allergies, !allergies.isEmpty {
                    HStack(spacing: FSSpacing.xxxs) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.fsWarning)
                        Text(allergies)
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsWarning)
                    }
                }
            }

            Spacer()
        }
        .padding(.vertical, FSSpacing.xxxs)
    }

    /// Edit-mode kid card matching the profile's editing style.
    @ViewBuilder
    private func profileKidEditCard(index: Int) -> some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            // Header with remove button
            HStack {
                Label("ילד/ה \(index + 1)", systemImage: "figure.child")
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                Spacer()
                if editKids.count > 1 {
                    Button {
                        withAnimation(.spring(duration: 0.3)) {
                            let formID = editKids[index].id
                            // Track original kid ID for deletion from Supabase
                            if let originalID = editKidOriginalIDs[formID] {
                                deletedKidIDs.append(originalID)
                                editKidOriginalIDs.removeValue(forKey: formID)
                            }
                            editKids.remove(at: index)
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.fsDestructive)
                    }
                }
            }

            // Name
            HStack {
                Text("שם")
                    .frame(minWidth: 70, alignment: .leading)
                TextField("שם הילד/ה", text: $editKids[index].name)
                    .multilineTextAlignment(.leading)
            }

            // Birthdate
            HStack {
                Text("תאריך לידה")
                    .frame(minWidth: 70, alignment: .leading)
                DatePicker(
                    "",
                    selection: Binding(
                        get: { editKids[index].birthdate ?? Date() },
                        set: {
                            editKids[index].birthdate = $0
                            editKids[index].updateAgeFromBirthdate()
                        }
                    ),
                    in: ...Date(),
                    displayedComponents: .date
                )
                .datePickerStyle(.compact)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "he"))

                if !editKids[index].age.isEmpty {
                    Text("(\(editKids[index].age))")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
            }

            // Gender
            Picker("מין", selection: $editKids[index].gender) {
                Text("בחר/י").tag(String?.none)
                Text("זכר").tag(String?("male"))
                Text("נקבה").tag(String?("female"))
                Text("מעדיפ/ה לא לציין").tag(String?("prefer_not_to_say"))
            }
            .pickerStyle(.segmented)

            // Allergies (same style as onboarding KidFormCard)
            TextField("אלרגיות (אופציונלי)", text: $editKids[index].allergies)
                .font(.fsBody)
                .padding(.horizontal, FSSpacing.md)
                .padding(.vertical, FSSpacing.xs)
                .background(Color.fsSecondaryBackground)
                .clipShape(RoundedRectangle(cornerRadius: FSRadius.sm))
                .padding(.bottom, FSSpacing.xs)
        }
    }

    // MARK: - Info Row (כותרת ואז התוכן מיד אחריה, באפור)

    private func infoRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: FSSpacing.sm) {
            Text(label)
                .frame(minWidth: 70, alignment: .leading)
            Text(value)
                .foregroundStyle(Color.fsSecondaryLabel)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Editable Field (IL MAKIAGE style: label + field in one row)

    private func editableField(label: String, text: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        HStack {
            Text(label)
                .frame(minWidth: 70, alignment: .leading)
            TextField(label, text: text)
                .keyboardType(keyboard)
                .multilineTextAlignment(.leading)
        }
    }

    // MARK: - Profile Avatar

    @ViewBuilder
    private func profileAvatar(user: AppUser) -> some View {
        ZStack {
            Circle()
                .fill(Color.fsTertiaryFill)
                .frame(width: 100, height: 100)

            if let pending = pendingProfileImage {
                // Show pending image selection
                Image(uiImage: pending)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 100, height: 100)
                    .clipShape(Circle())
            } else if let url = user.profileImageURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        Image(systemName: user.role.systemImage)
                            .font(.system(size: 36))
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }
                }
                .frame(width: 100, height: 100)
                .clipShape(Circle())
            } else {
                Image(systemName: user.role.systemImage)
                    .font(.system(size: 36))
                    .foregroundStyle(Color.fsSecondaryLabel)
            }
        }
    }

    // MARK: - Editing Actions

    private func startEditing() {
        guard let user else { return }
        editName = user.name
        editPhone = user.phone ?? ""
        editCity = user.city ?? ""
        editAddress = user.address ?? ""
        editLatitude = user.latitude
        editLongitude = user.longitude
        editBio = user.bio ?? ""
        editExperience = user.experience ?? "<1"
        editMinPrice = user.minPrice.map { String(Int($0)) } ?? ""
        editMaxPrice = user.maxPrice.map { String(Int($0)) } ?? ""
        editAvailability = user.availability ?? [:]
        pendingProfileImage = nil

        // Populate kids for editing
        editKidOriginalIDs = [:]
        editKids = kids.map { kid in
            var form = KidFormData()
            form.name = kid.name
            form.age = kid.age ?? ""
            form.gender = kid.gender
            form.allergies = kid.allergies ?? ""
            form.birthdate = nil
            editKidOriginalIDs[form.id] = kid.id
            return form
        }
        deletedKidIDs = []

        withAnimation(.easeInOut(duration: 0.25)) {
            isEditing = true
        }
    }

    private func cancelEditing() {
        pendingProfileImage = nil
        withAnimation(.easeInOut(duration: 0.25)) {
            isEditing = false
            errorMessage = nil
        }
    }

    private func save() async {
        guard let user else { return }
        isSaving = true
        errorMessage = nil

        var fields: [String: AnyJSON] = [
            "name": .string(editName.trimmingCharacters(in: .whitespaces)),
            "phone": .string(editPhone.trimmingCharacters(in: .whitespaces)),
            "city": editCity.isEmpty ? .null : .string(editCity.trimmingCharacters(in: .whitespaces)),
            "address": editAddress.isEmpty ? .null : .string(editAddress.trimmingCharacters(in: .whitespaces)),
            "latitude": editLatitude.map { AnyJSON.double($0) } ?? .null,
            "longitude": editLongitude.map { AnyJSON.double($0) } ?? .null
        ]

        // Upload new profile image if selected
        if let image = pendingProfileImage {
            do {
                let url = try await uploadProfileImage(image, userID: user.id)
                fields["profile_image_url"] = .string(url)
            } catch {
                errorMessage = "שגיאה בהעלאת התמונה: \(error.localizedDescription)"
                isSaving = false
                return
            }
        }

        if user.role == .sitter {
            fields["bio"] = editBio.isEmpty ? .null : .string(editBio)
            fields["experience"] = .string(editExperience)
            if let min = Double(editMinPrice) { fields["min_price"] = .double(min) }
            if let max = Double(editMaxPrice) { fields["max_price"] = .double(max) }

            // Encode availability
            if let availData = try? JSONEncoder().encode(editAvailability),
               let availString = String(data: availData, encoding: .utf8) {
                fields["availability"] = .string(availString)
            }
        }

        do {
            let updatedUser = try await repository.updateProfile(
                userID: user.id,
                role: user.role,
                fields: fields
            )
            authViewModel.updateUser(updatedUser)

            // Save kids for parents
            if user.role == .parent {
                try await saveKids(parentID: user.id)
            }

            pendingProfileImage = nil
            withAnimation(.easeInOut(duration: 0.25)) {
                isEditing = false
            }
        } catch {
            errorMessage = "שגיאה בשמירה: \(error.localizedDescription)"
        }

        isSaving = false
    }

    // MARK: - Profile Image Upload

    private func uploadProfileImage(_ image: UIImage, userID: String) async throws -> String {
        guard let jpegData = ChatMediaUploader.compressImage(image, maxDimension: 600, quality: 0.8) else {
            throw ChatMediaError.compressionFailed
        }

        let fileName = "profiles/\(userID)_\(UUID().uuidString).jpg"
        let options = FileOptions(contentType: "image/jpeg", upsert: true)

        _ = try await SupabaseClientFactory.shared.storage
            .from("profile-images")
            .upload(fileName, data: jpegData, options: options)

        let publicURL = try SupabaseClientFactory.shared.storage
            .from("profile-images")
            .getPublicURL(path: fileName)

        return publicURL.absoluteString
    }

    // MARK: - Favorites Sheet

    @ViewBuilder
    private var favoritesSheet: some View {
        NavigationStack {
            Group {
                if let user {
                    if user.role == .parent {
                        parentFavoritesContent
                    } else {
                        sitterFavoritesContent
                    }
                } else {
                    ContentUnavailableView("לא מחובר", systemImage: "person.slash")
                }
            }
            .background(Color.clear)
            .environment(\.layoutDirection, .rightToLeft)
            .navigationTitle(user?.role == .sitter ? "אהבו אותי" : "מועדפים")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") { showFavorites = false }
                }
            }
            .task {
                await loadFavorites()
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.regularMaterial)
    }

    // MARK: - Parent Favorites (sitters they liked)

    @ViewBuilder
    private var parentFavoritesContent: some View {
        Group {
            if favoritesLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if favorites.isEmpty {
                VStack(spacing: FSSpacing.lg) {
                    Image(systemName: "heart.slash")
                        .font(.system(size: 48))
                        .foregroundStyle(Color.fsTertiaryLabel)
                    Text("אין מועדפים עדיין")
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                    Text("סימון בייביסיטרים כמועדפים יופיע כאן")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(favorites) { favorite in
                        sitterFavoriteRow(favorite)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
    }

    @ViewBuilder
    private func sitterFavoriteRow(_ favorite: Favorite) -> some View {
        HStack(spacing: FSSpacing.sm) {
            // Sitter avatar
            ZStack {
                Circle()
                    .fill(Color.fsTertiaryFill)
                    .frame(width: 48, height: 48)

                if let url = favorite.sitterImageURL {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        AvatarPlaceholder(size: 44)
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(Circle())
                } else {
                    AvatarPlaceholder(size: 44)
                }
            }

            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                Text(favorite.sitterName ?? "בייביסיטר")
                    .font(.fsBody)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.fsLabel)

                HStack(spacing: FSSpacing.xs) {
                    if let city = favorite.sitterCityDisplay {
                        Text(city)
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsSecondaryLabel)
                    }

                    if let rating = favorite.sitterRating {
                        HStack(spacing: 2) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.orange)
                            Text(String(format: "%.1f", rating))
                                .font(.fsCaption)
                                .foregroundStyle(Color.fsSecondaryLabel)
                        }
                    }
                }
            }

            Spacer()

            Image(systemName: "heart.fill")
                .font(.system(size: 16))
                .foregroundStyle(Color.fsDestructive)
        }
        .padding(.vertical, FSSpacing.xxxs)
    }

    // MARK: - Sitter Favorites (parents who liked them)

    @ViewBuilder
    private var sitterFavoritesContent: some View {
        Group {
            if favoritesLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if favorites.isEmpty {
                VStack(spacing: FSSpacing.lg) {
                    Image(systemName: "heart.slash")
                        .font(.system(size: 48))
                        .foregroundStyle(Color.fsTertiaryLabel)
                    Text("עוד אף אחד לא סימן לייק")
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                    Text("הורים שיסמנו אותך כמועדפת יופיעו כאן")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    // Likes count header
                    Section {
                        HStack(spacing: FSSpacing.sm) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(Color.fsDestructive)
                            Text("\(favorites.count) הורים אהבו אותך")
                                .font(.fsHeadline)
                                .foregroundStyle(Color.fsLabel)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .listRowBackground(Color.clear)
                    }

                    Section {
                        ForEach(favorites) { favorite in
                            parentFavoriteRow(favorite)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
    }

    @ViewBuilder
    private func parentFavoriteRow(_ favorite: Favorite) -> some View {
        HStack(spacing: FSSpacing.sm) {
            // Parent avatar
            ZStack {
                Circle()
                    .fill(Color.fsTertiaryFill)
                    .frame(width: 48, height: 48)

                if let url = favorite.parentImageURL {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        AvatarPlaceholder(size: 44)
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(Circle())
                } else {
                    AvatarPlaceholder(size: 44)
                }
            }

            VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                Text(favorite.parentName ?? "הורה")
                    .font(.fsBody)
                    .fontWeight(.medium)
                    .foregroundStyle(Color.fsLabel)

                if let city = favorite.parentCityDisplay {
                    Text(city)
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }
            }

            Spacer()

            Image(systemName: "heart.fill")
                .font(.system(size: 14))
                .foregroundStyle(Color.fsDestructive)
        }
        .padding(.vertical, FSSpacing.xxxs)
    }

    // MARK: - Ratings Sheet

    @ViewBuilder
    private var ratingsSheet: some View {
        NavigationStack {
            Group {
                if let user {
                    if user.role == .parent {
                        parentRatingsContent(user: user)
                    } else {
                        sitterRatingsContent(user: user)
                    }
                } else {
                    ContentUnavailableView("לא מחובר", systemImage: "person.slash")
                }
            }
            .environment(\.layoutDirection, .rightToLeft)
            .navigationTitle(user?.role == .parent ? "דירוגים שנתתי" : "דירוגים וביקורות")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") { showRatings = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.regularMaterial)
    }

    // MARK: - Parent Ratings Content (reviews they gave)

    @ViewBuilder
    private func parentRatingsContent(user: AppUser) -> some View {
        Group {
            if parentReviewsLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if parentReviews.isEmpty {
                VStack(spacing: FSSpacing.lg) {
                    Image(systemName: "star")
                        .font(.system(size: 48))
                        .foregroundStyle(Color.fsTertiaryLabel)
                    Text("אין דירוגים עדיין")
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                    Text("דירוגים שתיתנו לבייביסיטרים יופיעו כאן")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(parentReviews) { review in
                        parentReviewRow(review)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .background(Color.clear)
        .task {
            await loadParentReviews()
        }
    }

    @ViewBuilder
    private func parentReviewRow(_ review: Review) -> some View {
        VStack(alignment: .leading, spacing: FSSpacing.sm) {
            HStack(spacing: FSSpacing.sm) {
                // Sitter avatar
                ZStack {
                    Circle()
                        .fill(Color.fsTertiaryFill)
                        .frame(width: 44, height: 44)

                    if let url = review.sitterImageURL {
                        AsyncImage(url: url) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            AvatarPlaceholder(size: 40)
                        }
                        .frame(width: 40, height: 40)
                        .clipShape(Circle())
                    } else {
                        AvatarPlaceholder(size: 40)
                    }
                }

                VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                    Text(review.sitterName ?? "בייביסיטר")
                        .font(.fsBody)
                        .fontWeight(.medium)
                        .foregroundStyle(Color.fsLabel)

                    // Stars
                    HStack(spacing: 2) {
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: star <= review.rating ? "star.fill" : "star")
                                .font(.system(size: 12))
                                .foregroundStyle(.orange)
                        }
                    }
                }

                Spacer()

                if let date = review.formattedDate {
                    Text(date)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.fsTertiaryLabel)
                }
            }

            if let comment = review.comment, !comment.isEmpty {
                Text(comment)
                    .font(.fsSubheadline)
                    .foregroundStyle(Color.fsSecondaryLabel)
                    .lineLimit(3)
            }
        }
        .padding(.vertical, FSSpacing.xxxs)
    }

    // MARK: - Sitter Ratings Content (reviews they received)

    @ViewBuilder
    private func sitterRatingsContent(user: AppUser) -> some View {
        let hasReviews = (user.reviewCount ?? 0) > 0

        ScrollView {
            VStack(spacing: FSSpacing.lg) {
                if hasReviews {
                    // Rating summary card
                    ratingsSummaryCard(user: user)
                        .padding(.horizontal, FSSpacing.md)
                }

                // Reviews list or empty state
                VStack(spacing: FSSpacing.md) {
                    Image(systemName: hasReviews ? "text.bubble.fill" : "text.bubble")
                        .font(.system(size: 40))
                        .foregroundStyle(hasReviews ? Color.fsTint : Color.fsTertiaryLabel)
                    Text(hasReviews ? "ביקורות מפורטות יופיעו כאן בקרוב" : "אין ביקורות עדיין")
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                    Text(hasReviews ? "הורים יוכלו להשאיר ביקורות לאחר סיום תיאום" : "ביקורות שתקבלו יופיעו כאן")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, hasReviews ? FSSpacing.md : FSSpacing.xl)
            }
            .padding(.top, FSSpacing.md)
        }
        .background(Color.clear)
    }

    @ViewBuilder
    private func ratingsSummaryCard(user: AppUser) -> some View {
        VStack(spacing: FSSpacing.md) {
            HStack(spacing: FSSpacing.lg) {
                // Big rating number
                VStack(spacing: FSSpacing.xxs) {
                    Text(user.rating.map { String(format: "%.1f", $0) } ?? "—")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.fsLabel)

                    // Star row
                    HStack(spacing: 2) {
                        ForEach(1...5, id: \.self) { star in
                            starImage(for: star, rating: user.rating ?? 0)
                                .font(.system(size: 14))
                                .foregroundStyle(.orange)
                        }
                    }

                    Text("\(user.reviewCount ?? 0) ביקורות")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsSecondaryLabel)
                }

                Spacer()

                // Rating breakdown bars
                VStack(spacing: 4) {
                    ForEach((1...5).reversed(), id: \.self) { stars in
                        HStack(spacing: 6) {
                            Text("\(stars)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.fsSecondaryLabel)
                                .frame(width: 12)

                            Image(systemName: "star.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(.orange)

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(Color.fsTertiaryFill)
                                        .frame(height: 6)

                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(Color.fsWarning)
                                        .frame(width: geo.size.width * barFraction(for: stars, rating: user.rating ?? 0), height: 6)
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                }
                .frame(maxWidth: 160)
            }
        }
        .padding(FSSpacing.md)
        .background(Color.fsSecondaryBackground, in: RoundedRectangle(cornerRadius: FSRadius.md))
    }

    // MARK: - Rating Helpers

    @ViewBuilder
    private func starImage(for position: Int, rating: Double) -> some View {
        let floored = Int(rating)
        let fraction = rating - Double(floored)

        if position <= floored {
            Image(systemName: "star.fill")
        } else if position == floored + 1, fraction >= 0.5 {
            Image(systemName: "star.leadinghalf.filled")
        } else {
            Image(systemName: "star")
        }
    }

    private func barFraction(for stars: Int, rating: Double) -> Double {
        let distance = abs(Double(stars) - rating)
        if distance < 0.5 { return 1.0 }
        if distance < 1.0 { return 0.6 }
        if distance < 1.5 { return 0.3 }
        if distance < 2.5 { return 0.1 }
        return 0.05
    }

    // MARK: - Data Loading

    private func loadParentReviews() async {
        guard let user, user.role == .parent else { return }
        guard parentReviews.isEmpty else { return }
        parentReviewsLoading = true
        do {
            let repo = ReviewRepository()
            parentReviews = try await repo.fetchReviewsByParent(parentID: user.id)
        } catch {
            print("[UserProfileView] Error loading parent reviews: \(error)")
        }
        parentReviewsLoading = false
    }

    private func loadFavorites() async {
        guard let user else { return }
        guard favorites.isEmpty else { return }
        favoritesLoading = true
        do {
            let repo = FavoriteRepository()
            if user.role == .parent {
                favorites = try await repo.fetchFavorites(parentID: user.id)
            } else {
                favorites = try await repo.fetchFavoritesBySitter(sitterID: user.id)
            }
        } catch {
            print("[UserProfileView] Error loading favorites: \(error)")
        }
        favoritesLoading = false
    }

    // MARK: - Kids Loading & Saving

    private func loadKids(parentID: String) async {
        kidsLoading = true
        do {
            let fetched: [Kid] = try await SupabaseClientFactory.shared
                .from("kids")
                .select()
                .eq("parent_id", value: parentID)
                .order("created_at")
                .execute()
                .value
            kids = fetched
        } catch {
            print("[UserProfileView] Error loading kids: \(error)")
        }
        kidsLoading = false
    }

    /// Saves kids changes: deletes removed kids, updates existing ones, inserts new ones.
    private func saveKids(parentID: String) async throws {
        let client = SupabaseClientFactory.shared

        // 1. Delete removed kids
        for kidID in deletedKidIDs {
            try await client
                .from("kids")
                .delete()
                .eq("id", value: kidID)
                .execute()
        }

        // 2. Update existing kids / insert new ones
        let validKids = editKids.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }

        for editKid in validKids {
            let trimmedAllergies = editKid.allergies.trimmingCharacters(in: .whitespaces)
            let kidData: [String: AnyJSON] = [
                "parent_id": .string(parentID),
                "name": .string(editKid.name.trimmingCharacters(in: .whitespaces)),
                "age": .string(editKid.age),
                "gender": editKid.gender.map { .string($0) } ?? .null,
                "allergies": trimmedAllergies.isEmpty ? .null : .string(trimmedAllergies)
            ]

            if let originalID = editKidOriginalIDs[editKid.id] {
                // Update existing kid
                try await client
                    .from("kids")
                    .update(kidData)
                    .eq("id", value: originalID)
                    .execute()
            } else {
                // Insert new kid
                try await client
                    .from("kids")
                    .insert(kidData)
                    .execute()
            }
        }

        // Reload kids to get fresh data
        await loadKids(parentID: parentID)
    }
}

// MARK: - Legacy Alias

/// Preserved for backward compatibility — wraps the new UserProfileView in a NavigationStack sheet.
struct UserProfileSheet: View {
    @Environment(AuthViewModel.self) private var authViewModel
    let user: AppUser

    var body: some View {
        NavigationStack {
            UserProfileView()
                .environment(authViewModel)
        }
    }
}
