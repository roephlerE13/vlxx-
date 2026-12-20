//
//  PickerHooks.swift
//  CamGhost
//
//  Hook UIImagePickerController -> trả ảnh giả khi app mở camera selfie
//  (rất nhiều luồng eKYC / xác thực danh tính dùng picker thay vì AVCapture custom)
//

import Foundation
import UIKit
import ObjectiveC

typealias SetPickerDelegateFn = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
typealias DidPickMediaFn = @convention(c) (AnyObject, Selector, AnyObject, AnyObject) -> Void

private func camghost_setPickerDelegate(_ obj: AnyObject, _ cmd: Selector, _ delegate: AnyObject?) {
    if let orig = HookRegistry.shared.originalIMP(for: obj, selector: cmd) {
        unsafeBitCast(orig, to: SetPickerDelegateFn.self)(obj, cmd, delegate)
    }
    if let d = delegate {
        PickerHooks.hook(delegate: d)
    }
}

private func camghost_didPickMedia(_ obj: AnyObject,
                                   _ cmd: Selector,
                                   _ picker: AnyObject,
                                   _ infoObject: AnyObject) {
    let config = ConfigStore.shared.config
    guard config.enabled,
          config.applyToImagePicker,
          config.allowsCurrentBundle(),
          let image = CaptureUtils.fakeImageForPhotoOrVideo(),
          let orig = HookRegistry.shared.originalIMP(for: obj, selector: cmd) else {
        if let orig = HookRegistry.shared.originalIMP(for: obj, selector: cmd) {
            unsafeBitCast(orig, to: DidPickMediaFn.self)(obj, cmd, picker, infoObject)
        }
        return
    }

    var info: [String: Any] = [:]
    if let dict = infoObject as? [String: Any] { info = dict }

    info["UIImagePickerControllerOriginalImage"] = image
    info["UIImagePickerControllerEditedImage"] = image
    info["UIImagePickerControllerMediaType"] = "public.image"

    unsafeBitCast(orig, to: DidPickMediaFn.self)(obj, cmd, picker, info as AnyObject)
}

public enum PickerHooks {

    public static func install() {
        _ = HookRegistry.shared.hook(UIImagePickerController.self,
                                     selector: NSSelectorFromString("setDelegate:"),
                                     replacement: asIMP(camghost_setPickerDelegate as SetPickerDelegateFn))
    }

    static func hook(delegate: AnyObject) {
        let sel = NSSelectorFromString("imagePickerController:didFinishPickingMediaWithInfo:")
        guard let cls = object_getClass(delegate) else { return }
        guard HookRegistry.owner(of: cls, selector: sel) != nil else { return }
        _ = HookRegistry.shared.hook(cls,
                                     selector: sel,
                                     replacement: asIMP(camghost_didPickMedia as DidPickMediaFn))
    }
}
