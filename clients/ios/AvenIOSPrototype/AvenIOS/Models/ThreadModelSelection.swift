/// The choice for the next run. A missing selection lets the server choose its default.
struct ThreadModelSelection: Hashable, Sendable {
    let providerID: String
    let providerName: String
    let model: ThreadModelProvider.Model
    var effort: String? = nil

    var resolvedEffort: String? {
        if let effort, model.efforts.contains(effort) { return effort }
        return model.defaultEffort.flatMap { model.efforts.contains($0) ? $0 : nil }
    }

    func choosing(_ model: ThreadModelProvider.Model, from provider: ThreadModelProvider) -> Self {
        Self(
            providerID: provider.id, providerName: provider.name, model: model,
            effort: effort.flatMap { model.efforts.contains($0) ? $0 : nil })
    }
}

struct ThreadModelProvider: Identifiable, Equatable, Sendable {
    struct Model: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
        var efforts: [String] = []
        var defaultEffort: String? = nil
    }

    let id: String
    let name: String
    let models: [Model]
}

enum ThreadModelCatalogState: Equatable {
    case loading
    case ready([ThreadModelProvider])
    case failed(AvenError)
}
