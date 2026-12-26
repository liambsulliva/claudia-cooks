//
//  FoodDataStore.swift
//  claudia-cooks
//

import CryptoKit
import Foundation
import Observation

//* downloads, updates and removes the nutrition and price files, which are kept apart from the app
@Observable
final class FoodDataStore {
    static let shared = FoodDataStore()

    enum Status: Equatable {
        case idle
        case working
        case upToDate
        case failed(String)
    }

    //* the list beside the files, which says what the newest ones are
    private struct Manifest: Decodable {
        struct File: Decodable {
            let set: String
            let name: String
            let sha256: String
        }

        let version: Int
        let files: [File]
    }

    private struct DamagedFile: Error {}

    private enum Upgrade: String {
        case pending
        case done
    }

    static let upgradeKey = "nutritionDataUpgrade"
    private static let source = URL(string: "https://github.com/liambsulliva/claudia-cooks/releases/download/food-data/")!

    private(set) var installed: Set<FoodDataSet> = []
    private(set) var statuses: [FoodDataSet: Status] = [:]
    //* the month the prices are for, such as "November 2026"
    private(set) var priceMonth: String?

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fetch: (URL) async throws -> Data

    init(
        folder: URL = FoodDataSet.folder, defaults: UserDefaults = .standard,
        fetch: @escaping (URL) async throws -> Data = FoodDataStore.fetchFile
    ) {
        self.folder = folder
        self.defaults = defaults
        self.fetch = fetch
        FoodDataSet.allCases.forEach(load)
    }

    func has(_ set: FoodDataSet) -> Bool { installed.contains(set) }
    func status(of set: FoodDataSet) -> Status { statuses[set] ?? .idle }

    //* gets the newest file of a set, or finds that this Mac already has it
    //* the first price file turns price estimates on, since they are the only thing it is for
    @discardableResult
    func download(_ set: FoodDataSet) async -> Bool {
        guard status(of: set) != .working else { return false }
        statuses[set] = .working
        let isNew = !has(set)

        do {
            let manifest = try JSONDecoder().decode(Manifest.self, from: await fetch(Self.source.appendingPathComponent("food-data.json")))
            guard manifest.version == 1, let file = manifest.files.first(where: { $0.set == set.rawValue }) else { throw DamagedFile() }

            if !isNew, let current = try? Data(contentsOf: set.url(in: folder)), Self.checksum(current) == file.sha256 {
                statuses[set] = .upToDate
                return true
            }

            let data = try await fetch(Self.source.appendingPathComponent(file.name))
            guard Self.checksum(data) == file.sha256, Self.isReadable(data, as: set) else { throw DamagedFile() }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: set.url(in: folder), options: .atomic)
            load(set)
            if set == .prices, isNew { defaults.set(true, forKey: PriceEstimatesPreferenceStore.userDefaultsKey) }
            statuses[set] = isNew ? .idle : .upToDate
            return true
        } catch is DamagedFile {
            statuses[set] = .failed("The downloaded file was damaged, so try again later.")
        } catch {
            statuses[set] = .failed("The download didn't finish, so check your connection and try again.")
        }
        return false
    }

    func remove(_ set: FoodDataSet) {
        guard status(of: set) != .working else { return }
        do {
            try FileManager.default.removeItem(at: set.url(in: folder))
            statuses[set] = .idle
        } catch {
            statuses[set] = .failed("The file couldn't be removed.")
        }
        load(set)
    }

    //* forgets the last result, so Settings opens without an old message
    func clearResults() {
        statuses = statuses.filter { $0.value == .working }
    }

    //* gets the nutrition file once for someone whose older version came with it, and tries again at the next launch if that fails
    func downloadForUpgrade(isUpgrade: Bool, usesNutrition: Bool) async {
        if defaults.string(forKey: Self.upgradeKey) == nil {
            defaults.set((isUpgrade && usesNutrition ? Upgrade.pending : .done).rawValue, forKey: Self.upgradeKey)
        }
        guard defaults.string(forKey: Self.upgradeKey) == Upgrade.pending.rawValue else { return }
        if !has(.nutrition), await !download(.nutrition) { return }
        defaults.set(Upgrade.done.rawValue, forKey: Self.upgradeKey)
    }

    // MARK: - Files

    private func load(_ set: FoodDataSet) {
        let url = set.url(in: folder)
        let isEmpty: Bool
        switch set {
        case .nutrition:
            FoodTables.nutrition = FoodNutritionTable(url: url)
            isEmpty = FoodTables.nutrition.isEmpty
        case .prices:
            FoodTables.prices = FoodPriceTable(url: url)
            priceMonth = FoodTables.prices.month
            isEmpty = FoodTables.prices.isEmpty
        }
        if isEmpty {
            installed.remove(set)
        } else {
            installed.insert(set)
        }
    }

    private static func isReadable(_ data: Data, as set: FoodDataSet) -> Bool {
        switch set {
        case .nutrition: !FoodNutritionTable(data: data).isEmpty
        case .prices: !FoodPriceTable(data: data).isEmpty
        }
    }

    private static func checksum(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func fetchFile(_ url: URL) async throws -> Data {
        // the files keep their address when they change
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}
