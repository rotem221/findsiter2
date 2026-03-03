// NewTicketSheet.swift
// Findsiter
//
// Modal sheet for creating a new support ticket.
// Collects subject, category, and initial message from the user.

import SwiftUI

struct NewTicketSheet: View {

    @Bindable var viewModel: SupportViewModel
    let user: AppUser
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                // Category Picker
                Section {
                    Picker("קטגוריה", selection: $viewModel.newCategory) {
                        ForEach(TicketCategory.allCases, id: \.self) { category in
                            Label(category.label, systemImage: category.icon)
                                .tag(category)
                        }
                    }
                } header: {
                    Text("סוג הפנייה")
                }

                // Subject
                Section {
                    TextField("נושא הפנייה", text: $viewModel.newSubject)
                        .font(.fsBody)
                } header: {
                    Text("נושא")
                } footer: {
                    Text("תאר בקצרה את הבעיה או השאלה.")
                }

                // Message
                Section {
                    TextEditor(text: $viewModel.newMessage)
                        .font(.fsBody)
                        .frame(minHeight: 120)
                        .scrollContentBackground(.hidden)
                } header: {
                    Text("פירוט")
                } footer: {
                    Text("ככל שתפרט יותר, כך נוכל לעזור מהר יותר.")
                }
            }
            .navigationTitle("פנייה חדשה")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("ביטול") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            // support_tickets.user_id references auth.users(id)
                            await viewModel.createTicket(
                                userID: user.authUserID ?? user.id,
                                userType: user.role.rawValue,
                                userName: user.name,
                                userAvatar: user.profileImageURL?.absoluteString
                            )
                        }
                    } label: {
                        if viewModel.isCreatingTicket {
                            ProgressView()
                        } else {
                            Text("שלח")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!isFormValid || viewModel.isCreatingTicket)
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var isFormValid: Bool {
        !viewModel.newSubject.trimmingCharacters(in: .whitespaces).isEmpty
        && !viewModel.newMessage.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

#Preview {
    NewTicketSheet(
        viewModel: SupportViewModel(),
        user: AppUser(id: "1", name: "Test User")
    )
}
