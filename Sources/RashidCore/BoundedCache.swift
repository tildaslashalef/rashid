/// Remembers what was worked out lately. It holds two generations: when the
/// newer one is full it becomes the older, and what nobody asked for since
/// is forgotten.
struct BoundedCache<Key: Hashable, Value> {
    private let limit: Int
    private var new: [Key: Value] = [:]
    private var old: [Key: Value] = [:]

    init(limit: Int) { self.limit = limit }

    var count: Int { new.count + old.count }

    subscript(key: Key) -> Value? {
        mutating get {
            if let found = new[key] { return found }
            guard let found = old.removeValue(forKey: key) else { return nil }
            insert(found, for: key)
            return found
        }
        set {
            guard let newValue else { new[key] = nil; old[key] = nil; return }
            insert(newValue, for: key)
        }
    }

    private mutating func insert(_ value: Value, for key: Key) {
        if new.count >= limit { (old, new) = (new, [:]) }
        new[key] = value
    }
}
