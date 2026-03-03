// AboutView.swift
// Findsiter
//
// View displaying app information, story, credits, and website link.

import SwiftUI

struct AboutView: View {

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: FSSpacing.xl) {

                // MARK: - Logo & Version

                VStack(spacing: FSSpacing.sm) {
                    Image("FindsiterLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 60)

                    Text("גרסה \(appVersion) (\(buildNumber))")
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .environment(\.layoutDirection, .leftToRight)
                }
                .padding(.top, FSSpacing.xl)

                // MARK: - Story

                VStack(spacing: FSSpacing.md) {
                    Text("נוצרה באהבה")
                        .font(.fsTitle)
                        .foregroundStyle(Color.fsLabel)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text("Findsiter נולדה מתוך צורך אישי אמיתי.\nכהורה, חיפשתי דרך פשוטה ובטוחה למצוא בייביסיטר איכותית באזור שלי. כשלא מצאתי פתרון שמספק אותי — יצרתי אחד.\n\nהאפליקציה נבנתה לטובת הציבור, מתוך אמונה שכל הורה ראוי לשקט נפשי, וכל בייביסיטר ראויה לפלטפורמה הוגנת.")
                        .font(.fsBody)
                        .foregroundStyle(Color.fsSecondaryLabel)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, FSSpacing.lg)

                // MARK: - Credits

                VStack(alignment: .leading, spacing: FSSpacing.md) {
                    Text("הצוות")
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsLabel)

                    creditCard(
                        name: "רותם דדון",
                        role: "מייסד ומפתח",
                        linkedInURL: "https://www.linkedin.com/in/rotem-dadon-5424a71a3"
                    )
                }
                .padding(.horizontal, FSSpacing.lg)

                // MARK: - Website

                VStack(alignment: .leading, spacing: FSSpacing.md) {
                    Button {
                        if let url = URL(string: "https://findsiter.com") {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack(spacing: FSSpacing.sm) {
                            Image(systemName: "globe")
                                .font(.system(size: 16))
                            Text("findsiter.com")
                                .font(.fsBody)
                        }
                        .foregroundStyle(Color.fsTint)
                        .frame(maxWidth: .infinity)
                        .padding(FSSpacing.md)
                        .background(Color.fsSecondaryBackground)
                        .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, FSSpacing.lg)

                // MARK: - Footer

                VStack(spacing: FSSpacing.xs) {
                    Text("© 2026 Findsiter. כל הזכויות שמורות.")
                        .font(.fsCaption)
                        .foregroundStyle(Color.fsTertiaryLabel)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .multilineTextAlignment(.center)
                }
                .padding(.bottom, FSSpacing.xl)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .background(Color.fsGroupedBackground)
        .navigationTitle("אודות")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    // MARK: - Credit Card

    @ViewBuilder
    private func creditCard(name: String, role: String, subtitle: String? = nil, linkedInURL: String) -> some View {
        Button {
            if let url = URL(string: linkedInURL) {
                UIApplication.shared.open(url)
            }
        } label: {
            HStack(spacing: FSSpacing.md) {
                ZStack {
                    Circle()
                        .fill(Color.fsTint.opacity(0.1))
                        .frame(width: 48, height: 48)
                    Image(systemName: "person.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.fsTint)
                }

                VStack(alignment: .leading, spacing: FSSpacing.xxxs) {
                    Text(name)
                        .font(.fsHeadline)
                        .foregroundStyle(Color.fsLabel)
                    Text(role)
                        .font(.fsSubheadline)
                        .foregroundStyle(Color.fsSecondaryLabel)
                    if let subtitle {
                        Text(subtitle)
                            .font(.fsCaption)
                            .foregroundStyle(Color.fsTertiaryLabel)
                    }
                }

                Spacer()

                Image(systemName: "link")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.fsTint)
            }
            .padding(FSSpacing.md)
            .background(Color.fsSecondaryBackground)
            .clipShape(RoundedRectangle(cornerRadius: FSRadius.md))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    NavigationStack {
        AboutView()
    }
    .environment(\.layoutDirection, .rightToLeft)
}
