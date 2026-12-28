import SwiftUI
import UIKit

/// Shared drivers keep duplicate icon renderings on the same animation phase.
/// Geometry and scripts follow Android 1.0.64 NavIconParts/NavIconMotion.
@MainActor
private final class NavigationIconMotion: ObservableObject {
    @Published private(set) var pulses: [String: CGFloat] = [:]
    @Published private(set) var spins: [String: CGFloat] = [:]
    // #544: 课表/今日/我的按住期间的连续动效幅度(课表=格子序号 0..6, 今日/我的=
    // 往复位移 -1..1); 齿轮仍走 spins/gear, 互不冲突。NavigationIcon 据 id 择一读取。
    @Published private(set) var presses: [String: CGFloat] = [:]
    private var selected = Set<String>()
    private var initialized = false
    private var activePulses: [String: Pulse] = [:]
    private var gear: GearSpring?
    private var gearPosition = 0.0
    private var gearVelocity = 0.0
    private var gearPressed = false
    private var displayLink: CADisplayLink?
    private var frameTarget: NavigationIconFrameTarget?

    // #544: 课表/今日/我的的按住动效状态机 — 齿轮用物理弹簧连续缓转, 这三个用
    // Android 原版 tween/keyframes 的确定性时间采样(非弹簧), 逐帧按 CADisplayLink 采样。
    private enum PressPhase {
        case idle
        case loopingSchedule(loopStart: CFTimeInterval)
        case loopingWobble(loopStart: CFTimeInterval)
        case settling(from: Double, to: Double, start: CFTimeInterval, duration: Double, next: PressSettleTarget)
    }
    private enum PressSettleTarget { case idle, scheduleLoop, wobbleLoop }
    private var pressPhases: [String: PressPhase] = [:]
    // NavIconRepressSettleMs(安卓) — 复位途中再按, 先收到最近静止位再起循环。
    private let pressRepressSettleDuration: Double = 0.06
    private let pressScheduleReleaseDuration: Double = 0.10   // 课表松手: 100ms
    private let pressOtherReleaseDuration: Double = 0.12      // 今日/我的松手: 120ms
    private let pressLoopPeriod: Double = 1.2                 // 两套循环都是 1200ms 一轮

    private struct Pulse {
        let start: CFTimeInterval
        let duration: Double
        let linear: Bool
    }

    private struct GearSpring {
        let start: CFTimeInterval
        let origin: Double
        let velocity: Double
        let target: Double
        let stiffness: Double
        let damping: Double
        let press: Bool

        func sample(at time: CFTimeInterval) -> (position: Double, velocity: Double) {
            let t = max(0, time - start)
            let omega = sqrt(stiffness)
            let displacement = origin - target
            if damping == 1 {
                let coefficient = velocity + omega * displacement
                let envelope = exp(-omega * t)
                let position = displacement + coefficient * t
                return (target + envelope * position,
                        envelope * (coefficient - omega * position))
            }
            let decay = damping * omega
            let frequency = omega * sqrt(1 - damping * damping)
            let coefficient = (velocity + decay * displacement) / frequency
            let envelope = exp(-decay * t)
            let position = displacement * cos(frequency * t) + coefficient * sin(frequency * t)
            let derivative = -displacement * frequency * sin(frequency * t)
                + coefficient * frequency * cos(frequency * t)
            return (target + envelope * position, envelope * (derivative - decay * position))
        }
    }

    func synchronize(_ ids: [String], animate: Bool, reduceMotion: Bool) {
        let next = Set(ids)
        let activated = next.subtracting(selected)
        selected = next
        defer { initialized = true }
        guard initialized, animate, !reduceMotion else { return }
        let now = CACurrentMediaTime()
        for id in activated {
            if id == "manage" {
                sampleGear(at: now)
                gear = GearSpring(start: now, origin: gearPosition, velocity: gearVelocity,
                                  target: gearPosition + .pi / 2, stiffness: 200,
                                  damping: 0.75, press: false)
            } else {
                activePulses[id] = Pulse(start: now,
                                         duration: id == "schedule" ? 0.65 : id == "today" ? 0.5 : 0.6,
                                         linear: id == "schedule")
            }
        }
        advance(to: now)
        startFramesIfNeeded()
    }

