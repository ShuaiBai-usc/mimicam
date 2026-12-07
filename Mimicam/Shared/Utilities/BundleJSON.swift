// Loads JSON files bundled in Resources/Mocks. Owner: P5.

import Foundation

enum BundleJSON {
    enum LoadError: Error {
        case missing(String)
    }

    static func load<T: Decodable>(_ type: T.Type, named name: String) throws -> T {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
            throw LoadError.missing("\(name).json")
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(T.self, from: data)
    }
}
