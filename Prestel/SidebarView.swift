import SwiftUI

struct SidebarView: View {
    @ObservedObject var model: TerminalModel
    @ObservedObject private var dragCoordinator = TabDragCoordinator.shared
    let width: CGFloat
    var closeTab: (UUID) -> Void
    var closeSettledTab: (UUID) -> Void = { _ in }
    @FocusState private var focusedTarget: SidebarFocusTarget?
    @State private var renaming: SidebarRenameTarget?
    @AppStorage(SidebarDefaults.activityView) private var showsActivity = false
    @Namespace private var rowSpace
    @StateObject private var gitStats = SidebarGitStatsModel()
    @StateObject private var flightAnimator = SidebarFlightAnimator()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activitySpaceHeaders: [UUID: SidebarActivitySpaceHeaderFrame] = [:]
    @State private var activityHeaderCompression: CGFloat = UserDefaults.standard.bool(forKey: SidebarDefaults.activityView) ? 0 : 1

    private var rowWidth: CGFloat { width - ShellMetrics.sidebarInset * 2 }

    private var renamingTabID: UUID? {
        guard case .tab(let id) = renaming else { return nil }
        return id
    }

    var body: some View {
        ScrollView(.vertical) {
            if showsActivity {
                SidebarActivityList(
                    model: model,
                    width: rowWidth,
                    compression: $activityHeaderCompression,
                    closeTab: closeTab,
                    closeSettledTab: closeSettledTab,
                    renamingTabID: renamingTabID,
                    beginRename: { beginRename(.tab($0)) },
                    commitRename: { commitRename(.tab($0), $1) },
                    cancelRename: { renaming = nil },
                    gitStats: gitStats
                )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, ShellMetrics.sidebarInset)
                    .allowsHitTesting(showsActivity)
            } else {
                tabList
                    .allowsHitTesting(!showsActivity)
            }
        }
        .environment(\.sidebarRowNamespace, rowSpace)
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: showsActivity)
        // AppKit needs the native scroller to render the safe-area edge effect.
        .scrollIndicators(.automatic)
        .safeAreaBar(edge: .top, spacing: 0) {
            SidebarSearchField(text: $model.searchText)
                .frame(height: ShellMetrics.searchHeight)
                .padding(.horizontal, ShellMetrics.sidebarInset)
                .frame(width: width)
                .padding(.top, 42)
                .padding(.bottom, ShellMetrics.sidebarInset)
                .focused($focusedTarget, equals: .search)
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            SidebarFooter(model: model, width: rowWidth)
                .padding(.horizontal, ShellMetrics.sidebarInset)
                .padding(.top, ShellMetrics.sidebarInset)
                .padding(.bottom, ShellMetrics.sidebarInset)
                .frame(width: width)
        }
        .scrollClipDisabled()
        .scrollEdgeEffectStyle(.hard, for: .vertical)
        .frame(width: width)
        .coordinateSpace(name: SidebarFlightCoordinate.space)
        .overlay(alignment: .topLeading) {
            SidebarFlightGhostLayer()
        }
        .overlay(alignment: .topLeading) {
            if !activitySpaceHeaders.isEmpty {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(activitySpaceHeaders), id: \.key) { _, header in
                        ActivityHeader(title: header.title, isFirst: header.isFirst, width: header.frame.width)
                            .frame(width: header.frame.width, height: header.frame.height)
                            .position(
                                x: header.frame.midX,
                                y: header.frame.midY - header.expansion * activityHeaderCompression
                            )
                            .opacity(1 - activityHeaderCompression)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
            }
        }
        .environmentObject(flightAnimator)
        .onPreferenceChange(SidebarFlightFramesPreferenceKey.self) { frames in
            flightAnimator.updateFrames(frames)
        }
        .onPreferenceChange(SidebarActivitySpaceHeadersPreferenceKey.self) { headers in
            if !headers.isEmpty {
                activitySpaceHeaders = headers
            }
        }
        .onChange(of: showsActivity) { _, isOn in
            if reduceMotion {
                activityHeaderCompression = isOn ? 0 : 1
            } else {
                withAnimation(.smooth(duration: 0.3)) {
                    activityHeaderCompression = isOn ? 0 : 1
                }
            }
        }
        .onAppear {
            activityHeaderCompression = showsActivity ? 0 : 1
            gitStats.start(directories: sidebarGitDirectories)
        }
        .onChange(of: sidebarGitDirectories) { _, directories in
            gitStats.update(directories: directories)
        }
        .onDisappear { gitStats.stop() }
    }

    private var sidebarGitDirectories: [String] {
        Array(Set(model.allSessions.filter { $0.kind == .terminal }.map { SidebarGitStatsModel.standardized($0.directory) })).sorted()
    }

    private var tabList: some View {
        VStack(spacing: ShellMetrics.sidebarRowSpacing) {
            VStack(spacing: ShellMetrics.sidebarRowSpacing) {
                let sections = model.sidebarSections
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                    switch section {
                    case .loose(let item):
                        SidebarItemRow(
                            model: model,
                            item: item,
                            previousItem: looseItem(at: index - 1, in: sections),
                            nextItem: looseItem(at: index + 1, in: sections),
                            width: rowWidth,
                            renaming: renaming,
                            closeTab: closeTab,
                            beginRename: beginRename,
                            commitRename: commitRename,
                            cancelRename: { renaming = nil }
                        )
                        .focused($focusedTarget, equals: .item(item.id))
                        .transition(.identity)
                    case .folder(let group):
                        FolderSection(
                            model: model,
                            group: group,
                            width: rowWidth,
                            renaming: renaming,
                            closeTab: closeTab,
                            beginRename: beginRename,
                            commitRename: commitRename,
                            cancelRename: { renaming = nil }
                        )
                        .focused($focusedTarget, equals: .item(group.id))
                        .transition(.sidebarRowRemoval)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topLeading) {
                if let pin = dragCoordinator.pin, pin.windowID == model.id {
                    TabInsertionPin(
                        width: rowWidth,
                        leadingIndent: pin.folderID == nil ? 0 : ShellMetrics.sidebarGroupSpacing
                    )
                    .offset(x: ShellMetrics.sidebarInset, y: TabInsertionGeometry.pinOffsetY(insertionIndex: pin.insertionIndex))
                }
            }
            .background {
                TabListDropZone(windowID: model.id).frame(width: 0, height: 0)
            }
            SettledSection(model: model, width: rowWidth, closeSettledTab: closeSettledTab)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, ShellMetrics.sidebarInset)
        .padding(.bottom, ShellMetrics.sidebarInset)
    }

    private func looseItem(at index: Int, in sections: [SidebarSection]) -> SidebarTabItem? {
        guard sections.indices.contains(index), case .loose(let item) = sections[index] else { return nil }
        return item
    }

    private func beginRename(_ target: SidebarRenameTarget) {
        if case .folder(let id) = target,
           model.folders.first(where: { $0.id == id })?.collapsed == true {
            model.toggleFolder(id)
        }
        focusedTarget = nil
        renaming = target
    }

    private func commitRename(_ target: SidebarRenameTarget, _ proposed: String) {
        switch target {
        case .tab(let id):
            model.renameTab(id, to: proposed)
        case .folder(let id):
            model.renameFolder(id, to: proposed)
        }
        renaming = nil
    }
}