    func setPressed(_ id: String, _ active: Bool, reduceMotion: Bool) {
        if id == "manage" {
            let active = active && !reduceMotion
            guard active != gearPressed else { return }
            gearPressed = active
            let now = CACurrentMediaTime()
            sampleGear(at: now)
            if active {
                beginPressStep(at: now)
                startFramesIfNeeded()
            } else if gear?.press == true {
                // Cancellation freezes the actual sampled angle, including an in-flight spring.
                gear = nil
                gearVelocity = 0
                publish(pulses: pulses, presses: presses)
                stopFramesIfIdle()
            }
            return
        }
        // #544: 此前底栏只有齿轮按住持续动, 课表/今日/我的只在切换页面播一次。
        // 现在三者按住期间也要连续播放(课表逐格缩放、今日弧线往返、我的头部轻晃)。
        guard id == "schedule" || id == "today" || id == "mine" else { return }
        let active = active && !reduceMotion
        let now = CACurrentMediaTime()
        let v = samplePress(pressPhases[id] ?? .idle, at: now)
        if active {
            if id == "schedule" {
                let target = v.rounded()
                pressPhases[id] = abs(v - target) < 0.0001
                    ? .loopingSchedule(loopStart: now)
                    : .settling(from: v, to: target, start: now, duration: pressRepressSettleDuration, next: .scheduleLoop)
            } else {
                pressPhases[id] = abs(v) < 0.0001
                    ? .loopingWobble(loopStart: now)
                    : .settling(from: v, to: 0, start: now, duration: pressRepressSettleDuration, next: .wobbleLoop)
            }
        } else if id == "schedule" {
            let target = v.rounded()
            if abs(v - target) < 0.0001 {
                pressPhases.removeValue(forKey: id)
            } else {
                pressPhases[id] = .settling(from: v, to: target, start: now, duration: pressScheduleReleaseDuration, next: .idle)
            }
        } else {
            if abs(v) < 0.0001 {
                pressPhases.removeValue(forKey: id)
            } else {
                pressPhases[id] = .settling(from: v, to: 0, start: now, duration: pressOtherReleaseDuration, next: .idle)
            }
        }
        advance(to: now)
        startFramesIfNeeded()
    }

    func stop() {
        sampleGear(at: CACurrentMediaTime())
        gear = nil
        gearVelocity = 0
        gearPressed = false
        activePulses.removeAll()
        pressPhases.removeAll()
        publish(pulses: [:], presses: [:])
        stopFramesIfIdle()
    }

    fileprivate func advance(to time: CFTimeInterval) {
        var values = pulses
        for (id, pulse) in activePulses {
            let progress = min(1, max(0, (time - pulse.start) / pulse.duration))
            values[id] = CGFloat(1 - (pulse.linear ? progress : Self.fastOutSlowIn(progress)))
            if progress == 1 { activePulses.removeValue(forKey: id) }
        }
        sampleGear(at: time)
        if let spring = gear,
           abs(gearPosition - spring.target) < 0.01, abs(gearVelocity) < 0.625 {
            // Compose Float springs use a .01-radian visibility threshold.
            gearPosition = spring.target
            gearVelocity = 0
            gear = nil
            if spring.press && gearPressed { beginPressStep(at: time) }
        }
        var pressOut = presses
        advancePressPhases(to: time, into: &pressOut)
        publish(pulses: values, presses: pressOut)
        stopFramesIfIdle()
    }

