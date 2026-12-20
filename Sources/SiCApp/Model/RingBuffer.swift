/// 容量固定のリングバッファ。容量を超えたら古いものから捨てる。
struct RingBuffer<Element>: Sendable where Element: Sendable {
    let capacity: Int
    private var storage: [Element] = []
    private var head = 0   // 最も古い要素の位置（満杯のときだけ意味がある）

    /// capacity は 1 以上に丸める。
    init(capacity: Int) {
        self.capacity = max(capacity, 1)
        storage.reserveCapacity(self.capacity)
    }

    var count: Int { storage.count }
    var isEmpty: Bool { storage.isEmpty }

    mutating func append(_ element: Element) {
        if storage.count < capacity {
            storage.append(element)
        } else {
            storage[head] = element
            head = (head + 1) % capacity
        }
    }

    mutating func removeAll() {
        storage.removeAll(keepingCapacity: true)
        head = 0
    }

    /// 古い順の配列。
    var elements: [Element] {
        storage.count < capacity ? storage : Array(storage[head...] + storage[..<head])
    }

    var last: Element? {
        guard !storage.isEmpty else { return nil }
        return storage.count < capacity ? storage.last : storage[(head + capacity - 1) % capacity]
    }
}
