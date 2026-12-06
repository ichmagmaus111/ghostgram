import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import Postbox
import TelegramCore
import TelegramPresentationData
import AccountContext
import PromptUI
import GiftItemComponent
import GGCore

// «Визуальные украшения» as tiles, like the profile's «Gifts» tab, and the catalog the tiles are
// picked from: Telegram's plain gifts, collectibles of any collection through the resale market
// (`payments.getResaleStarGifts`, filters by model / backdrop / pattern), and a collectible by its
// t.me/nft link. Nobody's profile has to be opened. The catalog asks Telegram's server, exactly as the
// gift shop does; what is picked stays on this device.

/// A screen of tiles with an optional segmented control and search field above them.
class GGFakeGiftsTilesController: ViewController, UITextFieldDelegate {
    let context: AccountContext
    private(set) var presentationData: PresentationData
    private var presentationDataDisposable: Disposable?
    let gridView = GGGiftGridView()
    private let segmentedControl: UISegmentedControl?
    private let searchField: UITextField?
    private var tilesLayout: ContainerViewLayout?
    private(set) var query: String = ""

    init(context: AccountContext, title: String, segments: [String], searchPlaceholder: String?) {
        self.context = context
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.presentationData = presentationData
        if segments.isEmpty {
            self.segmentedControl = nil
        } else {
            let control = UISegmentedControl(items: segments)
            control.selectedSegmentIndex = 0
            self.segmentedControl = control
        }
        if let searchPlaceholder = searchPlaceholder {
            let field = UITextField()
            field.placeholder = searchPlaceholder
            field.clearButtonMode = .whileEditing
            field.returnKeyType = .search
            field.autocorrectionType = .no
            field.layer.cornerRadius = 10.0
            let padding = UIView(frame: CGRect(x: 0.0, y: 0.0, width: 12.0, height: 10.0))
            field.leftView = padding
            field.leftViewMode = .always
            self.searchField = field
        } else {
            self.searchField = nil
        }
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: presentationData))
        self.title = title
        self.statusBar.statusBarStyle = presentationData.theme.rootController.statusBarStyle.style
        self.presentationDataDisposable = (context.sharedContext.presentationData
        |> deliverOnMainQueue).start(next: { [weak self] presentationData in
            guard let self else {
                return
            }
            if self.presentationData.theme === presentationData.theme && self.presentationData.strings === presentationData.strings {
                return
            }
            self.presentationData = presentationData
            self.statusBar.statusBarStyle = presentationData.theme.rootController.statusBarStyle.style
            self.navigationBar?.updatePresentationData(NavigationBarPresentationData(presentationData: presentationData), transition: .immediate)
            if self.isNodeLoaded {
                self.applyTheme()
                self.reloadGrid()
            }
        })
    }

    required init(coder aDecoder: NSCoder) {
        preconditionFailure()
    }

    deinit {
        self.presentationDataDisposable?.dispose()
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        self.displayNodeDidLoad()
        self.displayNode.view.addSubview(self.gridView)
        self.gridView.scrollView.keyboardDismissMode = .onDrag
        if let segmentedControl = self.segmentedControl {
            segmentedControl.addTarget(self, action: #selector(self.segmentChangedAction), for: .valueChanged)
            self.displayNode.view.addSubview(segmentedControl)
        }
        if let searchField = self.searchField {
            searchField.delegate = self
            searchField.addTarget(self, action: #selector(self.searchChangedAction), for: .editingChanged)
            self.displayNode.view.addSubview(searchField)
        }
        self.applyTheme()
        self.reloadGrid()
    }

    private func applyTheme() {
        let theme = self.presentationData.theme
        self.displayNode.backgroundColor = theme.list.blocksBackgroundColor
        self.displayNode.view.overrideUserInterfaceStyle = theme.overallDarkAppearance ? .dark : .light
        if let searchField = self.searchField {
            searchField.backgroundColor = theme.list.itemBlocksBackgroundColor
            searchField.textColor = theme.list.itemPrimaryTextColor
            searchField.tintColor = theme.list.itemAccentColor
            searchField.font = Font.regular(16.0)
            if let placeholder = searchField.placeholder {
                searchField.attributedPlaceholder = NSAttributedString(string: placeholder, font: Font.regular(16.0), textColor: theme.list.itemPlaceholderTextColor)
            }
        }
    }

    var selectedSegment: Int {
        return self.segmentedControl?.selectedSegmentIndex ?? 0
    }

    @objc private func segmentChangedAction() {
        self.gridView.scrollView.setContentOffset(CGPoint(), animated: false)
        self.reloadGrid()
    }

    @objc private func searchChangedAction() {
        self.query = (self.searchField?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.reloadGrid()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    /// The tiles to show now (subclasses).
    func makeItems() -> [GGGiftGridItem] {
        return []
    }

    /// The text when there are no tiles (nil = nothing).
    func emptyText() -> String? {
        return nil
    }

    /// A view under the tiles and its height (subclasses).
    func footer() -> (UIView, CGFloat)? {
        return nil
    }

    func reloadGrid() {
        guard self.isNodeLoaded else {
            return
        }
        let footer = self.footer()
        if self.gridView.footerView !== footer?.0 {
            self.gridView.footerView = footer?.0
        }
        self.gridView.update(context: self.context, presentationData: self.presentationData, items: self.makeItems(), emptyText: self.emptyText(), insets: self.gridInsets(), footerHeight: footer?.1 ?? 0.0)
    }

    /// Whether `title` matches the search field (an empty field matches everything).
    func matchesQuery(_ title: String) -> Bool {
        if self.query.isEmpty {
            return true
        }
        return title.lowercased().contains(self.query)
    }

    private func gridInsets() -> UIEdgeInsets {
        guard let layout = self.tilesLayout else {
            return UIEdgeInsets()
        }
        var top = self.navigationLayout(layout: layout).navigationFrame.maxY + 8.0
        if self.segmentedControl != nil {
            top += 32.0 + 8.0
        }
        if self.searchField != nil {
            top += 36.0 + 8.0
        }
        return UIEdgeInsets(top: top, left: layout.safeInsets.left, bottom: max(layout.intrinsicInsets.bottom, layout.safeInsets.bottom) + 16.0, right: layout.safeInsets.right)
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.tilesLayout = layout
        let sideInset: CGFloat = 16.0 + max(layout.safeInsets.left, layout.safeInsets.right)
        var top = self.navigationLayout(layout: layout).navigationFrame.maxY + 8.0
        if let segmentedControl = self.segmentedControl {
            transition.updateFrame(view: segmentedControl, frame: CGRect(x: sideInset, y: top, width: layout.size.width - sideInset * 2.0, height: 32.0))
            top += 32.0 + 8.0
        }
        if let searchField = self.searchField {
            transition.updateFrame(view: searchField, frame: CGRect(x: sideInset, y: top, width: layout.size.width - sideInset * 2.0, height: 36.0))
        }
        transition.updateFrame(view: self.gridView, frame: CGRect(origin: CGPoint(), size: layout.size))
        self.reloadGrid()
    }
}

// MARK: - The account's local gifts

final class GGFakeGiftsGridController: GGFakeGiftsTilesController {
    private let accountPeerId: EnginePeer.Id
    private var disposable: Disposable?
    private var gifts: [ProfileGiftsContext.State.StarGift] = []
    private let deleteAllButton = UIButton(type: .system)

    init(context: AccountContext) {
        self.accountPeerId = context.account.peerId
        super.init(context: context, title: GGStrings.FakeGifts.List.title, segments: [], searchPlaceholder: nil)
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: GGStrings.FakeGifts.Grid.add, style: .plain, target: self, action: #selector(self.addPressed))
        self.deleteAllButton.addTarget(self, action: #selector(self.deleteAllPressed), for: .touchUpInside)
        let accountPeerId = self.accountPeerId
        self.disposable = (GGFakeGiftsStore.shared.recordsSignal(accountPeerId: accountPeerId)
        |> deliverOnMainQueue).start(next: { [weak self] _ in
            guard let self else {
                return
            }
            self.gifts = GGFakeGiftsStore.shared.resolvedGifts(accountPeerId: accountPeerId)
            self.reloadGrid()
        })
    }

    required init(coder aDecoder: NSCoder) {
        preconditionFailure()
    }

    deinit {
        self.disposable?.dispose()
    }

    @objc private func addPressed() {
        self.push(GGFakeGiftsCatalogController(context: self.context))
    }

    @objc private func deleteAllPressed() {
        let accountPeerId = self.accountPeerId
        ggPEConfirmDestructive(context: self.context, from: self, title: GGStrings.FakeGifts.List.deleteAllTitle, text: GGStrings.FakeGifts.List.deleteAllText, confirm: GGStrings.FakeGifts.List.deleteAllConfirm, action: {
            GGFakeGiftsStore.shared.removeAll(accountPeerId: accountPeerId)
        })
    }

    override func makeItems() -> [GGGiftGridItem] {
        let presentationData = self.presentationData
        let accountPeerId = self.accountPeerId
        var items: [GGGiftGridItem] = []
        for gift in self.gifts {
            guard let localId = GGFakeGiftsStore.localId(of: gift.reference, accountPeerId: accountPeerId) else {
                continue
            }
            let peer: GiftItemComponent.Peer?
            if gift.nameHidden {
                peer = .anonymous
            } else {
                peer = gift.fromPeer.flatMap { .peer($0) }
            }
            items.append(GGGiftGridItem(
                id: "local\(localId)",
                subject: GGGiftGridItem.subject(for: gift.gift),
                peer: peer,
                ribbon: GGGiftGridItem.ribbon(for: gift.gift, presentationData: presentationData),
                isHidden: !gift.savedToProfile,
                isPinned: gift.pinnedToTop,
                action: { [weak self] in
                    self?.openActions(localId: localId, savedToProfile: gift.savedToProfile, pinnedToTop: gift.pinnedToTop)
                }
            ))
        }
        return items
    }

    override func emptyText() -> String? {
        return GGStrings.FakeGifts.Grid.empty
    }

    override func footer() -> (UIView, CGFloat)? {
        if self.gifts.isEmpty {
            return nil
        }
        self.deleteAllButton.setTitle(GGStrings.FakeGifts.List.deleteAll, for: .normal)
        self.deleteAllButton.setTitleColor(self.presentationData.theme.list.itemDestructiveColor, for: .normal)
        self.deleteAllButton.titleLabel?.font = Font.regular(17.0)
        self.deleteAllButton.backgroundColor = self.presentationData.theme.list.itemBlocksBackgroundColor
        self.deleteAllButton.layer.cornerRadius = 12.0
        return (self.deleteAllButton, 48.0)
    }

    private func openActions(localId: Int64, savedToProfile: Bool, pinnedToTop: Bool) {
        let context = self.context
        let accountPeerId = self.accountPeerId
        ggPEPresentActionSheet(context: context, from: self, buttons: [
            (title: GGStrings.FakeGifts.Grid.edit, isDestructive: false, action: { [weak self] in
                self?.push(ggMakeFakeGiftEditor(context: context, localId: localId))
            }),
            (title: savedToProfile ? GGStrings.FakeGifts.Grid.hide : GGStrings.FakeGifts.Grid.show, isDestructive: false, action: {
                GGFakeGiftsStore.shared.updateFlags(accountPeerId: accountPeerId, localId: localId, savedToProfile: !savedToProfile, pinnedToTop: savedToProfile ? false : nil)
            }),
            (title: pinnedToTop ? GGStrings.FakeGifts.Grid.unpin : GGStrings.FakeGifts.Grid.pin, isDestructive: false, action: {
                GGFakeGiftsStore.shared.updateFlags(accountPeerId: accountPeerId, localId: localId, savedToProfile: pinnedToTop ? nil : true, pinnedToTop: !pinnedToTop)
            }),
            (title: GGStrings.FakeGifts.Grid.remove, isDestructive: true, action: {
                GGFakeGiftsStore.shared.remove(accountPeerId: accountPeerId, localId: localId)
            })
        ])
    }
}

/// Adds `gift` to the account's local gifts and offers its editor.
private func ggAddCatalogGift(_ gift: StarGift, context: AccountContext, from controller: ViewController?) {
    let date = Int32(Date().timeIntervalSince1970)
    GGFakeGiftsStore.shared.add(accountPeerId: context.account.peerId, gift: gift, fromPeer: nil, nameHidden: false, date: date, text: nil, entities: nil, number: nil, completion: { [weak controller] localId in
        guard let localId = localId else {
            return
        }
        ggPEPresentToast(context: context, from: controller, text: GGStrings.FakeGifts.Toast.added, actionTitle: GGStrings.FakeGifts.Toast.edit, action: { [weak controller] in
            controller?.push(ggMakeFakeGiftEditor(context: context, localId: localId))
        })
    })
}

// MARK: - The catalog

final class GGFakeGiftsCatalogController: GGFakeGiftsTilesController {
    private var catalog: [StarGift.Gift] = []
    private var isLoaded = false
    private let catalogDisposable = MetaDisposable()
    private let updateDisposable = MetaDisposable()
    private let lookupDisposable = MetaDisposable()

    init(context: AccountContext) {
        super.init(context: context, title: GGStrings.FakeGifts.Catalog.title, segments: [GGStrings.FakeGifts.Catalog.gifts, GGStrings.FakeGifts.Catalog.collectibles], searchPlaceholder: GGStrings.FakeGifts.Catalog.search)
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: GGStrings.FakeGifts.Catalog.byLink, style: .plain, target: self, action: #selector(self.byLinkPressed))
        self.updateDisposable.set(context.engine.payments.keepStarGiftsUpdated().start())
        self.catalogDisposable.set((context.engine.payments.cachedStarGifts()
        |> deliverOnMainQueue).start(next: { [weak self] gifts in
            guard let self else {
                return
            }
            var catalog: [StarGift.Gift] = []
            for gift in gifts ?? [] {
                if case let .generic(generic) = gift {
                    catalog.append(generic)
                }
            }
            self.catalog = catalog
            self.isLoaded = gifts != nil
            self.reloadGrid()
        }))
    }

    required init(coder aDecoder: NSCoder) {
        preconditionFailure()
    }

    deinit {
        self.catalogDisposable.dispose()
        self.updateDisposable.dispose()
        self.lookupDisposable.dispose()
    }

    private var showsCollections: Bool {
        return self.selectedSegment == 1
    }

    override func makeItems() -> [GGGiftGridItem] {
        let presentationData = self.presentationData
        let context = self.context
        var items: [GGGiftGridItem] = []
        for gift in self.catalog {
            let title = gift.title ?? ""
            if !self.matchesQuery(title) {
                continue
            }
            if self.showsCollections {
                // A collection is reachable while its collectibles are on the resale market.
                let resale = gift.availability?.resale ?? 0
                if resale <= 0 {
                    continue
                }
                let giftId = gift.id
                items.append(GGGiftGridItem(
                    id: "collection\(gift.id)",
                    subject: .starGift(gift: gift, price: "# \(gift.price)"),
                    peer: nil,
                    ribbon: GiftItemComponent.Ribbon(text: GGStrings.FakeGifts.Catalog.onSale(number: compactNumericCountString(Int(resale), decimalSeparator: presentationData.dateTimeFormat.decimalSeparator)), color: .green),
                    isHidden: false,
                    isPinned: false,
                    action: { [weak self] in
                        self?.push(GGFakeGiftsResaleController(context: context, giftId: giftId, title: title))
                    }
                ))
            } else {
                items.append(GGGiftGridItem(
                    id: "gift\(gift.id)",
                    subject: .starGift(gift: gift, price: "# \(gift.price)"),
                    peer: nil,
                    ribbon: GGGiftGridItem.ribbon(for: .generic(gift), presentationData: presentationData),
                    isHidden: false,
                    isPinned: false,
                    action: { [weak self] in
                        ggAddCatalogGift(.generic(gift), context: context, from: self)
                    }
                ))
            }
        }
        return items
    }

    override func emptyText() -> String? {
        return self.isLoaded ? GGStrings.FakeGifts.Catalog.empty : GGStrings.FakeGifts.Catalog.loading
    }

    @objc private func byLinkPressed() {
        let context = self.context
        self.present(promptController(context: context, text: GGStrings.FakeGifts.Catalog.linkTitle, subtitle: GGStrings.FakeGifts.Catalog.linkText, value: nil, placeholder: GGStrings.FakeGifts.Catalog.linkPlaceholder, characterLimit: 256, apply: { [weak self] value in
            guard let self, let value, let slug = ggFakeGiftSlug(fromLink: value) else {
                return
            }
            self.lookUp(slug: slug)
        }), in: .window(.root))
    }

    private func lookUp(slug: String) {
        let context = self.context
        self.lookupDisposable.set((context.engine.payments.getUniqueStarGift(slug: slug)
        |> deliverOnMainQueue).start(next: { [weak self] gift in
            ggAddCatalogGift(.unique(gift), context: context, from: self)
        }, error: { [weak self] _ in
            ggPEPresentToast(context: context, from: self, text: GGStrings.FakeGifts.Catalog.linkNotFound)
        }))
    }
}

/// The slug of a collectible link: `t.me/nft/<slug>`, `https://t.me/nft/<slug>`, `tg://nft?slug=<slug>`,
/// or the slug itself (`PlushPepe-1`).
func ggFakeGiftSlug(fromLink link: String) -> String? {
    var value = link.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.isEmpty {
        return nil
    }
    if let components = URLComponents(string: value), components.scheme?.lowercased() == "tg", let slug = components.queryItems?.first(where: { $0.name == "slug" })?.value {
        value = slug
    } else if let range = value.range(of: "/nft/", options: .caseInsensitive) {
        value = String(value[range.upperBound...])
    }
    if let end = value.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) {
        value = String(value[..<end])
    }
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
    if value.isEmpty || value.unicodeScalars.contains(where: { !allowed.contains($0) }) {
        return nil
    }
    return value
}

// MARK: - A collection on the resale market

final class GGFakeGiftsResaleController: GGFakeGiftsTilesController {
    private let resaleContext: ResaleGiftsContext
    private let stateDisposable = MetaDisposable()
    private var state: ResaleGiftsContext.State?
    private var filters: [Int: ResaleGiftsContext.Attribute] = [:]

    init(context: AccountContext, giftId: Int64, title: String) {
        self.resaleContext = ResaleGiftsContext(account: context.account, giftId: giftId, forCrafting: false)
        super.init(context: context, title: title, segments: [], searchPlaceholder: GGStrings.FakeGifts.Catalog.searchNumber)
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: GGStrings.FakeGifts.Catalog.filter, style: .plain, target: self, action: #selector(self.filterPressed))
        self.stateDisposable.set((self.resaleContext.state
        |> deliverOnMainQueue).start(next: { [weak self] state in
            guard let self else {
                return
            }
            self.state = state
            self.reloadGrid()
        }))
        self.gridView.nearBottom = { [weak self] in
            guard let self, let state = self.state, case .ready(true, _) = state.dataState else {
                return
            }
            self.resaleContext.loadMore()
        }
    }

    required init(coder aDecoder: NSCoder) {
        preconditionFailure()
    }

    deinit {
        self.stateDisposable.dispose()
    }

    override func makeItems() -> [GGGiftGridItem] {
        let presentationData = self.presentationData
        let context = self.context
        var items: [GGGiftGridItem] = []
        for gift in self.state?.gifts ?? [] {
            guard case let .unique(unique) = gift else {
                continue
            }
            if !self.matchesQuery("\(unique.title) #\(unique.number) \(unique.number)") {
                continue
            }
            items.append(GGGiftGridItem(
                id: "unique\(unique.id)",
                subject: .uniqueGift(gift: unique, price: nil),
                peer: nil,
                ribbon: GGGiftGridItem.ribbon(for: gift, presentationData: presentationData),
                isHidden: false,
                isPinned: false,
                action: { [weak self] in
                    ggAddCatalogGift(gift, context: context, from: self)
                }
            ))
        }
        return items
    }

    override func emptyText() -> String? {
        if let state = self.state, case .ready = state.dataState {
            return GGStrings.FakeGifts.Catalog.empty
        }
        return GGStrings.FakeGifts.Catalog.loading
    }

    /// Filters: one model, one backdrop and one pattern at most, picked from the collection's own
    /// attributes; «Сбросить фильтр» removes them.
    @objc private func filterPressed() {
        var buttons: [(title: String, isDestructive: Bool, action: () -> Void)] = [
            (title: GGStrings.FakeGifts.Catalog.filterModel, isDestructive: false, action: { [weak self] in
                self?.chooseAttribute(kind: 0)
            }),
            (title: GGStrings.FakeGifts.Catalog.filterBackdrop, isDestructive: false, action: { [weak self] in
                self?.chooseAttribute(kind: 1)
            }),
            (title: GGStrings.FakeGifts.Catalog.filterPattern, isDestructive: false, action: { [weak self] in
                self?.chooseAttribute(kind: 2)
            })
        ]
        if !self.filters.isEmpty {
            buttons.append((title: GGStrings.FakeGifts.Catalog.filterReset, isDestructive: true, action: { [weak self] in
                guard let self else {
                    return
                }
                self.filters.removeAll()
                self.resaleContext.updateFilterAttributes([])
            }))
        }
        ggPEPresentActionSheet(context: self.context, from: self, buttons: buttons)
    }

    /// `kind`: 0 model, 1 backdrop, 2 pattern.
    private func chooseAttribute(kind: Int) {
        var buttons: [(title: String, isDestructive: Bool, action: () -> Void)] = []
        for attribute in self.state?.attributes ?? [] {
            let filter: ResaleGiftsContext.Attribute
            let name: String
            switch attribute {
            case let .model(modelName, file, _, _):
                guard kind == 0 else {
                    continue
                }
                filter = .model(file.fileId.id)
                name = modelName
            case let .backdrop(backdropName, id, _, _, _, _, _):
                guard kind == 1 else {
                    continue
                }
                filter = .backdrop(id)
                name = backdropName
            case let .pattern(patternName, file, _):
                guard kind == 2 else {
                    continue
                }
                filter = .pattern(file.fileId.id)
                name = patternName
            default:
                continue
            }
            var title = name
            if let count = self.state?.attributeCount[filter] {
                title += " · \(count)"
            }
            buttons.append((title: title, isDestructive: false, action: { [weak self] in
                guard let self else {
                    return
                }
                self.filters[kind] = filter
                self.resaleContext.updateFilterAttributes(self.filters.keys.sorted().compactMap { self.filters[$0] })
            }))
            if buttons.count >= 60 {
                break
            }
        }
        if buttons.isEmpty {
            return
        }
        ggPEPresentActionSheet(context: self.context, from: self, buttons: buttons)
    }
}
