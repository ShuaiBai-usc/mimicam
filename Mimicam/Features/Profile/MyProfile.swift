// Owner: P1. Task card: Docs/tasks/P1-07.md
// The name, username and photo shown at the top of Profile, edited in the Edit profile
// sheet. The app has no accounts, so this lives on the phone only: text in UserDefaults,
// the photo as a JPEG in Application Support.

import UIKit

struct MyProfile: Equatable {
    var name: String
    /// Without the leading "@".
    var username: String
    var photo: UIImage?

    /// The person in the Figma frame (74:1664), shown until the user edits the profile.
    static let placeholder = MyProfile(name: "Alex Rivera", username: "alexmakes", photo: nil)

    /// Up to two initials for the avatar when there is no photo: "Alex Rivera" → "AR".
    var initials: String {
        let letters = name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    // MARK: Storage

    static let nameKey = "myProfile.name"
    static let usernameKey = "myProfile.username"
    /// Longest side of the saved photo, in pixels. The avatar is 64 pt, so 3x is enough with room to spare.
    static let photoMaxPixels: CGFloat = 512

    static var photoURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("profile-photo.jpg")
    }

    static func load(defaults: UserDefaults = .standard) -> MyProfile {
        let photo = photoURL.flatMap { try? Data(contentsOf: $0) }.flatMap(UIImage.init(data:))
        return MyProfile(name: defaults.string(forKey: nameKey) ?? placeholder.name,
                         username: defaults.string(forKey: usernameKey) ?? placeholder.username,
                         photo: photo)
    }

    /// Saves the text and the photo. A nil photo deletes the saved one.
    func save(defaults: UserDefaults = .standard) {
        defaults.set(name, forKey: Self.nameKey)
        defaults.set(username, forKey: Self.usernameKey)
        guard let url = Self.photoURL else { return }
        if let photo, let data = photo.jpegData(compressionQuality: 0.85) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Trims spaces, and a leading "@" and inner spaces from the username.
    static func cleanUsername(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasPrefix("@") { text.removeFirst() }
        return text.filter { !$0.isWhitespace }
    }

    /// Scales a picked photo down so its longest side is at most `photoMaxPixels`.
    static func downscaled(_ image: UIImage) -> UIImage {
        let longest = max(image.size.width * image.scale, image.size.height * image.scale)
        guard longest > photoMaxPixels else { return image }
        let factor = photoMaxPixels / longest
        let size = CGSize(width: image.size.width * image.scale * factor,
                          height: image.size.height * image.scale * factor)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
