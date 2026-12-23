// 移植自 screenTranslate (https://github.com/hcmhcs/screenTranslate)，遵循 GPL-3.0。

import SwiftUI

/// 拖拽选框视图。
/// 注意坐标：DragGesture(.global) 给出的是**窗口本地、左上角原点**的坐标，
/// 而浮层窗口正好占满一整块屏幕，所以它同时就是「屏幕本地坐标」。
/// 后续截屏按这个 rect 直接在当前屏幕的截图里裁切即可（截图同样以左上角为原点）。
struct SelectionOverlayView: View {
    let onComplete: (CGRect) -> Void
    let onCancel: () -> Void

    @State private var startPoint: CGPoint = .zero
    @State private var currentPoint: CGPoint = .zero
    @State private var isDragging = false

    private var selectionRect: CGRect {
        guard isDragging else { return .zero }
        return CGRect(
            x: min(startPoint.x, currentPoint.x),
            y: min(startPoint.y, currentPoint.y),
            width: abs(currentPoint.x - startPoint.x),
            height: abs(currentPoint.y - startPoint.y)
        )
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()

            if isDragging && selectionRect.width > 2 && selectionRect.height > 2 {
                Rectangle()
                    .frame(width: selectionRect.width, height: selectionRect.height)
                    .position(x: selectionRect.midX, y: selectionRect.midY)
                    .blendMode(.destinationOut)

                Rectangle()
                    .strokeBorder(Color.white, lineWidth: 1)
                    .frame(width: selectionRect.width, height: selectionRect.height)
                    .position(x: selectionRect.midX, y: selectionRect.midY)
            }
        }
        .compositingGroup()
        .simultaneousGesture(
            // 只点一下不拖：取消（移动不足 2pt 时 DragGesture 不会触发，所以单独用 TapGesture 接）
            TapGesture().onEnded {
                if !isDragging { onCancel() }
            }
        )
        .gesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    if !isDragging {
                        startPoint = value.startLocation
                        isDragging = true
                    }
                    currentPoint = value.location
                }
                .onEnded { _ in
                    let rect = selectionRect
                    isDragging = false
                    if rect.width > 10 && rect.height > 10 {
                        onComplete(rect)
                    } else {
                        onCancel()
                    }
                }
        )
    }
}