private enum SidebarFocusTarget: Hashable {
    case search
    case item(UUID)
    case settings
}

private enum SidebarRenameTarget: Hashable {
    case tab(UUID)
    case folder(UUID)
}

private struct FolderSection: View {
    @ObservedObject var model: TerminalModel
    let group: SidebarFolderGroup
    let width: CGFloat
    let renaming: SidebarRenameTarget?
    let closeTab: (UUID) -> Void
    let beginRename: (SidebarRenameTarget) -> Void
    let commitRename: (SidebarRenameTarget, String) -> Void
    let cancelRename: () -> Void
    private var open: Bool { group.showsChildren }

    init(
        model: TerminalModel,
        group: SidebarFolderGroup,
        width: CGFloat,
        renaming: SidebarRenameTarget?,
        closeTab: @escaping (UUID) -> Void,
        beginRename: @escaping (SidebarRenameTarget) -> Void,
        commitRename: @escaping (SidebarRenameTarget, String) -> Void,
        cancelRename: @escaping () -> Void
    ) {
        self.model = model
        self.group = group
        self.width = width
        self.renaming = renaming
        self.closeTab = closeTab
        self.beginRename = beginRename
        self.commitRename = commitRename
        self.cancelRename = cancelRename
    }

    /// Header gap plus one 28pt row per child; animates with the model's transaction.
    private var rowsHeight: CGFloat {
        let count = CGFloat(group.children.count)
        guard open, count > 0 else { return 0 }
        let gap = ShellMetrics.sidebarRowSpacing
        return gap + count * ShellMetrics.sidebarRowHeight + (count - 1) * gap
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            FolderSidebarRow(
                windowID: model.id,
                folder: group.folder,
                isActive: group.active,
                width: width,
                isRenaming: renaming == .folder(group.folder.id),
                onToggle: { model.toggleFolder(group.folder.id) },
                onBeginRename: { beginRename(.folder(group.folder.id)) },
                onCommitRename: { commitRename(.folder(group.folder.id), $0) },
                onCancelRename: cancelRename,
                onDelete: { model.deleteFolder(group.folder.id) },
                onClose: { AppDelegate.current?.controllers[model.id]?.requestCloseFolder(group.folder.id) }
            )
            VStack(alignment: .trailing, spacing: ShellMetrics.sidebarRowSpacing) {
                ForEach(Array(group.children.enumerated()), id: \.element.id) { index, item in
                    SidebarItemRow(
                        model: model,
                        item: item,
                        previousItem: index > 0 ? group.children[index - 1] : nil,
                        nextItem: index + 1 < group.children.count ? group.children[index + 1] : nil,
                        width: width - 12,
                        acceptsPointer: group.showsChildren,
                        renaming: renaming,
                        closeTab: closeTab,
                        beginRename: beginRename,
                        commitRename: commitRename,
                        cancelRename: cancelRename
                    )
                }
            }
            .padding(.top, open && !group.children.isEmpty ? ShellMetrics.sidebarRowSpacing : 0)
            // Rows slide the whole way behind the folder header as the frame
            // shrinks, on the same transaction, so their bottom edge tracks the
            // frame's. Only the top is masked (they emerge from behind the
            // header); nothing is clipped below.
            .offset(y: open ? 0 : -rowsFullHeight)
            .frame(height: rowsHeight, alignment: .top)
            .mask(alignment: .top) { Rectangle().frame(width: width + 80, height: 4000) }
            .allowsHitTesting(group.showsChildren)
        }
        .background {
            // Follows the folder's animating height and fades on the same curve.
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.045))
                .opacity(open ? 1 : 0)
        }
        .frame(width: width, alignment: .trailing)
    }

    /// Height of the rows when open: how far they travel to hide behind the header.
    private var rowsFullHeight: CGFloat {
        let count = CGFloat(group.children.count)
        guard count > 0 else { return 0 }
        let gap = ShellMetrics.sidebarRowSpacing
        return gap + count * ShellMetrics.sidebarRowHeight + (count - 1) * gap
    }

}

private struct SidebarItemRow: View {
    @ObservedObject var model: TerminalModel
    @EnvironmentObject private var flightAnimator: SidebarFlightAnimator
    @AppStorage(SidebarDefaults.activityView) private var activityView = false
    let item: SidebarTabItem
    var previousItem: SidebarTabItem?
    var nextItem: SidebarTabItem?
    let width: CGFloat
    var acceptsPointer = true
    let renaming: SidebarRenameTarget?
    let closeTab: (UUID) -> Void
    let beginRename: (SidebarRenameTarget) -> Void
    let commitRename: (SidebarRenameTarget, String) -> Void
    let cancelRename: () -> Void

