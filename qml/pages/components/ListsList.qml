import QtQuick 2.2
import Sailfish.Silica 1.0
import "../../lib/API.js" as Logic

// The user's lists (GET /api/v1/lists), with the number of accounts in each.
// Mastodon lists have no icon of their own, so an emoji at the start of the
// title is shown as the list's icon. Tapping a list opens its timeline.
SilicaListView {
    id: listsList

    property string title: qsTr("Lists")
    property bool loading: false
    property bool loadFailed: false
    property double lastLoaded: 0

    // creating a list
    property string createError: ""
    property bool creating: false
    // a list was created while the lists were loading: load them once more
    property bool reloadPending: false
    property bool canCreate: !creating
                             && (createField.text.trim().length > 0 || createField.inputMethodComposing)
    // open the account search when the list has been created, unless the user
    // has gone to another page in the meantime
    property bool addMembersNext: false
    property var createPage: null

    signal openDrawer (bool setDrawer)

    model: ListModel { id: listModel }

    header: PageHeader {
        title: listsList.title
    }

    PullDownMenu {
        MenuItem {
            text: qsTr("Reload")
            onClicked: listsList.reload()
        }
        MenuItem {
            text: qsTr("Create list")
            onClicked: listsList.toggleCreate()
        }
    }

    // Confirmation for deleting a list
    RemorseItem {
        id: remorseRemoveList
    }

    delegate: ListItem {
        id: delegate

        property var parts: Logic.splitLeadingEmoji(model.list_title)

        width: parent.width
        contentHeight: Math.max(listIcon.height, listInfo.height) + Theme.paddingLarge * 2

        // The list's emoji, or a people icon when the title has none
        Item {
            id: listIcon
            width: Theme.iconSizeMedium
            height: Theme.iconSizeMedium
            anchors {
                left: parent.left
                leftMargin: Theme.horizontalPageMargin
                verticalCenter: parent.verticalCenter
            }

            Label {
                visible: delegate.parts.emoji !== ""
                text: delegate.parts.emoji
                font.pixelSize: Theme.fontSizeExtraLarge
                anchors.centerIn: parent
            }

            Icon {
                visible: delegate.parts.emoji === ""
                source: "image://theme/icon-m-people"
                highlighted: delegate.highlighted
                anchors.centerIn: parent
            }
        }

        Column {
            id: listInfo
            anchors {
                left: listIcon.right
                leftMargin: Theme.paddingLarge
                right: parent.right
                rightMargin: Theme.horizontalPageMargin
                verticalCenter: parent.verticalCenter
            }

            Label {
                width: parent.width
                text: delegate.parts.text
                color: delegate.highlighted ? Theme.highlightColor : Theme.primaryColor
                truncationMode: TruncationMode.Fade
            }

            Label {
                width: parent.width
                text: model.list_members < 0 ? " "
                                             : qsTr("%n user(s)", "", model.list_members)
                font.pixelSize: Theme.fontSizeExtraSmall
                color: delegate.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                truncationMode: TruncationMode.Fade
            }
        }

        // Press and hold: edit (show the members) or delete the list
        menu: ContextMenu {
            MenuItem {
                text: qsTr("Edit list")
                onClicked: {
                    var page = pageStack.push(Qt.resolvedUrl("../ListMembersPage.qml"), {
                                                  "listId": model.list_id,
                                                  "listTitle": model.list_title
                                              })
                    page.membersChanged.connect(listsList.membersChanged)
                }
            }
            MenuItem {
                text: qsTr("Delete list")
                onClicked: {
                    var listId = model.list_id
                    remorseRemoveList.execute(delegate, qsTr("Deleting list"), function() {
                        listWorker.sendMessage({
                                                   "conf": Logic.conf,
                                                   "method": "DELETE",
                                                   "params": [],
                                                   "action": "lists/" + listId
                                               })
                    })
                }
            }
        }

        onClicked: pageStack.push(Qt.resolvedUrl("../ListPage.qml"), {
                                      "listId": model.list_id,
                                      "listTitle": model.list_title
                                  })
    }

    ViewPlaceholder {
        enabled: listsList.count === 0 && !listsList.loading
        text: listsList.loadFailed ? qsTr("Could not load lists") : qsTr("No lists")
        hintText: listsList.loadFailed ? "" : qsTr("Lists you make on Mastodon are shown here")
    }

    BusyIndicator {
        size: BusyIndicatorSize.Large
        anchors.centerIn: parent
        running: (listsList.loading && listsList.count === 0) || listsList.addMembersNext
    }

    VerticalScrollDecorator {}

    // Room below the last list, so the input field does not cover it
    footer: Item {
        width: listsList.width
        height: createBar.visible ? createBar.height : 0
    }

    // Create a list: input field at the bottom of the screen
    Item {
        id: createBar
        visible: false
        width: parent.width
        height: createColumn.height + Theme.paddingLarge * 2
        anchors.bottom: parent.bottom

        // Dims the lists behind the field
        Rectangle {
            anchors.fill: parent
            color: Theme.overlayBackgroundColor
            opacity: .8
        }

        Column {
            id: createColumn
            width: parent.width
            spacing: Theme.paddingMedium
            opacity: .9
            anchors.verticalCenter: parent.verticalCenter

            Label {
                visible: createError !== ""
                width: parent.width
                leftPadding: Theme.horizontalPageMargin
                rightPadding: Theme.horizontalPageMargin
                text: createError
                wrapMode: Text.Wrap
                color: Theme.errorColor
            }

            Row {
                id: createRow
                width: parent.width

                // An emoji first in the title is shown as the list's icon
                IconButton {
                    id: emojiButton
                    width: Theme.itemSizeSmall
                    height: Theme.itemSizeSmall
                    icon {
                        source: "../../images/icon-m-emoji.svg?"
                        color: Theme.primaryColor
                        width: Theme.iconSizeSmallPlus
                        fillMode: Image.PreserveAspectFit
                    }
                    onClicked: {
                        Qt.inputMethod.commit()
                        pageStack.push(Qt.resolvedUrl("EmojiSelect.qml"), { "textField": createField })
                    }
                }

                TextField {
                    id: createField
                    width: parent.width - emojiButton.width
                    textLeftMargin: Theme.paddingSmall
                    text: ""
                    placeholderText: qsTr("List title")
                    color: Theme.highlightColor
                    opacity: .96
                    EnterKey.enabled: listsList.canCreate
                    EnterKey.highlighted: true
                    EnterKey.iconSource: "image://theme/icon-m-accept"
                    EnterKey.onClicked: listsList.submitCreate(false)
                }
            }

            // Create the list and go on to search for accounts to add to it
            IconButton {
                id: createNextButton
                anchors {
                    right: parent.right
                    rightMargin: Theme.horizontalPageMargin
                }
                icon.source: "image://theme/icon-m-forward"
                enabled: listsList.canCreate
                onClicked: listsList.submitCreate(true)
            }
        }
    }

    // Hide and show the navigation panel while scrolling, like the other timelines
    property real scrollOffset: 0
    onContentYChanged: {
        if (Math.abs(contentY - scrollOffset) > Theme.itemSizeMedium) {
            openDrawer(contentY - scrollOffset > 0 ? false : true)
            scrollOffset = contentY
        }
    }

    WorkerScript {
        id: listWorker
        source: "../../lib/Worker.js"
        onMessage: {
            // A list was created: reload to show it
            if (messageObject.method === "POST" && messageObject.action === "lists") {
                creating = false
                createTimeout.stop()
                if (messageObject.success) {
                    // also when the answer came after the timeout
                    if (createError !== "") closeCreate()
                    listsList.reloadSoon()
                    if (addMembersNext && messageObject.data && pageStack.currentPage === createPage)
                        openAddMembers(String(messageObject.data.id), messageObject.data.title)
                    addMembersNext = false
                } else {
                    showCreateError(messageObject.status
                                    ? qsTr("The server did not create the list (error %1)").arg(messageObject.status)
                                    : qsTr("Could not create the list. Check the connection and try again."))
                }
                return
            }
            // Accounts were added to a new list: reload to show how many
            if (messageObject.mode === "addListMembers") {
                listsList.reloadSoon()
                return
            }
            // A list deleted on the server: remove it here too
            if (messageObject.method === "DELETE" && messageObject.action
                    && messageObject.action.indexOf("lists/") === 0) {
                if (messageObject.success) {
                    var deletedId = messageObject.action.substring(6)
                    for (var d = listModel.count - 1; d >= 0; d--) {
                        if (listModel.get(d).list_id === deletedId) {
                            listModel.remove(d)
                            break
                        }
                    }
                }
                return
            }
            if (messageObject.action !== "lists") return
            // The number of accounts in one list
            if (messageObject.mode === "listMembers") {
                for (var i = 0; i < listModel.count; i++) {
                    if (listModel.get(i).list_id === messageObject.listId) {
                        listModel.setProperty(i, "list_members", messageObject.count)
                        break
                    }
                }
                return
            }
            loadTimeout.stop()
            listsList.loading = false
            listsList.loadFailed = !messageObject.success
            if (messageObject.success)
                listsList.lastLoaded = Date.now()
            listsList.reloadIfPending()
        }
    }

    // Members were added or removed on the members page: update the count
    function membersChanged(listId, delta) {
        for (var i = 0; i < listModel.count; i++) {
            if (listModel.get(i).list_id === listId) {
                if (listModel.get(i).list_members >= 0)
                    listModel.setProperty(i, "list_members", Math.max(0, listModel.get(i).list_members + delta))
                break
            }
        }
    }

    function reload() {
        if (loading) return
        loading = true
        loadTimeout.restart()
        listWorker.sendMessage({
                                   "action": "lists",
                                   "method": "GET",
                                   "mode": "followedLists",
                                   "model": listModel,
                                   "params": [],
                                   "conf": Logic.conf
                               })
    }

    // Reload now, or when the loading in progress is done
    function reloadSoon() {
        if (loading) reloadPending = true
        else reload()
    }

    function reloadIfPending() {
        if (!reloadPending) return
        reloadPending = false
        reload()
    }

    // Called when the page is shown: lists made or changed elsewhere show up,
    // without asking the server more than once a minute
    function reloadIfStale() {
        if (Date.now() - lastLoaded > 60 * 1000)
            reload()
    }

    // ---- Create a list ----

    function toggleCreate() {
        if (createBar.visible)
            closeCreate()
        else
            openCreate()
    }

    function openCreate() {
        createError = ""
        createField.text = ""
        createBar.visible = true
        createField.forceActiveFocus()
    }

    function closeCreate() {
        createError = ""
        createBar.visible = false
    }

    // Show the field again, with the title still in it
    function showCreateError(message) {
        addMembersNext = false
        createError = message
        createBar.visible = true
    }

    // addMembers: go on to the account search when the list has been created
    function submitCreate(addMembers) {
        if (creating) return
        Qt.inputMethod.commit()
        var name = createField.text.trim()
        if (name === "") return
        createError = ""
        createBar.visible = false
        creating = true
        createPage = pageStack.currentPage
        addMembersNext = addMembers
        createTimeout.restart()
        listWorker.sendMessage({
                                   "conf": Logic.conf,
                                   "method": "POST",
                                   "params": { "title": name },
                                   "action": "lists"
                               })
    }

    // Search for accounts to add to a list that was just created
    function openAddMembers(listId, listTitle) {
        var page = pageStack.push(Qt.resolvedUrl("../AddMembersPage.qml"), { "listTitle": listTitle })
        page.accountsChosen.connect(function(accountIds) {
            if (!accountIds || accountIds.length === 0) return
            listWorker.sendMessage({
                                       "conf": Logic.conf,
                                       "method": "POST",
                                       "mode": "addListMembers",
                                       "count": accountIds.length,
                                       "params": { "account_ids": accountIds },
                                       "action": "lists/" + listId + "/accounts"
                                   })
        })
    }

    // The worker sends no answer when no account is logged in
    Timer {
        id: loadTimeout
        interval: 30 * 1000
        onTriggered: {
            listsList.loading = false
            listsList.reloadIfPending()
        }
    }

    // Nothing heard from the server in time. The list may still have been
    // created, so ask the user to check before trying again
    Timer {
        id: createTimeout
        interval: 30 * 1000
        onTriggered: {
            creating = false
            showCreateError(qsTr("No answer from the server. Check your lists before trying again."))
        }
    }

    Timer {
        id: initialLoadTimer
        interval: 400
        running: true
        onTriggered: listsList.reload()
    }
}
