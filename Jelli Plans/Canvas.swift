import SwiftUI
import PencilKit

struct InkCanvas: UIViewRepresentable {
    let data: Data
    let drawing: Bool
    let save: (Data) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> PKCanvasView {
        let v = PKCanvasView()
        v.backgroundColor = .clear
        v.isOpaque = false
        v.drawingPolicy = .anyInput   // Pencil, finger, mouse
        v.isScrollEnabled = false
        v.delegate = context.coordinator
        context.coordinator.picker.addObserver(v)
        return v
    }
    func updateUIView(_ v: PKCanvasView, context: Context) {
        let c = context.coordinator
        c.parent = self
        v.isUserInteractionEnabled = false
        if data != c.last {
            c.last = data
            v.drawing = (try? PKDrawing(data: data)) ?? PKDrawing()
        }
        v.isUserInteractionEnabled = drawing
        c.picker.setVisible(drawing, forFirstResponder: v)
        DispatchQueue.main.async {
            if drawing { v.becomeFirstResponder() } else { v.resignFirstResponder() }
        }
    }
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var parent: InkCanvas
        var last: Data?
        let picker = PKToolPicker()
        init(_ p: InkCanvas) { parent = p }
        func canvasViewDrawingDidChange(_ v: PKCanvasView) {
            guard v.isUserInteractionEnabled else { return }
            last = v.drawing.dataRepresentation()
            parent.save(last!)
        }
    }
}

final class PageHost: UIHostingController<AnyView> {
    var index = 0
}

struct Pager: UIViewControllerRepresentable {
    @Binding var index: Int
    let drawing: Bool
    let page: (Int) -> AnyView

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> UIPageViewController {
        let p = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal)
        p.dataSource = context.coordinator
        p.delegate = context.coordinator
        p.setViewControllers([context.coordinator.host(index)], direction: .forward, animated: false)
        return p
    }
    func updateUIViewController(_ p: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        let shown = (p.viewControllers?.first as? PageHost)?.index ?? 0
        if shown != index {
            p.setViewControllers([context.coordinator.host(index)], direction: index > shown ? .forward : .reverse, animated: true)
        }
        p.gestureRecognizers.forEach { $0.isEnabled = !drawing }   // no flipping while scribbling
    }
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: Pager
        init(_ p: Pager) { parent = p }
        func host(_ i: Int) -> PageHost {
            let h = PageHost(rootView: parent.page(i))
            h.index = i
            return h
        }
        func pageViewController(_ p: UIPageViewController, viewControllerBefore v: UIViewController) -> UIViewController? {
            host((v as! PageHost).index - 1)
        }
        func pageViewController(_ p: UIPageViewController, viewControllerAfter v: UIViewController) -> UIViewController? {
            host((v as! PageHost).index + 1)
        }
        func pageViewController(_ p: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted: Bool) {
            if transitionCompleted, let h = p.viewControllers?.first as? PageHost { parent.index = h.index }
        }
    }
}