    var body: some View {
        row
            .background {
                SidebarSelectionChrome(
                    item: item,
                    previousItem: previousItem,
                    nextItem: nextItem,
                    selectedTabIDs: model.selectedTabIDs
                )
                .animation(.easeInOut(duration: 0.16), value: model.selectedTabIDs)
            }
            .geometryGroup()
            .sidebarRowMatch(.tab(item.members.first ?? item.id), enabled: acceptsPointer)
            .sidebarFlightFrame(
                item.members.first ?? item.id,
                form: .compactOpen,
                appearance: flightAppearance,
                enabled: acceptsPointer && !activityView && !item.isPair
            )
            .opacity(!activityView && flightAnimator.shouldHideForFlight(item.members.first ?? item.id, form: .compactOpen) ? 0 : 1)
            .animation(.easeOut(duration: 0.12), value: flightAnimator.shouldHideForFlight(item.members.first ?? item.id, form: .compactOpen))
    }

    @ViewBuilder
    private var row: some View {
        if item.isPair,
           let leading = model.tab(id: item.members[0]),
           let trailing = model.tab(id: item.members[1]) {
            CombinedSidebarRow(
                windowID: model.id,
                listRowID: item.id,
                leading: leading,
                trailing: trailing,
                selectedTabIDs: model.selectedTabIDs,
                leadingShortcutHint: model.showsTabShortcutHints ? model.tabShortcutNumber(for: leading.id) : nil,
                trailingShortcutHint: model.showsTabShortcutHints ? model.tabShortcutNumber(for: trailing.id) : nil,
                width: width,
                acceptsPointer: acceptsPointer,
                renaming: renaming,
                onSelect: { model.select($0) },
                onModifiedSelect: { id, shift, command in
                    model.select(id, shift: shift, command: command)
                },
                onPrepareDrag: { model.prepareSelectionForDrag($0) },
                onClose: closeTab,
                onSplitWithActive: { model.split(with: $0, on: .trailing) },
                onUnsplit: { model.unsplit(tabID: leading.id) },
                onArchive: {
                    flightAnimator.prepareSettle($0, activity: false)
                    model.settleTab($0)
                },
                onBeginRename: { beginRename(.tab($0)) },
                onDoubleClick: { model.focusTab($0) },
                onCommitRename: { commitRename(.tab($0), $1) },
                onCancelRename: cancelRename,
                onNewFolder: { _ = model.makeFolder(containing: $0) },
                onRemoveFromFolder: model.folderContaining(leading.id) == nil ? nil : { model.removeFromFolder($0) },
                folderDestinations: folderDestinations(for: leading.id)
            )
        } else if let session = model.tab(id: item.id) {
            SidebarRow(
                windowID: model.id,
                tabID: session.id,
                title: session.displayTitle,
                symbol: session.sidebarIcon,
                isSelected: model.selectedTabIDs.contains(session.id),
                isWorking: session.isWorking,
                shortcutHint: model.showsTabShortcutHints ? model.tabShortcutNumber(for: session.id) : nil,
                width: width,
                acceptsPointer: acceptsPointer,
                help: "\(session.displayTitle) — \(session.directory)",
                isRenaming: renaming == .tab(session.id),
                onSelect: { model.select(session.id) },
                onModifiedSelect: { shift, command in
                    model.select(session.id, shift: shift, command: command)
                },
                onPrepareDrag: { model.prepareSelectionForDrag(session.id) },
                onClose: { closeTab(session.id) },
                splitWithActiveEnabled: model.selectedID != session.id,
                onSplitWithActive: { model.split(with: session.id, on: .trailing) },
                onUnsplit: model.split(containing: session.id) == nil ? nil : { model.unsplit(tabID: session.id) },
                onArchive: {
                    flightAnimator.prepareSettle(session.id, activity: false)
                    model.settleTab(session.id)
                },
                onBeginRename: { beginRename(.tab(session.id)) },
                onDoubleClick: { model.focusTab(session.id) },
                onCommitRename: { commitRename(.tab(session.id), $0) },
                onCancelRename: cancelRename,
                onNewFolder: { _ = model.makeFolder(containing: session.id) },
                onRemoveFromFolder: model.folderContaining(session.id) == nil ? nil : { model.removeFromFolder(session.id) },
                folderDestinations: folderDestinations(for: session.id)
            )
        }
    }

    private var flightAppearance: SidebarFlightAppearance {
        let id = item.members.first ?? item.id
        let session = model.tab(id: id)
        return SidebarFlightAppearance(
            title: session?.displayTitle ?? "",
            symbol: session?.sidebarIcon ?? .terminal,
            selected: model.selectedTabIDs.contains(id),
            fill: model.selectedTabIDs.contains(id) ? 0.16 : 0
        )
    }

    private func folderDestinations(for tabID: UUID) -> [(title: String, handler: () -> Void)] {
        let current = model.folderContaining(tabID)?.id
        return model.folders.compactMap { folder in
            guard folder.id != current else { return nil }
            return (folder.name, { model.add(tabID, to: folder.id) })
        }
    }
}

/// One continuous Lume-style selection band. Each half records whether a
/// split-tab segment occupies it, then bridges the list's 1pt row spacing.
private struct SidebarSelectionChrome: View {
    let item: SidebarTabItem
    let previousItem: SidebarTabItem?
    let nextItem: SidebarTabItem?
    let selectedTabIDs: Set<UUID>

    private let cornerRadius: CGFloat = 7
    private var current: Occupancy { occupancy(of: item) }
    private var previous: Occupancy { occupancy(of: previousItem) }
    private var next: Occupancy { occupancy(of: nextItem) }

