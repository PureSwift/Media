import Foundation

/// Memory for blocks of a size that comes again and again, as coded
/// pictures' do: what its allocator is given back it keeps a while, and
/// gives out again.
public final class CMMemoryPool: @unchecked Sendable {

    /// The blocks given back, and those out. The allocator keeps it, as it
    /// goes on once the pool is gone.
    private final class Store: @unchecked Sendable {

        private struct Spare {
            let memory: UnsafeMutableRawPointer
            let since: UInt64
        }

        private let lock = NSLock()

        private let age: UInt64

        private var spares: [Int: [Spare]] = [:]

        private var sizes: [UnsafeMutableRawPointer: Int] = [:]

        private var isValid = true

        init(age: Double) {
            self.age = UInt64(max(age, 0) * 1e9)
        }

        func allocate(_ size: Int) -> UnsafeMutableRawPointer? {
            guard size > 0 else { return nil }
            return lock.withLock {
                expire()
                guard let memory = spares[size]?.popLast()?.memory ?? malloc(size) else { return nil }
                sizes[memory] = size
                return memory
            }
        }

        func deallocate(_ memory: UnsafeMutableRawPointer) {
            lock.withLock {
                guard let size = sizes.removeValue(forKey: memory) else { return }
                if isValid { spares[size, default: []].append(Spare(memory: memory, since: CVGetCurrentHostTime())) } else { free(memory) }
                expire()
            }
        }

        /// Frees blocks that have waited longer than the age.
        private func expire() {
            let now = CVGetCurrentHostTime()
            for (size, blocks) in spares {
                let kept = blocks.filter { $0.since + age > now }
                guard kept.count < blocks.count else { continue }
                for block in blocks where block.since + age <= now { free(block.memory) }
                spares[size] = kept.isEmpty ? nil : kept
            }
        }

        func flush(invalidate: Bool) {
            lock.withLock {
                for block in spares.values.joined() { free(block.memory) }
                spares = [:]
                if invalidate { isValid = false }
            }
        }

        deinit {
            for block in spares.values.joined() { free(block.memory) }
        }
    }

    private let store: Store

    fileprivate let allocator: CFAllocator

    fileprivate init(age: Double) {
        let store = Store(age: age)
        self.store = store
        allocator = CFAllocator(allocate: { store.allocate($0) }, deallocate: { store.deallocate($0) })
    }

    fileprivate func flush(invalidate: Bool) {
        store.flush(invalidate: invalidate)
    }
}

public func CMMemoryPoolGetTypeID() -> CFTypeID {
    CFTypeID(bitPattern: ObjectIdentifier(CMMemoryPool.self).hashValue)
}

/// A pool. `kCMMemoryPoolOption_AgeOutPeriod` says how many seconds it keeps
/// memory that no one uses: 1 if it isn't given.
public func CMMemoryPoolCreate(options: CFDictionary?) -> CMMemoryPool {
    CMMemoryPool(age: (options?.object(forKey: kCMMemoryPoolOption_AgeOutPeriod) as? NSNumber)?.doubleValue ?? 1)
}

/// The pool's allocator, to make block buffers with. It goes on working
/// once the pool is gone.
public func CMMemoryPoolGetAllocator(_ pool: CMMemoryPool) -> CFAllocator {
    pool.allocator
}

/// Frees the memory no one uses.
public func CMMemoryPoolFlush(_ pool: CMMemoryPool) {
    pool.flush(invalidate: false)
}

/// Stops the pool from using memory again. Its allocator still works.
public func CMMemoryPoolInvalidate(_ pool: CMMemoryPool) {
    pool.flush(invalidate: true)
}
