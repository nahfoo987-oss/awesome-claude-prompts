import Foundation

public enum ContextBudgetError: Error, Equatable, LocalizedError {
    case pinnedItemsExceedBudget(needed: Int, budget: Int)
    public var errorDescription: String? {
        switch self {
        case .pinnedItemsExceedBudget(let needed, let budget):
            "Pinned items need \(needed) tokens, but the budget is \(budget)."
        }
    }
}

/// Keeps every pinned item, then adds others by priority while they fit. Text is never shortened.
/// Items are counted one by one, so leave room for any separators added when they're joined.
public struct BudgetContextOptimizer: ContextOptimizing {
    let count: @Sendable (String) async throws -> Int
    /// The counter should be the target model's own tokenizer. There is no built-in estimate.
    public init(count: @escaping @Sendable (String) async throws -> Int) { self.count = count }

    public func optimize(_ items: [ContextItem], tokenBudget: Int) async throws -> [ContextItem] {
        guard tokenBudget >= 0 else { throw HiveError.invalidInput("token budget") }
        var costs: [Int] = []
        for item in items {
            let n = try await count(item.text)
            guard n >= 0 else { throw HiveError.invalidInput("token count") }
            costs.append(n)
        }
        var kept = Set(items.indices.filter { items[$0].pinned })
        let needed = kept.reduce(0) { $0 + costs[$1] }
        guard needed <= tokenBudget else {
            throw ContextBudgetError.pinnedItemsExceedBudget(needed: needed, budget: tokenBudget)
        }
        var remaining = tokenBudget - needed
        func rank(_ i: Int) -> Double { items[i].priority.isNaN ? -.infinity : items[i].priority }
        // Equal priorities go to the earlier item.
        for i in items.indices.filter({ !items[$0].pinned }).sorted(by: { (rank($1), $0) < (rank($0), $1) })
        where costs[i] <= remaining {
            kept.insert(i); remaining -= costs[i]
        }
        return items.indices.filter(kept.contains).map { items[$0] }
    }
}
