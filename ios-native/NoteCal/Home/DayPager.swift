import NoteCalKit
import SwiftUI

extension Transaction {
    /// Set by the arrows. Any other change of day, like a calendar jump, shows the page at once.
    @Entry var slidesToDay = false
}

/// Endless horizontal paging over days.
struct DayPager<Page: View>: UIViewControllerRepresentable {
    @Binding var day: DayKey
    @ViewBuilder let page: (DayKey) -> Page

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        (pager.dataSource, pager.delegate) = (context.coordinator, context.coordinator)
        pager.setViewControllers([context.coordinator.host(day)], direction: .forward, animated: false)
        return pager
    }

    func updateUIViewController(_ pager: UIPageViewController, context: Context) {
        let isNewDay = context.coordinator.pager.day != day
        context.coordinator.pager = self
        // Any other update during a swipe would undo the swipe.
        guard isNewDay else { return }
        context.coordinator.slides = context.transaction.slidesToDay
        context.coordinator.showDay(in: pager)
    }

    final class Host: UIHostingController<Page> {
        let day: DayKey

        init(day: DayKey, page: Page) {
            self.day = day
            super.init(rootView: page)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
        }
    }

    @MainActor final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var pager: DayPager
        var slides = false
        private var isAnimating = false

        init(_ pager: DayPager) { self.pager = pager }

        func host(_ day: DayKey) -> Host { Host(day: day, page: pager.page(day)) }

        func showDay(in controller: UIPageViewController) {
            // UIKit shows the wrong neighbors if a transition starts during another one.
            guard !isAnimating, let shown = day(in: controller), shown != pager.day else { return }
            let distance = DayKeys.days(from: shown, to: pager.day) ?? 0
            isAnimating = slides && abs(distance) == 1
            controller.setViewControllers([host(pager.day)], direction: distance < 0 ? .reverse : .forward, animated: isAnimating) { [weak self, weak controller] _ in
                guard let self, let controller, isAnimating else { return }
                isAnimating = false
                showDay(in: controller)
            }
        }

        func pageViewController(_ controller: UIPageViewController, viewControllerBefore page: UIViewController) -> UIViewController? {
            neighbor(of: page, days: -1)
        }

        func pageViewController(_ controller: UIPageViewController, viewControllerAfter page: UIViewController) -> UIViewController? {
            neighbor(of: page, days: 1)
        }

        func pageViewController(_ controller: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            if completed, let shown = day(in: controller) { pager.day = shown }
        }

        private func day(in controller: UIPageViewController) -> DayKey? { (controller.viewControllers?.first as? Host)?.day }

        private func neighbor(of page: UIViewController, days: Int) -> UIViewController? {
            (page as? Host).flatMap { DayKeys.adding(days: days, to: $0.day) }.map(host)
        }
    }
}
