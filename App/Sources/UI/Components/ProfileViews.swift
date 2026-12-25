import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import BinisoftKit
import HeraCore

/// The person as a small round picture: their photo, else their initials, else a figure.
struct ProfilePhoto: View {
    let name: String?
    let photo: Data?
    let size: CGFloat
    var ground: Color = Palette.raised

    var body: some View {
        ZStack {
            Circle().fill(ground)
            if let image = photo.flatMap(ProfilePicture.image) {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else if let initials = Person.initials(name) {
                Text(initials).font(.system(size: size * 0.38, weight: .semibold, design: .rounded)).foregroundStyle(Palette.text)
            } else {
                Image(systemName: "person.fill").font(.system(size: size * 0.42)).foregroundStyle(Palette.label)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

/// The photo of a profile as it is kept: square, small, and without the place and time the camera wrote into it.
enum ProfilePicture {
    static let side = 512

    static func image(_ data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    /// The middle of any picture. nil when it isn't one.
    static func square(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Double, let height = facts[kCGImagePropertyPixelHeight] as? Double, min(width, height) > 0 else { return nil }
        // Read only as large as needed: the short edge gets the size of the square.
        let longest = min(max(width, height) / min(width, height) * Double(side), 4_096).rounded(.up)
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: longest]
        guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let edge = min(small.width, small.height)
        guard let middle = small.cropping(to: CGRect(x: (small.width - edge) / 2, y: (small.height - edge) / 2, width: edge, height: edge)) else { return nil }
        let result = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(result as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, middle, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(target) ? result as Data : nil
    }
}

/// Name, picture and body of the person, and the ways to everything else about them.
struct ProfileView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HeraPage(spacing: Space.large) {
            if app.health.isMirror { NoteLine(symbol: "iphone", text: tr("Your iPhone keeps these. Change them there.", "Das verwaltet dein iPhone. Ändere es dort.")) }
            ProfileForm()
            small(tr("Birthday and sex go into your maximum heart rate, your sleep ranges and your biological age. Height and weight follow the newest value in Apple Health.",
                     "Geburtstag und Geschlecht fließen in Maximalpuls, Schlafbereiche und biologisches Alter ein. Größe und Gewicht folgen dem neuesten Wert in Apple Health."))
            HeraCard(padding: 0) {
                VStack(spacing: 0) {
                    NavigationLink { PersonSettingsView() } label: {
                        StartRow(symbol: "heart.text.square.fill", tint: ScoreKind.recovery.ink, title: tr("Heart and lab values", "Herz und Laborwerte"),
                                 detail: tr("Maximum heart rate, medicines, goals", "Maximalpuls, Medikamente, Ziele"))
                    }
                    Hairline().padding(.leading, 48)
                    Button { app.open(.questionnaire) } label: {
                        StartRow(symbol: "list.clipboard", tint: ScoreKind.recovery.ink, title: tr("Questions about your life", "Fragen zu deinem Leben"),
                                 detail: tr("Habits and family, for your biological age", "Gewohnheiten und Familie, für dein biologisches Alter"))
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Space.large)
                .padding(.vertical, Space.small)
            }
            small(tr("Your profile stays on this device. You don't need an account: Hera uses the Apple Account of this device, so every person needs their own device or user.",
                     "Dein Profil bleibt auf diesem Gerät. Ein Konto brauchst du nicht: Hera nutzt den Apple Account dieses Geräts, darum braucht jede Person ihr eigenes Gerät."))
        }
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .numberPadDone()
        .navigationTitle(tr("Your profile", "Dein Profil"))
        .inlineNavigationTitle()
    }

    private func small(_ text: String) -> some View { SettingsFooter(text).padding(.horizontal, Space.small) }
}

/// The first row of the settings: who this is.
struct ProfileSettingsRow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let person = app.store.person
        SettingsPlaceButton { app.open(.profile) } label: {
            HStack(spacing: Space.medium) {
                ProfilePhoto(name: person.name, photo: app.store.photo, size: 52, ground: Palette.raisedInRow)
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.name ?? tr("Set up your profile", "Profil einrichten")).font(.headline).foregroundStyle(Palette.text)
                    Text(details(person.profile)).font(.footnote).foregroundStyle(Palette.label)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Space.small)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).padding(.trailing, 2).accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
    }

    private func details(_ profile: Profile) -> String {
        let age = profile.age(on: DayKey(Date())).map { tr("\($0) years", "\($0) Jahre") }, height = profile.heightCm.map { HeraFormat.number($0) + "\u{00A0}cm" }
        let known = [age, height].compactMap { $0 }
        return known.isEmpty ? tr("Name, birthday, height, weight", "Name, Geburtstag, Größe, Gewicht") : known.joined(separator: " · ")
    }
}

// MARK: - The form

/// Photo, name and body, in the profile and in the first minutes. Everything can stay empty.
struct ProfileForm: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var picked: PhotosPickerItem?
    @State private var isPickingBirthday = false

    static let row: CGFloat = 48

    private var isStacked: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        PersonDraft { person in
            VStack(spacing: Space.large) {
                photo(person.wrappedValue.name)
                HeraCard(padding: 0) {
                    VStack(spacing: 0) {
                        ProfileNameRow(name: person.name)
                        Hairline()
                        birthday(person)
                        Hairline()
                        sex(person)
                        Hairline()
                        SettingsNumberRow(title: tr("Height", "Größe"), unit: "cm", range: 100...230, minHeight: Self.row, value: person.profile.heightCm)
                        Hairline()
                        SettingsNumberRow(title: tr("Weight", "Gewicht"), unit: "kg", range: 30...300, decimals: 1, minHeight: Self.row, value: person.profile.weightKg)
                    }
                    .padding(.horizontal, Space.large)
                    .padding(.vertical, 4)
                }
            }
            .disabled(app.health.isMirror)
            .sheet(isPresented: $isPickingBirthday) {
                BirthdaySheet(birthDay: person.wrappedValue.profile.birthDay) { person.wrappedValue.profile.birthDay = $0 }.tint(Palette.accent)
            }
        }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                withAnimation(.snappy) { app.store.setPhoto(data) }
            }
        }
    }

    private func photo(_ name: String?) -> some View {
        let photo = app.store.photo, hasPhoto = photo != nil
        return VStack(spacing: 0) {
            PhotosPicker(selection: $picked, matching: .images) {
                VStack(spacing: Space.small) {
                    ProfilePhoto(name: name, photo: photo, size: 96)
                    Text(hasPhoto ? tr("Change the photo", "Foto ändern") : tr("Choose a photo", "Foto wählen")).font(.subheadline.weight(.medium)).foregroundStyle(Palette.accent)
                }
                .contentShape(.rect)
            }
            if hasPhoto {
                Button { withAnimation(.snappy) { app.store.setPhoto(nil) } } label: {
                    Text(tr("Remove", "Entfernen")).font(.subheadline).foregroundStyle(Palette.label).frame(minWidth: 88, minHeight: 44).contentShape(.rect)
                }
                .accessibilityLabel(tr("Remove the photo", "Foto entfernen"))
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private func birthday(_ person: Binding<Person>) -> some View {
        let profile = person.wrappedValue.profile, age = profile.age(on: DayKey(Date()))
        return Button { isPickingBirthday = true } label: {
            typeSize.rowLayout {
                Text(tr("Birthday", "Geburtstag")).foregroundStyle(Palette.text)
                if !isStacked { Spacer(minLength: Space.small) }
                if let day = profile.birthDay {
                    Text(HeraFormat.day(day, withYear: true) + (age.map { " (\($0))" } ?? "")).foregroundStyle(Palette.label)
                        .multilineTextAlignment(isStacked ? .leading : .trailing)
                } else {
                    Text(tr("Add", "Ergänzen")).foregroundStyle(Palette.accent)
                }
            }
            .padding(.vertical, isStacked ? Space.small : 0)
            .frame(maxWidth: .infinity, minHeight: Self.row, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func sex(_ person: Binding<Person>) -> some View {
        typeSize.rowLayout {
            Text(tr("Sex", "Geschlecht")).foregroundStyle(Palette.text).accessibilityHidden(true)
            if !isStacked { Spacer(minLength: Space.small) }
            Picker(tr("Sex", "Geschlecht"), selection: person.profile.sex) {
                Text(tr("Not specified", "Keine Angabe")).tag(BiologicalSex?.none)
                ForEach(BiologicalSex.allCases, id: \.self) { sex in Text(sex.title).tag(Optional(sex)) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .tint(Palette.label)
            // The menu brings room of its own; without it the word stands under the others.
            .padding(isStacked ? .leading : .trailing, isStacked ? -Space.large : -Space.medium)
        }
        .padding(.vertical, isStacked ? Space.small : 0)
        .frame(maxWidth: .infinity, minHeight: Self.row, alignment: .leading)
    }
}

/// The name while it is typed. Spaces around it only go once it is kept, otherwise nobody could write a second word.
private struct ProfileNameRow: View {
    @Binding var name: String?
    @State private var text = ""
    @FocusState private var isFocused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isEnabled) private var isEnabled

    private var isStacked: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        typeSize.rowLayout {
            Text(tr("Name", "Name")).foregroundStyle(Palette.text).accessibilityHidden(true)
            TextField(tr("Name", "Name"), text: $text, prompt: Text(tr("What should I call you?", "Wie darf ich dich nennen?")).foregroundStyle(Palette.axis))
                .labelsHidden()
                .textFieldStyle(.plain)
                // Grey on the Mac while the iPhone keeps the profile.
                .foregroundStyle(isEnabled ? Palette.text : Palette.label)
                .multilineTextAlignment(isStacked ? .leading : .trailing)
                #if os(iOS)
                .textContentType(.givenName)
                #endif
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($isFocused)
                .frame(maxWidth: .infinity)
        }
        .padding(.vertical, isStacked ? Space.small : 0)
        .frame(maxWidth: .infinity, minHeight: ProfileForm.row)
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        .onAppear { text = name ?? "" }
        .onChange(of: text) { _, new in if isFocused { name = Person.cleanName(new) } }
        .onChange(of: name) { _, new in if !isFocused { text = new ?? "" } }
        .onChange(of: isFocused) { _, focused in if !focused { text = name ?? "" } }
    }
}

/// A wheel, saved only with the button: nobody gets a birthday by looking.
private struct BirthdaySheet: View {
    let onSave: (DayKey) -> Void
    @State private var date: Date
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    init(birthDay: DayKey?, onSave: @escaping (DayKey) -> Void) {
        self.onSave = onSave
        _date = State(initialValue: (birthDay ?? DayKey(year: 1990, month: 1, day: 1)).start())
    }

    var body: some View {
        NavigationStack {
            DatePicker(tr("Birthday", "Geburtstag"), selection: $date, in: DayKey(year: 1910, month: 1, day: 1).start()...Date(), displayedComponents: .date)
                .labelsHidden()
                #if os(iOS)
                .datePickerStyle(.wheel)
                #else
                .datePickerStyle(.graphical)
                #endif
                .environment(\.locale, HeraLanguage.locale)
                .padding(Space.page)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.background.ignoresSafeArea())
                .navigationTitle(tr("Birthday", "Geburtstag"))
                .inlineNavigationTitle()
                .sheetTitleColour()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel", "Abbrechen")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Save", "Sichern")) {
                            onSave(DayKey(date))
                            dismiss()
                        }
                    }
                }
        }
        #if os(iOS)
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium])
        #else
        .frame(minWidth: 360, minHeight: 360)
        .sheetEdgeColour()
        #endif
    }
}