    /// #544 逐帧采样三个按住循环(课表/今日/我的), 到点收尾(settling)则切下一段相位。
    private func advancePressPhases(to time: CFTimeInterval, into pressOut: inout [String: CGFloat]) {
        guard !pressPhases.isEmpty else { return }
        for id in Array(pressPhases.keys) {
            guard let phase = pressPhases[id] else { continue }
            if case .settling(_, let to, let start, let duration, let next) = phase,
               time - start >= duration {
                switch next {
                case .idle:
                    pressPhases.removeValue(forKey: id)
                    pressOut[id] = CGFloat(to)
                    continue
                case .scheduleLoop:
                    pressPhases[id] = .loopingSchedule(loopStart: time)
                case .wobbleLoop:
                    pressPhases[id] = .loopingWobble(loopStart: time)
                }
            }
            let current = pressPhases[id] ?? .idle
            pressOut[id] = CGFloat(samplePress(current, at: time))
        }
    }

    /// 纯函数: 给定相位和绝对时间, 算出该时刻的按住幅度。不改变任何状态 —
    /// setPressed 据此读"当前值"再决定下一段相位的起点(from), 和 Android
    /// pressMotion.value 读取一致。
    private func samplePress(_ phase: PressPhase, at time: CFTimeInterval) -> Double {
        switch phase {
        case .idle:
            return 0
        case .loopingSchedule(let loopStart):
            let elapsed = max(0, time - loopStart)
            let tp = elapsed.truncatingRemainder(dividingBy: pressLoopPeriod)
            return 6 * (tp / pressLoopPeriod)
        case .loopingWobble(let loopStart):
            let elapsed = max(0, time - loopStart)
            let tp = elapsed.truncatingRemainder(dividingBy: pressLoopPeriod)
            return Self.wobbleSample(tp)
        case .settling(let from, let to, let start, let duration, _):
            guard duration > 0 else { return to }
            let t = min(1, max(0, (time - start) / duration))
            // Compose tween() 缺省 easing = FastOutSlowIn, 与松手/齿轮共用同一曲线。
            return from + (to - from) * Self.fastOutSlowIn(t)
        }
    }

    // keyframes { 0 at 0 using EaseOutSine; 1 at 300 using EaseInOutSine;
    //             -1 at 900 using EaseInSine; 0 at 1200 } — 今日弧线往返/我的轻晃共用。
    private static func wobbleSample(_ tp: Double) -> Double {
        if tp < 0.3 {
            return easeOutSine(tp / 0.3)
        } else if tp < 0.9 {
            let local = (tp - 0.3) / 0.6
            return 1 - 2 * easeInOutSine(local)
        } else {
            let local = (tp - 0.9) / 0.3
            return -1 + easeInSine(local)
        }
    }
    private static func easeOutSine(_ t: Double) -> Double { sin(t * .pi / 2) }
    private static func easeInSine(_ t: Double) -> Double { 1 - cos(t * .pi / 2) }
    private static func easeInOutSine(_ t: Double) -> Double { -(cos(.pi * t) - 1) / 2 }

    private func sampleGear(at time: CFTimeInterval) {
        guard let gear else { return }
        (gearPosition, gearVelocity) = gear.sample(at: time)
    }

    private func beginPressStep(at time: CFTimeInterval) {
        gear = GearSpring(start: time, origin: gearPosition, velocity: gearVelocity,
                          target: gearPosition + .pi / 6, stiffness: 50, damping: 1, press: true)
    }

