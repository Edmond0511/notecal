struct Spring: Sendable {
    var value: Double
    private var velocity = 0.0
    private(set) var isResting = true

    init(_ value: Double = 0) { self.value = value }

    mutating func step(_ dt: Double, to target: Double, stiffness: Double, damping: Double) {
        velocity += ((target - value) * stiffness - velocity * damping) * dt
        value += velocity * dt
        isResting = abs(target - value) < 0.001 && abs(velocity) < 0.01
        if isResting { (value, velocity) = (target, 0) }
    }
}
