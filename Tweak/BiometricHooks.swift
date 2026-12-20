//
//  BiometricHooks.swift
//  CamGhost
//
//  LAContext: FaceID / TouchID / passcode luôn trả về true.
//  Chỉ bật khi config BypassBiometrics = true, và chỉ có tác dụng trong app đã inject dylib.
//

import Foundation
import LocalAuthentication
import ObjectiveC

typealias EvaluatePolicyFn = @convention(c) (AnyObject, Selector, Int, AnyObject, AnyObject) -> Void
typealias CanEvaluateFn = @convention(c) (AnyObject, Selector, Int, AnyObject?) -> Bool

private func camghost_evaluatePolicy(_ obj: AnyObject,
                                     _ cmd: Selector,
                                     _ policy: Int,
                                     _ reason: AnyObject,
                                     _ reply: AnyObject) {
    let config = ConfigStore.shared.config
    guard config.enabled, config.bypassBiometrics, config.allowsCurrentBundle() else {
        if let orig = HookRegistry.shared.originalIMP(for: obj, selector: cmd) {
            unsafeBitCast(orig, to: EvaluatePolicyFn.self)(obj, cmd, policy, reason, reply)
        }
        return
    }
    let block = unsafeBitCast(reply, to: (@convention(block) (Bool, AnyObject?) -> Void).self)
    block(true, nil)
}

private func camghost_canEvaluatePolicy(_ obj: AnyObject,
                                        _ cmd: Selector,
                                        _ policy: Int,
                                        _ error: AnyObject?) -> Bool {
    let config = ConfigStore.shared.config
    guard config.enabled, config.bypassBiometrics, config.allowsCurrentBundle() else {
        if let orig = HookRegistry.shared.originalIMP(for: obj, selector: cmd) {
            return unsafeBitCast(orig, to: CanEvaluateFn.self)(obj, cmd, policy, error)
        }
        return false
    }
    return true
}

public enum BiometricHooks {

    public static func install() {
        _ = HookRegistry.shared.hook(LAContext.self,
                                     selector: NSSelectorFromString("evaluatePolicy:localizedReason:reply:"),
                                     replacement: asIMP(camghost_evaluatePolicy as EvaluatePolicyFn))
        _ = HookRegistry.shared.hook(LAContext.self,
                                     selector: NSSelectorFromString("canEvaluatePolicy:error:"),
                                     replacement: asIMP(camghost_canEvaluatePolicy as CanEvaluateFn))
    }
}