    private func publish(pulses values: [String: CGFloat], presses pressValues: [String: CGFloat]) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            pulses = values
            presses = pressValues
            spins["manage"] = CGFloat(gearPosition * 180 / .pi)
        }
    }

    private func startFramesIfNeeded() {
        guard displayLink == nil, !activePulses.isEmpty || gear != nil || !pressPhases.isEmpty else { return }
        let target = NavigationIconFrameTarget()
        target.motion = self
        let link = CADisplayLink(target: target, selector: #selector(NavigationIconFrameTarget.tick(_:)))
        frameTarget = target
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    private func stopFramesIfIdle() {
        guard activePulses.isEmpty, gear == nil, pressPhases.isEmpty else { return }
        displayLink?.invalidate()
        displayLink = nil
        frameTarget = nil
    }

    private static func fastOutSlowIn(_ progress: Double) -> Double {
        // Invert cubic x(t) for Android FastOutSlowInEasing(.4, 0, .2, 1).
        guard progress > 0, progress < 1 else { return progress }
        var lower = 0.0
        var upper = 1.0
        for _ in 0..<20 {
            let t = (lower + upper) / 2
            let x = 3 * (1 - t) * (1 - t) * t * 0.4 + 3 * (1 - t) * t * t * 0.2 + t * t * t
            if x < progress { lower = t } else { upper = t }
        }
        let t = (lower + upper) / 2
        return 3 * (1 - t) * t * t + t * t * t
    }
}

@MainActor
private final class NavigationIconFrameTarget: NSObject {
    weak var motion: NavigationIconMotion?
    @objc func tick(_ link: CADisplayLink) { motion?.advance(to: link.timestamp) }
}

/// Owns the driver without observing its per-frame publications at the bar level.
@MainActor
private final class NavigationIconBarState: ObservableObject {
    let motion = NavigationIconMotion()
}

private struct AndroidNavigationIconBar: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var state = NavigationIconBarState()
    let selectedIDs: [String]

    func body(content: Content) -> some View {
        content.environmentObject(state.motion)
            .onAppear { state.motion.synchronize(selectedIDs, animate: false, reduceMotion: reduceMotion) }
            .onChange(of: selectedIDs) {
                state.motion.synchronize($0, animate: true, reduceMotion: reduceMotion)
            }
            .onChange(of: reduceMotion) { if $0 { state.motion.stop() } }
            .onChange(of: scenePhase) { if $0 != .active { state.motion.stop() } }
            .onDisappear { state.motion.stop() }
    }
}

struct NavigationIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var motion: NavigationIconMotion
    let id: String
    let selected: Bool
    var size: CGFloat = 24
    var activationID: String? = nil

    private var motionID: String { activationID ?? id }

    var body: some View {
        NavigationIconParts(id: id,
                            pulse: reduceMotion ? 0 : motion.pulses[motionID, default: 0],
                            // "manage" 用齿轮角度(spins); 其余三个用 #544 按住幅度(presses) —
                            // 两者互斥, 复用同一个 animatable 槽位, 免得多拆一路插值。
                            spin: reduceMotion ? 0 : (id == "manage" ? motion.spins[motionID, default: 0]
                                                                     : motion.presses[motionID, default: 0]))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Observe a button's press without replacing its action or native button style.
private struct AndroidNavigationIconPress: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var motion: NavigationIconMotion
    @GestureState private var pressed = false
    let id: String

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(DragGesture(minimumDistance: 0).updating($pressed) { _, active, _ in
                active = true
            })
            .onChange(of: pressed) {
                motion.setPressed(id, $0, reduceMotion: reduceMotion)
            }
            .onDisappear { motion.setPressed(id, false, reduceMotion: reduceMotion) }
    }
}

extension View {
    func androidNavigationIconBar(selectedIDs: [String]) -> some View {
        modifier(AndroidNavigationIconBar(selectedIDs: selectedIDs))
    }

    func androidNavigationIconPress(id: String) -> some View {
        modifier(AndroidNavigationIconPress(id: id))
    }
}

