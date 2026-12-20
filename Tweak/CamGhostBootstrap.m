//
//  CamGhostBootstrap.m
//  CamGhost
//
//  Chỉ 1 việc: dylib vừa được load thì gọi sang Swift để cài hook.
//
//  QUAN TRỌNG: cài NGAY, không dời 0.4s như bản trước.
//  Dylib inject được nạp trước main() -> hook có mặt trước khi app kịp tạo
//  AVCaptureSession. Bản cũ dời 0.4s nên app nào mở camera sớm (app demo, app
//  tự mở camera lúc launch) là setSampleBufferDelegate/addOutput/startRunning
//  đều chạy trước hook -> không hook được ai -> màn hình vẫn là camera thật.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

extern void CamGhostStart(void);

__attribute__((constructor))
static void camghost_bootstrap(void) {
    // Cài ngay trong constructor (CamGhostStart tự chống gọi trùng).
    CamGhostStart();

    // Quét lại thêm 1 nhịp cho chắc, phòng khi lớp AVFoundation được realise muộn.
    // Đã cài rồi thì lần gọi này là no-op.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        CamGhostStart();
    });
}