    var body: some View {
        GeometryReader { geometry in
            let spacing = ShellMetrics.sidebarRowSpacing
            let dividerWidth = item.members.count > 1 ? spacing : 0
            let halfWidth = (geometry.size.width - dividerWidth) / 2
            ZStack(alignment: .topLeading) {
                // One fill. Two translucent rects stacked on the seam read as a lighter line.
                if current.leading && current.trailing {
                    joinedBand(width: geometry.size.width, height: geometry.size.height, spacing: spacing)
                    if next.leading && !next.trailing {
                        gapBridge(width: halfWidth, spacing: spacing)
                            .offset(y: geometry.size.height)
                    }
                    if next.trailing && !next.leading {
                        gapBridge(width: halfWidth, spacing: spacing)
                            .offset(x: halfWidth + dividerWidth, y: geometry.size.height)
                    }
                } else {
                    if current.leading {
                        halfBand(leading: true, width: halfWidth, height: geometry.size.height, spacing: spacing)
                    }
                    if current.trailing {
                        halfBand(leading: false, width: halfWidth, height: geometry.size.height, spacing: spacing)
                            .offset(x: halfWidth + dividerWidth)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func joinedBand(width: CGFloat, height: CGFloat, spacing: CGFloat) -> some View {
        let extend = next.leading && next.trailing
        return UnevenRoundedRectangle(
            topLeadingRadius: previous.leading ? 0 : cornerRadius,
            bottomLeadingRadius: next.leading ? 0 : cornerRadius,
            bottomTrailingRadius: next.trailing ? 0 : cornerRadius,
            topTrailingRadius: previous.trailing ? 0 : cornerRadius,
            style: .continuous
        )
        .fill(selectionColor)
        .frame(width: width, height: height + (extend ? spacing : 0))
    }

    private func gapBridge(width: CGFloat, spacing: CGFloat) -> some View {
        Rectangle()
            .fill(selectionColor)
            .frame(width: width, height: spacing)
    }

    private func halfBand(leading: Bool, width: CGFloat, height: CGFloat, spacing: CGFloat) -> some View {
        UnevenRoundedRectangle(
            topLeadingRadius: (leading ? previous.leading : previous.trailing || current.leading) ? 0 : cornerRadius,
            bottomLeadingRadius: (leading ? next.leading : next.trailing || current.leading) ? 0 : cornerRadius,
            bottomTrailingRadius: (leading ? next.leading || current.trailing : next.trailing) ? 0 : cornerRadius,
            topTrailingRadius: (leading ? previous.leading || current.trailing : previous.trailing) ? 0 : cornerRadius,
            style: .continuous
        )
        .fill(selectionColor)
        .frame(
            width: width,
            height: height + ((leading ? next.leading : next.trailing) ? spacing : 0)
        )
    }

    private var selectionColor: Color {
        Color.primary.opacity(0.16)
    }

    private func occupancy(of item: SidebarTabItem?) -> Occupancy {
        guard let item, let first = item.members.first else { return Occupancy() }
        if item.members.count == 1 {
            let selected = selectedTabIDs.contains(first)
            return Occupancy(leading: selected, trailing: selected)
        }
        return Occupancy(
            leading: selectedTabIDs.contains(first),
            trailing: item.members.dropFirst().first.map(selectedTabIDs.contains) ?? false
        )
    }

    private struct Occupancy {
        var leading = false
        var trailing = false
    }
}

// MARK: - Sidebar row (28pt, 20px rounded-square tile)

private struct SidebarRow: View {
    let windowID: UUID
    let tabID: UUID
    let title: String
    let symbol: TerminalProgramIcon
    let isSelected: Bool
    var isWorking = false
    var shortcutHint: Int? = nil
    let width: CGFloat
    var acceptsPointer = true
    let help: String
    var isRenaming = false
    let onSelect: () -> Void
    var onModifiedSelect: ((Bool, Bool) -> Void)?
    var onPrepareDrag: (() -> Void)?
    let onClose: () -> Void
    var splitWithActiveEnabled = false
    var onSplitWithActive: (() -> Void)?
    var onUnsplit: (() -> Void)?
    var onArchive: (() -> Void)?
    var onBeginRename: () -> Void = {}
    var onDoubleClick: () -> Void = {}
    var onCommitRename: (String) -> Void = { _ in }
    var onCancelRename: () -> Void = {}
    var onNewFolder: (() -> Void)?
    var onRemoveFromFolder: (() -> Void)?
    var folderDestinations: [(title: String, handler: () -> Void)] = []

    @ObservedObject private var hover = TabDragCoordinator.shared

    private var isHovered: Bool { hover.hoveredRowKey == tabID }

    var body: some View {
        rowChrome
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(backgroundColor)
                    .animation(.easeInOut(duration: 0.14), value: isHovered)
                    .animation(.easeInOut(duration: 0.16), value: isSelected)
            }
            .overlay {
                if !isRenaming, acceptsPointer {
                    TabRowHitRepresentable(
                        windowID: windowID,
                        tabID: tabID,
                        title: title,
                        symbol: symbol,
                        onSelect: onSelect,
                        onModifiedSelect: onModifiedSelect,
                        onPrepareDrag: onPrepareDrag,
                        onClose: onClose,
                        onHover: { _ in },
                        splitWithActiveEnabled: splitWithActiveEnabled,
                        onSplitWithActive: onSplitWithActive,
                        onUnsplit: onUnsplit,
                        onArchive: onArchive,
                        onRename: onBeginRename,
                        onDoubleClick: onDoubleClick,
                        onNewFolder: onNewFolder,
                        onRemoveFromFolder: onRemoveFromFolder,
                        folderDestinations: folderDestinations,
                        closeButtonEnabled: shortcutHint == nil
                    )
                }
            }
            .frame(width: width)
            .contentShape(
                .focusEffect,
                RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .help(help)
    }

    @ViewBuilder
    private var rowChrome: some View {
        if isRenaming {
            label
        } else {
            Button(action: onSelect) { label }
                .buttonStyle(.plain)
        }
    }

    private var label: some View {
        HStack(spacing: 8) {
            SidebarTile(symbol: symbol, boxable: true)
            SidebarTitleLabel(
                title: title,
                isSelected: isSelected,
                isRenaming: isRenaming,
                isWorking: isWorking,
                onCommit: onCommitRename,
                onCancel: onCancelRename
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, isHovered && !isRenaming && shortcutHint == nil ? TabCloseMetrics.side + TabCloseMetrics.trailingInset : 0)
            .animation(.easeInOut(duration: TabCloseMetrics.fadeDuration), value: isHovered)
            Spacer(minLength: 0)
            if let shortcutHint {
                SidebarShortcutHint(number: shortcutHint)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: ShellMetrics.sidebarRowHeight)
        .animation(.easeOut(duration: 0.12), value: shortcutHint)
        .contentShape(
            .interaction,
            RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
    }

    private var backgroundColor: Color {
        if isSelected {
            return .clear
        }
        if isHovered {
            return Color.primary.opacity(0.075)
        }
        return .clear
    }
}

private struct CombinedSidebarRow: View {
    @EnvironmentObject private var flightAnimator: SidebarFlightAnimator
    @AppStorage(SidebarDefaults.activityView) private var activityView = false
    let windowID: UUID
    let listRowID: UUID
    let leading: TerminalSession
    let trailing: TerminalSession
    let selectedTabIDs: Set<UUID>
    var leadingShortcutHint: Int? = nil
    var trailingShortcutHint: Int? = nil
    let width: CGFloat
    var acceptsPointer = true
    let renaming: SidebarRenameTarget?
    let onSelect: (UUID) -> Void
    let onModifiedSelect: (UUID, Bool, Bool) -> Void
    let onPrepareDrag: (UUID) -> Void
    let onClose: (UUID) -> Void
    let onSplitWithActive: (UUID) -> Void
    let onUnsplit: () -> Void
    let onArchive: (UUID) -> Void
    let onBeginRename: (UUID) -> Void
    let onDoubleClick: (UUID) -> Void
    let onCommitRename: (UUID, String) -> Void
    let onCancelRename: () -> Void
    let onNewFolder: (UUID) -> Void
    var onRemoveFromFolder: ((UUID) -> Void)?
    var folderDestinations: [(title: String, handler: () -> Void)] = []

    @ObservedObject private var hover = TabDragCoordinator.shared

    private var hoveringLeading: Bool { hover.hoveredRowKey == leading.id }
    private var hoveringTrailing: Bool { hover.hoveredRowKey == trailing.id }

    private var showsDivider: Bool {
        !hoveringLeading && !hoveringTrailing
            && !selectedTabIDs.contains(leading.id) && !selectedTabIDs.contains(trailing.id)
    }

    var body: some View {
        HStack(spacing: 0) {
            segment(
                session: leading,
                isSelected: selectedTabIDs.contains(leading.id),
                isHovered: hoveringLeading,
                shortcutHint: leadingShortcutHint
            )
            ZStack {
                Rectangle()
                    .fill(Color.primary.opacity(0.14))
                    .padding(.vertical, 6)
                    .opacity(showsDivider ? 1 : 0)
                    .animation(.easeInOut(duration: 0.14), value: showsDivider)
            }
            .frame(width: ShellMetrics.sidebarRowSpacing)
            segment(
                session: trailing,
                isSelected: selectedTabIDs.contains(trailing.id),
                isHovered: hoveringTrailing,
                shortcutHint: trailingShortcutHint
            )
        }
        .frame(height: ShellMetrics.sidebarRowHeight)
        .frame(width: width)
        .help("\(leading.displayTitle) / \(trailing.displayTitle)")
    }

    @ViewBuilder
    private func segment(
        session: TerminalSession,
        isSelected: Bool,
        isHovered: Bool,
        shortcutHint: Int?
    ) -> some View {
        let renamingThis = renaming == .tab(session.id)
        Group {
            if renamingThis {
            segmentLabel(session: session, isSelected: isSelected, isHovered: isHovered, shortcutHint: shortcutHint)
        } else {
            Button {
                onSelect(session.id)
            } label: {
                segmentLabel(session: session, isSelected: isSelected, isHovered: isHovered, shortcutHint: shortcutHint)
            }
            .buttonStyle(.plain)
            .overlay {
                if acceptsPointer {
                TabRowHitRepresentable(
                    windowID: windowID,
                    tabID: session.id,
                    listRowID: listRowID,
                    title: session.displayTitle,
                    symbol: session.sidebarIcon,
                    onSelect: { onSelect(session.id) },
                    onModifiedSelect: { shift, command in
                        onModifiedSelect(session.id, shift, command)
                    },
                    onPrepareDrag: { onPrepareDrag(session.id) },
                    onClose: { onClose(session.id) },
                    onHover: { _ in },
                    splitWithActiveEnabled: false,
                    onSplitWithActive: { onSplitWithActive(session.id) },
                    onUnsplit: onUnsplit,
                    onArchive: { onArchive(session.id) },
                    onRename: { onBeginRename(session.id) },
                    onDoubleClick: { onDoubleClick(session.id) },
                    onNewFolder: { onNewFolder(session.id) },
                    onRemoveFromFolder: onRemoveFromFolder.map { remove in { remove(session.id) } },
                    folderDestinations: folderDestinations,
                    closeButtonEnabled: shortcutHint == nil
                )
                }
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityLabel(session.displayTitle)
            }
        }
        .sidebarFlightFrame(
            session.id,
            form: .compactOpen,
            appearance: SidebarFlightAppearance(
                title: session.displayTitle,
                symbol: session.sidebarIcon,
                selected: isSelected,
                fill: isSelected ? 0.16 : 0
            ),
            enabled: acceptsPointer && !activityView
        )
        .opacity(!activityView && flightAnimator.shouldHideForFlight(session.id, form: .compactOpen) ? 0 : 1)
        .animation(.easeOut(duration: 0.12), value: flightAnimator.shouldHideForFlight(session.id, form: .compactOpen))
    }

    private func segmentLabel(
        session: TerminalSession,
        isSelected: Bool,
        isHovered: Bool,
        shortcutHint: Int?
    ) -> some View {
        HStack(spacing: 8) {
            SidebarTile(symbol: session.sidebarIcon, boxable: true)
            SidebarTitleLabel(
                title: session.displayTitle,
                isSelected: isSelected,
                isRenaming: renaming == .tab(session.id),
                isWorking: session.isWorking,
                onCommit: { onCommitRename(session.id, $0) },
                onCancel: onCancelRename
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, isHovered && renaming != .tab(session.id) && shortcutHint == nil ? TabCloseMetrics.side + TabCloseMetrics.trailingInset : 0)
            .animation(.easeInOut(duration: TabCloseMetrics.fadeDuration), value: isHovered)
            Spacer(minLength: 0)
            if let shortcutHint {
                SidebarShortcutHint(number: shortcutHint)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeOut(duration: 0.12), value: shortcutHint)
        .background {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(segmentBackground(isSelected: isSelected, isHovered: isHovered))
                .animation(.easeInOut(duration: 0.14), value: isHovered)
                .animation(.easeInOut(duration: 0.16), value: isSelected)
        }
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func segmentBackground(isSelected: Bool, isHovered: Bool) -> Color {
        if isSelected {
            return .clear
        }
        if isHovered {
            return Color.primary.opacity(0.075)
        }
        return .clear
    }
}

// MARK: - Folder row

private struct FolderSidebarRow: View {
    let windowID: UUID
    let folder: TabFolder
    let isActive: Bool
    let width: CGFloat
    let isRenaming: Bool
    let onToggle: () -> Void
    let onBeginRename: () -> Void
    let onCommitRename: (String) -> Void
    let onCancelRename: () -> Void
    let onDelete: () -> Void
    let onClose: () -> Void

    @ObservedObject private var hover = TabDragCoordinator.shared
    @AppStorage(SidebarDefaults.activityView) private var showsActivity = false

    private var isHovered: Bool { hover.hoveredRowKey == folder.id }

    var body: some View {
        HStack(spacing: 8) {
            SidebarTile(symbol: "folder.fill", boxable: true)

            SidebarTitleLabel(
                title: folder.name,
                isSelected: isActive,
                isRenaming: isRenaming,
                onCommit: onCommitRename,
                onCancel: onCancelRename
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, isHovered && !isRenaming ? TabCloseMetrics.side + TabCloseMetrics.trailingInset : 0)
            .animation(.easeInOut(duration: TabCloseMetrics.fadeDuration), value: isHovered)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(height: ShellMetrics.sidebarRowHeight)
        .frame(width: width)
        .background {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(backgroundColor)
                .animation(.easeInOut(duration: 0.14), value: isHovered)
                .animation(.easeInOut(duration: 0.16), value: isActive)
        }
        .overlay {
            if !isRenaming, !showsActivity {
                TabRowHitRepresentable(
                    windowID: windowID,
                    tabID: nil,
                    listRowID: folder.id,
                    title: folder.name,
                    symbol: "folder.fill",
                    onSelect: onToggle,
                    onClose: onClose,
                    onHover: { _ in },
                    onRename: onBeginRename,
                    onDeleteFolder: onDelete,
                    isFolder: true
                )
            }
        }
        .geometryGroup()
        // The activity view has no folder row: this one clears out at once when it opens, and
        // slides back from its first tab's row when it closes (see `SidebarActivityList`).
        .opacity(showsActivity ? 0 : 1)
        .animation(showsActivity ? .easeOut(duration: 0.06) : nil, value: showsActivity)
        .sidebarRowMatch(.folder(folder.id))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(folder.name), folder")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: folder.collapsed ? "Expand" : "Collapse", onToggle)
    }

    private var backgroundColor: Color {
        if isActive { return Color.primary.opacity(0.16) }
        if isHovered { return Color.primary.opacity(0.075) }
        return .clear
    }
}

struct SidebarShortcutHint: View {
    let number: Int

    var body: some View {
        Text("⌘\(number)")
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// One text view draws the label and edits it. Swapping in a field editor moves the glyphs.
private struct SidebarTitleLabel: View {
    let title: String
    let isSelected: Bool
    let isRenaming: Bool
    var isWorking = false
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    var body: some View {
        let showsSpinner = isWorking && !isRenaming
        HStack(spacing: 2) {
            if showsSpinner {
                SidebarWorkingSpinner(isSelected: isSelected)
            }
            SidebarInlineName(
                text: ProgramActivity.sidebarTitle(title, isWorking: showsSpinner),
                isSelected: isSelected,
                isRenaming: isRenaming,
                onCommit: onCommit,
                onCancel: onCancel
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SidebarWorkingSpinner: View {
    var isSelected: Bool
    private static let frames = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧"]
    private static let interval: TimeInterval = 0.08

    var body: some View {
        TimelineView(.periodic(from: .now, by: Self.interval)) { context in
            let tick = Int(context.date.timeIntervalSinceReferenceDate / Self.interval)
            Text(Self.frames[tick % Self.frames.count])
                .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                .foregroundStyle(.primary)
        }
        .accessibilityHidden(true)
    }
}

struct SidebarInlineName: View {
    var text: String
    var isSelected: Bool
    var isRenaming: Bool
    var onCommit: (String) -> Void
    var onCancel: () -> Void
    var horizontalInset: CGFloat = 2

    var body: some View {
        if isRenaming {
            SidebarInlineNameEditor(
                text: text,
                isSelected: isSelected,
                isRenaming: isRenaming,
                onCommit: onCommit,
                onCancel: onCancel,
                horizontalInset: horizontalInset
            )
        } else {
            Text(text)
                .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, horizontalInset)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct SidebarInlineNameEditor: NSViewRepresentable {
    var text: String
    var isSelected: Bool
    var isRenaming: Bool
    var onCommit: (String) -> Void
    var onCancel: () -> Void
    var horizontalInset: CGFloat = 2

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SidebarInlineNameScrollView {
        let scroll = SidebarInlineNameScrollView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.focusRingType = .none
        scroll.verticalScrollElasticity = .none
        scroll.horizontalScrollElasticity = .none

        let textView = SidebarInlineNameView(frame: NSRect(x: 0, y: 0, width: 80, height: 16))
        textView.delegate = context.coordinator
        textView.autoresizingMask = NSView.AutoresizingMask.width
        scroll.documentView = textView
        scroll.nameView = textView
        apply(to: textView, context: context)
        return scroll
    }

    func updateNSView(_ nsView: SidebarInlineNameScrollView, context: Context) {
        guard let textView = nsView.nameView else { return }
        apply(to: textView, context: context)
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: SidebarInlineNameScrollView,
        context: Context
    ) -> CGSize? {
        let font = Self.labelFont(selected: isSelected)
        let line = ceil(nsView.nameView?.layoutManager?.defaultLineHeight(for: font) ?? font.boundingRectForFont.height)
        let width = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 80
        return CGSize(width: width, height: line)
    }

    private func apply(to textView: SidebarInlineNameView, context: Context) {
        if textView.horizontalInset != horizontalInset {
            textView.horizontalInset = horizontalInset
            textView.textContainerInset = NSSize(width: horizontalInset, height: 0)
        }
        textView.onCommit = onCommit
        textView.onCancel = onCancel
        textView.labelFont = Self.labelFont(selected: isSelected)
        textView.textColor = .labelColor
        textView.insertionPointColor = .labelColor

        let wasEditing = textView.isEditingMode
        let firstApply = !context.coordinator.didApplyOnce
        context.coordinator.didApplyOnce = true

        if !isRenaming || !wasEditing {
            if textView.string != text {
                textView.string = text
            }
        }
        textView.restyle()

        textView.isEditingMode = isRenaming
        if wasEditing && !isRenaming {
            textView.string = text
            textView.restyle()
            textView.resetScroll()
        }

        let entersEditing = isRenaming && !wasEditing && !firstApply
        if entersEditing || (firstApply && isRenaming) {
            textView.prepareEditingSession()
            DispatchQueue.main.async { [weak textView] in
                guard let textView, textView.isEditingMode, textView.window != nil else { return }
                textView.window?.makeFirstResponder(textView)
                textView.selectAllDeferred()
            }
        }
    }

    private static func labelFont(selected: Bool) -> NSFont {
        NSFont.systemFont(ofSize: 13, weight: selected ? .medium : .regular)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var didApplyOnce = false

        func textDidEndEditing(_ notification: Notification) {
            guard let textView = notification.object as? SidebarInlineNameView else { return }
            textView.commitUnlessCancelled()
        }
    }
}

final class SidebarInlineNameScrollView: NSScrollView {
    weak var nameView: SidebarInlineNameView?

    override func layout() {
        super.layout()
        guard let nameView else { return }
        var frame = nameView.frame
        frame.origin = .zero
        frame.size.height = contentSize.height
        if !nameView.isEditingMode || frame.width < contentSize.width {
            frame.size.width = contentSize.width
        }
        if nameView.frame != frame { nameView.frame = frame }
        nameView.restyle()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard nameView?.isEditingMode == true else { return nil }
        return super.hitTest(point)
    }

    override func scrollWheel(with event: NSEvent) {
        nextResponder?.scrollWheel(with: event)
    }
}

/// Label and editor are this same view, so the glyphs do not move when renaming starts.
final class SidebarInlineNameView: NSTextView {
    var onCommit: ((String) -> Void)?
    var onCancel: (() -> Void)?
    private var cancelled = false
    private var committed = false
    private var mouseDownMonitor: Any?
    private var appliedStyle: String?
    var horizontalInset: CGFloat = 2
    /// Read this, never `font`: `font` returns the first character's face, a regular-weight fallback when a title starts with a symbol like ✳.
    var labelFont = NSFont.systemFont(ofSize: 13, weight: .regular) {
        didSet { if labelFont != oldValue { restyle() } }
    }

    var isEditingMode = false {
        didSet {
            guard isEditingMode != oldValue else { return }
            isEditable = isEditingMode
            isSelectable = isEditingMode
            if !isEditingMode {
                updateInsertionPointStateAndRestartTimer(false)
                setSelectedRange(NSRange(location: 0, length: 0))
                removeMouseDownMonitor()
                if window?.firstResponder === self {
                    window?.makeFirstResponder(nil)
                }
            }
            restyle()
        }
    }

    override convenience init(frame frameRect: NSRect) {
        let container = NSTextContainer(size: NSSize(width: frameRect.width, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        let layout = NSLayoutManager()
        layout.addTextContainer(container)
        let storage = NSTextStorage()
        storage.addLayoutManager(layout)
        self.init(frame: frameRect, textContainer: container)
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        drawsBackground = false
        isRichText = false
        isEditable = false
        isSelectable = false
        isVerticallyResizable = false
        isHorizontallyResizable = false
        focusRingType = .none
        textContainerInset = NSSize(width: horizontalInset, height: 0)
        textContainer?.lineFragmentPadding = 0
        textContainer?.maximumNumberOfLines = 1
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        font = labelFont
        textColor = .labelColor
        insertionPointColor = .labelColor
    }

    func prepareEditingSession() {
        cancelled = false
        committed = false
    }

    func restyle() {
        guard let container = textContainer, let layoutManager else { return }
        let font = labelFont
        let mark = "\(isEditingMode)|\(font.fontName)|\(font.pointSize)|\(string)|\(Int(bounds.width))|\(Int(bounds.height))"
        if mark == appliedStyle { return }
        appliedStyle = mark
        let selection = selectedRange()
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = isEditingMode ? .byClipping : .byTruncatingTail
        style.alignment = .left
        let color = textColor ?? .labelColor
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style,
        ]
        typingAttributes = attributes
        if let storage = textStorage, storage.length > 0 {
            storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
            if isEditingMode { setSelectedRange(selection) }
        }
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = 1
        let lineHeight = layoutManager.defaultLineHeight(for: font)
        let vertical = max(0, (bounds.height - lineHeight) / 2)
        let inset = NSSize(width: horizontalInset, height: vertical)
        if textContainerInset != inset { textContainerInset = inset }

        if isEditingMode {
            container.widthTracksTextView = false
            container.containerSize = NSSize(
                width: CGFloat.greatestFiniteMagnitude,
                height: CGFloat.greatestFiniteMagnitude
            )
            isHorizontallyResizable = true
            layoutManager.ensureLayout(for: container)
            let used = ceil(layoutManager.usedRect(for: container).width)
            let width = max(enclosingScrollView?.contentSize.width ?? bounds.width, used + horizontalInset * 2)
            if abs(frame.width - width) > 0.5 {
                var next = frame
                next.size.width = width
                frame = next
            }
        } else {
            isHorizontallyResizable = false
            container.widthTracksTextView = false
            let visible = enclosingScrollView?.contentSize.width ?? bounds.width
            container.containerSize = NSSize(
                width: max(0, visible - horizontalInset * 2),
                height: CGFloat.greatestFiniteMagnitude
            )
        }
    }

    func resetScroll() {
        guard let scrollView = enclosingScrollView else { return }
        var next = frame
        next.origin.x = 0
        next.size.width = scrollView.contentSize.width
        frame = next
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    override func becomeFirstResponder() -> Bool {
        guard isEditingMode else { return false }
        let accepted = super.becomeFirstResponder()
        if accepted { installMouseDownMonitor() }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { removeMouseDownMonitor() }
        return resigned
    }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)),
             #selector(NSResponder.insertLineBreak(_:)),
             #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            commitUnlessCancelled()
            window?.makeFirstResponder(nil)
        case #selector(NSResponder.cancelOperation(_:)),
             #selector(NSStandardKeyBindingResponding.complete(_:)):
            cancelled = true
            onCancel?()
            window?.makeFirstResponder(nil)
        default:
            super.doCommand(by: selector)
        }
    }

    func selectAllDeferred() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isEditingMode, self.window?.firstResponder === self else { return }
            self.setSelectedRange(NSRange(location: 0, length: (self.string as NSString).length))
        }
    }

    func commitUnlessCancelled() {
        guard isEditingMode, !cancelled, !committed else { return }
        committed = true
        onCommit?(string)
    }

    private func installMouseDownMonitor() {
        guard mouseDownMonitor == nil else { return }
        mouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let window = self.window, event.window === window, window.firstResponder === self else {
                return event
            }
            let host = self.enclosingScrollView ?? self
            let point = host.convert(event.locationInWindow, from: nil)
            guard !host.bounds.contains(point) else { return event }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, window.firstResponder === self else { return }
                window.makeFirstResponder(nil)
            }
            return event
        }
    }

    private func removeMouseDownMonitor() {
        if let mouseDownMonitor { NSEvent.removeMonitor(mouseDownMonitor) }
        mouseDownMonitor = nil
    }

    isolated deinit {
        if let mouseDownMonitor { NSEvent.removeMonitor(mouseDownMonitor) }
    }
}

// MARK: - Tab icons

struct SidebarTile: View {
    let symbol: TerminalProgramIcon
    var size: CGFloat = 20
    var boxable = false

    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(SidebarDefaults.tabIconStyle) private var tabIconStyleRaw = SidebarDefaults.defaultTabIconStyle.rawValue

    private var iconStyle: TabIconStyle {
        TabIconStyle(rawValue: tabIconStyleRaw) ?? SidebarDefaults.defaultTabIconStyle
    }

    var body: some View {
        if boxable {
            switch iconStyle {
            case .plain:
                plain
            case .boxed:
                box
            case .soft:
                softBox
            }
        } else {
            plain
        }
    }

    private var plain: some View {
        glyph(size: size * 0.76, tint: .primary.opacity(0.78))
            .frame(width: size, height: size)
    }

    private func glyph(size: CGFloat, tint: Color, weight: Font.Weight = .regular) -> some View {
        TerminalProgramIconView(icon: symbol, size: size, tint: tint, weight: weight)
            .id(symbol)
            .transition(.opacity)
            .animation(.easeOut(duration: 0.12), value: symbol)
    }

    private var box: some View {
        let style = IconBoxStyle(dark: colorScheme == .dark)
        let shape = RoundedRectangle(cornerRadius: size * IconBoxStyle.cornerRatio, style: .continuous)
        return shape
            .fill(LinearGradient(
                colors: [Color(nsColor: style.top), Color(nsColor: style.bottom)],
                startPoint: .top,
                endPoint: .bottom
            ))
            .shadow(
                color: Color(nsColor: style.shadow),
                radius: IconBoxStyle.shadowBlur,
                x: 0,
                y: IconBoxStyle.shadowDrop
            )
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: style.rim.map { Color(nsColor: $0) },
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: IconBoxStyle.rimWidth
                )
            }
            .overlay {
                glyph(size: size * IconBoxStyle.glyphRatio, tint: Color(nsColor: style.glyph))
            }
            .frame(width: size, height: size)
    }

    private var softBox: some View {
        let shape = RoundedRectangle(cornerRadius: size * SoftIconBoxStyle.cornerRatio, style: .continuous)
        let ratio: CGFloat
        if case .asset = symbol {
            ratio = SoftIconBoxStyle.assetGlyphRatio
        } else {
            ratio = SoftIconBoxStyle.glyphRatio
        }
        return ZStack {
            shape
                .fill(Color.primary.opacity(SoftIconBoxStyle.fillOpacity(dark: colorScheme == .dark)))
            glyph(size: size * ratio, tint: .primary, weight: .medium)
        }
        .frame(width: size, height: size)
    }
}