private struct NavigationIconParts: View, Animatable {
    let id: String
    var pulse: CGFloat
    var spin: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(pulse, spin) }
        set { pulse = newValue.first; spin = newValue.second }
    }

    var body: some View {
        GeometryReader { geometry in
            let unit = min(geometry.size.width, geometry.size.height) / 24
            ZStack {
                switch id {
                case "schedule":
                    part(AndroidIconGeometry.calFrameAndHoles)
                    ForEach(0..<6, id: \.self) { index in
                        let state = calendarDot(index, press: spin)
                        part(calendarDots[index])
                            .scaleEffect(state.scale, anchor: UnitPoint(x: CGFloat(index % 3 * 4 + 8) / 24,
                                                                       y: CGFloat(index / 3 * 4 + 13) / 24))
                            .opacity(state.alpha)
                    }
                case "today":
                    let state = todaySquare
                    // #544: 未在选中弹出动画中(pulse<=0)时, 按住幅度(spin, -1..1)驱动方块
                    // 沿小弧线往返: x = press², 横向 5x、纵向 -4x(1-x)(与安卓 kt 1:1)。
                    let todayArc = pulse <= 0 ? spin * spin : 0
                    part(AndroidIconGeometry.todayFrameAndHoles)
                    part(AndroidIconGeometry.todayCenterSquare)
                        .scaleEffect(state.scale, anchor: UnitPoint(x: 9.5 / 24, y: 13.5 / 24))
                        .opacity(state.alpha)
                        .offset(x: 5 * todayArc * unit, y: -4 * todayArc * (1 - todayArc) * unit)
                case "manage":
                    part(AndroidIconGeometry.settingsRing).rotationEffect(.degrees(Double(spin)))
                    part(AndroidIconGeometry.settingsCore).scaleEffect(1 + 0.12 * sin(pulse * .pi))
                case "mine":
                    let progress = min(1, max(0, 1 - pulse))
                    let wave = pulse > 0 ? pulse * sin(progress * 4 * .pi) : 0
                    // #544: 按住(pulse<=0)时头部改走轻晃 rotationZ=14*press, x=1.3*press;
                    // 与选中弹跳的 wave 互斥(一者恒为 0), 同一组修饰符上直接相加即可。
                    let pressWobble = pulse <= 0 ? spin : 0
                    part(AndroidIconGeometry.personHeadRing)
                        .rotationEffect(.degrees(Double(18 * wave + 14 * pressWobble)), anchor: UnitPoint(x: 0.5, y: 10.0 / 24))
                        .offset(x: (1.2 * wave + 1.3 * pressWobble) * unit)
                    part(AndroidIconGeometry.personBody)
                default:
                    EmptyView()
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    private func part(_ vector: Path) -> some View {
        AndroidVectorShape(vector: vector).fill()
    }

    private var calendarDots: [Path] {
        [AndroidIconGeometry.calDot1, AndroidIconGeometry.calDot2, AndroidIconGeometry.calDot3,
         AndroidIconGeometry.calDot4, AndroidIconGeometry.calDot5, AndroidIconGeometry.calDot6]
    }

    private func calendarDot(_ index: Int, press: CGFloat) -> (scale: CGFloat, alpha: Double) {
        guard pulse > 0 else {
            // #544: 按住期间六格按阅读顺序(0..5, 与 calendarDots 既有排布顺序一致)
            // 依次放大再缩小; press 在 0..6 线性往复扫过, 每格占一个 1 宽的窗口。
            let progress = press - CGFloat(index)
            if progress > 0, progress < 1 {
                return (1 + 0.75 * sin(progress * .pi), 1)
            }
            return (1, 1)
        }
        let progress = min(1, max(0, 1 - pulse))
        let start = CGFloat(index) * 0.08
        guard progress >= start else { return (0, 0) }
        let u = min(1, max(0, (progress - start) / (1 - start)))
        return (u + 0.25 * sin(u * .pi), Double(min(1, u * 2.5)))
    }

    private var todaySquare: (scale: CGFloat, alpha: Double) {
        guard pulse > 0 else { return (1, 1) }
        let progress = min(1, max(0, 1 - pulse))
        return (progress + 0.35 * sin(progress * .pi), Double(min(1, progress * 2.5)))
    }
}
